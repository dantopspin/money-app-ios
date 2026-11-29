import Foundation

/// Daily rates for every ISO currency (KZT, UZS and INR included), no API key.
/// Source: open.er-api.com by ExchangeRate-API. Their free tier asks for a
/// visible attribution link, shown in Settings.
///
/// Rates are cached on disk so totals still work offline with the last known rate.
enum ExchangeRateService {
    static let attributionURL = URL(string: "https://www.exchangerate-api.com")
    private static let endpoint = URL(string: "https://open.er-api.com/v6/latest/USD")

    private struct Response: Decodable {
        let result: String
        let baseCode: String
        let timeLastUpdateUnix: TimeInterval
        let rates: [String: Decimal]

        enum CodingKeys: String, CodingKey {
            case result
            case baseCode = "base_code"
            case timeLastUpdateUnix = "time_last_update_unix"
            case rates
        }
    }

    private static var cacheURL: URL {
        SharedContainer.url.appending(path: "rates.json")
    }

    static func cached() -> RateTable? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil }
        return try? JSONDecoder().decode(RateTable.self, from: data)
    }

    /// Fresh rates from the network, saved to the cache. Throws when offline.
    static func fetch() async throws -> RateTable {
        guard let endpoint else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(from: endpoint)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        guard decoded.result == "success" else { throw URLError(.cannotParseResponse) }
        let table = RateTable(base: decoded.baseCode, rates: decoded.rates, updatedAt: Date(timeIntervalSince1970: decoded.timeLastUpdateUnix))
        try? JSONEncoder().encode(table).write(to: cacheURL, options: .atomic)
        return table
    }
}
