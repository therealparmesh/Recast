import Sparkle
import SwiftUI

@main
struct RecastApp: App {
    @State private var model = ConvertModel()
    private let updater = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil
    )

    var body: some Scene {
        Window("Recast", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 480, minHeight: 440)
        }
        .defaultSize(width: 560, height: 560)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add Files…", action: model.pickFiles)
                    .keyboardShortcut("o")
                    .disabled(model.isWorking)
                Button("Choose Save Folder…", action: model.pickDestination)
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                    .disabled(model.isWorking)
                Divider()
                Button("Remove All Files", action: model.clear)
                    .keyboardShortcut(.delete, modifiers: [.command, .shift])
                    .disabled(model.files.isEmpty || model.isWorking)
                Button("Restore Defaults", action: model.restoreDefaults)
                    .disabled(!model.hasCustomSettings || model.isWorking)
            }
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton(updater: updater.updater)
            }
        }
    }
}

/// Sparkle's "Check for Updates…" menu item, enabled only when a check can start.
private struct CheckForUpdatesButton: View {
    let updater: SPUUpdater
    @State private var canCheck = false

    var body: some View {
        Button("Check for Updates…", action: updater.checkForUpdates)
            .disabled(!canCheck)
            .onReceive(updater.publisher(for: \.canCheckForUpdates)) { canCheck = $0 }
    }
}
