import AppKit
import SwiftUI
import UsageBarCore

/// MenuBarExtra 会把复杂标签按模板内容处理，导致颜色丢失或宽度裁切。
/// 将完整标签预渲染为非模板 NSImage，可同时保留颜色和准确的固有宽度。
struct MenuBarRenderedLabel: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var store: UsageStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Group {
            if let renderedImage {
                Image(nsImage: renderedImage)
                    .renderingMode(.original)
            } else {
                Image(systemName: "chart.bar.fill")
                    .foregroundStyle(.primary)
            }
        }
        .accessibilityLabel(accessibilityText)
    }

    private var renderedImage: NSImage? {
        let content = MenuBarLabelView(settings: settings, store: store)
            .font(.system(size: 14, weight: .medium, design: .rounded))
            .padding(.horizontal, 1)
            .frame(height: 22)
            .fixedSize(horizontal: true, vertical: true)
            .environment(\.colorScheme, colorScheme)

        let renderer = ImageRenderer(content: content)
        renderer.scale = displayScale
        guard let image = renderer.nsImage else {
            return nil
        }
        image.isTemplate = false
        return image
    }

    private func remaining(_ kind: UsageWindowKind) -> String {
        guard let value = store.snapshot?.window(for: kind)?.remainingPercent else {
            return "—"
        }
        return "\(value)%"
    }

    private var accessibilityText: String {
        var parts = ["ChatGPT Usage"]
        if settings.showFiveHourUsage {
            parts.append("5 小时剩余 \(remaining(.fiveHours))")
        }
        if settings.showWeeklyUsage {
            parts.append("周额度剩余 \(remaining(.weekly))")
        }
        if parts.count == 1 {
            parts.append("5 小时和周额度已隐藏")
        }
        return parts.joined(separator: "，")
    }
}

