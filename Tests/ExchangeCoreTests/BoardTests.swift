import ExchangeCore
import Foundation
import Testing
import os

private final class TemporaryPreferences {
    let name = "GEFlips.tests." + UUID().uuidString
    let store: UserDefaults

    init() throws {
        store = try #require(UserDefaults(suiteName: name))
    }

    deinit { store.removePersistentDomain(forName: name) }
}

/// The board and feed share a main actor so a test can pause a specific reply,
/// change selection, then deliver the old reply even after cancellation.
@MainActor private final class BoardFeed: PriceTransport {
    var requests: [PriceRoute] = []
    var failures: [PriceRoute: FeedError] = [:]
    var pauseNext: PriceRoute?
    private var pending: CheckedContinuation<Void, Never>?
    private(set) var cancelled: [PriceRoute] = []
    var paused: Bool { pending != nil }
    var historyIDs: [Int] {
        requests.compactMap { if case .history(let id) = $0 { id } else { nil } }
    }

    func resume() {
        let reply = pending
        pending = nil
        pauseNext = nil
        reply?.resume()
    }

    func data(for route: PriceRoute) async throws -> Data {
        requests.append(route)
        let failure = failures[route]
        if pauseNext == route {
            pauseNext = nil
            await withCheckedContinuation { pending = $0 }
            if Task.isCancelled { cancelled.append(route) }
        }
        if let failure { throw failure }
        let json: String
        switch route {
        case .mapping:
            json = """
            [{"id":9,"name":"Copper ore","members":false,"limit":10},
             {"id":4151,"name":"قوس خشبي","members":true,"limit":3},
             {"id":81,"name":"Old ore","members":false,"limit":8},
             {"id":86,"name":"Unknown age","members":true,"limit":10}]
            """
        case .latest:
            // At 120029 the first item is exactly one hour old and the third is one second older.
            json = """
            {"data":{
              "9":{"low":100,"high":130,"lowTime":116429,"highTime":120025},
              "4151":{"low":200,"high":230,"lowTime":120000,"highTime":120022},
              "81":{"low":10,"high":20,"lowTime":116428,"highTime":120000},
              "86":{"low":10,"high":20,"highTime":120000}
            }}
            """
        case .volume:
            json = """
            {"timestamp":33629,"data":{
              "9":{"highPriceVolume":100,"lowPriceVolume":10},
              "4151":{"highPriceVolume":70}
            }}
            """
        case .history(let id):
            json = """
            {"itemId":\(id),"data":[
              {"timestamp":110000,"avgLowPrice":\(id)},
              {"timestamp":115000,"avgHighPrice":\(id + 10)}
            ]}
            """
        }
        return Data(json.utf8)
    }
}

@MainActor struct BoardTests {
    private let preferences: TemporaryPreferences
    private let feed: BoardFeed
    private let clock: OSAllocatedUnfairLock<Int>
    private let board: Board

    init() throws {
        let preferences = try TemporaryPreferences()
        let feed = BoardFeed()
        let clock = OSAllocatedUnfairLock(initialState: 120_029)
        self.preferences = preferences
        self.feed = feed
        self.clock = clock
        board = Board(preferences: preferences.store, client: MarketClient(transport: feed),
                      clock: { clock.withLock { $0 } })
    }

    private func reopen() -> Board {
        Board(preferences: preferences.store, client: MarketClient(transport: feed),
              clock: { [clock] in clock.withLock { $0 } })
    }

    private func advance(_ seconds: Int, tick: Bool = true) {
        clock.withLock { $0 += seconds }
        if tick { board.tick() }
    }

    /// Only wait for an observable event. The deadline bounds a broken implementation.
    private func waitFor(_ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !ready() && ContinuousClock.now < deadline {
            try Task.checkCancellation()
            await Task.yield()
        }
        try #require(ready())
    }

    private func loadMarket() async throws {
        board.requestMarket()
        try #require(board.loading)
        try await waitFor { !board.loading }
        try #require(!board.isSample && board.problem == nil)
    }

    private func loadHistory() async throws {
        board.requestHistory()
        try #require(board.loadingHistory)
        try await waitFor { !board.loadingHistory }
        try #require(!board.history.isEmpty && board.historyProblem == nil)
    }

