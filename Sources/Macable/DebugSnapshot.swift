import AppKit
import SwiftUI

/// `Macable --snapshot <dir>` renders each main-window section and the menu-bar panel to PNG files and exits.
/// Uses the app's own view drawing, so it needs no screen-recording permission. Handy for docs and UI checks.
@MainActor
enum DebugSnapshot {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return }
        let dir = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let model = AppModel()

        var items: [(String, SidebarItem)] = [("overview", .overview), ("power", .power), ("usb", .usb),
                                              ("diagnostics", .diagnostics), ("events", .events)]
        items += model.snapshot.ports.map { ("port-\($0.id)", .port($0.id)) }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { // let the Thunderbolt query land
            for (name, item) in items {
                model.selection = item
                render(AnyView(MainWindow().environment(model)), size: CGSize(width: 1100, height: 1400), to: dir.appendingPathComponent("\(name).png"))
            }
            render(AnyView(MenuContentView().environment(model)), size: CGSize(width: 380, height: 600), to: dir.appendingPathComponent("menu.png"))
            print("Snapshots written to \(dir.path)")
            exit(0)
        }
    }

    static func render(_ view: AnyView, size: CGSize, to url: URL) {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).background(Color(nsColor: .windowBackgroundColor)))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        window.orderOut(nil)
    }
}