struct MenuBarLabelView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var store: UsageStore

    var body: some View {
        labelContent
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .inset(by: 0.75)
                .stroke(capsuleBorderGradient, lineWidth: 1.45)
                .shadow(color: .black.opacity(0.32), radius: 0.8, y: 0.4)
        }
        .accessibilityLabel(accessibilityText)
    }

    @ViewBuilder
    private var labelContent: some View {
        if !showsAnyQuota {
            Image(systemName: store.snapshot == nil && store.lastError != nil ? "exclamationmark.triangle.fill" : "chart.bar.fill")
                .foregroundStyle(store.snapshot == nil && store.lastError != nil ? .orange : .secondary)
        } else {
            switch settings.menuBarDisplayMode {
            case .detailed:
                HStack(spacing: 6) {
                    if settings.showFiveHourUsage {
                        Text("5h \(remaining(.fiveHours))")
                            .foregroundStyle(displayColor(for: .fiveHours))
                    }
                    if settings.showWeeklyUsage {
                        Text("周 \(remaining(.weekly))")
                            .foregroundStyle(displayColor(for: .weekly))
                    }
                }
                .monospacedDigit()
            case .compact:
                HStack(spacing: 3) {
                    if settings.showFiveHourUsage {
                        Text(compactRemaining(.fiveHours))
                            .foregroundStyle(displayColor(for: .fiveHours))
                    }
                    if settings.showFiveHourUsage && settings.showWeeklyUsage {
                        Text("/")
                            .foregroundStyle(.secondary)
                    }
                    if settings.showWeeklyUsage {
                        Text(compactRemaining(.weekly))
                            .foregroundStyle(displayColor(for: .weekly))
                    }
                }
                .monospacedDigit()
            case .segmented:
                HStack(spacing: 5) {
                    if settings.showFiveHourUsage {
                        Text("5h")
                            .foregroundStyle(displayColor(for: .fiveHours))
                        MiniMenuSegmentBar(
                            window: window(for: .fiveHours),
                            color: displayColor(for: .fiveHours)
                        )
                    }
                    if settings.showWeeklyUsage {
                        Text("周")
                            .foregroundStyle(displayColor(for: .weekly))
                        MiniMenuSegmentBar(
                            window: window(for: .weekly),
                            color: displayColor(for: .weekly)
                        )
                    }
                }
            case .indicators:
                HStack(spacing: 7) {
                    if settings.showFiveHourUsage {
                        MenuBarQuotaIndicator(
                            value: compactRemaining(.fiveHours),
                            color: displayColor(for: .fiveHours)
                        )
                    }
                    if settings.showWeeklyUsage {
                        MenuBarQuotaIndicator(
                            value: compactRemaining(.weekly),
                            color: displayColor(for: .weekly)
                        )
                    }
                }
                .monospacedDigit()
            case .iconOnly:
                DualColorStatusGlyph(
                    fiveHourColor: displayColor(for: .fiveHours),
                    weeklyColor: displayColor(for: .weekly),
                    showsFiveHour: settings.showFiveHourUsage,
                    showsWeekly: settings.showWeeklyUsage,
                    showsError: store.snapshot == nil && store.lastError != nil
                )
            }
        }
    }

    private var accessibilityText: String {
        var parts = ["ChatGPT Usage"]
        if settings.showFiveHourUsage {
            parts.append("5 小时剩余 \(remaining(.fiveHours))")
        }
        if settings.showWeeklyUsage {
            parts.append("周额度剩余 \(remaining(.weekly))")
        }
        if parts.count == 1 {
            parts.append("5 小时和周额度已隐藏")
        }
        return parts.joined(separator: "，")
    }

    private var showsAnyQuota: Bool {
        settings.showFiveHourUsage || settings.showWeeklyUsage
    }

    private var capsuleBorderGradient: LinearGradient {
        if store.snapshot == nil && store.lastError != nil {
            return LinearGradient(
                colors: [.orange, .red],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
        if store.snapshot == nil {
            return LinearGradient(
                colors: [.secondary.opacity(0.8), .secondary.opacity(0.5)],
                startPoint: .leading,
                endPoint: .trailing
            )
        }

        let colors = visibleQuotaColors
        return LinearGradient(
            colors: colors.count == 1
                ? [colors[0].opacity(0.92), colors[0].opacity(0.62)]
                : colors.map { $0.opacity(0.92) },
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private var visibleQuotaColors: [Color] {
        var colors: [Color] = []
        if settings.showFiveHourUsage {
            colors.append(displayColor(for: .fiveHours))
        }
        if settings.showWeeklyUsage {
            colors.append(displayColor(for: .weekly))
        }
        return colors.isEmpty ? [.secondary] : colors
    }

    private func remaining(_ kind: UsageWindowKind) -> String {
        guard let value = store.snapshot?.window(for: kind)?.remainingPercent else {
            return "—"
        }
        return "\(value)%"
    }

    private func compactRemaining(_ kind: UsageWindowKind) -> String {
        guard let value = store.snapshot?.window(for: kind)?.remainingPercent else {
            return "—"
        }
        return "\(value)"
    }

    private func window(for kind: UsageWindowKind) -> UsageWindow? {
        store.snapshot?.window(for: kind)
    }

    private func displayColor(for kind: UsageWindowKind) -> Color {
        guard let window = window(for: kind) else {
            return .secondary
        }
        return UsageColorPalette.displayColor(for: window)
    }
}

private struct MiniMenuSegmentBar: View {
    let window: UsageWindow?
    let color: Color

    private let segmentCount = 6

    var body: some View {
        HStack(spacing: 1.5) {
            ForEach(0..<segmentCount, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(index < activeSegmentCount ? color : Color.primary.opacity(0.13))
                    .frame(width: 3, height: 10)
            }
        }
        .accessibilityHidden(true)
    }

    private var activeSegmentCount: Int {
        guard let window else {
            return 0
        }
        return Int((Double(window.remainingPercent) * Double(segmentCount) / 100).rounded())
    }
}

private struct MenuBarQuotaIndicator: View {
    let value: String
    let color: Color

    var body: some View {
        HStack(spacing: 3) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(value)
                .foregroundStyle(color)
        }
    }
}

private struct DualColorStatusGlyph: View {
    let fiveHourColor: Color
    let weeklyColor: Color
    let showsFiveHour: Bool
    let showsWeekly: Bool
    let showsError: Bool

    var body: some View {
        if showsError {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        } else {
            HStack(spacing: 2) {
                if showsFiveHour {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(fiveHourColor)
                        .frame(width: 4, height: 11)
                }
                if showsWeekly {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(weeklyColor)
                        .frame(width: 4, height: 11)
                }
            }
        }
    }
}

struct UsagePopoverView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: UsageStore

    var body: some View {
        VStack(spacing: 16) {
            header

            if let snapshot = store.snapshot, !snapshot.windows.isEmpty {
                usageContent(snapshot)
            } else if store.isRefreshing {
                loadingContent
            } else {
                unavailableContent
            }

            Divider()
            footer
        }
        .padding(18)
        .frame(width: 400)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            store.refreshIfNeeded()
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text("ChatGPT Usage")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                Text("Codex / Agentic Usage")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 5) {
                if let planLabel {
                    Text(planLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                BreathingStatusDot(
                    color: statusColor,
                    isActive: hasLiveData
                )
                .frame(width: 7, height: 7)
                Text(planContextLabel)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    @ViewBuilder
    private func usageContent(_ snapshot: UsageSnapshot) -> some View {
        VStack(spacing: 10) {
            ForEach(snapshot.windows.filter { shouldShow($0) }) { window in
                UsageWindowCard(window: window, now: store.now)
            }

            if settings.showResetCredits, let count = snapshot.resetCreditsAvailable {
                ResetCreditsView(
                    credits: snapshot.resetCredits,
                    count: count,
                    now: store.now
                )
            }

            if store.isSnapshotStale {
                freshnessNotice("正在显示上次成功读取的额度。")
            }

            if let error = store.lastError {
                freshnessNotice(error.errorDescription ?? "暂时无法刷新。", isError: true)
            }
        }
    }

    private func shouldShow(_ window: UsageWindow) -> Bool {
        return switch window.kind {
        case .fiveHours:
            settings.showFiveHourUsage
        case .weekly:
            settings.showWeeklyUsage
        case .custom:
            true
        }
    }

    private var loadingContent: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
            Text("正在读取当前额度…")
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(height: 112)
    }

    private var unavailableContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: store.lastError == nil ? "chart.bar" : "exclamationmark.triangle")
                .font(.title2)
                .foregroundStyle(store.lastError == nil ? Color.secondary : Color.orange)

            Text(store.lastError?.errorDescription ?? "暂时没有可展示的 Usage 数据。")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("重新读取") {
                    store.refreshSoon()
                }
                .buttonStyle(.borderedProminent)

                if store.lastError == .notSignedIn {
                    Button("打开 ChatGPT") {
                        openChatGPT()
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if settings.showDailyTokenUsage {
                DailyTokenUsageLabel(
                    usage: store.dailyTokenUsage,
                    dollarEstimate: store.dailyTokenDollarEstimate
                )
            }

            Spacer()

            Button {
                store.refreshSoon()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.plain)
            .disabled(store.isRefreshing)
            .help("立即刷新")

            Button {
                SettingsWindowController.shared.show(settings: settings, store: store)
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.plain)
            .help("设置")

            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .buttonStyle(.plain)
            .help("退出 UsageBar")
        }
    }

    private func freshnessNotice(_ text: String, isError: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: isError ? "exclamationmark.circle" : "clock")
                .foregroundStyle(isError ? .orange : .secondary)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(isError ? Color.orange.opacity(0.10) : Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private var planLabel: String? {
        guard let plan = store.snapshot?.planType?.lowercased(), !plan.isEmpty else {
            return nil
        }

        // 仅展示可以确定为公开订阅名的值；prolite 等内部枚举不面向用户显示。
        return switch plan {
        case "free": "Free"
        case "go": "Go"
        case "plus": "Plus"
        case "pro": "Pro"
        case "team": "Team"
        case "self_serve_business_usage_based", "business": "Business"
        case "enterprise_cbp_usage_based", "enterprise": "Enterprise"
        case "edu": "Edu"
        default: nil
        }
    }

    private var planContextLabel: String {
        store.isSnapshotStale ? "缓存数据" : "实时数据"
    }

    private var statusColor: Color {
        if store.lastError != nil && store.snapshot == nil {
            return .orange
        }
        if store.isSnapshotStale {
            return .secondary
        }
        return .green
    }

    private var hasLiveData: Bool {
        store.snapshot != nil && !store.isSnapshotStale && store.lastError == nil
    }

    private func openChatGPT() {
        let appURL = URL(fileURLWithPath: "/Applications/ChatGPT.app")
        guard FileManager.default.fileExists(atPath: appURL.path) else {
            return
        }
        NSWorkspace.shared.openApplication(at: appURL, configuration: .init())
    }
}

private struct DailyTokenUsageLabel: View {
    let usage: DailyTokenUsage?
    let dollarEstimate: DailyTokenDollarEstimate?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                Text("今日Token估值")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Image(systemName: "info.circle")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .help(detailText)
                    .accessibilityLabel("查看 Token 明细")
            }
            if let usage, usage.totalTokens > 0 {
                Text(valueText(for: usage))
                    .font(.caption.weight(.medium))
                    .monospacedDigit()

                if let dollarEstimate, dollarEstimate.hasUnknownPricing {
                    Label("含未定价模型", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            } else {
                Text("今日暂无 Token 记录")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var detailText: String {
        guard let usage, usage.totalTokens > 0 else {
            return "尚未在本机 Codex 会话记录中发现今日 Token。"
        }

        return """
        输入总量：\(tokenText(usage.inputTokens))（缓存 \(cachePercentage)%）
        输出总量：\(tokenText(usage.outputTokens))
        """
    }

    private var accessibilityText: String {
        guard let usage, usage.totalTokens > 0 else {
            return "今日Token估值，今日暂无 Token 记录"
        }
        var text = "今日Token估值 \(valueText(for: usage))"
        if let dollarEstimate, dollarEstimate.hasUnknownPricing {
            text += "，含未定价模型"
        }
        return text
    }

    private func tokenText(_ value: Int64) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return "\(formatter.string(from: NSNumber(value: value)) ?? "0") tokens"
    }

    private var cachePercentage: String {
        guard let usage, usage.inputTokens > 0 else {
            return "0"
        }
        let percentage = Double(usage.cachedInputTokens) / Double(usage.inputTokens) * 100
        return String(format: "%.0f", percentage)
    }

    private func valueText(for usage: DailyTokenUsage) -> String {
        let tokens = tokenText(usage.totalTokens)
        guard let dollarEstimate else {
            return tokens
        }
        return "\(tokens) = \(dollarText(dollarEstimate.dollars))$"
    }

    private func dollarText(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSNumber(value: value)) ?? "0.00"
    }
}

private struct ResetCreditsView: View {
    let credits: [UsageResetCredit]
    let count: Int
    let now: Date

    private let previewLimit = 4
    private let ticketAccent = Color(red: 0.84, green: 0.50, blue: 0.14)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                HStack(spacing: 6) {
                    Image(systemName: "ticket")
                        .foregroundStyle(ticketAccent)
                    Text("重置券")
                        .foregroundStyle(.primary)
                }
                .font(.caption.weight(.semibold))

                Spacer()

                Text("\(count) 张")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ticketAccent)
            }

            if couponCount > 0 {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        ForEach(0..<couponCount, id: \.self) { index in
                            ResetCreditCoupon(
                                credit: credits.indices.contains(index) ? credits[index] : nil,
                                ordinal: index + 1,
                                now: now
                            )
                        }

                        if count > previewLimit {
                            Text("+\(count - previewLimit)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 36, height: 70)
                        }
                    }
                    .padding(.horizontal, 1)
                }
                .frame(height: 74)
            } else {
                Text("暂无可用重置券")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            }
        }
        .padding(12)
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(ticketAccent.opacity(0.20), lineWidth: 0.8)
        }
        .help("每张券均可手动重置额度；到期时间来自 Codex App Server。")
    }

    private var couponCount: Int {
        min(max(count, 0), previewLimit)
    }
}

