import SwiftUI

@main
struct QuotaIslandApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsView(store: appDelegate.store) {
                appDelegate.refreshAllUI()
            }
        }
    }
}
