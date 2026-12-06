import AppKit
import MacableCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu-bar app: no Dock icon until the main window is opened.
        NSApp.setActivationPolicy(.accessory)
        MainActor.assumeIsolated { DebugSnapshot.runIfRequested() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
struct MacableApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuContentView()
                .environment(model)
        } label: {
            MenuBarLabel().environment(model)
        }
        .menuBarExtraStyle(.window)

        Window("Macable", id: "main") {
            MainWindow()
                .environment(model)
                .frame(minWidth: 860, minHeight: 560)
                .onAppear { model.surfaceAppeared("window"); NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true) }
                .onDisappear { model.surfaceDisappeared("window"); NSApp.setActivationPolicy(.accessory) }
        }
        .defaultSize(width: 1080, height: 720)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Refresh") { model.refresh(trigger: .manual) }.keyboardShortcut("r")
                Button("Copy Report") { model.copyReport() }.keyboardShortcut("c", modifiers: [.command, .shift])
                Button("Export Report…") { model.exportReport(json: false) }.keyboardShortcut("e")
                Button("Export JSON…") { model.exportReport(json: true) }.keyboardShortcut("e", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView()
                .environment(model)
        }
    }
}

/// Menu bar icon. Also handles `--window [section]` at launch, which opens the main window directly.
struct MenuBarLabel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: model.menuBarSymbol)
            .task {
                let args = CommandLine.arguments
                guard let i = args.firstIndex(of: "--window") else { return }
                if i + 1 < args.count {
                    let section = args[i + 1]
                    switch section {
                    case "power": model.selection = .power
                    case "usb": model.selection = .usb
                    case "diagnostics": model.selection = .diagnostics
                    case "events": model.selection = .events
                    case "raw": model.selection = .raw
                    default:
                        if section.hasPrefix("port:") { model.selection = .port(String(section.dropFirst(5))) }
                    }
                }
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }
    }
}