/// 使用 Core Animation 实现呼吸效果，避免 SwiftUI 状态动画触发 MenuBarExtra 反复测量与重新定位。
private struct BreathingStatusDot: NSViewRepresentable {
    let color: Color
    let isActive: Bool

    func makeNSView(context: Context) -> DotView {
        let view = DotView(frame: .zero)
        view.update(color: color, isActive: isActive)
        return view
    }

    func updateNSView(_ view: DotView, context: Context) {
        view.update(color: color, isActive: isActive)
    }

    final class DotView: NSView {
        private let dotLayer = CALayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.addSublayer(dotLayer)
        }

        required init?(coder: NSCoder) {
            nil
        }

        override func layout() {
            super.layout()
            let size = min(bounds.width, bounds.height)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            dotLayer.frame = CGRect(
                x: (bounds.width - size) / 2,
                y: (bounds.height - size) / 2,
                width: size,
                height: size
            )
            dotLayer.cornerRadius = size / 2
            CATransaction.commit()
        }

        func update(color: Color, isActive: Bool) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            dotLayer.backgroundColor = NSColor(color).cgColor
            dotLayer.opacity = 1
            CATransaction.commit()

            dotLayer.removeAnimation(forKey: "usagebar.breathing")
            guard isActive else {
                return
            }

