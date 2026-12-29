import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var sessionService: SessionService
    @EnvironmentObject private var settingsService: SettingsService

    @State private var profile = ConnectionProfileStore.load()
    @State private var needsSetup = false

    var body: some View {
        Group {
            if needsSetup || !profile.isComplete || sessionService.setupError != nil {
                SetupView()
            } else if !sessionService.isAuthenticated {
                LoginView()
            } else {
                MainTabView()
            }
        }
        .onAppear {
            profile = ConnectionProfileStore.load()
            needsSetup = !profile.isComplete
        }
        .onChange(of: sessionService.isAuthenticated) { _, _ in
            profile = ConnectionProfileStore.load()
            needsSetup = !profile.isComplete
        }
        .onChange(of: sessionService.profileVersion) { _, _ in
            profile = ConnectionProfileStore.load()
            needsSetup = !profile.isComplete
        }
    }
}

struct MainTabView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                // iPad：固定左侧边栏菜单
                SidebarView()
            } else {
                // iPhone：底部标签栏
                tabView
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await CourseListViewModel.shared.load() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            Task { await CourseListViewModel.shared.load() }
        }
    }

    private var tabView: some View {
        TabView {
            NavigationStack {
                DashboardView()
            }
            .tabItem {
                Label("首页", systemImage: "house.fill")
            }

            NavigationStack {
                ItemListView()
            }
            .tabItem {
                Label("事项", systemImage: "checklist")
            }

            NavigationStack {
                CourseListView()
            }
            .tabItem {
                Label("课表", systemImage: "calendar")
            }

            NavigationStack {
                CityServicesView()
            }
            .tabItem {
                Label("服务", systemImage: "building.2.fill")
            }

            NavigationStack {
                MoreView()
            }
            .tabItem {
                Label("更多", systemImage: "ellipsis")
            }
        }
    }
}

/// iPad 专用：左侧固定边栏菜单 + 右侧内容区
struct SidebarView: View {
    @State private var selection: SidebarItem? = .dashboard

    private enum SidebarItem: Hashable {
        case dashboard, items, courses, services
        case cycles, renewals, projects, checklists
        case settings
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section {
                    Label("首页", systemImage: "house.fill").tag(SidebarItem.dashboard)
                    Label("事项", systemImage: "checklist").tag(SidebarItem.items)
                    Label("课表", systemImage: "calendar").tag(SidebarItem.courses)
                    Label("服务", systemImage: "building.2.fill").tag(SidebarItem.services)
                }
                Section("管理") {
                    Label("周期任务", systemImage: "arrow.triangle.2.circlepath").tag(SidebarItem.cycles)
                    Label("续订提醒", systemImage: "bell").tag(SidebarItem.renewals)
                    Label("项目", systemImage: "folder").tag(SidebarItem.projects)
                    Label("检查清单", systemImage: "checklist").tag(SidebarItem.checklists)
                }
                Section {
                    Label("设置", systemImage: "gear").tag(SidebarItem.settings)
                }
            }
            .navigationTitle("MikeAgenda")
        } detail: {
            NavigationStack {
                detailView
            }
        }
    }

    @ViewBuilder
    private var detailView: some View {
        switch selection ?? .dashboard {
        case .dashboard:
            DashboardView()
        case .items:
            ItemListView()
        case .courses:
            CourseListView()
        case .services:
            CityServicesView()
        case .cycles:
            CycleListView()
        case .renewals:
            RenewalListView()
        case .projects:
            ProjectListView()
        case .checklists:
            ChecklistListView()
        case .settings:
            SettingsView()
        }
    }
}

struct MoreView: View {
    var body: some View {
        List {
            Section("管理") {
                NavigationLink { CycleListView() } label: { Label("周期任务", systemImage: "arrow.triangle.2.circlepath") }
                NavigationLink { RenewalListView() } label: { Label("续订提醒", systemImage: "bell") }
                NavigationLink { ProjectListView() } label: { Label("项目", systemImage: "folder") }
                NavigationLink { ChecklistListView() } label: { Label("检查清单", systemImage: "checklist") }
            }

            Section {
                NavigationLink { SettingsView() } label: { Label("设置", systemImage: "gear") }
            }
        }
        .navigationTitle("更多")
    }

    private func openURL(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        UIApplication.shared.open(url)
    }
}
