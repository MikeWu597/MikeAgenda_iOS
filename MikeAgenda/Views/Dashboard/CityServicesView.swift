import SwiftUI
import MapKit

struct CityServicesView: View {
    @ObservedObject private var locationService = LocationService.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var detectedCity: ServiceCity?

    private var city: ServiceCity? {
        locationService.manualCity ?? detectedCity
    }

    private var automaticLocation: CLLocation? {
        locationService.manualCity == nil ? locationService.currentLocation : nil
    }

    var body: some View {
        List {
            switch city {
            case .shenzhen:
                ShenzhenView()
            case .hongKong:
                HongKongView()
            case .other, nil:
                EmptyView()
            }

            #if !targetEnvironment(macCatalyst)
            Section("生活") {
                NavigationLink {
                    LocalAlarmListView()
                } label: {
                    Label("任务闹钟", systemImage: "alarm.fill")
                }
            }
            #endif

            ServiceToolsSection()
        }
        .navigationTitle(city?.title ?? "服务")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("城市", selection: $locationService.manualCity) {
                        Text("自动（定位）").tag(nil as ServiceCity?)
                        Text("深圳").tag(ServiceCity.shenzhen)
                        Text("香港").tag(ServiceCity.hongKong)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("切换城市")
            }
        }
        .onAppear { refreshLocation() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshLocation() }
        }
        .onChange(of: locationService.manualCity) { _, _ in refreshLocation() }
        .task(id: automaticLocation) {
            guard let location = automaticLocation,
                  let request = MKReverseGeocodingRequest(location: location) else {
                detectedCity = nil
                return
            }
            request.preferredLocale = Locale(identifier: "zh_CN")
            let address = try? await request.mapItems.first?.addressRepresentations
            guard !Task.isCancelled else { return }
            detectedCity = ServiceCity(name: address?.cityName, regionCode: address?.region?.identifier)
        }
    }

    private func refreshLocation() {
        if locationService.manualCity == nil {
            locationService.requestLocation()
        }
    }
}
