import CoreLocation
import Foundation

@MainActor
final class WeatherService: NSObject, CLLocationManagerDelegate {
    static let shared = WeatherService()

    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocationCoordinate2D?, Never>?
    private let fallback = CLLocationCoordinate2D(latitude: 41.036, longitude: 29.179)

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func load() async -> WeatherInfo {
        let located = await locate()
        let coords = located ?? fallback
        let place = located == nil ? "Çekmeköy" : "Bulunduğun yer"

        let urlString =
            "https://api.open-meteo.com/v1/forecast?latitude=\(coords.latitude)&longitude=\(coords.longitude)&current=temperature_2m,apparent_temperature,weather_code,wind_speed_10m,is_day&daily=precipitation_probability_max&timezone=Europe%2FIstanbul&forecast_days=1"
        guard let url = URL(string: urlString) else {
            return errorInfo(place: place)
        }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let current = json?["current"] as? [String: Any]
            let daily = json?["daily"] as? [String: Any]
            let rains = daily?["precipitation_probability_max"] as? [Int]
            let code = current?["weather_code"] as? Int ?? 3
            return WeatherInfo(
                at: Date().timeIntervalSince1970,
                place: place,
                temp: current?["temperature_2m"] as? Double ?? 0,
                feels: current?["apparent_temperature"] as? Double ?? 0,
                wind: current?["wind_speed_10m"] as? Double ?? 0,
                rain: rains?.first ?? 0,
                label: Self.skyLabel(code),
                code: code,
                isDay: (current?["is_day"] as? Int ?? 1) == 1,
                error: false
            )
        } catch {
            return errorInfo(place: place)
        }
    }

    static func skyLabel(_ code: Int) -> String {
        if code == 0 { return "Açık" }
        if code <= 3 { return "Parçalı bulutlu" }
        if code == 45 || code == 48 { return "Sisli" }
        if (51...67).contains(code) { return "Yağmurlu" }
        if (71...77).contains(code) { return "Karlı" }
        if (80...82).contains(code) { return "Sağanak" }
        if code >= 95 { return "Gök gürültülü" }
        return "Bulutlu"
    }

    static func outfit(feels: Double, rain: Int, wind: Double, warmer: Bool, gender: String? = nil) -> String {
        let temp = warmer ? feels - 2 : feels
        let girl = gender == "kız"
        let boy = gender == "erkek"
        var pieces: [String] = []
        if temp < 5 {
            pieces += ["kalın mont", "bere", "atkı", "eldiven"]
            pieces += girl ? ["kalın tayt veya pantolon", "kapalı bot"] : ["uzun kollu", "kalın pantolon", "kapalı bot"]
        } else if temp < 12 {
            pieces += ["mont", "uzun kollu"]
            pieces += girl ? ["pantolon veya kalın tayt", "kapalı ayakkabı"] : ["uzun pantolon", "kapalı ayakkabı"]
        } else if temp < 18 {
            pieces += ["ince mont veya hırka", "uzun kollu"]
            pieces += girl ? ["pantolon veya elbise + tayt"] : ["uzun pantolon"]
        } else if temp < 24 {
            if girl {
                pieces += ["tişört veya ince bluz", "rahat pantolon veya elbise"]
            } else if boy {
                pieces += ["tişört", "rahat pantolon veya şort"]
            } else {
                pieces += ["tişört", "ince bir üst", "rahat pantolon"]
            }
        } else {
            if girl {
                pieces += ["ince tişört veya yazlık elbise", "şapka", "yanına su"]
            } else if boy {
                pieces += ["ince tişört", "şort", "şapka", "yanına su"]
            } else {
                pieces += ["ince tişört", "şapka", "yanına su"]
            }
        }
        if rain >= 40 { pieces += ["yağmurluk", "su geçirmez ayakkabı"] }
        if wind >= 30 { pieces.append("rüzgarlık") }
        return pieces.joined(separator: ", ")
    }

    /// RGB triples for sky gradient (top → bottom).
    static func skyRGB(code: Int, isDay: Bool) -> [(Double, Double, Double)] {
        if !isDay {
            return [(0.05, 0.08, 0.20), (0.12, 0.16, 0.32)]
        }
        if code == 0 { return [(0.45, 0.72, 0.98), (0.78, 0.90, 1.0)] }
        if code <= 3 { return [(0.55, 0.70, 0.88), (0.82, 0.88, 0.95)] }
        if code == 45 || code == 48 { return [(0.62, 0.66, 0.72), (0.78, 0.80, 0.84)] }
        if (51...67).contains(code) || (80...82).contains(code) {
            return [(0.35, 0.45, 0.58), (0.55, 0.62, 0.72)]
        }
        if (71...77).contains(code) { return [(0.70, 0.78, 0.88), (0.90, 0.93, 0.97)] }
        if code >= 95 { return [(0.22, 0.28, 0.40), (0.42, 0.48, 0.58)] }
        return [(0.58, 0.68, 0.82), (0.80, 0.86, 0.92)]
    }
}

    private func errorInfo(place: String) -> WeatherInfo {
        WeatherInfo(at: Date().timeIntervalSince1970, place: place, temp: 0, feels: 0, wind: 0, rain: 0, label: "", code: 0, isDay: true, error: true)
    }

    private func locate() async -> CLLocationCoordinate2D? {
        await withCheckedContinuation { continuation in
            self.continuation?.resume(returning: nil)
            self.continuation = continuation
            if manager.authorizationStatus == .notDetermined {
                manager.requestWhenInUseAuthorization()
            }
            manager.requestLocation()
            Task {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                if let pending = self.continuation {
                    self.continuation = nil
                    pending.resume(returning: nil)
                }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            guard let continuation else { return }
            self.continuation = nil
            continuation.resume(returning: locations.last?.coordinate)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            guard let continuation else { return }
            self.continuation = nil
            continuation.resume(returning: nil)
        }
    }
}
