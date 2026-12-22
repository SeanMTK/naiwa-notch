import Foundation

struct WeatherCity: Codable, Equatable, Sendable {
    let id: Int
    let name: String
    let latitude: Double
    let longitude: Double
    let timezone: String?
    let admin1: String?
    let admin2: String?
    let country: String?

    var displayName: String {
        var parts = [name]
        for part in [admin2, admin1, country].compactMap({ $0 }) where !parts.contains(part) {
            parts.append(part)
        }
        return parts.joined(separator: " · ")
    }
}

enum WeatherMode: String, CaseIterable {
    case automatic = "跟随实时天气"
    case sunny = "始终晴天"
    case rain = "雨天氛围"
    case night = "夜晚氛围"

    var title: String {
        switch self {
        case .automatic: tr(rawValue, "Live Weather")
        case .sunny: tr(rawValue, "Sunny")
        case .rain: tr(rawValue, "Rainy")
        case .night: tr(rawValue, "Night")
        }
    }
}

struct WindowScene: Equatable {
    enum Light { case day, dawn, dusk, night }
    enum Sky { case clear, cloud, rain, storm, snow }
    let light: Light
    let sky: Sky

    init(light: Light, sky: Sky) {
        self.light = light
        self.sky = sky
    }

    init(date: Date, code: Int, sunrise: Date, sunset: Date) {
        if abs(date.timeIntervalSince(sunrise)) <= 2700 { light = .dawn }
        else if abs(date.timeIntervalSince(sunset)) <= 2700 { light = .dusk }
        else if date < sunrise || date > sunset { light = .night }
        else { light = .day }
        switch code {
        case 95...99: sky = .storm
        case 71...77, 85, 86: sky = .snow
        case 51...67, 80...82: sky = .rain
        case 2, 3, 45, 48: sky = .cloud
        default: sky = .clear
        }
    }

    var summary: String {
        switch sky {
        case .storm: return tr("雷雨", "Storm")
        case .rain: return tr("雨", "Rain")
        case .snow: return tr("雪", "Snow")
        case .cloud: return tr("多云", "Cloudy")
        case .clear:
            switch light {
            case .day: return tr("晴", "Clear")
            case .night: return tr("晴夜", "Clear night")
            case .dawn: return tr("日出", "Sunrise")
            case .dusk: return tr("黄昏", "Dusk")
            }
        }
    }

    static func local(at date: Date, calendar: Calendar = .current) -> Self {
        let start = calendar.startOfDay(for: date)
        return Self(date: date, code: 0, sunrise: calendar.date(bySettingHour: 6, minute: 0, second: 0, of: start) ?? start,
                    sunset: calendar.date(bySettingHour: 18, minute: 0, second: 0, of: start) ?? start)
    }

    func applying(_ mode: WeatherMode) -> Self {
        switch mode {
        case .automatic: self
        case .sunny: Self(light: .day, sky: .clear)
        case .rain: Self(light: .day, sky: .rain)
        case .night: Self(light: .night, sky: .clear)
        }
    }
}

struct WeatherForecast: Codable, Sendable {
    struct Hour: Codable, Sendable {
        let date: Date
        let degrees: Double
        let code: Int
        let sunrise: Date
        let sunset: Date
    }
    let cityID: Int
    let timezone: String
    let fetched: Date
    let hours: [Hour]

    var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(identifier: timezone) ?? .current
        return result
    }

    func hour(at date: Date) -> Hour? {
        hours.last { $0.date <= date && date.timeIntervalSince($0.date) < 3600 }
    }

    func valid(for city: WeatherCity, at date: Date) -> Bool {
        city.id == cityID && calendar.isDate(fetched, inSameDayAs: date) && hour(at: date) != nil
    }
}

protocol WeatherProvider: Sendable {
    func search(_ query: String) async throws -> [WeatherCity]
    func forecast(for city: WeatherCity) async throws -> WeatherForecast
}

struct OpenMeteoProvider: WeatherProvider {
    private struct Search: Decodable { let results: [WeatherCity]? }
    private struct Response: Decodable {
        struct Hourly: Decodable {
            let time: [Double]
            let temperature_2m: [Double?]
            let weather_code: [Int?]
        }
        struct Daily: Decodable {
            let time: [Double]
            let sunrise: [Double?]
            let sunset: [Double?]
        }
        let timezone: String
        let hourly: Hourly
        let daily: Daily
    }

