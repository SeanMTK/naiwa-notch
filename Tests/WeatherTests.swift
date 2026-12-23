import Foundation

private struct SampleWeather: WeatherProvider {
    let forecast: WeatherForecast?
    func search(_ query: String) async throws -> [WeatherCity] { [] }
    func forecast(for city: WeatherCity) async throws -> WeatherForecast {
        guard let forecast else { throw URLError(.notConnectedToInternet) }
        return forecast
    }
}

@main
struct WeatherTests {
    @MainActor static func main() async throws {
        let suite = "test.naifrog.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let city = WeatherCity(id: 1, name: "测试城市", latitude: 1, longitude: 2, timezone: "UTC",
                               admin1: nil, admin2: nil, country: nil)
        let json = """
        {"timezone":"UTC","hourly":{"time":[0,3600,7200],"temperature_2m":[12.5,11,10],
        "weather_code":[0,61,73]},"daily":{"time":[0],"sunrise":[21600],"sunset":[64800]}}
        """
        let timestamp = Date(timeIntervalSince1970: 4000)
        let decoded = try OpenMeteoProvider.decode(Data(json.utf8), city: city, now: timestamp)
        let sample = decoded.hour(at: timestamp)!
        precondition(sample.code == 61 && sample.degrees == 11 && sample.sunrise.timeIntervalSince1970 == 21600)
        precondition(decoded.hour(at: Date(timeIntervalSince1970: 7200))?.code == 73)
        precondition(decoded.hour(at: Date(timeIntervalSince1970: 10800)) == nil)
        func scene(_ hour: Double, _ code: Int) -> WindowScene {
            WindowScene(date: Date(timeIntervalSince1970: hour * 3600), code: code,
                        sunrise: sample.sunrise, sunset: sample.sunset)
        }
        precondition(scene(5.5,0).light == .dawn && scene(18.5,0).light == .dusk)
        precondition(scene(12,2).sky == .cloud && scene(13,95).sky == .storm)
        precondition(scene(23,61) == WindowScene(light:.night,sky:.rain))
        precondition(scene(2,85) == WindowScene(light:.night,sky:.snow))
        let now = Date()
        let hours = (0..<6).map { offset in
            WeatherForecast.Hour(date: now.addingTimeInterval(Double(offset) * 3600 - 1),
                degrees: 17, code: offset == 0 ? 61 : 3, sunrise: now.addingTimeInterval(-6000),
                sunset: now.addingTimeInterval(26000))
        }
        let data = WeatherForecast(cityID: 1, timezone: "UTC", fetched: now, hours: hours)
        let service = WeatherService(provider: SampleWeather(forecast: data), defaults: defaults)
        defer { service.stop() }
        precondition(service.display(at: now).showHint)
        service.dismissHint()
        precondition(!service.display(at: now).showHint)
        service.choose(city)
        try await Task.sleep(nanoseconds: 100_000_000)
        precondition(service.display(at: now).scene.sky == .rain && service.display(at: now).outlook.contains("多云"))
        service.setMode(.night)
        precondition(service.display(at: now).scene.light == .night)
        let offline = WeatherService(provider: SampleWeather(forecast: nil), defaults: defaults)
        defer { offline.stop() }
        precondition(offline.mode == .night && offline.city?.id == 1)
        offline.setMode(.automatic)
        offline.refresh(force: true)
        try await Task.sleep(nanoseconds: 100_000_000)
        precondition(offline.display(at: now).headline.contains("缓存"))
        let tomorrow = now.addingTimeInterval(86400)
        precondition(offline.display(at: tomorrow).scene == WindowScene.local(at: tomorrow))
        offline.choose(nil)
        precondition(offline.display(at: now).needsCity && !offline.display(at: now).showHint)

        // Rain white noise preferences, state rules & original procedural WAV synthesis
        let rainSuite = "test.rain.\(UUID().uuidString)"
        let rainDefaults = UserDefaults(suiteName: rainSuite)!
        defer { rainDefaults.removePersistentDomain(forName: rainSuite) }
        let rain = RainAmbienceController(defaults: rainDefaults)
        rain.audioEnabled = false
        defer { rain.stopImmediate() }
        precondition(!rain.preferences.enabled && abs(rain.preferences.volume - 0.45) < 0.001)
        rain.update(scene: WindowScene(light: .day, sky: .rain))
        precondition(!rain.shouldPlay)
        rain.setEnabled(true)
        precondition(rain.shouldPlay)
        rain.update(scene: WindowScene(light: .night, sky: .storm))
        precondition(rain.shouldPlay)
        rain.update(scene: WindowScene(light: .day, sky: .clear))
        precondition(!rain.shouldPlay)
        rain.update(scene: WindowScene(light: .day, sky: .rain))
        rain.setSuspended(true)
        precondition(!rain.shouldPlay)
        rain.setSuspended(false)
        precondition(rain.shouldPlay)
        rain.setVolume(0.72)
        let reloadedRain = RainNoisePreferences.load(from: rainDefaults)
        precondition(reloadedRain.enabled && abs(reloadedRain.volume - 0.72) < 0.001)
        let wav = RainAmbienceController.synthesizeRainWAV(duration: 1.0, sampleRate: 12000)
        precondition(wav.count == 44 + 12000 * 4 && String(data: wav.prefix(4), encoding: .ascii) == "RIFF")

        print("PASS hourly decode, sunrise/sunset, night rain/snow, offline cache, modes, rain ambience and hint state")
    }
}
