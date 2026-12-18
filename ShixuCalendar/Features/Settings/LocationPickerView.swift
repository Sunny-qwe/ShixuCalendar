import SwiftUI
import MapKit
import CoreLocation
import Combine

struct PlaceResult: Identifiable {
    let id = UUID()
    let item: MKMapItem
}

private struct SavedPlace: Codable, Identifiable {
    var id = UUID()
    var name: String
    var address: String
    var latitude: Double
    var longitude: Double
    var mapItem: MKMapItem { let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude))); item.name = name; return item }
}

@MainActor final class PlaceSearchService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var results: [PlaceResult] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var travelMinutes: Int?
    private let locationManager = CLLocationManager()
    private var destination: MKMapItem?
    private var transport: MKDirectionsTransportType = .automobile
    private var search: MKLocalSearch?
    private var directions: MKDirections?
    override init() { super.init(); locationManager.delegate = self; locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters }
    func search(_ text: String) async {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines); guard !query.isEmpty else { results = []; return }
        search?.cancel(); isLoading = true; errorMessage = nil
        let request = MKLocalSearch.Request(); request.naturalLanguageQuery = query; request.resultTypes = [.address, .pointOfInterest]
        let operation = MKLocalSearch(request: request); search = operation
        do { let response = try await operation.start(); guard search === operation else { return }; results = response.mapItems.map { PlaceResult(item: $0) }; if results.isEmpty { errorMessage = "未找到此地点，可直接保存手动输入的地址。" } }
        catch { if search === operation { errorMessage = "地点搜索暂不可用，请检查网络后重试。" } }
        if search === operation { isLoading = false }
    }
    func estimate(to item: MKMapItem, walking: Bool) {
        destination = item; transport = walking ? .walking : .automobile; travelMinutes = nil; errorMessage = nil
        switch locationManager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: isLoading = true; locationManager.requestLocation()
        case .notDetermined: locationManager.requestWhenInUseAuthorization()
        case .denied, .restricted: errorMessage = "尚未获得定位权限，请在系统设置中开启。你仍可搜索和保存地点。"
        @unknown default: errorMessage = "无法获取定位权限状态"
        }
    }
    func resetEstimate() { destination = nil; directions?.cancel(); directions = nil; travelMinutes = nil; isLoading = false }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard destination != nil else { return }
            if status == .authorizedAlways || status == .authorizedWhenInUse { isLoading = true; locationManager.requestLocation() }
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else {
            Task { @MainActor in isLoading = false }
            return
        }
        Task { @MainActor in
            guard let destination else { isLoading = false; return }
            directions?.cancel()
            let request = MKDirections.Request(); request.source = MKMapItem(placemark: MKPlacemark(coordinate: location.coordinate)); request.destination = destination; request.transportType = transport; request.requestsAlternateRoutes = false
            let operation = MKDirections(request: request); directions = operation
            do { let response = try await operation.calculateETA(); guard directions === operation else { return }; travelMinutes = max(1, Int(ceil(response.expectedTravelTime / 60))); errorMessage = nil }
            catch { guard directions === operation else { return }; errorMessage = "该路线暂时无法估算，可手动设置提前提醒。" }
            if directions === operation { isLoading = false }
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in isLoading = false; errorMessage = "无法确定当前位置，请检查定位服务。" }
    }
}

