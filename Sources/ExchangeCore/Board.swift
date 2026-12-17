import Foundation
import Combine

public enum Screen: String, CaseIterable, Sendable { case market, watch, plan }
public enum RequestProblem: Sendable { case unavailable, empty, limited }

/// All settings are scoped to this app. Market snapshots and history stay in memory.
@MainActor public final class Board: ObservableObject {
    private let preferences: UserDefaults
    private let client: MarketClient
    private let clock: @Sendable () -> Int
    private var marketTask: Task<Void, Never>?
    private var historyTask: Task<Void, Never>?
    private var cache: [Int: [PricePoint]] = [:]
    private var nextExpiry = Int.max
    private var retryAt = 0
    private var historyRetryAt = 0
    @Published public private(set) var snapshot: PriceSnapshot
    @Published public private(set) var ranked: [Flip] = []
    @Published public private(set) var favorites: Set<Int>
    @Published public private(set) var now: Int
    @Published public private(set) var loading = false
    @Published public private(set) var loadingHistory = false
    @Published public private(set) var problem: RequestProblem?
    @Published public private(set) var historyProblem: RequestProblem?
    @Published public private(set) var history: [PricePoint] = []
    @Published public private(set) var activeID: Int?
    @Published public var search = "" { didSet { reconcile() } }
    @Published public var page: Screen = .market { didSet { reconcile() } }
    @Published public var favoritesOnly = false
    @Published public var rules = Screening() {
        didSet { if rules.maxAge != oldValue.maxAge { rank() } else { reconcile() } }
    }
    @Published public var sort: SortMode { didSet { save(sort.rawValue, "sort"); rank() } }
    @Published public var arabic: Bool { didSet { save(arabic, "arabic") } }
    @Published public var quantity = "1"
    @Published public var budget: String {
        didSet { if let value = Coins.parse(budget) { save(value, "budget") } }
    }
    @Published public var capPercent: Int { didSet { save(capPercent, "cap") } }
    public static let taxCaps = [1_000_000, 2_500_000, 5_000_000, 10_000_000]
    @Published public var taxCap: Int {
        didSet { save(taxCap, "taxCap"); rank() }
    }
    @Published public var taxPercent: Int {
        didSet { save(taxPercent, "tax"); rank() }
    }

    public init(preferences: UserDefaults = .standard, client: MarketClient = MarketClient(),
                clock: @escaping @Sendable () -> Int = { Int(Date().timeIntervalSince1970) }) {
        self.preferences = preferences
        self.client = client
        self.clock = clock
        let timestamp = clock()
        self.now = timestamp
        self.snapshot = Sample.market(at: timestamp)
        let language = Locale.preferredLanguages.first?.hasPrefix("ar") == true
        self.arabic = (preferences.object(forKey: "ge.arabic") as? Bool) ?? language
        self.favorites = Set((preferences.array(forKey: "ge.favorites") as? [Int] ?? []).filter { $0 > 0 })
        self.sort = SortMode(rawValue: preferences.string(forKey: "ge.sort") ?? "") ?? .adjusted
        let saved = preferences.integer(forKey: "ge.budget")
        self.budget = String((1...Coins.maximumBudget).contains(saved) ? saved : 5_000_000)
        let cap = preferences.integer(forKey: "ge.cap")
        self.capPercent = [10, 25, 50, 100].contains(cap) ? cap : 25
        let tax = preferences.object(forKey: "ge.tax") as? Int ?? 2
        self.taxPercent = (0...5).contains(tax) ? tax : 2
        let taxCap = preferences.integer(forKey: "ge.taxCap")
        self.taxCap = Self.taxCaps.contains(taxCap) ? taxCap : 5_000_000
        rank()
    }

