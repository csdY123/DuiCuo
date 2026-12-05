//
//  ContentView.swift
//  DuiCuo
//
//  Created by ChenSenDa on 2026/12/4.
//

import SwiftUI

enum LaunchScreen {
    case home
    case scan
    case sample
    case report
    case manual
    case records
    case settings

    static func fromProcess() -> LaunchScreen {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-ui-scan") { return .scan }
        if args.contains("-ui-sample") { return .sample }
        if args.contains("-ui-report") { return .report }
        if args.contains("-ui-manual") { return .manual }
        if args.contains("-ui-records") { return .records }
        if args.contains("-ui-settings") { return .settings }
        #endif
        return .home
    }
}

struct ContentView: View {
    @Environment(AppStore.self) private var store
    @State private var selectedTab = 0
    @State private var launchFlow: FlowCoordinator?
    @State private var showLaunchSettings = false

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                HomeView(onOpenRecords: { selectedTab = 1 }, externalFlow: $launchFlow, externalSettings: $showLaunchSettings)
            }
            .tabItem {
                Label("复盘", systemImage: "text.alignleft")
            }
            .tag(0)

            NavigationStack {
                RecordsView()
            }
            .tabItem {
                Label("记录", systemImage: "tray")
            }
            .tag(1)
        }
        .tint(AppPalette.forest)
        .environment(store)
        .onAppear(perform: applyLaunchScreen)
    }

    private func applyLaunchScreen() {
        switch LaunchScreen.fromProcess() {
        case .home:
            break
        case .scan:
            launchFlow = FlowCoordinator(origin: .scan)
        case .sample:
            launchFlow = FlowCoordinator(origin: .sample)
        case .report:
            let conversation = SampleContent.conversation()
            launchFlow = FlowCoordinator(
                origin: .savedReport,
                conversation: conversation,
                report: SampleContent.report(for: conversation)
            )
        case .manual:
            launchFlow = FlowCoordinator(origin: .manual)
        case .records:
            selectedTab = 1
        case .settings:
            showLaunchSettings = true
        }
    }
}

#Preview {
    ContentView()
        .environment(AppStore())
}
