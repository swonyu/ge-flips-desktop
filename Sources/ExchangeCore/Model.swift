// GE Flips by swonyu
// The caller supplies a snapshot and clock. No player session or network is needed.

public struct Quote: Identifiable, Hashable, Codable, Sendable {
    public let id: Int
    public let name: String
    public let members: Bool
    public let buy: Int
    public let sell: Int
    public let limit: Int
    public let volume: Int
    public let lowTime: Int?
    public let highTime: Int?
    public let highAlch: Int?

    public init(
        id: Int, name: String, members: Bool, buy: Int, sell: Int, limit: Int, volume: Int,
        lowTime: Int? = nil, highTime: Int? = nil, highAlch: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.members = members
        self.buy = buy
        self.sell = sell
        self.limit = limit
        self.volume = volume
        self.lowTime = lowTime
        self.highTime = highTime
        self.highAlch = highAlch
    }

    fileprivate var oldestTrade: Int? {
        guard let lowTime, lowTime > 0, let highTime, highTime > 0 else { return nil }
        return min(lowTime, highTime)
    }
}

public struct Flip: Identifiable, Hashable, Sendable {
    public let quote: Quote
    public var id: Int { quote.id }
    public let tax: Int
    /// Profit per item after sell tax, in gp.
    public let net: Int
    /// Return on the buy price, in percent.
    public let roi: Double
    public let potential: Int
    public let hourly: Double
    public let adjusted: Double
    public let confidence: Double
    /// Age in seconds of the older trade. Both timestamps must be present.
    public let age: Int?
    /// Only a profitable alternative with a known nature rune price is shown.
    public let alchProfit: Int?
    public let alchHourly: Double?
}

public enum SortMode: String, CaseIterable, Identifiable, Sendable {
    case potential, margin, roi, hourly, adjusted, volume
    public var id: String { rawValue }
}

public struct Allocation: Identifiable, Hashable, Sendable {
    public let flip: Flip
    public var id: Int { flip.id }
    public let quantity: Int
    public let cost: Int
    public let profit: Int
}

public struct Plan: Hashable, Sendable {
    public let allocations: [Allocation]
    public let used: Int
    public let profit: Int
    /// Estimated gp/hour for the quantities actually funded.
    public let adjusted: Double
    /// Sum of squared shares of invested capital. Unspent gp are excluded.
    public let concentration: Double
}

public enum Exchange: Sendable {
    private static let natureRuneID = 561
    private static let windowHours = 4.0

    /// OSRS Wiki, Grand Exchange tax exemptions. IDs include all energy potion doses.
    /// https://oldschool.runescape.wiki/w/Grand_Exchange#Exempt_from_tax
    public static let taxExemptIDs: Set<Int> = [
        233, 315, 329, 347, 351, 355, 361, 365, 379, 558, 806, 807, 808, 882, 884, 886,
        952, 1733, 1735, 1755, 1785, 1891, 2140, 2142, 2309, 2327, 2347, 2552,
        3008, 3010, 3012, 3014, 3853, 5325, 5329, 5331, 5341, 5343,
        8007, 8008, 8009, 8010, 8011, 8013, 8794, 13190, 28790, 28824
    ]