            let animation = CABasicAnimation(keyPath: "opacity")
            animation.fromValue = 1
            animation.toValue = 0.45
            animation.duration = 1.8
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animation.autoreverses = true
            animation.repeatCount = .infinity
            dotLayer.add(animation, forKey: "usagebar.breathing")
        }
    }
}

private struct ResetCreditCoupon: View {
    let credit: UsageResetCredit?
    let ordinal: Int
    let now: Date

    private let defaultAccent = Color(red: 0.84, green: 0.50, blue: 0.14)
    private let expiryAlertAccent = Color(red: 0.88, green: 0.25, blue: 0.18)
    private let cutoutColor = Color(nsColor: .windowBackgroundColor)
    private let couponWidth: CGFloat = 170

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(accent.opacity(0.11))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(accent.opacity(0.28), lineWidth: 0.9)
                }

            HStack(spacing: 0) {
                VStack(spacing: 3) {
                    Image(systemName: "ticket")
                        .font(.system(size: 11, weight: .semibold))
                    Text("#\(ordinal)")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(accent)
                .frame(width: 29)

                VStack(alignment: .leading, spacing: 2) {
                    Text(remainingText)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(expiryColor)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(expiryDateText)
                        .font(.system(size: 9, weight: .regular, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.leading, 9)
                .padding(.trailing, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            CouponPerforation(color: accent.opacity(0.36))
                .padding(.leading, 29)

            Circle()
                .fill(cutoutColor)
                .frame(width: 10, height: 10)
                .offset(x: -couponWidth / 2 + 3)

            Circle()
                .fill(cutoutColor)
                .frame(width: 10, height: 10)
                .offset(x: couponWidth / 2 - 3)
        }
        .frame(width: couponWidth, height: 70)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("第 \(ordinal) 张重置券，\(remainingText)，\(expiryDateText)")
    }

    private var remainingText: String {
        guard let expiresAt = credit?.expiresAt else {
            return "剩余时间待确认"
        }

        guard expiresAt > now else {
            return "已到期"
        }

        let totalHours = max(1, Int(ceil(expiresAt.timeIntervalSince(now) / 3_600)))
        let days = totalHours / 24
        let hours = totalHours % 24
        return "剩余 \(days) 天 \(hours) 小时"
    }

    private var expiryDateText: String {
        guard let expiresAt = credit?.expiresAt else {
            return "到期日期待确认"
        }

        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.setLocalizedDateFormatFromTemplate("yMdHm")
        return "\(formatter.string(from: expiresAt)) 到期"
    }

    private var expiryColor: Color {
        credit?.expiresAt == nil ? .secondary : accent
    }

    private var accent: Color {
        isExpiringSoon || isExpired ? expiryAlertAccent : defaultAccent
    }

    private var isExpiringSoon: Bool {
        guard let expiresAt = credit?.expiresAt, expiresAt > now else {
            return false
        }
        return expiresAt.timeIntervalSince(now) <= 48 * 60 * 60
    }

    private var isExpired: Bool {
        guard let expiresAt = credit?.expiresAt else {
            return false
        }
        return expiresAt <= now
    }
}

private struct CouponPerforation: View {
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            Path { path in
                let x = 0.5
                path.move(to: CGPoint(x: x, y: 9))
                path.addLine(to: CGPoint(x: x, y: proxy.size.height - 9))
            }
            .stroke(
                color,
                style: StrokeStyle(lineWidth: 1, dash: [2, 2])
            )
        }
    }
}

