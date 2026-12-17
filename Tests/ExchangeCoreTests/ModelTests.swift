import ExchangeCore
import Foundation
import XCTest

final class ModelTests: XCTestCase {
    private let now = 100_000

    private func item(
        _ id: Int, name: String = "Example", members: Bool = false,
        buy: Int = 100, sell: Int = 130, limit: Int = 10, volume: Int = 1_000,
        low: Int? = 99_980, high: Int? = 99_970, alch: Int? = nil
    ) -> Quote {
        Quote(id: id, name: name, members: members, buy: buy, sell: sell,
              limit: limit, volume: volume, lowTime: low, highTime: high, highAlch: alch)
    }

    private var ranked: [Flip] {
        Exchange.rank([item(1), item(2, buy: 1_000, sell: 1_100, limit: 5)], now: now)
    }

    func testQuoteRoundTripAndPostTaxValues() throws {
        let quote = item(1, name: "Example A", members: true, buy: 1_000, sell: 1_100, limit: 100)
        let encoded = try JSONEncoder().encode(quote)
        XCTAssertEqual(try JSONDecoder().decode(Quote.self, from: encoded), quote)
        let flip = try XCTUnwrap(Exchange.rank([quote], now: now).first)
        XCTAssertEqual(flip.id, quote.id)
        XCTAssertEqual(flip.quote, quote)
        XCTAssertEqual(flip.tax, 22)
        XCTAssertEqual(flip.net, 78)
        XCTAssertEqual(flip.roi, 7.8, accuracy: 1e-10)
        XCTAssertEqual(flip.potential, 7_800)
        XCTAssertEqual(flip.hourly, 1_950)
        XCTAssertEqual(flip.adjusted, 1_950)
    }

    func testTaxThresholdFloorCapAndCustomSettings() {
        func tax(_ sell: Int, rate: Int = 2, cap: Int = 5_000_000) -> Int? {
            Exchange.rank([item(1, buy: 1, sell: sell, limit: 1)],
                          now: now, taxPercent: rate, taxCap: cap).first?.tax
        }
        XCTAssertEqual(tax(49, rate: 100), 0)
        XCTAssertEqual(tax(50), 1)
        XCTAssertEqual(tax(149), 2)
        XCTAssertEqual(tax(150), 3)
        XCTAssertEqual(tax(1_000_000_000), 5_000_000)
        XCTAssertEqual(tax(1_000, rate: 7), 70)
        XCTAssertEqual(tax(1_000, rate: 7, cap: 30), 30)
        XCTAssertEqual(tax(1_000, rate: -1), 0)
        XCTAssertEqual(tax(1_000, cap: 0), 0)
        XCTAssertEqual(tax(1_000, cap: -1), 0)
    }

    func testExemptItemsUseTheirIDsRatherThanDisplayNames() {
        let ids = [379, 8013, 13190, 3008, 3010, 3012, 3014]
        let quotes = [
            item(379, name: "Lobster"), item(8013, name: "Teleport to house"),
            item(13190, name: "Old school bond", buy: 1_000_000, sell: 1_100_000),
            item(3008), item(3010), item(3012), item(3014), item(1, name: "Lobster")
        ]
        let flips = Exchange.rank(quotes, now: now)
        XCTAssertEqual(Exchange.taxExemptIDs.count, 48)
        XCTAssertTrue(Exchange.taxExemptIDs.isSuperset(of: ids))
        XCTAssertEqual(Set(flips.filter { $0.tax == 0 }.map(\.id)), Set(ids))
        XCTAssertEqual(flips.first { $0.id == 13190 }?.net, 100_000)
        XCTAssertEqual(flips.first { $0.id == 1 }?.tax, 2)
    }

    func testPricesAboveSigned32BitRangeStayExact() throws {
        let quote = item(1, buy: 3_400_000_000, sell: 3_500_000_001, limit: 40, volume: 5_000_000_000)
        let flip = try XCTUnwrap(Exchange.rank([quote], now: now).first)
        XCTAssertEqual(flip.tax, 5_000_000)
        XCTAssertEqual(flip.net, 95_000_001)
        XCTAssertEqual(flip.potential, 3_800_000_040)
        XCTAssertEqual(flip.quote.volume, 5_000_000_000)
        let plan = Exchange.plan([flip], budget: 150_000_000_000)
        XCTAssertEqual(plan.used, 136_000_000_000)
        XCTAssertEqual(plan.profit, 3_800_000_040)
    }

