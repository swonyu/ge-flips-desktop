import Foundation

/// Community market data only. No game process or player information is available to this interface.
public struct PriceSnapshot: Equatable, Sendable {
    public let quotes: [Quote]
    public let fetched: Int
    public let volumeBucket: Int?
    public let sample: Bool
    public init(quotes: [Quote], fetched: Int, volumeBucket: Int?, sample: Bool) {
        self.quotes = quotes
        self.fetched = fetched
        self.volumeBucket = volumeBucket
        self.sample = sample
    }
}

public struct PricePoint: Identifiable, Equatable, Sendable {
    public let id: Int
    public let high: Double?
    public let low: Double?
    public init(id: Int, high: Double?, low: Double?) {
        self.id = id
        self.high = high
        self.low = low
    }
}

public enum FeedError: Error, Equatable, Sendable {
    case invalidRequest, invalidResponse, tooLarge, incomplete, rateLimited
}

public enum PriceRoute: Hashable, Sendable {
    case mapping, latest, volume, history(Int)

    public func request() throws -> URLRequest {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "prices.runescape.wiki"
        let base = "/api/v2/osrs/"
        switch self {
        case .mapping: parts.path = base + "mapping"
        case .latest: parts.path = base + "latest"
        case .volume: parts.path = base + "24h"
        case .history(let id):
            guard (1...10_000_000).contains(id) else { throw FeedError.invalidRequest }
            parts.path = base + "timeseries"
            parts.queryItems = [URLQueryItem(name: "lookback", value: "24h"),
                                URLQueryItem(name: "id", value: String(id))]
        }
        guard let url = parts.url else { throw FeedError.invalidRequest }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 18)
        request.setValue("GEFlips/1.0 (standalone desktop market viewer, user-requested quotes)",
                         forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpShouldHandleCookies = false
        return request
    }
}

public protocol PriceTransport: Sendable {
    func data(for route: PriceRoute) async throws -> Data
}

private final class StayOnSource: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

public struct WikiTransport: PriceTransport {
    public init() {}
    static let maxBytes = 6 * 1024 * 1024

    static func validate(_ response: HTTPURLResponse, for request: URLRequest) throws {
        if response.statusCode == 429 { throw FeedError.rateLimited }
        guard response.statusCode == 200, response.url == request.url, response.mimeType == "application/json"
        else { throw FeedError.invalidResponse }
        guard response.expectedContentLength <= maxBytes else { throw FeedError.tooLarge }
    }