private struct UsageWindowCard: View {
    let window: UsageWindow
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Circle()
                            .fill(identityColor)
                            .frame(width: 7, height: 7)
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                    }
                    Text(resetText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text("\(window.remainingPercent)%")
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(progressColor)
                Text("剩余")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            SegmentedUsageBar(
                remainingPercent: window.remainingPercent,
                color: progressColor
            )

            HStack {
                Text("已用 \(window.usedPercent)%")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Text(durationText)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(14)
        .background(identityColor.opacity(0.055))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(identityColor.opacity(0.14), lineWidth: 1)
        }
    }

    private var title: String {
        switch window.kind {
        case .fiveHours: "5 小时额度"
        case .weekly: "周额度"
        case .custom: "额度窗口"
        }
    }

    private var progressColor: Color {
        UsageColorPalette.displayColor(for: window)
    }

    private var identityColor: Color {
        UsageColorPalette.identityColor(for: window.kind)
    }

    private var durationText: String {
        guard let minutes = window.durationMinutes else {
            return "滚动窗口"
        }
        if minutes % (24 * 60) == 0 {
            return "\(minutes / (24 * 60)) 天窗口"
        }
        if minutes % 60 == 0 {
            return "\(minutes / 60) 小时窗口"
        }
        return "\(minutes) 分钟窗口"
    }

    private var resetText: String {
        guard let resetDate = window.resetsAt else {
            return "重置时间暂不可用"
        }

        let interval = resetDate.timeIntervalSince(now)
        guard interval > 0 else {
            return "正在重置"
        }

        let minutes = max(1, Int(interval / 60))
        if minutes < 60 {
            return "约 \(minutes) 分钟后重置"
        }
        if minutes < 24 * 60 {
            return "约 \(minutes / 60) 小时 \(minutes % 60) 分后重置"
        }

        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.setLocalizedDateFormatFromTemplate("MdHm")
        return "\(formatter.string(from: resetDate)) 重置"
    }
}