    @Test func settingsSurviveRelaunchButSearchAndDownloadedDataDoNot() async throws {
        board.arabic = true
        board.sort = .margin
        board.taxPercent = 0
        board.capPercent = 50
        board.budget = "١٬٢٥٠"
        board.budget = "12.5"
        #expect(board.plan.allocations.isEmpty)
        board.star(4151)
        board.star(9)
        board.star(9)
        try await loadMarket()
        board.search = "خشبي"
        board.quantity = "3"
        try await loadHistory()
        board.rules.membership = .members
        board.page = .watch
        let keys = preferences.store.persistentDomain(forName: preferences.name)?.keys
        #expect(Set(keys?.map { $0 } ?? []) == ["ge.arabic", "ge.sort", "ge.tax", "ge.cap", "ge.budget", "ge.favorites"])

        let fresh = reopen()
        #expect(fresh.arabic && fresh.sort == .margin)
        #expect(fresh.taxPercent == 0 && fresh.capPercent == 50)
        #expect(fresh.budget == "1250" && fresh.favorites == [4151])
        #expect(fresh.isSample && fresh.page == .market)
        #expect(fresh.search.isEmpty && fresh.quantity == "1" && fresh.rules == Screening())
        #expect(fresh.history != board.history)
        #expect(feed.historyIDs == [4151])
    }

    @Test func invalidPreferencesFallBackToSafeDefaults() {
        let store = preferences.store
        store.set(-1, forKey: "ge.budget")
        store.set(7, forKey: "ge.cap")
        store.set(105, forKey: "ge.tax")
        store.set("obsolete", forKey: "ge.sort")
        store.set([0, -1, 9, 9], forKey: "ge.favorites")
        let fresh = reopen()
        #expect(fresh.budget == "5000000" && fresh.capPercent == 25)
        #expect(fresh.taxPercent == 2 && fresh.sort == .adjusted)
        #expect(fresh.favorites == [9])
    }

    @Test func sampleNavigationAndClockStayOffline() throws {
        #expect(board.isSample)
        let initial = board.ranked
        board.select(379)
        let quote = try #require(board.active?.quote)
        let expected = Sample.history(quote, at: board.now)
        #expect(board.history == expected)
        board.star(379)
        board.page = .watch
        board.requestHistory()
        advance(86_400)
        #expect(board.ranked == initial)
        #expect(board.history == expected)
        #expect(board.activeID == 379)
        #expect(!board.loadingHistory && !board.loading && feed.requests.isEmpty)
    }

    @Test func arabicAndEnglishSearchReconcileSelectionAndFilters() async throws {
        try await loadMarket()
        board.arabic = true
        for query in ["  cOpPeR  ", "9", "٩"] {
            board.search = query
            #expect(board.visible.map(\.id) == [9] && board.activeID == 9)
        }
        board.quantity = "6"
        board.arabic = false
        for query in [" خشبي ", "٤٬١٥١", "4151"] {
            board.search = query
            #expect(board.visible.map(\.id) == [4151] && board.activeID == 4151)
        }
        #expect(board.quantity == "1")
        board.rules.membership = .free
        #expect(board.visible.isEmpty && board.active == nil && board.history.isEmpty)
        board.resetFilters()
        #expect(board.search.isEmpty && board.rules == Screening())
        board.rules.minimumVolume = 110
        board.rules.minimumMargin = 28
        board.rules.maxBuy = 100
        #expect(board.visible.map(\.id) == [9])
        board.rules.maxBuy = 99
        #expect(board.visible.isEmpty)
        board.resetFilters()
        board.rules.membership = .members
        #expect(board.visible.map(\.id) == [4151])
        #expect(feed.historyIDs.isEmpty)
    }

    @Test func watchlistAndPlannerUseFiltersButPlanningIgnoresSearch() async throws {
        try await loadMarket()
        board.star(4151)
        board.star(81)
        board.page = .watch
        #expect(board.visible.map(\.id) == [4151] && board.activeID == 4151)
        #expect(board.hiddenFavorites == 1)
        board.star(4151)
        #expect(board.activeID == nil && board.visible.isEmpty)
        board.star(4151)
        board.search = "unmatched"
        board.page = .plan
        board.sort = .margin
        board.budget = "١٬٠٠٠"
        board.capPercent = 50
        #expect(board.plan.allocations.map(\.id) == [9, 4151])
        #expect(board.plan.allocations.map(\.quantity) == [5, 2])
        #expect(board.plan.used == 900 && board.plan.profit == 192)
        board.favoritesOnly = true
        #expect(board.plan.allocations.map(\.id) == [4151])
        board.rules.membership = .free
        #expect(board.plan.allocations.isEmpty)
        board.resetFilters()
        board.capPercent = 100
        let row = try #require(board.plan.allocations.first)
        board.page = .market
        board.select(row.id)
        board.quantity = String(row.quantity)
        #expect(board.activeID == 4151 && board.quantity == "3")
        board.taxPercent = 0
        #expect(board.active?.net == 30 && board.plan.profit == 90)
        #expect(feed.historyIDs.isEmpty)
    }