    public func data(for route: PriceRoute) async throws -> Data {
        try Task.checkCancellation()
        let request = try route.request()
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 30
        config.waitsForConnectivity = false
        let session = URLSession(configuration: config, delegate: StayOnSource(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (stream, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw FeedError.invalidResponse }
        try Self.validate(http, for: request)
        var payload = Data()
        payload.reserveCapacity(max(0, Int(http.expectedContentLength)))
        for try await byte in stream {
            guard payload.count < Self.maxBytes else { throw FeedError.tooLarge }
            if payload.count & 8191 == 0 { try Task.checkCancellation() }
            payload.append(byte)
        }
        try Task.checkCancellation()
        return payload
    }
}

/// Reference: https://oldschool.runescape.wiki/w/RuneScape:Real-time_Prices
public struct MarketClient: Sendable {
    let transport: any PriceTransport
    public init(transport: any PriceTransport = WikiTransport()) { self.transport = transport }

    private struct Item: Decodable {
        let id: Int
        let name: String
        let limit: Int?
        let members: Bool
        let highalch: Int?
    }
    private struct Book: Decodable {
        let data: [String: Trade]
        struct Trade: Decodable {
            let high, low, highTime, lowTime: Int?
        }
    }
    private struct Volumes: Decodable {
        let timestamp: Int?
        let data: [String: Bucket]
        struct Bucket: Decodable {
            let highPriceVolume, lowPriceVolume: Int?
            var volume: Int? {
                let a = highPriceVolume ?? 0
                let b = lowPriceVolume ?? 0
                guard a >= 0, b >= 0, a <= Int.max - b else { return nil }
                return a + b
            }
        }
    }
    private struct Series: Decodable {
        let itemId: Int
        let data: [Point]
        struct Point: Decodable {
            let timestamp: Int
            let avgHighPrice, avgLowPrice: Double?
        }
    }

    private func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        guard data.count <= WikiTransport.maxBytes else { throw FeedError.tooLarge }
        guard let item = try? JSONDecoder().decode(type, from: data) else { throw FeedError.invalidResponse }
        return item
    }

    public func fetch() async throws -> PriceSnapshot {
        try Task.checkCancellation()
        async let mapping = transport.data(for: .mapping)
        async let quotes = transport.data(for: .latest)
        async let volumes = transport.data(for: .volume)
        let payloads = try await (mapping, quotes, volumes)
        try Task.checkCancellation()
        let items = try decode([Item].self, from: payloads.0)
        let latest = try decode(Book.self, from: payloads.1)
        let volume = try decode(Volumes.self, from: payloads.2)
        guard !items.isEmpty, !latest.data.isEmpty, !volume.data.isEmpty else { throw FeedError.incomplete }
        let now = Int(Date().timeIntervalSince1970)
        var result: [Quote] = []
        var seen = Set<Int>()
        for item in items {
            guard (1...10_000_000).contains(item.id),
                  let prices = latest.data[String(item.id)], let high = prices.high,
                  high > 0, (item.limit ?? 0) >= 0, (item.highalch ?? 0) >= 0 else { continue }
            // Alchemy consumes a nature rune at the instant-buy price even if
            // there is no instant-sell quote. An absent buy leg cannot be ranked.
            let low = prices.low ?? 0
            guard low > 0 || item.id == 561 else { continue }
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.utf8.count <= 160,
                  !name.unicodeScalars.contains(where: { $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0) })
            else { continue }
            let units: Int
            if let row = volume.data[String(item.id)] {
                guard let amount = row.volume else { continue }
                units = amount
            } else { units = 0 }
            func stamp(_ number: Int?) -> Int? {
                guard let number, number > 0, number <= now + 60 else { return nil }
                return number
            }
            guard seen.insert(item.id).inserted else { continue }
            result.append(Quote(id: item.id, name: name, members: item.members, buy: low, sell: high,
                                limit: item.limit ?? 0, volume: units, lowTime: stamp(prices.lowTime),
                                highTime: stamp(prices.highTime), highAlch: item.highalch))
        }
        try Task.checkCancellation()
        guard result.contains(where: { $0.buy > 0 }) else { throw FeedError.incomplete }
        let bucket = volume.timestamp.flatMap { (1...now).contains($0) ? $0 : nil }
        return PriceSnapshot(quotes: result, fetched: now, volumeBucket: bucket, sample: false)
    }

    public func history(for item: Int) async throws -> [PricePoint] {
        let route = PriceRoute.history(item)
        _ = try route.request()
        let series = try decode(Series.self, from: await transport.data(for: route))
        try Task.checkCancellation()
        guard series.itemId == item else { throw FeedError.invalidResponse }
        let now = Int(Date().timeIntervalSince1970)
        var unique = [Int: PricePoint]()
        for point in series.data where point.timestamp > 0 && point.timestamp <= now + 60 {
            let high = point.avgHighPrice.flatMap { $0.isFinite && $0 > 0 && $0 < Double(Int.max) ? $0 : nil }
            let low = point.avgLowPrice.flatMap { $0.isFinite && $0 > 0 && $0 < Double(Int.max) ? $0 : nil }
            guard high != nil || low != nil else { continue }
            unique[point.timestamp] = PricePoint(id: point.timestamp, high: high, low: low)
        }
        guard unique.count >= 2 else { throw FeedError.incomplete }
        return unique.values.sorted { $0.id < $1.id }
    }
}
