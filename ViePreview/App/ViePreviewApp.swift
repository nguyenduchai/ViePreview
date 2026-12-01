import SwiftUI

@main
struct ViePreviewApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = BrowserModel.shared

    var body: some Scene {
        Window("ViePreview", id: "main") {
            ContentView(model: model)
        }
        .defaultSize(width: 1100, height: 760)
        .commands { AppCommands(model: model) }

        Settings {
            SettingsView(model: model, settings: AppSettings.shared)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Mở từ Finder ("Open With", kéo vào icon Dock) hoặc `open -a ViePreview <đường dẫn>`.
    func application(_ application: NSApplication, open urls: [URL]) {
        BrowserModel.shared.open(urls)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