    public var isSample: Bool { snapshot.sample }
    public var active: Flip? { ranked.first { $0.id == activeID } }
    public var visible: [Flip] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = Coins.parse(query, maximum: 10_000_000)
        return ranked.filter {
            rules.matches($0) && (page != .watch || favorites.contains($0.id)) &&
            (query.isEmpty || $0.quote.name.localizedCaseInsensitiveContains(query) || $0.id == id)
        }
    }
    public var plan: Plan {
        let funds = Coins.parse(budget) ?? 0
        let candidates = ranked.filter { rules.matches($0) && (!favoritesOnly || favorites.contains($0.id)) }
        return Exchange.plan(candidates, budget: funds, cap: Coins.cap(budget: funds, percent: capPercent))
    }
    public var hiddenFavorites: Int {
        let ids = Set(ranked.lazy.filter { self.rules.matches($0) }.map(\.id))
        return favorites.subtracting(ids).count
    }

    public func star(_ id: Int) {
        if favorites.contains(id) { favorites.remove(id) } else { favorites.insert(id) }
        save(favorites.sorted(), "favorites")
        reconcile()
    }

    public func select(_ id: Int?) {
        guard id != activeID else { return }
        cancelHistory()
        activeID = id
        quantity = "1"
        showLocalHistory()
    }

    public func resetFilters() {
        search = ""
        rules = Screening()
    }

    /// Refreshes age labels and local rankings, never the network.
    public func tick() {
        let timestamp = clock()
        guard timestamp != now else { return }
        let rerank = timestamp / 30 != now / 30 || timestamp < now || timestamp >= nextExpiry
        now = timestamp
        if !isSample && rerank { rank() }
    }

    public var waitForMarket: Int { max(0, retryAt - now) }
    public var waitForHistory: Int { max(0, historyRetryAt - now) }

    public func requestMarket() {
        tick()
        guard !loading, waitForMarket == 0 else { return }
        loading = true
        problem = nil
        cancelHistory()
        retryAt = now + 10
        let client = self.client
        marketTask = Task { [weak self] in
            do {
                let result = try await client.fetch()
                guard let self, !Task.isCancelled else { return }
                self.snapshot = result
                self.now = self.clock()
                self.retryAt = self.now + 60
                self.cache.removeAll()
                self.applySnapshot()
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.tick()
                self.problem = Self.classify(error)
                self.retryAt = self.now + (self.problem == .limited ? 60 : 10)
            }
            self?.loading = false
            self?.marketTask = nil
        }
    }

    public func cancelMarket() {
        marketTask?.cancel()
        marketTask = nil
        loading = false
    }

    public func returnToSample() {
        cancelMarket()
        cancelHistory()
        cache.removeAll()
        now = clock()
        snapshot = Sample.market(at: now)
        problem = nil
        applySnapshot()
    }

    public func requestHistory() {
        let requested = activeID
        tick()
        guard !isSample, !loading, !loadingHistory, waitForHistory == 0,
              let id = activeID, requested == id, cache[id] == nil else { return }
        loadingHistory = true
        historyProblem = nil
        historyRetryAt = now + 3
        let client = self.client
        historyTask = Task { [weak self] in
            do {
                let points = try await client.history(for: id)
                guard let self, !Task.isCancelled, self.activeID == id else { return }
                if self.cache.count >= 25 { self.cache.removeAll() }
                self.cache[id] = points
                self.history = points
            } catch {
                guard let self, !Task.isCancelled, self.activeID == id else { return }
                self.historyProblem = Self.classify(error)
                self.historyRetryAt = self.clock() + (self.historyProblem == .limited ? 60 : 5)
            }
            self?.loadingHistory = false
            self?.historyTask = nil
        }
    }

    public func cancelHistory() {
        historyTask?.cancel()
        historyTask = nil
        loadingHistory = false
        historyProblem = nil
    }

    private func save(_ value: Any, _ key: String) { preferences.set(value, forKey: "ge." + key) }

    private func applySnapshot() {
        cancelHistory()
        quantity = "1"
        rank()
        showLocalHistory()
    }

    private func rank() {
        ranked = Exchange.rank(snapshot.quotes, now: isSample ? snapshot.fetched : now,
                               taxPercent: taxPercent, taxCap: taxCap, sort: sort)
        // A quote leaves the eligible set on the first tick past its age limit,
        // even when the next periodic re-ranking is several seconds away.
        nextExpiry = .max
        if !isSample && rules.maxAge > 0 && rules.maxAge < Int.max - 1 {
            for flip in ranked {
                guard let older = flip.age, older <= rules.maxAge else { continue }
                let (expiry, overflow) = now.addingReportingOverflow(rules.maxAge - older + 1)
                if !overflow { nextExpiry = min(expiry, nextExpiry) }
            }
        }
        reconcile()
    }

    private func reconcile() {
        if page == .plan { cancelHistory(); return }
        let rows = visible
        if !rows.contains(where: { $0.id == activeID }) { select(rows.first?.id) }
    }

    private func showLocalHistory() {
        guard let active else { history = []; return }
        history = isSample ? Sample.history(active.quote, at: snapshot.fetched) : cache[active.id] ?? []
    }

    private static func classify(_ error: Error) -> RequestProblem {
        switch error as? FeedError {
        case .rateLimited: return .limited
        case .incomplete, .invalidResponse, .tooLarge: return .empty
        default: return .unavailable
        }
    }
}