    private func request(_ endpoint: String, _ params: [String: String]) async throws -> Data {
        var components = URLComponents(string: endpoint)!
        components.queryItems = params.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { throw URLError(.badURL) }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    func search(_ query: String) async throws -> [WeatherCity] {
        let data = try await request("https://geocoding-api.open-meteo.com/v1/search",
                                     ["name": query, "count": "12", "language": tr("zh", "en"), "format": "json"])
        return try JSONDecoder().decode(Search.self, from: data).results ?? []
    }

    func forecast(for city: WeatherCity) async throws -> WeatherForecast {
        // Include tomorrow so the window still shows the next few hours late in the evening.
        let data = try await request("https://api.open-meteo.com/v1/forecast", [
            "latitude": String(city.latitude), "longitude": String(city.longitude),
            "hourly": "temperature_2m,weather_code", "daily": "sunrise,sunset",
            "timezone": "auto", "forecast_days": "2", "timeformat": "unixtime"
        ])
        return try Self.decode(data, city: city, now: Date())
    }

    static func decode(_ data: Data, city: WeatherCity, now: Date) throws -> WeatherForecast {
        let response = try JSONDecoder().decode(Response.self, from: data)
        let hourly = response.hourly, daily = response.daily
        guard hourly.time.count == hourly.temperature_2m.count, hourly.time.count == hourly.weather_code.count,
              daily.time.count == daily.sunrise.count, daily.time.count == daily.sunset.count else {
            throw URLError(.cannotParseResponse)
        }
        let hours: [WeatherForecast.Hour] = hourly.time.indices.compactMap { i in
            guard let day = daily.time.lastIndex(where: { $0 <= hourly.time[i] }),
                  let temperature = hourly.temperature_2m[i], let code = hourly.weather_code[i] else { return nil }
            let start = daily.time[day]
            return WeatherForecast.Hour(date: Date(timeIntervalSince1970: hourly.time[i]), degrees: temperature, code: code,
                sunrise: Date(timeIntervalSince1970: daily.sunrise[day] ?? start + 21600),
                sunset: Date(timeIntervalSince1970: daily.sunset[day] ?? start + 64800))
        }
        let forecast = WeatherForecast(cityID: city.id, timezone: response.timezone, fetched: now, hours: hours)
        guard forecast.valid(for: city, at: now) else { throw URLError(.cannotParseResponse) }
        return forecast
    }
}

struct WeatherDisplay: Equatable {
    let scene: WindowScene
    let headline: String
    let outlook: String
    let needsCity: Bool
    let showHint: Bool
}

@MainActor
final class WeatherService {
    private let provider: any WeatherProvider
    private let defaults: UserDefaults
    private var cached: WeatherForecast?
    private var request: Task<Void, Never>?
    private var lastAttempt: Date?
    private var timer: Timer?
    private var offline = false
    private var visible = false
    private(set) var city: WeatherCity?
    private(set) var mode: WeatherMode
    var onChange: ((WeatherDisplay) -> Void)?

    init(provider: any WeatherProvider = OpenMeteoProvider(), defaults: UserDefaults = .standard) {
        self.provider = provider
        self.defaults = defaults
        city = defaults.data(forKey: "weather.city").flatMap { try? JSONDecoder().decode(WeatherCity.self, from: $0) }
        mode = WeatherMode(rawValue: defaults.string(forKey: "weather.mode") ?? "") ?? .automatic
        cached = defaults.data(forKey: "weather.cache").flatMap { try? JSONDecoder().decode(WeatherForecast.self, from: $0) }
    }

    func search(_ text: String) async throws -> [WeatherCity] { try await provider.search(text) }

    func choose(_ selection: WeatherCity?) {
        request?.cancel()
        request = nil
        lastAttempt = nil
        offline = false
        if selection?.id != city?.id {
            cached = nil
            defaults.removeObject(forKey: "weather.cache")
        }
        city = selection
        if let selection {
            defaults.set(try? JSONEncoder().encode(selection), forKey: "weather.city")
            defaults.set(true, forKey: "weather.hintShown")
        } else {
            defaults.removeObject(forKey: "weather.city")
        }
        refresh(force: true)
    }

