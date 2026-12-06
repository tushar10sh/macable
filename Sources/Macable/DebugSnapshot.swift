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
                render(AnyView(SectionView(item: item).environment(model)), size: CGSize(width: 900, height: 2400), to: dir.appendingPathComponent("\(name).png"))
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
        let out = cropToContent(rep) ?? rep
        try? out.representation(using: .png, properties: [:])?.write(to: url)
        window.orderOut(nil)
    }

    /// Trims rows at the top and bottom that are plain background, keeping a small margin.
    static func cropToContent(_ rep: NSBitmapImageRep) -> NSBitmapImageRep? {
        let w = rep.pixelsWide, h = rep.pixelsHigh
        guard w > 0, h > 0, let bg = rep.colorAt(x: w - 1, y: h - 1) else { return nil }
        func rowIsBackground(_ y: Int) -> Bool {
            stride(from: 0, to: w, by: 2).allSatisfy { x in
                guard let c = rep.colorAt(x: x, y: y) else { return true }
                return abs(c.redComponent - bg.redComponent) < 0.02 && abs(c.greenComponent - bg.greenComponent) < 0.02
                    && abs(c.blueComponent - bg.blueComponent) < 0.02
            }
        }
        var top = 0, bottom = h - 1
        while top < h && rowIsBackground(top) { top += 1 }
        while bottom > top && rowIsBackground(bottom) { bottom -= 1 }
        guard top < bottom else { return nil }
        let margin = Int(rep.size.height > 0 ? Double(h) / rep.size.height * 16 : 16)
        top = max(0, top - margin); bottom = min(h - 1, bottom + margin)
        guard let cg = rep.cgImage?.cropping(to: CGRect(x: 0, y: top, width: w, height: bottom - top + 1)) else { return nil }
        return NSBitmapImageRep(cgImage: cg)
    }
}
