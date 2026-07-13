import AppKit
import Combine
import SwiftUI

/// 使用原生状态项分别处理左右点击：左键打开面板，右键显示快捷菜单。
@MainActor
final class StatusItemController: NSObject {
    private let settings: AppSettings
    private let store: UsageStore
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let panel = NSPanel(
        contentRect: .zero,
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )
    private let labelView: PassthroughHostingView<MenuBarRenderedLabel>
    private var cancellables = Set<AnyCancellable>()
    private var outsideClickMonitor: Any?
    private var isLayoutUpdateScheduled = false
    private var panelContentWidth: CGFloat?
    private var panelHostingController: NSHostingController<AnyView>?

    private static let preferredPanelContentWidth: CGFloat = 400
    private static let minimumPanelContentWidth: CGFloat = 240
    private static let panelScreenMargin: CGFloat = 12
    private static let panelTopSpacing: CGFloat = 6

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
        configurePanel()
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

    private func configurePanel() {
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.level = .popUpMenu
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        setPanelContent(width: Self.preferredPanelContentWidth)
        updatePanelBehavior()
    }

    private func setPanelContent(width: CGFloat) {
        guard panelContentWidth != width else {
            return
        }
        let content = AnyView(
            UsagePopoverView(contentWidth: width)
                .environmentObject(settings)
                .environmentObject(store)
        )
        let controller = NSHostingController(rootView: content)
        panel.contentViewController = controller
        panelHostingController = controller
        panelContentWidth = width
    }

    private func updatePanelContentWidth(for button: NSStatusBarButton) {
        guard let window = button.window,
              let screen = window.screen
        else {
            setPanelContent(width: Self.preferredPanelContentWidth)
            return
        }

        let buttonRectInWindow = button.convert(button.bounds, to: nil)
        let buttonRectOnScreen = window.convertToScreen(buttonRectInWindow)
        let anchorX = buttonRectOnScreen.midX
        let visibleFrame = screen.visibleFrame
        let availableHalfWidth = max(
            0,
            min(anchorX - visibleFrame.minX, visibleFrame.maxX - anchorX)
                - Self.panelScreenMargin
        )
        let centeredWidth = floor(availableHalfWidth * 2)
        let width = min(
            Self.preferredPanelContentWidth,
            max(Self.minimumPanelContentWidth, centeredWidth)
        )
        setPanelContent(width: width)
    }

    private func updatePanelLayout(for button: NSStatusBarButton) {
        updatePanelContentWidth(for: button)
        guard let buttonWindow = button.window,
              let hostingView = panelHostingController?.view
        else {
            return
        }

        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        guard fittingSize.width > 0, fittingSize.height > 0 else {
            return
        }

        let buttonRectInWindow = button.convert(button.bounds, to: nil)
        let buttonRectOnScreen = buttonWindow.convertToScreen(buttonRectInWindow)
        let panelOrigin = NSPoint(
            x: buttonRectOnScreen.midX - fittingSize.width / 2,
            y: buttonRectOnScreen.minY - fittingSize.height - Self.panelTopSpacing
        )
        panel.setFrame(
            NSRect(origin: panelOrigin, size: fittingSize),
            display: true,
            animate: false
        )
    }

    private func observeLabelChanges() {
        settings.objectWillChange
            .merge(with: store.objectWillChange)
            .sink { [weak self] _ in
                self?.scheduleLabelLayout()
                self?.schedulePanelLayout()
            }
            .store(in: &cancellables)

        settings.$closePopoverOnOutsideClick
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.updatePanelBehavior()
            }
            .store(in: &cancellables)
    }

    private func updatePanelBehavior() {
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

        // 菜单栏应用不会自动收到其他应用内的鼠标事件，因此使用全局监听关闭面板。
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.closePanelForOutsideClick()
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

    private func closePanelForOutsideClick() {
        guard settings.closePopoverOnOutsideClick, panel.isVisible else {
            return
        }
        panel.orderOut(nil)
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

    private func schedulePanelLayout() {
        guard panel.isVisible else {
            return
        }
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  self.panel.isVisible,
                  let button = self.statusItem.button
            else {
                return
            }
            self.updatePanelLayout(for: button)
        }
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            panel.orderOut(nil)
            NSMenu.popUpContextMenu(makeContextMenu(), with: event, for: sender)
            return
        }

        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            updatePanelLayout(for: sender)
            panel.orderFrontRegardless()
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