    func setMode(_ mode: WeatherMode) {
        self.mode = mode
        defaults.set(mode.rawValue, forKey: "weather.mode")
        publish()
    }

    func dismissHint() {
        defaults.set(true, forKey: "weather.hintShown")
        publish()
    }

    func setVisible(_ value: Bool) {
        guard value != visible else { return }
        visible = value
        refresh()
    }

    func stop() {
        timer?.invalidate()
        request?.cancel()
        request = nil
    }

    func refresh(force: Bool = false) {
        let now = Date()
        defer { publish() }
        guard let city, request == nil else { return }
        if !force {
            if let cached, cached.valid(for: city, at: now), (0..<2700).contains(now.timeIntervalSince(cached.fetched)) { return }
            if offline, let lastAttempt, (0..<900).contains(now.timeIntervalSince(lastAttempt)) { return }
        }
        lastAttempt = now
        let provider = self.provider
        request = Task { [weak self] in
            let result = try? await provider.forecast(for: city)
            guard let self, !Task.isCancelled, self.city?.id == city.id else { return }
            self.request = nil
            self.offline = result == nil
            if let result {
                self.cached = result
                self.defaults.set(try? JSONEncoder().encode(result), forKey: "weather.cache")
            }
            self.publish()
        }
    }

    private func publish() {
        onChange?(display(at: Date()))
        timer?.invalidate()
        // Hidden rooms only wake for forecast refresh. No animation is driven by this clock.
        guard visible || city != nil else { return }
        let now = Date()
        var interval: TimeInterval = visible ? 60 : 2700
        if let city {
            let refreshAt: Date
            if request == nil, let cached, cached.valid(for: city, at: now), !offline {
                refreshAt = cached.fetched.addingTimeInterval(2700)
            } else {
                refreshAt = (lastAttempt ?? now).addingTimeInterval(900)
            }
            interval = min(interval, max(1, refreshAt.timeIntervalSince(now)))
            var cal = Calendar.current
            if let zone = city.timezone.flatMap(TimeZone.init(identifier:)) { cal.timeZone = zone }
            if let end = cal.dateInterval(of: .day, for: now)?.end {
                interval = min(interval, max(1, end.timeIntervalSince(now) + 1))
            }
        }
        let next = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        next.tolerance = 5
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    func display(at date: Date) -> WeatherDisplay {
        let local = WindowScene.local(at: date).applying(mode)
        guard let city else {
            return WeatherDisplay(scene: local, headline: tr("如果想看窗外天气，去设置中选择城市哦", "Choose a city in Settings to see the weather"),
                outlook: tr("选择城市", "Choose city"), needsCity: true, showHint: !defaults.bool(forKey: "weather.hintShown"))
        }
        guard let cached, cached.valid(for: city, at: date), let current = cached.hour(at: date) else {
            return WeatherDisplay(scene: local, headline: city.name + (offline ? tr(" · 暂无预报", " · No forecast") : tr(" · 正在更新", " · Updating")),
                                  outlook: tr("暂按本地时间显示晴朗昼夜", "Showing clear skies using local time"), needsCity: false, showHint: false)
        }
        let scene = WindowScene(date: date, code: current.code, sunrise: current.sunrise, sunset: current.sunset)
        let text = "\(city.name)  \(Int(current.degrees.rounded()))°C  ·  \(scene.summary)" + (offline ? tr("（缓存）", " (cached)") : "")
        let outlook = [0, 2, 4].compactMap { offset -> String? in
            let instant = date.addingTimeInterval(Double(offset) * 3600)
            guard let hour = cached.hour(at: instant) else { return nil }
            let forecast = WindowScene(date: instant, code: hour.code, sunrise: hour.sunrise, sunset: hour.sunset)
            return tr("\(cached.calendar.component(.hour, from: instant))时 \(forecast.summary)", "\(cached.calendar.component(.hour, from: instant)):00 \(forecast.summary)")
        }.joined(separator: "  →  ")
        return WeatherDisplay(scene: scene.applying(mode), headline: text, outlook: outlook, needsCity: false, showHint: false)
    }
}
