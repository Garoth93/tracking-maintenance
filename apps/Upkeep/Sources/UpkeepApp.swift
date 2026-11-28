import SwiftUI
import UpkeepCore

@main
struct UpkeepApp: App {
    @State private var store = AppStore.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ThemedRoot()
                .environment(store)
                .onOpenURL { store.receive(url: $0) }
                .preferredColorScheme(store.data.settings.theme.colorScheme)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                store.refreshToday()
                store.scheduleReminders()
            case .background:
                // Last chance to save to iCloud before iOS suspends the app.
                Task { await store.cloud.backup(store.data, force: false) }
                CloudBackupService.scheduleBackgroundRefresh()
            default:
                break
            }
        }
        .backgroundTask(.appRefresh(CloudBackupService.refreshTaskID)) {
            await CloudBackupService.backgroundRefresh()
        }
    }
}

/// Builds the Material palette for the current light/dark appearance.
private struct ThemedRoot: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = M3Theme(seed: store.data.settings.accent, dark: colorScheme == .dark)
        RootView()
            .environment(\.m3, theme)
            .tint(theme.primary)
    }
}
