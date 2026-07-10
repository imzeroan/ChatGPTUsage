import AppKit
import SwiftUI

/// 菜单栏 App 不依赖 responder chain 打开设置，避免 `showSettingsWindow:` 无效。
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()

    private var windowController: NSWindowController?

    private init() {}

    func show(settings: AppSettings, store: UsageStore) {
        if let controller = windowController, let window = controller.window {
            // 关闭窗口不会销毁它；二次打开时直接复用原来的 Hosting Controller。
            // 如果重新赋值 contentViewController，SwiftUI Form 会短暂失去固有高度，
            // AppKit 可能把窗口压缩成只剩标题栏。
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            if window.frame.height < window.minSize.height {
                window.setContentSize(NSSize(width: 560, height: 450))
                window.center()
            }
            controller.showWindow(nil)
            window.makeKeyAndOrderFront(nil)
        } else {
            let content = AnyView(
                SettingsView()
                    .environmentObject(settings)
                    .environmentObject(store)
            )
            let hostingController = NSHostingController(rootView: content)
            let window = NSWindow(contentViewController: hostingController)
            window.title = "UsageBar 设置"
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.toolbarStyle = .unifiedCompact
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 560, height: 450))
            window.minSize = NSSize(width: 500, height: 390)
            window.center()

            let controller = NSWindowController(window: window)
            controller.shouldCascadeWindows = false
            windowController = controller
            controller.showWindow(nil)
            window.makeKeyAndOrderFront(nil)
        }

        NSApp.activate(ignoringOtherApps: true)
    }
}