private enum UsageColorPalette {
    static func identityColor(for kind: UsageWindowKind) -> Color {
        switch kind {
        case .fiveHours:
            Color(red: 0.16, green: 0.78, blue: 0.47)
        case .weekly:
            Color(red: 0.45, green: 0.49, blue: 0.95)
        case .custom:
            .accentColor
        }
    }

    static func displayColor(for window: UsageWindow) -> Color {
        switch window.remainingPercent {
        case ...10:
            .red
        case ...20:
            .orange
        default:
            identityColor(for: window.kind)
        }
    }
}

/// 高密度离散额度条：50 个竖向短条，每段代表约 2% 额度。
private struct SegmentedUsageBar: View {
    let remainingPercent: Int
    let color: Color

    private let segmentCount = 50
    private let spacing: CGFloat = 3

    var body: some View {
        GeometryReader { proxy in
            let totalSpacing = spacing * CGFloat(segmentCount - 1)
            let segmentWidth = max(2, (proxy.size.width - totalSpacing) / CGFloat(segmentCount))

            HStack(spacing: spacing) {
                ForEach(0..<segmentCount, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 1.6, style: .continuous)
                        .fill(index < activeSegmentCount ? color : Color.primary.opacity(0.075))
                        .frame(width: segmentWidth, height: 18)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("剩余额度")
        .accessibilityValue("\(remainingPercent)%")
    }

    private var activeSegmentCount: Int {
        let clampedPercent = min(max(remainingPercent, 0), 100)
        return Int((Double(clampedPercent) * Double(segmentCount) / 100).rounded())
    }
}
