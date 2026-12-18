import AppKit
import SwiftUI

@main
struct FindshotApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @ViewState private var model = AppModel()

    var body: some Scene {
        WindowGroup("Findshot") {
            ContentView()
                .environment(model)
                .frame(minWidth: 980, minHeight: 600)
        }
        .defaultSize(width: 1280, height: 820)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Index") {
                Button("Index 50 More") { model.startIndexing(limit: 50) }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                    .disabled(model.isIndexing)
                Button("Index 200 More") { model.startIndexing(limit: 200) }
                    .disabled(model.isIndexing)
                Button("Stop Indexing") { model.stopIndexing() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(!model.isIndexing)
                Divider()
                Button("Rescan Folder") { model.scanFolder() }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Lets the app take focus when launched straight from `swift run`, without a bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// `@State` is a macro in the macOS 27 SDK, and its plugin only ships with Xcode.
/// The property wrapper underneath still works when named through a typealias.
typealias ViewState<Value> = SwiftUI.State<Value>
