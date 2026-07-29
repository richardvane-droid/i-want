import SwiftUI
import IWantCore

@main
struct IWantMenuBarApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuBarPanel()
                .environmentObject(model)
                .frame(width: 360)
        } label: {
            Label("I want", systemImage: model.statusSymbol)
        }
        .menuBarExtraStyle(.window)

        Window("I want 行情监控", id: "main") {
            MainWindow()
                .environmentObject(model)
                .frame(minWidth: 900, minHeight: 600)
        }

        Settings {
            SettingsView()
                .environmentObject(model)
                .frame(width: 480)
                .padding()
        }
    }
}