    /// Rank the whole snapshot. The caller can filter by volume, membership or age afterward.
    public static func rank(
        _ quotes: [Quote], now: Int, taxPercent: Int = 2, taxCap: Int = 5_000_000,
        sort: SortMode = .potential
    ) -> [Flip] {
        let rate = min(100, max(0, taxPercent))
        let cap = max(0, taxCap)
        var byID: [Int: Quote] = [:]
        var runePrice = 0
        var runeTime = 0

        for quote in quotes where quote.id > 0 && quote.sell > 0 {
            // Only the instant-buy leg is needed for a rune, even if it has no spread.
            if quote.id == natureRuneID {
                let time = max(0, quote.highTime ?? 0)
                if (time, quote.sell) > (runeTime, runePrice) {
                    runeTime = time
                    runePrice = quote.sell
                }
            }
            guard quote.buy > 0, quote.limit >= 0, quote.volume >= 0,
                  quote.name.contains(where: { !$0.isWhitespace }) else { continue }
            if let existing = byID[quote.id], !prefer(quote, over: existing) { continue }
            byID[quote.id] = quote
        }

        var flips: [Flip] = []
        flips.reserveCapacity(byID.count)
        for quote in byID.values where quote.sell > quote.buy {
            let sell = quote.sell
            // Split before multiplication to preserve integer flooring even at Int.max.
            let tax = taxExemptIDs.contains(quote.id) || sell < 50
                ? 0 : min(cap, (sell / 100) * rate + (sell % 100) * rate / 100)
            let net = sell - quote.buy - tax
            guard net > 0 else { continue }
            let (potential, overflow) = net.multipliedReportingOverflow(by: quote.limit)
            guard !overflow else { continue } // Exclude totals that cannot be represented in gp.
            let age = now > 0 ? quote.oldestTrade.map { max(0, now - $0) } : nil
            let confidence = confidence(for: age)
            let hourly = Double(potential) / windowHours
            let alchProfit = quote.highAlch.flatMap { value -> Int? in
                guard runePrice > 0, value > runePrice, value - runePrice > quote.buy else { return nil }
                return value - runePrice - quote.buy
            }
            let casts = quote.limit > 0 ? min(1_200, Double(quote.limit) / windowHours) : 1_200
            flips.append(Flip(
                quote: quote, tax: tax, net: net, roi: Double(net) / Double(quote.buy) * 100,
                potential: potential, hourly: hourly, adjusted: hourly * confidence,
                confidence: confidence, age: age, alchProfit: alchProfit,
                alchHourly: alchProfit.map { Double($0) * casts }
            ))
        }
        flips.sort { left, right in
            switch sort {
            case .potential, .hourly:
                // The window is fixed. Use the exact integer even beyond Double's precision.
                if left.potential != right.potential { return left.potential > right.potential }
            case .margin:
                if left.net != right.net { return left.net > right.net }
            case .roi:
                if left.roi != right.roi { return left.roi > right.roi }
            case .adjusted:
                if left.adjusted != right.adjusted { return left.adjusted > right.adjusted }
            case .volume:
                if left.quote.volume != right.quote.volume { return left.quote.volume > right.quote.volume }
            }
            return left.id < right.id
        }
        return flips
    }

    /// Spend in the order supplied. A positive cap is an amount of gp per item.
    public static func plan(_ flips: [Flip], budget: Int, cap: Int = 0) -> Plan {
        var remaining = max(0, budget)
        var seen: Set<Int> = []
        var allocations: [Allocation] = []
        var profit = 0
        var adjusted = 0.0
        for flip in flips {
            if remaining == 0 || profit == Int.max { break }
            let quote = flip.quote
            guard quote.buy > 0, quote.limit > 0, flip.net > 0, seen.insert(flip.id).inserted else { continue }
            let spendable = cap > 0 ? min(remaining, cap) : remaining
            // Division bounds both products and the cumulative profit before arithmetic.
            let quantity = min(quote.limit, spendable / quote.buy, (Int.max - profit) / flip.net)
            guard quantity > 0 else { continue }
            let cost = quantity * quote.buy
            let gain = quantity * flip.net
            allocations.append(Allocation(flip: flip, quantity: quantity, cost: cost, profit: gain))
            remaining -= cost
            profit += gain
            adjusted += flip.adjusted * (Double(quantity) / Double(quote.limit))
        }
        let used = max(0, budget) - remaining
        let concentration = allocations.reduce(0.0) { total, allocation in
            let share = Double(allocation.cost) / Double(used)
            return total + share * share
        }
        return Plan(allocations: allocations, used: used, profit: profit,
                    adjusted: adjusted, concentration: concentration)
    }

    /// Fresh for 90 seconds, then a linear decline to a quarter at three hours.
    private static func confidence(for age: Int?) -> Double {
        guard let age, age < 10_800 else { return 0.25 }
        guard age > 90 else { return 1 }
        return 1 - 0.75 * Double(age - 90) / Double(10_800 - 90)
    }

    /// Prefer the freshest complete pair before checking profitability. Equal-time
    /// duplicates use stable secondary fields so input order never decides the result.
    private static func prefer(_ lhs: Quote, over rhs: Quote) -> Bool {
        let left = (lhs.oldestTrade ?? 0, lhs.highTime ?? 0, lhs.lowTime ?? 0, lhs.volume)
        let right = (rhs.oldestTrade ?? 0, rhs.highTime ?? 0, rhs.lowTime ?? 0, rhs.volume)
        if left != right { return left > right }
        if lhs.buy != rhs.buy { return lhs.buy > rhs.buy }
        if lhs.sell != rhs.sell { return lhs.sell < rhs.sell }
        if lhs.limit != rhs.limit { return lhs.limit < rhs.limit }
        if lhs.members != rhs.members { return lhs.members }
        if lhs.highAlch != rhs.highAlch {
            guard let value = lhs.highAlch else { return false }
            return rhs.highAlch.map { value > $0 } ?? true
        }
        if (lhs.highTime == nil) != (rhs.highTime == nil) { return lhs.highTime != nil }
        if (lhs.lowTime == nil) != (rhs.lowTime == nil) { return lhs.lowTime != nil }
        return lhs.name.utf8.lexicographicallyPrecedes(rhs.name.utf8)
    }
}