    func testAllSortModesPreserveUnfilteredMembershipAndVolume() {
        let a = item(1, members: true, buy: 1_000, sell: 1_100, limit: 1_000, volume: 0)
        let b = item(2, limit: 10_000, volume: 7_000, low: now - 10_800)
        let expected: [SortMode: [Int]] = [
            .potential: [2, 1], .margin: [1, 2], .roi: [2, 1], .hourly: [2, 1],
            .adjusted: [1, 2], .volume: [2, 1]
        ]
        for sort in SortMode.allCases {
            let flips = Exchange.rank([b, a], now: now, sort: sort)
            XCTAssertEqual(flips.map(\.id), expected[sort], sort.rawValue)
            XCTAssertEqual(flips.first { $0.id == 1 }?.quote, a)
            XCTAssertEqual(flips.first { $0.id == 2 }?.quote, b)
            let ties = Exchange.rank([item(7), item(1), item(3)], now: now, sort: sort)
            XCTAssertEqual(ties.map(\.id), [1, 3, 7])
        }
    }

    func testStrictlyPositiveNetAndValidInputsOnly() {
        let snapshot = [
            item(0), item(-1), item(2, name: " \n"), item(3, buy: 0), item(4, sell: 0),
            item(5, buy: 101, sell: 100), item(6, buy: 98, sell: 100),
            item(7, buy: 99, sell: 100), item(8, limit: -1), item(9, volume: -1),
            item(10, buy: .min), item(11, sell: .min), item(12, buy: 97, sell: 100)
        ]
        XCTAssertEqual(Exchange.rank(snapshot, now: now).map(\.id), [12])
        XCTAssertTrue(Exchange.rank([], now: now).isEmpty)
    }

    func testOldestLegAndConfidenceCurve() throws {
        for (seconds, expected) in [(0, 1.0), (90, 1), (3_660, 0.75), (10_800, 0.25), (25_000, 0.25)] {
            for quote in [item(1, low: now, high: now - seconds), item(1, low: now - seconds, high: now)] {
                let flip = try XCTUnwrap(Exchange.rank([quote], now: now).first)
                XCTAssertEqual(flip.age, seconds)
                XCTAssertEqual(flip.confidence, expected, accuracy: 1e-10)
                XCTAssertEqual(flip.adjusted, flip.hourly * expected, accuracy: 1e-10)
            }
        }
    }

    func testUnknownTimestampNeverGetsFreshConfidence() throws {
        let cases = [item(1, low: nil), item(1, high: nil), item(1, low: 0), item(1, high: .min)]
        for quote in cases {
            let flip = try XCTUnwrap(Exchange.rank([quote], now: now).first)
            XCTAssertNil(flip.age)
            XCTAssertEqual(flip.confidence, 0.25)
            XCTAssertEqual(flip.adjusted, flip.hourly / 4)
        }
        XCTAssertNil(Exchange.rank([item(1)], now: .min).first?.age)
        XCTAssertEqual(Exchange.rank([item(1, low: 1, high: .max)], now: .max).first?.age, Int.max - 1)
    }

    func testDeduplicationPrecedesProfitFilterAndDoesNotDependOnInputOrder() {
        let fresh = item(1, buy: 120, sell: 140)
        let old = item(1, sell: 500, low: now - 1_000)
        let partial = item(1, low: now, high: nil)
        let closed = item(2, buy: 100, sell: 100)
        let tie = item(3, buy: 106)
        let quotes = [old, fresh, partial, item(2, high: now - 200), closed, tie, item(3), tie]
        let result = Exchange.rank(quotes, now: now)
        XCTAssertEqual(Exchange.rank(quotes.reversed(), now: now), result)
        XCTAssertEqual(Set(result.map(\.id)), [1, 3])
        XCTAssertEqual(result.first { $0.id == 1 }?.quote, fresh)
        XCTAssertEqual(result.first { $0.id == 3 }?.quote, tie)
    }

    func testAlchemyUsesInstantBuyRuneAndItemCostWithCastLimit() throws {
        let rune = item(561, buy: 100, sell: 100)
        let target = item(1, buy: 35_000, sell: 36_000, limit: 70, alch: 38_000)
        let flip = try XCTUnwrap(Exchange.rank([target, rune], now: now).first)
        XCTAssertEqual(flip.alchProfit, 2_900)
        XCTAssertEqual(flip.alchHourly, 50_750)
        for limit in [0, 10_000] {
            let fast = item(3, limit: limit, alch: 205)
            let result = Exchange.rank([fast, rune], now: now)
            XCTAssertEqual(result.first?.alchHourly, 6_000)
        }
        XCTAssertNil(Exchange.rank([target], now: now).first?.alchProfit)
        for value in [Int.min, 150, 200] {
            let negative = Exchange.rank([rune, item(2, alch: value)], now: now)
            XCTAssertNil(negative.first?.alchProfit)
            XCTAssertNil(negative.first?.alchHourly)
        }
    }

