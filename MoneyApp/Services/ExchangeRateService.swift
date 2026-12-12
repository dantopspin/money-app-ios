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

    private static var historicalCacheURL: URL {
        SharedContainer.url.appending(path: "historical-rates.json")
    }

    /// Serializes all reads and writes to `historical-rates.json` and avoids
    /// re-reading/decoding the full 365-day JSON file on every payment in a loop.
    private final class HistoricalCacheStorage: @unchecked Sendable {
        private struct FileStamp: Equatable {
            let modifiedAt: Date?
            let size: Int?
        }

        private struct Entry {
            let stamp: FileStamp
            let tables: [String: RateTable]
        }

        private let lock = NSLock()
        private var entries: [URL: Entry] = [:]

        func load(from url: URL) -> [String: RateTable] {
            lock.lock()
            defer { lock.unlock() }
            let key = url.standardizedFileURL
            guard let stamp = fileStamp(for: key) else {
                entries.removeValue(forKey: key)
                return [:]
            }
            if let cached = entries[key], cached.stamp == stamp {
                return cached.tables
            }
            let decoded = readFromDisk(key)
            entries[key] = Entry(stamp: stamp, tables: decoded)
            return decoded
        }

        func update(url: URL, transform: (inout [String: RateTable]) -> Void) {
            lock.lock()
            defer { lock.unlock() }
            let key = url.standardizedFileURL
            var cache: [String: RateTable]
            if let stamp = fileStamp(for: key), let cached = entries[key], cached.stamp == stamp {
                cache = cached.tables
            } else {
                cache = readFromDisk(key)
            }
            transform(&cache)
            if let encoded = try? JSONEncoder().encode(cache),
               (try? encoded.write(to: key, options: .atomic)) != nil,
               let newStamp = fileStamp(for: key) {
                entries[key] = Entry(stamp: newStamp, tables: cache)
            } else {
                entries.removeValue(forKey: key)
            }
        }

        private func fileStamp(for url: URL) -> FileStamp? {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false)) else {
                return nil
            }
            return FileStamp(
                modifiedAt: attrs[.modificationDate] as? Date,
                size: (attrs[.size] as? NSNumber)?.intValue
            )
        }

        private func readFromDisk(_ url: URL) -> [String: RateTable] {
            guard let data = try? Data(contentsOf: url),
                  let cache = try? JSONDecoder().decode([String: RateTable].self, from: data) else { return [:] }
            return cache
        }
    }

    private static let historicalStorage = HistoricalCacheStorage()

    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
    }

    static func loadHistoricalCache(from url: URL = historicalCacheURL) -> [String: RateTable] {
        historicalStorage.load(from: url)
    }

    static func saveHistoricalTable(_ table: RateTable, for date: Date, calendar: Calendar = .current, to url: URL = historicalCacheURL) {
        guard table.isValid(at: max(.now, date)) else { return }
        let key = dayKey(for: date, calendar: calendar)
        historicalStorage.update(url: url) { cache in
            cache[key] = table
            // Keep up to 365 days of historical rate tables cached locally.
            if cache.count > 365 {
                let sortedKeys = cache.keys.sorted()
                for oldKey in sortedKeys.prefix(cache.count - 365) {
                    cache.removeValue(forKey: oldKey)
                }
            }
        }
    }

    /// A single-card statement needs at most one lookup per local day.
    struct StatementRates: Sendable {
        let source: String
        let target: String
        let calendar: Calendar
        private let values: [Date: Decimal]

        init(rows: [ImportedRow], source: String, target: String, calendar: Calendar) {
            self.source = source
            self.target = target
            self.calendar = calendar
            let tables = ExchangeRateService.loadHistoricalCache()
            let days = Set(rows.map { calendar.startOfDay(for: $0.date) })
            var rates: [Date: Decimal] = [:]
            for day in days {
                rates[day] = ExchangeRateService.historicalRate(
                    for: day, from: source, to: target, calendar: calendar, cache: tables
                )
            }
            values = rates
        }

        func rate(on date: Date) -> Decimal? {
            values[calendar.startOfDay(for: date)]
        }
    }

    /// Resolves a cached historical rate for a past date (exact day, or nearest cached day within ±3 days).
    /// Never fabricates rates when unavailable.
    static func cachedHistoricalRate(
        for date: Date,
        from: String,
        to: String,
        calendar: Calendar = .current,
        cacheURL: URL = historicalCacheURL
    ) -> Decimal? {
        if from == to { return 1 }
        return historicalRate(for: date, from: from, to: to, calendar: calendar,
                              cache: loadHistoricalCache(from: cacheURL))
    }

    static func historicalRate(for date: Date, from: String, to: String, calendar: Calendar,
                               cache: [String: RateTable]) -> Decimal? {
        guard !cache.isEmpty else { return nil }
        for offset in [0, -1, 1, -2, 2, -3, 3] {
            guard let candidate = calendar.date(byAdding: .day, value: offset, to: date) else { continue }
            if let table = cache[dayKey(for: candidate, calendar: calendar)],
               let rate = table.rate(from: from, to: to) {
                return rate
            }
        }
        return nil
    }

    /// Fetches a historical daily rate table from the free ECB Frankfurter API (no backend, no key)
    /// and caches it locally. Returns nil if offline or unsupported currency without fabricating a rate.
    static func fetchHistorical(for date: Date, calendar: Calendar = .current, cacheURL: URL = historicalCacheURL) async -> RateTable? {
        let key = dayKey(for: date, calendar: calendar)
        if let existing = loadHistoricalCache(from: cacheURL)[key] { return existing }
        guard let url = URL(string: "https://api.frankfurter.app/\(key)?from=USD") else { return nil }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 8
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        struct FrankfurterResponse: Decodable {
            let base: String
            let rates: [String: Decimal]
        }
        do {
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            let decoded = try JSONDecoder().decode(FrankfurterResponse.self, from: data)
            var rates = decoded.rates
            rates[decoded.base] = 1
            let table = RateTable(base: decoded.base, rates: rates, updatedAt: date)
            guard table.isValid(at: max(.now, date)) else { return nil }
            saveHistoricalTable(table, for: date, calendar: calendar, to: cacheURL)
            return table
        } catch {
            return nil
        }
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
                    saveHistoricalTable(table, for: table.updatedAt)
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
