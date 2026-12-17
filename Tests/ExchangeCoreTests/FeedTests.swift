import Foundation
import Testing
@testable import ExchangeCore

private struct Stub: PriceTransport {
    var changes: [PriceRoute: String] = [:]
    func data(for route: PriceRoute) async throws -> Data {
        if let replacement = changes[route] { return Data(replacement.utf8) }
        switch route {
        case .mapping:
            return Data(#"[{"id":9,"name":"Sample","members":true,"limit":10,"highalch":1500},{"id":561,"name":"Nature rune","members":false}]"#.utf8)
        case .latest:
            return Data(#"{"data":{"9":{"high":1100,"low":1000,"highTime":90,"lowTime":70},"561":{"high":100,"low":null}}}"#.utf8)
        case .volume:
            return Data(#"{"timestamp":10,"data":{"9":{"highPriceVolume":100,"lowPriceVolume":10,"avgLowPrice":1050.75}}}"#.utf8)
        case .history:
            return Data(#"{"itemId":9,"data":[{"timestamp":110,"avgHighPrice":1050.25},{"timestamp":80,"avgLowPrice":990.5},{"timestamp":80,"avgLowPrice":991.25},{"timestamp":120}]}"#.utf8)
        }
    }
}

struct FeedTests {
    @Test func endpointsAndTransport() throws {
        let scenarios: [(PriceRoute, String)] = [(.mapping,"mapping"),(.latest,"latest"),(.volume,"24h"),(.history(9),"timeseries?lookback=24h&id=9")]
        for (route, path) in scenarios {
            let req = try route.request()
            #expect(req.url?.absoluteString == "https://prices.runescape.wiki/api/v2/osrs/" + path)
            #expect(req.httpMethod == "GET" && req.httpBody == nil)
            #expect(!req.httpShouldHandleCookies)
            #expect(req.value(forHTTPHeaderField: "Authorization") == nil)
            #expect(req.value(forHTTPHeaderField: "User-Agent")?.contains("GEFlips") == true)
        }
        #expect(throws: FeedError.invalidRequest) { try PriceRoute.history(-1).request() }
        #expect(throws: FeedError.invalidRequest) { try PriceRoute.history(.max).request() }
    }

    @Test func httpRules() throws {
        let request = try PriceRoute.latest.request()
        func validate(status: Int, type: String = "application/json", length: Int = 8, host: URL? = nil) throws {
            let value = try #require(HTTPURLResponse(url: host ?? request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                                     headerFields: ["Content-Type": type, "Content-Length": "\(length)"]))
            try WikiTransport.validate(value, for: request)
        }
        try validate(status: 200)
        #expect(throws: FeedError.rateLimited) { try validate(status: 429) }
        #expect(throws: FeedError.invalidResponse) { try validate(status: 302) }
        #expect(throws: FeedError.invalidResponse) { try validate(status: 200, type: "text/html") }
        #expect(throws: FeedError.invalidResponse) { try validate(status: 200, host: URL(string: "https://example.org/")) }
        #expect(throws: FeedError.tooLarge) { try validate(status: 200, length: WikiTransport.maxBytes + 1) }
    }

    @Test func marketAndHighOnlyRune() async throws {
        let book = try await MarketClient(transport: Stub()).fetch()
        #expect(!book.sample)
        #expect(book.volumeBucket == 10)
        let flips = Exchange.rank(book.quotes, now: 100)
        #expect(flips.count == 1)
        #expect(flips.first?.age == 30 && flips.first?.quote.volume == 110)
        #expect(flips.first?.alchProfit == 400)
    }

    @Test func skippedIncompleteDuplicatesAndBigPrices() async throws {
        let source = Stub(changes: [
            .mapping: #"[{"id":9,"name":"\n","members":true},{"id":9,"name":"Valid","members":false},{"id":9,"name":"Duplicate","members":false}]"#,
            .latest: #"{"data":{"9":{"high":8550000000,"low":8260000000}}}"#
        ])
        let book = try await MarketClient(transport: source).fetch()
        #expect(book.quotes.count == 1)
        #expect(book.quotes.first?.sell == 8_550_000_000 && book.quotes.first?.name == "Valid")
    }

    @Test func refuseBadResponses() async {
        for (route, text) in [(PriceRoute.mapping, "[]"),(.latest, "invalid"),(.latest, #"{"data":{}}"#),
                              (.volume, #"{"data":{"9":{"highPriceVolume":9223372036854775807,"lowPriceVolume":2}}}"#),
                              (.latest, #"{"data":{"9":{"low":0,"high":100}}}"#),
                              (.mapping, #"[{"id":9,"name":"A\u202EB","members":false}]"#)] {
            await #expect(throws: FeedError.self) { try await MarketClient(transport: Stub(changes:[route:text])).fetch() }
        }
    }

    @Test func orderedSeries() async throws {
        let points = try await MarketClient(transport: Stub()).history(for: 9)
        #expect(points.map(\.id) == [80, 110])
        #expect(points.first?.low == 991.25 && points.last?.high == 1050.25)
        await #expect(throws: FeedError.invalidResponse) { try await MarketClient(transport: Stub()).history(for: 10) }
    }

    @Test func amountInputAndCap() {
        for text in ["1,250", "1250", "١٬٢٥٠", "١٢٥٠", "1 250"] { #expect(Coins.parse(text) == 1250) }
        for text in ["", "000", "-11", " 1,2", "23.45", "1,234 678", "١٫٢", "1M", "99999999999999999999999999999"] {
            #expect(Coins.parse(text) == nil)
        }
        #expect(Coins.cap(budget: 1, percent: 10) == 1)
        #expect(Coins.cap(budget: 999, percent: 50) == 499)
        #expect(Coins.cap(budget: Int.max, percent: 100) == 0)
        #expect(Coins.cap(budget: Int.max, percent: 50) == Int.max / 2)
        #expect(Coins.estimate(unitCost: Int.max, unitNet: 2, quantity: 3) == nil)
        #expect(Coins.estimate(unitCost: 101, unitNet: 7, quantity: 4)?.profit == 28)
    }

    @Test func sampleFilters() throws {
        let book = Sample.market(at: 2_000_000_000)
        #expect(book.sample)
        let ranked = Exchange.rank(book.quotes, now: book.fetched)
        var filter = Screening()
        let defaults = ranked.filter(filter.matches)
        #expect(!defaults.isEmpty && defaults.count < ranked.count)
        filter.membership = .free
        let free = ranked.filter(filter.matches)
        #expect(free.count < defaults.count && !free.isEmpty && free.allSatisfy({ !$0.quote.members }))
        filter.membership = .members
        filter.minimumVolume = 2000
        filter.minimumMargin = 100
        filter.maxBuy = 50000
        let subset = ranked.filter(filter.matches)
        #expect(!subset.isEmpty && subset.allSatisfy({ $0.quote.members && $0.quote.volume >= 2000 && $0.net >= 100 && $0.quote.buy <= 50000 }))
    }
}
