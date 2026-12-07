import Foundation
import OSLog

/// Daily rates, cached on disk. Never replaces a good cache with invalid provider data.
enum ExchangeRateService {
    static let attributionURL = URL(string: "https://www.exchangerate-api.com")
    private static let endpoint = URL(string: "https://open.er-api.com/v6/latest/USD")
    private static let logger = Logger(subsystem: "com.dantopspin.moneyapp", category: "ExchangeRates")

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
        guard let data = try? Data(contentsOf: cacheURL),
              let table = try? JSONDecoder().decode(RateTable.self, from: data),
              table.isValid(at: .now) else { return nil }
        return table
    }

    static func decode(_ data: Data, now: Date) throws -> RateTable {
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        let table = RateTable(base: decoded.baseCode, rates: decoded.rates, updatedAt: Date(timeIntervalSince1970: decoded.timeLastUpdateUnix))
        guard decoded.result == "success", table.base == "USD", table.isValid(at: now),
              table.rates["USD"] == 1 else { throw URLError(.cannotParseResponse) }
        return table
    }

    /// Bounded transport retries only. Never retry an invalid payload or client error.
    static func fetch() async throws -> RateTable {
        guard let endpoint else { throw URLError(.badURL) }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        config.waitsForConnectivity = false
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.httpMethod = "GET"
        for attempt in 0..<2 {
            do {
                try Task.checkCancellation()
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
                if attempt == 0, (500...599).contains(http.statusCode) {
                    try await Task.sleep(for: .milliseconds(350))
                    continue
                }
                guard http.statusCode == 200 else { throw URLError(.badServerResponse) }
                let table = try decode(data, now: .now)
                try Task.checkCancellation()
                if let old = cached(), old.updatedAt > table.updatedAt { throw URLError(.cannotParseResponse) }
                do {
                    try JSONEncoder().encode(table).write(to: cacheURL, options: .atomic)
                } catch {
                    logger.error("Exchange-rate cache write failed; using in-memory rates")
                }
                return table
            } catch let error as URLError {
                guard attempt == 0, !Task.isCancelled,
                      [.timedOut, .networkConnectionLost, .cannotConnectToHost].contains(error.code) else { throw error }
                try await Task.sleep(for: .milliseconds(350))
            }
        }
        throw URLError(.badServerResponse)
    }
}