    func testNewestRuneHighLegCanPriceAlchemyWithoutBeingTradable() throws {
        let incomplete = item(561, buy: 0, sell: 100, low: nil, high: now)
        let older = item(561, buy: 80, sell: 80, low: now - 60, high: now - 60)
        let target = item(1, buy: 1_000, sell: 1_100, limit: 4, alch: 1_250)
        for quotes in [[older, target, incomplete], [incomplete, target, older]] {
            let result = Exchange.rank(quotes, now: now)
            XCTAssertEqual(result.map(\.id), [1])
            let flip = try XCTUnwrap(result.first)
            XCTAssertEqual(flip.alchProfit, 150)
            XCTAssertEqual(flip.alchHourly, 150)
        }
    }

    func testPlanRespectsLimitAndLeavesExcessCashUnspent() {
        let plan = Exchange.plan(ranked, budget: 7_000)
        XCTAssertEqual(plan.allocations.map(\.id), [2, 1])
        XCTAssertEqual(plan.allocations.map(\.quantity), [5, 10])
        XCTAssertEqual(plan.allocations.map(\.cost), [5_000, 1_000])
        XCTAssertEqual(plan.allocations.map(\.profit), [390, 280])
        XCTAssertEqual(plan.used, 6_000)
        XCTAssertEqual(plan.profit, 670)
        XCTAssertEqual(plan.adjusted, 167.5)
        XCTAssertEqual(plan.concentration, 26.0 / 36.0, accuracy: 1e-10)
    }

    func testPartialPlanUsesOrderFundedFractionAndCapitalCap() {
        let partial = Exchange.plan(ranked, budget: 2_500)
        XCTAssertEqual(partial.allocations.map(\.quantity), [2, 5])
        XCTAssertEqual(partial.used, 2_500)
        XCTAssertEqual(partial.profit, 296)
        XCTAssertEqual(partial.adjusted, 74, accuracy: 1e-10)
        let capped = Exchange.plan(ranked, budget: 10_000, cap: 3_000)
        XCTAssertEqual(capped.allocations.map(\.quantity), [3, 10])
        XCTAssertEqual(capped.used, 4_000)
        XCTAssertEqual(Exchange.plan(ranked.reversed(), budget: 1_000).allocations.map(\.id), [1])
        XCTAssertEqual(Exchange.plan(ranked, budget: 500).allocations.map(\.id), [1])
        XCTAssertEqual(Exchange.plan(ranked, budget: 500).concentration, 1)
        let stale = Exchange.rank([item(1, low: nil)], now: now)
        XCTAssertEqual(Exchange.plan(stale, budget: 500).adjusted, 8.75)
    }

    func testNoLimitNoAllocationAndRepeatedIDsCannotBypassCaps() {
        let unknown = Exchange.rank([item(7, limit: 0)], now: now)
        XCTAssertEqual(unknown.first?.potential, 0)
        XCTAssertTrue(Exchange.plan(unknown, budget: .max).allocations.isEmpty)
        let doubled = Exchange.plan(ranked + ranked, budget: 90_000, cap: 3_000)
        XCTAssertEqual(doubled.allocations.map(\.quantity), [3, 10])
        for budget in [Int.min, -1, 0, 50] {
            let empty = Exchange.plan(ranked, budget: budget)
            XCTAssertTrue(empty.allocations.isEmpty)
            XCTAssertEqual(empty.used, 0)
            XCTAssertEqual(empty.profit, 0)
            XCTAssertEqual(empty.adjusted, 0)
            XCTAssertEqual(empty.concentration, 0)
        }
        XCTAssertTrue(Exchange.plan(ranked, budget: 1_000, cap: 1).allocations.isEmpty)
    }

    func testBoundsKeepExactTotalsWithoutWrappingOrOverspending() throws {
        let largest = item(1, buy: 1, sell: .max, limit: 1)
        let exact = try XCTUnwrap(Exchange.rank([largest], now: now, taxCap: .max).first)
        XCTAssertEqual(exact.tax, Int.max / 50)
        XCTAssertTrue(Exchange.rank([largest], now: now, taxPercent: .max, taxCap: .max).isEmpty)
        let overflow = item(2, buy: 1, sell: .max, limit: 2)
        XCTAssertTrue(Exchange.rank([overflow], now: now).isEmpty)
        let other = item(3, buy: 1, sell: 2, limit: 5)
        let flips = Exchange.rank([largest, other], now: now, taxPercent: 0)
        let full = Exchange.plan(flips, budget: .max)
        XCTAssertEqual(full.profit, Int.max)
        XCTAssertEqual(full.allocations.map(\.quantity), [1, 1])
        XCTAssertEqual(full.used, 2)
        XCTAssertTrue(full.adjusted.isFinite)

        let costly = item(4, buy: Int.max / 2, sell: Int.max / 2 + 1, limit: .max)
        let costlyPlan = Exchange.plan(Exchange.rank([costly], now: now, taxPercent: 0), budget: .max)
        XCTAssertEqual(costlyPlan.used, Int.max - 1)
        XCTAssertEqual(costlyPlan.profit, 2)
        XCTAssertEqual(costlyPlan.adjusted, 0.5, accuracy: 1e-10)
    }
}