    @Test func inclusiveFreshnessExpiresOneSecondLaterWithinTheSameClockBucket() async throws {
        advance(-1)
        try await loadMarket()
        board.select(81)
        #expect(board.active?.age == 3_600)
        #expect(Set(board.visible.map(\.id)) == [9, 81, 4151])
        advance(1)
        #expect(board.visible.map(\.id) == [9, 4151])
        #expect(board.activeID == 9)
        #expect(board.active?.age == 3_600)
        advance(1)
        #expect(board.visible.map(\.id) == [4151])
        board.rules.maxAge = 0
        #expect(Set(board.visible.map(\.id)) == [9, 81, 86, 4151])
        #expect(feed.requests.count == 3)
    }

    @Test func marketDeduplicatesRequestsAndEnforcesRefreshCooldown() async throws {
        board.requestMarket()
        board.requestMarket()
        try #require(board.loading)
        try await waitFor { !board.loading }
        #expect(!board.isSample && board.problem == nil)
        #expect(Set(feed.requests) == [.mapping, .latest, .volume])
        #expect(feed.requests.count == 3 && board.waitForMarket == 60)
        advance(59)
        board.requestMarket()
        #expect(!board.loading && board.waitForMarket == 1)
        advance(1)
        try await loadMarket()
        #expect(feed.requests.count == 6 && feed.historyIDs.isEmpty)
        #expect(board.waitForMarket == 60)
    }

    @Test(arguments: [FeedError.rateLimited, .incomplete, .invalidResponse, .tooLarge, .invalidRequest])
    func marketErrorsPreservePreviousSnapshotAndAllowRetry(_ error: FeedError) async throws {
        try await loadMarket()
        board.select(4151)
        try await loadHistory()
        let previous = board.snapshot
        let chart = board.history
        advance(60)
        feed.failures[.mapping] = error
        board.requestMarket()
        try await waitFor { !board.loading }
        let delay = error == .rateLimited ? 60 : 10
        let problem: RequestProblem = error == .rateLimited ? .limited : error == .invalidRequest ? .unavailable : .empty
        #expect(board.problem == problem && board.waitForMarket == delay)
        #expect(board.snapshot == previous && board.history == chart)
        advance(delay - 1)
        board.requestMarket()
        #expect(!board.loading && board.waitForMarket == 1)
        feed.failures = [:]
        advance(1)
        try await loadMarket()
        #expect(board.history.isEmpty && board.activeID == 4151)
    }

    @Test func cancelledMarketCannotReportALateErrorAfterASuccessfulRetry() async throws {
        let initial = board.snapshot
        feed.failures[.mapping] = .rateLimited
        feed.pauseNext = .mapping
        defer { feed.resume() }
        board.requestMarket()
        try await waitFor { feed.paused }
        board.cancelMarket()
        #expect(!board.loading && board.waitForMarket == 10)
        feed.failures = [:]
        advance(10)
        try await loadMarket()
        let replacement = board.snapshot
        #expect(replacement != initial)
        feed.resume()
        try await waitFor { feed.cancelled == [.mapping] }
        #expect(board.snapshot == replacement && board.problem == nil)
        #expect(board.waitForMarket == 60)
    }

    @Test func returningToSampleDiscardsAPendingRefreshAndStaysOffline() async throws {
        try await loadMarket()
        board.select(4151)
        try await loadHistory()
        advance(60)
        feed.pauseNext = .latest
        defer { feed.resume() }
        board.requestMarket()
        try await waitFor { feed.paused }
        board.select(9)
        board.requestHistory()
        #expect(!board.loadingHistory)
        board.returnToSample()
        let sample = board.snapshot
        #expect(sample.sample && !board.loading && board.problem == nil)
        feed.resume()
        try await waitFor { feed.cancelled == [.latest] }
        advance(60)
        board.requestHistory()
        #expect(board.snapshot == sample && feed.historyIDs == [4151])
        #expect(!board.history.isEmpty && !board.loadingHistory)
    }

    @Test func failedRefreshCannotMakeTheClockSkipAnExpiry() async throws {
        try await loadMarket()
        board.rules.maxAge = 89
        advance(60)
        try #require(board.activeID == 4151 && board.active?.age == 89)
        feed.pauseNext = .mapping
        feed.failures[.mapping] = .incomplete
        defer { feed.resume() }
        board.requestMarket()
        try await waitFor { feed.paused }
        advance(1, tick: false)
        feed.resume()
        try await waitFor { !board.loading }
        board.tick()
        #expect(board.problem == .empty)
        #expect(board.visible.isEmpty && board.activeID == nil)
        board.requestHistory()
        #expect(!board.loadingHistory && feed.historyIDs.isEmpty)
    }

