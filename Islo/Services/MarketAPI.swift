import Foundation

nonisolated struct Holding: Codable, Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable { case stock, crypto }

    var ticker: String
    var kind: Kind

    var id: String { "\(kind.rawValue):\(ticker)" }

    static let starters = [
        Holding(ticker: "TSLA", kind: .stock), Holding(ticker: "AMZN", kind: .stock), Holding(ticker: "AAPL", kind: .stock),
        Holding(ticker: "ETH", kind: .crypto), Holding(ticker: "BTC", kind: .crypto),
    ]
}

nonisolated struct Quote: Equatable, Sendable {
    var name: String
    var price: Double
    /// Yesterday's close for stocks, the price 24 hours ago for crypto.
    var reference: Double
    var currency: String
    var points: [Double]
    var fetchedAt: Date

    var change: Double { price - reference }
    var changePercent: Double { reference == 0 ? 0 : change / reference * 100 }
    var isUp: Bool { change >= 0 }
}

/// Free price sources that need no key. Crypto uses Coinbase's public market data;
/// stocks use the feed behind Yahoo Finance, which is unofficial and could change without notice.
nonisolated enum MarketAPI {
    enum Failure: Error { case notFound, badResponse }

    @concurrent
    static func quote(for holding: Holding) async throws -> Quote {
        switch holding.kind {
        case .stock: try await stock(holding.ticker)
        case .crypto: try await crypto(holding.ticker)
        }
    }

    static func logoURL(for holding: Holding) -> URL? {
        guard let ticker = holding.ticker.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: ".-"))) else { return nil }
        return switch holding.kind {
        case .stock: URL(string: "https://financialmodelingprep.com/image-stock/\(ticker).png")
        case .crypto: URL(string: "https://assets.coincap.io/assets/icons/\(ticker.lowercased())@2x.png")
        }
    }

    @concurrent
    static func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return data
        case 400, 404: throw Failure.notFound
        default: throw Failure.badResponse
        }
    }

    // MARK: Stocks

    private struct YahooChart: Decodable {
        struct Chart: Decodable { var result: [Result]? }
        struct Result: Decodable { var meta: Meta; var indicators: Indicators }
        struct Meta: Decodable {
            var currency: String?
            var symbol: String
            var longName: String?
            var shortName: String?
            var regularMarketPrice: Double
            var previousClose: Double?
            var chartPreviousClose: Double?
        }
        struct Indicators: Decodable { var quote: [Series] }
        struct Series: Decodable { var close: [Double?]? }
        var chart: Chart
    }

    private static func stock(_ ticker: String) async throws -> Quote {
        var parts = URLComponents(string: "https://query1.finance.yahoo.com")!
        parts.path = "/v8/finance/chart/\(ticker)"
        parts.queryItems = [URLQueryItem(name: "range", value: "1d"), URLQueryItem(name: "interval", value: "5m")]
        guard let url = parts.url else { throw Failure.notFound }
        return try parseStock(await get(url))
    }

    static func parseStock(_ data: Data, now: Date = .now) throws -> Quote {
        guard let result = try JSONDecoder().decode(YahooChart.self, from: data).chart.result?.first else { throw Failure.notFound }
        let meta = result.meta
        return Quote(name: meta.longName ?? meta.shortName ?? meta.symbol, price: meta.regularMarketPrice,
                     reference: meta.previousClose ?? meta.chartPreviousClose ?? meta.regularMarketPrice,
                     currency: meta.currency ?? "USD",
                     points: result.indicators.quote.first?.close?.compactMap { $0 } ?? [], fetchedAt: now)
    }

    // MARK: Crypto

    private struct Coin: Decodable { var name: String }

    private static func crypto(_ ticker: String) async throws -> Quote {
        let base = URL(string: "https://api.exchange.coinbase.com")!
        let candles = base.appending(path: "products/\(ticker)-USD/candles").appending(queryItems: [URLQueryItem(name: "granularity", value: "900")])
        async let prices = get(candles)
        async let coin = try? get(base.appending(path: "currencies/\(ticker)"))
        let name = await coin.flatMap { try? JSONDecoder().decode(Coin.self, from: $0).name }
        return try parseCrypto(await prices, name: name ?? ticker)
    }

    /// Coinbase sends rows of [time, low, high, open, close, volume], newest first.
    static func parseCrypto(_ data: Data, name: String, now: Date = .now) throws -> Quote {
        let day = try JSONDecoder().decode([[Double]].self, from: data).filter { $0.count >= 5 }.prefix(96)
        guard let newest = day.first, let oldest = day.last else { throw Failure.badResponse }
        return Quote(name: name, price: newest[4], reference: oldest[3], currency: "USD",
                     points: day.reversed().map { $0[4] }, fetchedAt: now)
    }
}