struct LocationPickerView: View {
    @Binding var selection: String
    var onTravelMinutes: (Int) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @StateObject private var service = PlaceSearchService()
    @State private var query = ""
    @State private var selected: MKMapItem?
    @State private var camera: MapCameraPosition = .automatic
    @State private var walking = false
    @State private var includeTravelReminder = true
    @AppStorage("savedCommonLocations") private var savedPlacesJSON = "[]"
    private var savedPlaces: [SavedPlace] { (try? JSONDecoder().decode([SavedPlace].self, from: Data(savedPlacesJSON.utf8))) ?? [] }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    HStack { Image(systemName: "magnifyingglass").foregroundStyle(Palette.muted); TextField("搜索地址、地点或线上会议链接", text: $query).submitLabel(.search).onSubmit { search() }; if service.isLoading { ProgressView().controlSize(.small) } else { Button("搜索", action: search) } }.padding(15).appCard(padding: 0)
                    if let selected {
                        Map(position: $camera) { Marker(selected.name ?? "选定地点", coordinate: selected.placemark.coordinate).tint(Palette.blue) }.frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 20))
                        VStack(alignment: .leading, spacing: 12) {
                            Text(selected.name ?? "选定地点").font(.headline)
                            Text(selected.placemark.title ?? "").font(.footnote).foregroundStyle(.secondary)
                            Picker("出行方式", selection: $walking) { Text("驾车").tag(false); Text("步行").tag(true) }.pickerStyle(.segmented)
                            Button { service.estimate(to: selected, walking: walking) } label: { Label("从当前位置估算出行时间", systemImage: "location") }
                            if let minutes = service.travelMinutes { Text("预计 \(minutes) 分钟（仅作出行参考）").font(.subheadline).foregroundStyle(Palette.blue); Toggle("加入提前出发提醒", isOn: $includeTravelReminder).font(.subheadline) }
                            Button { selected.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: walking ? MKLaunchOptionsDirectionsModeWalking : MKLaunchOptionsDirectionsModeDriving]) } label: { Label("在地图 App 中导航", systemImage: "arrow.triangle.turn.up.right.diamond") }
                            Button { saveCommonPlace(selected) } label: { Label("保存为常用地点", systemImage: "star") }
                        }.appCard()
                    }
                    if !savedPlaces.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("常用地点").font(.headline)
                            ForEach(savedPlaces) { place in
                                HStack {
                                    Button { choose(place.mapItem); query = place.name } label: { Label(place.name, systemImage: "star.fill").frame(maxWidth: .infinity, alignment: .leading) }.buttonStyle(.plain)
                                    Button { storePlaces(savedPlaces.filter { $0.id != place.id }) } label: { Image(systemName: "minus.circle").foregroundStyle(Palette.muted) }.accessibilityLabel("移除常用地点 \(place.name)")
                                }
                            }
                        }.appCard()
                    }
                    if !service.results.isEmpty {
                        VStack(spacing: 0) { ForEach(service.results) { place in
                            Button { choose(place.item) } label: { HStack(spacing: 11) { Image(systemName: "mappin.and.ellipse").foregroundStyle(Palette.blue); VStack(alignment: .leading, spacing: 4) { Text(place.item.name ?? "地点").font(.subheadline.weight(.medium)).foregroundStyle(.primary); Text(place.item.placemark.title ?? "").font(.caption).foregroundStyle(Palette.muted).lineLimit(2) }; Spacer(); if place.item === selected { Image(systemName: "checkmark").foregroundStyle(Palette.blue) } }.frame(maxWidth: .infinity, alignment: .leading).padding(14) }.buttonStyle(.plain); Divider().padding(.leading, 42)
                        } }.appCard(padding: 0)
                    }
                    if let message = service.errorMessage { ErrorBanner(message: message) }
                    Text("地点搜索由 Apple 地图提供。仅在你点按估算时请求当前位置；出行时间依赖网络和地图覆盖情况。").font(.caption).foregroundStyle(Palette.muted)
                    PrimaryButton(title: selected == nil ? "使用手动输入的地点" : "使用此地点") { save() }.disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && selected == nil)
                }.padding(20)
            }.pageBackground().navigationTitle("选择地点").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }; ToolbarItem(placement: .topBarTrailing) { Button("清除") { selection = ""; dismiss() } } }
                .onAppear { query = selection }
                .onChange(of: walking) { _, _ in service.resetEstimate() }
        }
    }
    private func choose(_ item: MKMapItem) { service.resetEstimate(); selected = item; camera = .region(MKCoordinateRegion(center: item.placemark.coordinate, latitudinalMeters: 2200, longitudinalMeters: 2200)) }
    private func saveCommonPlace(_ item: MKMapItem) {
        let coordinate = item.placemark.coordinate
        var places = savedPlaces.filter { abs($0.latitude - coordinate.latitude) > 0.0001 || abs($0.longitude - coordinate.longitude) > 0.0001 }
        places.insert(SavedPlace(name: item.name ?? "地点", address: item.placemark.title ?? "", latitude: coordinate.latitude, longitude: coordinate.longitude), at: 0)
        storePlaces(Array(places.prefix(12)))
    }
    private func storePlaces(_ places: [SavedPlace]) { if let data = try? JSONEncoder().encode(places), let text = String(data: data, encoding: .utf8) { savedPlacesJSON = text } }
    private func search() { selected = nil; service.resetEstimate(); Task { await service.search(query) } }
    private func save() { selection = selected.map { item in [item.name, item.placemark.title].compactMap { $0 }.joined(separator: " · ") } ?? query.trimmingCharacters(in: .whitespacesAndNewlines); if includeTravelReminder, let minutes = service.travelMinutes { onTravelMinutes(minutes) }; dismiss() }
}
