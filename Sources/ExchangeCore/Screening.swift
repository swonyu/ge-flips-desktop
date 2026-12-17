import Foundation

public enum Membership: Int, CaseIterable, Sendable {
    case all, free, members
}

public extension Flip {
    /// The historical plugin flags fewer than three full buy limits traded per day.
    var thinVolume: Bool { quote.limit > 0 && quote.volume / 3 < quote.limit }
}

public struct Screening: Equatable, Sendable {
    public var membership: Membership = .all
    public var minimumMargin = 1
    public var minimumVolume = 0
    public var maxAge = 3_600
    public var minBuy = 0
    public var maxBuy = 0
    public var maxSell = 0
    public init() {}

    public func matches(_ flip: Flip) -> Bool {
        switch membership {
        case .all: break
        case .free: if flip.quote.members { return false }
        case .members: if !flip.quote.members { return false }
        }
        if flip.net < minimumMargin || flip.quote.volume < minimumVolume { return false }
        if flip.quote.buy < minBuy { return false }
        if maxBuy > 0, flip.quote.buy > maxBuy { return false }
        if maxSell > 0, flip.quote.sell > maxSell { return false }
        if maxAge > 0, flip.age.map({ $0 <= maxAge }) != true { return false }
        return true
    }
}

public enum Coins {
    public static let maximumBudget = 1_000_000_000_000
    public static func parse(_ input: String, maximum: Int = maximumBudget) -> Int? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.count <= 60 else { return nil }
        var digits = ""
        var group = 0
        var separator: Character?
        for char in trimmed {
            if let n = char.wholeNumberValue, char.unicodeScalars.allSatisfy({ CharacterSet.decimalDigits.contains($0) }) {
                digits.append(String(n))
                group += 1
            } else if ",٬ \u{202f}\u{00a0}".contains(char),
                      (separator == nil ? (1...3).contains(group) : (char == separator && group == 3)) {
                separator = char
                group = 0
            } else { return nil }
        }
        guard separator == nil || group == 3, let amount = Int(digits), amount > 0, amount <= maximum else { return nil }
        return amount
    }
    public static func cap(budget: Int, percent: Int) -> Int {
        guard budget > 0, percent > 0, percent < 100 else { return 0 }
        return max(1, (budget / 100) * percent + (budget % 100) * percent / 100)
    }
    public static func estimate(unitCost: Int, unitNet: Int, quantity: Int) -> (cost: Int, profit: Int)? {
        guard unitCost > 0, unitNet > 0, quantity > 0 else { return nil }
        let (cost, costOverflows) = unitCost.multipliedReportingOverflow(by: quantity)
        let (profit, profitOverflows) = unitNet.multipliedReportingOverflow(by: quantity)
        return costOverflows || profitOverflows ? nil : (cost, profit)
    }
}
