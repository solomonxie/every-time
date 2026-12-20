import CoreLocation
import Foundation

struct Place: Codable, Hashable, Identifiable {
    var name: String
    var country: String?
    var latitude: Double
    var longitude: Double

    var id: String { String(format: "%.2f,%.2f", latitude, longitude) }
}

/// Daily history from Open-Meteo's archive, reduced to a Climate and kept in Caches per place.
@Observable @MainActor
final class WeatherStore {
    enum Phase: Equatable {
        case loading
        case loaded(Climate)
        case failed(String)
    }

    private(set) var phase: Phase = .loading
    private(set) var savedCopyDate: Date?
    private var current = ""
    private static let refreshAfter: TimeInterval = 24 * 3600
    nonisolated private static let historyYears = 5

    private struct Cached: Codable {
        var fetchedAt: Date
        var climate: Climate
    }

    func load(_ place: Place, force: Bool = false) async {
        current = place.id
        savedCopyDate = nil
        let cached = Self.readDisk(place.id)
        if let cached {
            phase = .loaded(cached.climate)
            if !force, Date.now.timeIntervalSince(cached.fetchedAt) < Self.refreshAfter { return }
        } else {
            phase = .loading
        }
        do {
            let climate = try await Self.fetch(place)
            Self.writeDisk(Cached(fetchedAt: .now, climate: climate), key: place.id)
            if current == place.id { phase = .loaded(climate) }
        } catch {
            if current != place.id || Task.isCancelled || (error as? URLError)?.code == .cancelled { return }
            if let cached { savedCopyDate = cached.fetchedAt } else { phase = .failed(Self.message(for: error)) }
        }
    }

    // MARK: Network

    nonisolated static func historyURL(_ place: Place, today: Date = .now, calendar: Calendar = .current) -> URL {
        let end = calendar.date(byAdding: .day, value: -3, to: today) ?? today
        let start = calendar.date(byAdding: .year, value: -historyYears, to: end) ?? end
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        var c = URLComponents(string: "https://archive-api.open-meteo.com/v1/archive")!
        c.queryItems = [
            .init(name: "latitude", value: String(place.latitude)),
            .init(name: "longitude", value: String(place.longitude)),
            .init(name: "start_date", value: f.string(from: start)),
            .init(name: "end_date", value: f.string(from: end)),
            .init(name: "daily", value: "precipitation_sum,snowfall_sum"),
            .init(name: "timezone", value: "auto"),
        ]
        return c.url!
    }

    nonisolated static func decodeDays(_ data: Data) throws -> [WeatherDay] {
        struct Reply: Decodable {
            struct Daily: Decodable {
                var time: [String]
                var precipitation_sum: [Double?]
                var snowfall_sum: [Double?]
            }
            var daily: Daily
        }
        let daily = try JSONDecoder().decode(Reply.self, from: data).daily
        return daily.time.indices.compactMap { i in
            let p = daily.time[i].split(separator: "-").compactMap { Int($0) }
            guard p.count == 3, i < daily.precipitation_sum.count, let rain = daily.precipitation_sum[i] else { return nil }
            let snow = i < daily.snowfall_sum.count ? daily.snowfall_sum[i] ?? 0 : 0
            return WeatherDay(year: p[0], month: p[1], day: p[2], precipitation: rain, snowfall: snow)
        }
    }

    private static func fetch(_ place: Place) async throws -> Climate {
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: historyURL(place), timeoutInterval: 30))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        guard let climate = Climate.compute(from: try decodeDays(data)) else { throw URLError(.cannotParseResponse) }
        return climate
    }

    static func search(_ query: String) async throws -> [Place] {
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: query), .init(name: "count", value: "10"), .init(name: "format", value: "json")]
        let (data, _) = try await URLSession.shared.data(for: URLRequest(url: c.url!, timeoutInterval: 15))
        struct Reply: Decodable {
            struct Hit: Decodable { var name: String; var country: String?; var admin1: String?; var latitude: Double; var longitude: Double }
            var results: [Hit]?
        }
        return try JSONDecoder().decode(Reply.self, from: data).results?.map {
            Place(name: $0.name, country: [$0.admin1, $0.country].compactMap { $0 }.joined(separator: ", "),
                  latitude: $0.latitude, longitude: $0.longitude)
        } ?? []
    }

    private static func message(for error: Error) -> String {
        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            return "You're offline. Places you've opened before stay available."
        case .timedOut: return "The weather archive took too long to answer."
        default: return "Couldn't load the weather history."
        }
    }

    // MARK: Disk

    private static let folder = URL.cachesDirectory.appending(path: "Weather", directoryHint: .isDirectory)

    private static func readDisk(_ key: String) -> Cached? {
        guard let data = try? Data(contentsOf: folder.appending(path: "\(key).json")) else { return nil }
        return try? JSONDecoder().decode(Cached.self, from: data)
    }

    private static func writeDisk(_ cached: Cached, key: String) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(cached).write(to: folder.appending(path: "\(key).json"), options: .atomic)
    }
}

/// One-shot current position, named by reverse geocoding.
@MainActor
final class LocationFinder: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, Error>?

    func place() async throws -> Place {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        let location = try await withCheckedThrowingContinuation { (c: CheckedContinuation<CLLocation, Error>) in
            continuation = c
            if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() } else { manager.requestLocation() }
        }
        let mark = try? await CLGeocoder().reverseGeocodeLocation(location).first
        return Place(name: mark?.locality ?? mark?.name ?? "Here", country: mark?.country,
                     latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
        case .denied, .restricted: finish(.failure(CLError(.denied)))
        default: break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let first = locations.first { finish(.success(first)) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { finish(.failure(error)) }

    private func finish(_ result: Result<CLLocation, Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }
}
