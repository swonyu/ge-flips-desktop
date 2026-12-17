import Foundation
import Testing
@testable import ExchangeCore

struct PriceFilterTests {
    private func flip(limit: Int = 10, volume: Int = 30) throws -> Flip {
        let q = Quote(id: 19, name: "Demo", members: true, buy: 100, sell: 150, limit: limit,
                      volume: volume, lowTime: 1, highTime: 10)
        return try #require(Exchange.rank([q], now: 20).first)
    }

    @Test func inclusiveBuyAndSellBounds() throws {
        let candidate = try flip()
        var filters = Screening()
        filters.minBuy = 100
        filters.maxBuy = 100
        filters.maxSell = 150
        #expect(filters.matches(candidate))
        filters.maxSell = 149
        #expect(!filters.matches(candidate))
        filters.maxSell = 0
        filters.minBuy = 101
        #expect(!filters.matches(candidate))
        filters.minBuy = 0
        filters.maxBuy = 99
        #expect(!filters.matches(candidate))
    }

    @Test func volumeWarningBelowThreeLimitsOnly() throws {
        #expect(try flip(volume: 29).thinVolume)
        #expect(try !flip(volume: 30).thinVolume)
        #expect(try !flip(limit: 0, volume: 0).thinVolume)
        #expect(try flip(limit: Int.max / 49, volume: 50).thinVolume)
    }

    @MainActor @Test func configuredCapPersistsAndUnknownValuesReset() throws {
        let suite = "test.cap." + UUID().uuidString
        let settings = try #require(UserDefaults(suiteName: suite))
        defer { settings.removePersistentDomain(forName: suite) }
        let board = Board(preferences: settings)
        #expect(board.taxCap == 5_000_000)
        board.taxCap = 1_000_000
        #expect(Board(preferences: settings).taxCap == 1_000_000)
        settings.set(-1, forKey: "ge.taxCap")
        #expect(Board(preferences: settings).taxCap == 5_000_000)
    }
}