    @Test func historyRequiresAnExplicitRequestAndIsCachedByIDUntilRefresh() async throws {
        try await loadMarket()
        board.rules.maxAge = 0
        board.select(4151)
        board.select(9)
        #expect(board.history.isEmpty && feed.historyIDs.isEmpty)
        board.requestHistory()
        board.requestHistory()
        try await waitFor { !board.loadingHistory }
        let first = board.history
        #expect(first.first?.low == 9 && first.last?.high == 19)
        board.select(4151)
        board.requestHistory()
        #expect(board.history.isEmpty && !board.loadingHistory && board.waitForHistory == 3)
        advance(3)
        try await loadHistory()
        #expect(board.history.first?.low == 4151)
        advance(3)
        board.select(9)
        #expect(board.history == first)
        board.requestHistory()
        #expect(!board.loadingHistory && feed.historyIDs == [9, 4151])
        board.select(4151)
        #expect(board.history.first?.low == 4151)
        advance(54)
        try await loadMarket()
        #expect(board.history.isEmpty)
        board.select(9)
        #expect(board.history.isEmpty && feed.historyIDs == [9, 4151])
        try await loadHistory()
        #expect(feed.historyIDs == [9, 4151, 9])
    }

    @Test(arguments: [FeedError.rateLimited, .incomplete, .invalidRequest])
    func historyErrorsAreSeparateFromTheMarketAndRespectRetryDelay(_ error: FeedError) async throws {
        try await loadMarket()
        board.select(4151)
        feed.failures[.history(4151)] = error
        board.requestHistory()
        try await waitFor { !board.loadingHistory }
        let delay = error == .rateLimited ? 60 : 5
        let issue: RequestProblem = error == .rateLimited ? .limited : error == .incomplete ? .empty : .unavailable
        #expect(board.historyProblem == issue && board.waitForHistory == delay)
        #expect(board.history.isEmpty && board.problem == nil && !board.isSample)
        feed.failures = [:]
        advance(delay - 1)
        board.requestHistory()
        #expect(!board.loadingHistory && board.waitForHistory == 1)
        advance(1)
        try await loadHistory()
        #expect(feed.historyIDs == [4151, 4151])
    }

    @Test func expirationDuringClickDoesNotRequestTheReplacementSelection() async throws {
        try await loadMarket()
        board.select(9)
        try #require(board.activeID == 9)
        advance(1, tick: false)
        board.requestHistory()
        #expect(board.activeID == 4151 && !board.loadingHistory)
        #expect(board.waitForHistory == 0 && feed.historyIDs.isEmpty)
        try await loadHistory()
        #expect(feed.historyIDs == [4151])
    }

    @Test func lateHistoryForPreviousSelectionCannotOverwriteCurrentChart() async throws {
        try await loadMarket()
        board.rules.maxAge = 0
        board.select(9)
        feed.pauseNext = .history(9)
        defer { feed.resume() }
        board.requestHistory()
        try await waitFor { feed.paused }
        board.select(4151)
        #expect(!board.loadingHistory && board.history.isEmpty)
        advance(3)
        try await loadHistory()
        let current = board.history
        feed.resume()
        try await waitFor { feed.cancelled == [.history(9)] }
        #expect(board.activeID == 4151 && board.history == current)
        board.select(9)
        #expect(board.history.isEmpty && board.historyProblem == nil)
    }

    @Test(arguments: ["cancel", "plan", "refresh", "sample"])
    func changingContextCancelsHistoryAndRejectsLateErrors(_ action: String) async throws {
        try await loadMarket()
        advance(60)
        board.select(4151)
        feed.failures[.history(4151)] = .rateLimited
        feed.pauseNext = .history(4151)
        defer { feed.resume() }
        board.requestHistory()
        try await waitFor { feed.paused }
        switch action {
        case "cancel": board.cancelHistory()
        case "plan": board.page = .plan
        case "refresh": try await loadMarket()
        default: board.returnToSample()
        }
        #expect(!board.loadingHistory)
        let current = board.history
        feed.resume()
        try await waitFor { feed.cancelled == [.history(4151)] }
        #expect(board.history == current && board.historyProblem == nil)
        #expect(board.waitForHistory <= 3)
        if action == "sample" {
            #expect(board.isSample && !current.isEmpty)
            board.requestHistory()
            #expect(!board.loadingHistory)
        } else {
            #expect(!board.isSample && current.isEmpty)
        }
        #expect(feed.historyIDs == [4151])
    }
}
