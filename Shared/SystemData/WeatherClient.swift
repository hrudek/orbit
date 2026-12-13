import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Fetches Open-Meteo forecasts (no key, no account). `load` is swapped out in tests.
public struct WeatherClient: Sendable {
    public var load: @Sendable (URL) async throws -> Data

    public init(load: @escaping @Sendable (URL) async throws -> Data = WeatherClient.download) {
        self.load = load
    }

    public func report(latitude: Double, longitude: Double, at date: Date) async throws -> WeatherReport {
        try WeatherData.decode(try await load(WeatherData.forecastURL(latitude: latitude, longitude: longitude)), fetchedAt: date)
    }

    public static func download(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}
