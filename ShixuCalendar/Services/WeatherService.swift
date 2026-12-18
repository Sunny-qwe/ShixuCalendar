import SwiftUI
import CoreLocation
import Combine

@MainActor final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = WeatherService()
    @Published private(set) var temperature: Double?
    @Published private(set) var city: String = "天气"
    @Published private(set) var symbol: String = "cloud.sun.fill"
    @Published private(set) var descriptionText: String = "点击开启天气"
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var lastRefresh: Date?
    private override init() {
        super.init(); manager.delegate = self; manager.desiredAccuracy = kCLLocationAccuracyKilometer; authorization = manager.authorizationStatus
    }
    func requestWeather() {
        UserDefaults.standard.set(true, forKey: "weatherLocationConsent")
        errorMessage = nil; authorization = manager.authorizationStatus
        switch authorization {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: isLoading = true; manager.requestLocation()
        case .denied, .restricted: errorMessage = "定位尚未授权，可在系统设置中开启。日历仍可正常使用。"
        @unknown default: errorMessage = "无法获取定位权限状态"
        }
    }
    func refreshIfAuthorized() {
        guard UserDefaults.standard.bool(forKey: "weatherLocationConsent") else { return }
        guard lastRefresh == nil || Date().timeIntervalSince(lastRefresh!) > 1800 else { return }
        if manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse { requestWeather() }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            authorization = status
            if UserDefaults.standard.bool(forKey: "weatherLocationConsent"), authorization == .authorizedWhenInUse || authorization == .authorizedAlways { requestWeather() }
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else {
            Task { @MainActor in isLoading = false }
            return
        }
        Task { @MainActor in
            do {
                let lat = String(format: "%.3f", location.coordinate.latitude)
                let lon = String(format: "%.3f", location.coordinate.longitude)
                guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,weather_code,precipitation&timezone=auto") else { return }
                var request = URLRequest(url: url); request.timeoutInterval = 15
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else { throw URLError(.badServerResponse) }
                let weather = try JSONDecoder().decode(WeatherResponse.self, from: data)
                temperature = weather.current.temperature_2m
                let code = weather.current.weather_code
                symbol = Self.symbol(for: code); descriptionText = Self.label(for: code)
                if weather.current.precipitation > 0 { descriptionText += " · 降水 \(weather.current.precipitation.formatted()) mm" }
                if let placemark = try? await geocoder.reverseGeocodeLocation(location).first { city = placemark.locality ?? placemark.administrativeArea ?? "当前位置" }
                lastRefresh = Date(); errorMessage = nil
            } catch { errorMessage = "天气服务暂不可用，请稍后重试。" }
            isLoading = false
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in isLoading = false; errorMessage = "无法获取位置，请检查定位服务后重试。" }
    }
    private struct WeatherResponse: Decodable { struct Current: Decodable { let temperature_2m: Double; let weather_code: Int; let precipitation: Double }; let current: Current }
    static func symbol(for code: Int) -> String {
        switch code { case 0: return "sun.max.fill"; case 1...3: return "cloud.sun.fill"; case 45...48: return "cloud.fog.fill"; case 51...67, 80...82: return "cloud.rain.fill"; case 71...77, 85...86: return "cloud.snow.fill"; case 95...99: return "cloud.bolt.rain.fill"; default: return "cloud.fill" }
    }
    static func label(for code: Int) -> String {
        switch code { case 0: return "晴"; case 1...3: return "多云"; case 45...48: return "雾"; case 51...67, 80...82: return "雨"; case 71...77, 85...86: return "雪"; case 95...99: return "雷雨"; default: return "天气" }
    }
}

struct WeatherBadgeView: View {
    @StateObject private var weather = WeatherService.shared
    @State private var showing = false
    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: 6) {
                if weather.isLoading { ProgressView().controlSize(.small) } else { Image(systemName: weather.symbol).symbolRenderingMode(.multicolor).font(.system(size: 23)) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(weather.temperature.map { "\(Int($0.rounded()))°C" } ?? "天气").font(.system(size: 14, weight: .medium))
                    Text(weather.temperature == nil ? "点按开启" : weather.city).font(.system(size: 10)).foregroundStyle(Palette.muted)
                }
            }.foregroundStyle(.primary)
        }.buttonStyle(.plain).task { weather.refreshIfAuthorized() }
            .sheet(isPresented: $showing) {
                NavigationStack {
                    VStack(spacing: 24) {
                        Image(systemName: weather.symbol).symbolRenderingMode(.multicolor).font(.system(size: 70))
                        Text(weather.temperature.map { "\(Int($0.rounded()))°" } ?? "当地天气").font(.system(size: 48, weight: .light))
                        Text(weather.city + " · " + weather.descriptionText).foregroundStyle(Palette.muted)
                        if let message = weather.errorMessage { ErrorBanner(message: message) }
                        Text("经你允许，天气服务会将近似经纬度发送至 Open-Meteo 获取当前天气。时序不会保存定位历史。").font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
                        PrimaryButton(title: weather.authorization == .denied ? "打开系统设置" : "获取当前天气") {
                            if weather.authorization == .denied { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } } else { weather.requestWeather() }
                        }
                        Link("天气数据：Open-Meteo", destination: URL(string: "https://open-meteo.com/")!).font(.caption)
                    }.padding(24).frame(maxHeight: .infinity).pageBackground().navigationTitle("天气").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { showing = false } } }
                }.presentationDetents([.medium, .large])
            }
    }
}
