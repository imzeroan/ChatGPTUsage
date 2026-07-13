import AppKit
import Combine
import SwiftUI

/// 使用原生状态项分别处理左右点击：左键打开面板，右键显示快捷菜单。
@MainActor
final class StatusItemController: NSObject {
    private let settings: AppSettings
    private let store: UsageStore
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let labelView: PassthroughHostingView<MenuBarRenderedLabel>
    private var cancellables = Set<AnyCancellable>()
    private var outsideClickMonitor: Any?
    private var isLayoutUpdateScheduled = false

    init(settings: AppSettings, store: UsageStore) {
        self.settings = settings
        self.store = store
        labelView = PassthroughHostingView(
            rootView: MenuBarRenderedLabel(settings: settings, store: store)
        )
        super.init()
    }

    func start() {
        configureStatusButton()
        configurePopover()
        observeLabelChanges()
        store.start()
        scheduleLabelLayout()
    }

    private func configureStatusButton() {
        guard let button = statusItem.button else {
            return
        }

        button.image = nil
        button.title = ""
        button.target = self
        button.action = #selector(handleStatusItemClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        labelView.translatesAutoresizingMaskIntoConstraints = true
        button.addSubview(labelView)
    }

    private func configurePopover() {
        let content = UsagePopoverView()
            .environmentObject(settings)
            .environmentObject(store)
        popover.contentViewController = NSHostingController(rootView: content)
        updatePopoverBehavior()
        popover.animates = true
    }

    private func observeLabelChanges() {
        settings.objectWillChange
            .merge(with: store.objectWillChange)
            .sink { [weak self] _ in
                self?.scheduleLabelLayout()
            }
            .store(in: &cancellables)

        settings.$closePopoverOnOutsideClick
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.updatePopoverBehavior()
            }
            .store(in: &cancellables)
    }

    private func updatePopoverBehavior() {
        popover.behavior = settings.closePopoverOnOutsideClick ? .transient : .applicationDefined

        if settings.closePopoverOnOutsideClick {
            startOutsideClickMonitoring()
        } else {
            stopOutsideClickMonitoring()
        }
    }

    private func startOutsideClickMonitoring() {
        guard outsideClickMonitor == nil else {
            return
        }

        // 菜单栏应用的 transient Popover 在部分系统交互中不会自动收到外部点击；
        // 因此额外监听其他应用收到的鼠标按下事件，并显式关闭已展开的面板。
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.closePopoverForOutsideClick()
            }
        }
    }

    private func stopOutsideClickMonitoring() {
        guard let outsideClickMonitor else {
            return
        }
        NSEvent.removeMonitor(outsideClickMonitor)
        self.outsideClickMonitor = nil
    }

    private func closePopoverForOutsideClick() {
        guard settings.closePopoverOnOutsideClick, popover.isShown else {
            return
        }
        popover.performClose(nil)
    }

    private func scheduleLabelLayout() {
        guard !isLayoutUpdateScheduled else {
            return
        }
        isLayoutUpdateScheduled = true

        DispatchQueue.main.async { [weak self] in
            guard let self else {
                return
            }
            self.isLayoutUpdateScheduled = false
            self.updateLabelLayout()
        }
    }

    private func updateLabelLayout() {
        guard let button = statusItem.button else {
            return
        }

        let fittingSize = labelView.fittingSize
        guard fittingSize.width > 0, fittingSize.height > 0 else {
            return
        }

        statusItem.length = ceil(fittingSize.width)
        button.layoutSubtreeIfNeeded()
        labelView.frame = NSRect(
            x: 0,
            y: max(0, (button.bounds.height - fittingSize.height) / 2),
            width: fittingSize.width,
            height: fittingSize.height
        )
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            popover.performClose(nil)
            NSMenu.popUpContextMenu(makeContextMenu(), with: event, for: sender)
            return
        }

        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }

    private func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        menu.addItem(toggleMenuItem(
            title: "显示重置次数",
            state: settings.showResetCredits,
            action: #selector(toggleResetCredits(_:))
        ))
        menu.addItem(toggleMenuItem(
            title: "开机启动",
            state: settings.launchAtLogin,
            action: #selector(toggleLaunchAtLogin(_:))
        ))
        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "退出应用",
            action: #selector(quitApplication(_:)),
            keyEquivalent: ""
        )
        quitItem.target = self
        menu.addItem(quitItem)
        return menu
    }

    private func toggleMenuItem(
        title: String,
        state: Bool,
        action: Selector
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = state ? .on : .off
        return item
    }

    @objc private func toggleResetCredits(_ sender: Any?) {
        settings.showResetCredits.toggle()
    }

    @objc private func toggleLaunchAtLogin(_ sender: Any?) {
        settings.setLaunchAtLogin(!settings.launchAtLogin)
    }

    @objc private func quitApplication(_ sender: Any?) {
        NSApp.terminate(nil)
    }
}

/// 让状态按钮接收左右鼠标事件，SwiftUI 标签只负责绘制内容。
private final class PassthroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}
