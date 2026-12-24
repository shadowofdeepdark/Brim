import AppKit
import SwiftUI

struct IslandHeader: View {
    let controller: IslandController
    @EnvironmentObject var model: IslandModel
    @ObservedObject var layout = AppServices.shared.layout

    private var focus: Module? { model.page == .home || model.page == .drop ? layout.focused : nil }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 2) {
                if focus != nil {
                    icon("arrow.down.right.and.arrow.up.left", T("退出聚焦，显示全部", "Leave focus and show everything"), on: true) { withAnimation(LayoutStore.spring) { layout.focus = nil } }
                    Spacer(minLength: 4)
                    TimelineView(.everyMinute) { c in Text(Clock.time(c.date)).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(.white).fixedSize() }.padding(.trailing, 12)
                } else {
                    if layout.hasHome { tab(.home, T("主页", "Home"), "house.fill") }
                    ForEach(layout.modules(.page)) { m in tab(.module(m), m.title, m.symbol) }
                    Spacer(minLength: 4)
                    ClockChip().padding(.trailing, 10).layoutPriority(1)
                }
            }.frame(maxWidth: .infinity)
            Color.clear.frame(width: model.notch.width)
            HStack(spacing: 2) {
                StatusChips(system: AppServices.shared.system) { controller.collapse() }.padding(.leading, 10).layoutPriority(1)
                Spacer(minLength: 0)
                if focus == nil {
                    ForEach(layout.dock) { m in icon(m.symbol, dockHelp(m), on: isOn(m)) { tapDock(m) } }
                    AwakeButton(system: AppServices.shared.system)
                }
                icon(model.pinned ? "pin.fill" : "pin", model.pinned ? T("取消固定", "Unpin") : T("固定，不自动收起", "Pin open"), on: model.pinned) { model.pinned.toggle() }
                if focus == nil { icon("gearshape.fill", T("设置", "Settings"), on: false) { controller.collapse(); SettingsWindow.show() } }
            }.frame(maxWidth: .infinity)
        }.padding(.horizontal, 18).frame(width: model.width, height: model.notch.height).environment(\.colorScheme, .dark)
    }

    private func isOn(_ m: Module) -> Bool { model.page == .module(m) || (model.page == .home && layout.columns.contains(m)) }
    private func dockHelp(_ m: Module) -> String { m == .prompter ? m.title : isOn(m) ? T("收起\(m.title)", "Hide \(m.title)") : T("展开\(m.title)", "Show \(m.title)") }
    /// 点一下在主页增减一栏；提词器单独占一页
    private func tapDock(_ m: Module) {
        if m == .prompter { controller.select(model.page == .module(m) ? layout.landing : .module(m)); return }
        let shown = layout.columns.contains(m)
        withAnimation(LayoutStore.spring) { if !(shown && model.page != .home) { layout.toggle(m) } }
        if model.page != .home { controller.select(layout.landing) }
    }

    private func tab(_ p: Page, _ t: String, _ sym: String) -> some View {
        let on = model.page == p
        return Button { controller.select(p) } label: {
            HStack(spacing: 5) {
                Image(systemName: sym).font(.system(size: 11, weight: .semibold))
                if on { Text(t).font(.system(size: 12, weight: .semibold)).fixedSize() }
            }.padding(.horizontal, 10).frame(height: 24).background(Capsule().fill(Color.white.opacity(on ? 0.16 : 0)))
                .foregroundStyle(on ? .white : Color.dim).contentShape(Capsule())
        }.buttonStyle(.plain).help(t).accessibilityLabel(t)
    }

    private func icon(_ sym: String, _ t: String, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: sym).font(.system(size: 12, weight: .semibold)).frame(width: 26, height: 24)
                .background(Capsule().fill(Color.white.opacity(on ? 0.16 : 0))).foregroundStyle(on ? .white : Color.dim).contentShape(Rectangle())
        }.buttonStyle(.plain).help(t).accessibilityLabel(t)
    }
}

struct IslandBody: View {
    let controller: IslandController
    let page: Page
    @EnvironmentObject var model: IslandModel
    @ObservedObject var layout = AppServices.shared.layout
    private var s: AppServices { .shared }

    var body: some View {
        VStack(spacing: 10) {
            ReminderBanner(center: s.reminder)
            content
        }.padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 18).frame(width: model.width).environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .drop: DropZones()
        case .module(let m): module(m, alone: true).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .home:
            let ms = layout.columns, ws = layout.widths(model.width - 48 - CGFloat(max(0, ms.count - 1)) * 29)
            HStack(spacing: 0) {
                ForEach(Array(ms.enumerated()), id: \.element) { i, m in
                    HStack(spacing: 0) {
                        if i > 0 { ColumnDivider(index: i - 1, widths: ws, layout: layout) }
                        module(m, alone: false).frame(width: ws[i]).frame(maxHeight: .infinity)
                            .modifier(ColumnTools(module: m, layout: layout))
                    }.transition(.opacity)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay { if ms.isEmpty { Text(T("主页是空的，可以在设置 › 功能里打开需要的功能", "Home is empty. Turn on what you need in Settings › Features.")).font(.system(size: 12)).foregroundStyle(Color.dim) } }
        }
    }

    @ViewBuilder private func module(_ m: Module, alone: Bool) -> some View {
        let close = { controller.collapse() }
        switch m {
        case .player: PlayerCard(media: s.media, players: s.players, close: close)
        case .calendar: CalendarCard(store: s.calendar, focus: controller.focusKeyboard, close: close)
        case .launcher: LauncherCard(list: s.launcher, close: close)
        case .tray: TrayView(store: s.tray, focus: controller.focusKeyboard)
        case .ai: AICard(claude: s.claudeAsk, gpt: s.gptAsk, status: s.claude, apps: s.aiApps, focus: { if alone { controller.focusKeyboard() } }, close: close)
        case .snippets: SnippetsCard(store: s.snippets, focus: controller.focusKeyboard, close: close)
        case .prompter: PrompterCard(store: s.prompter, focus: controller.focusKeyboard)
        case .notes: NotesCard()
        case .news: NewsCard(store: s.news, close: close)
        case .mirror: MirrorCard(autostart: alone || layout.placement(.mirror) == .button)
        }
    }
}

/// 鼠标移到某一栏上时，右上角露出「缩小」和「聚焦」
struct ColumnTools: ViewModifier {
    static var debugShow = false
    let module: Module
    @ObservedObject var layout: LayoutStore
    @State private var hover = false
    func body(content: Content) -> some View {
        content
            .padding(.top, Self.strip)        // 按钮在栏的上沿之外，这一条也要算进可点范围，不然看得见点不到
            .overlay(alignment: .topTrailing) {
                if hover || Self.debugShow, layout.focused == nil {
                    HStack(spacing: 0) {
                        if layout.canFold(module) { button("minus", T("缩到右上角", "Tuck into the top right")) { layout.toggle(module) } }
                        button("arrow.up.left.and.arrow.down.right", T("聚焦：只显示\(module.title)", "Focus: show only \(module.title)")) { layout.focus = module }
                    }
                    .background(Capsule().fill(Color(white: 0.22))).transition(.opacity)
                }
            }
            .contentShape(Rectangle())
            .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h }; if Pref.testHome != nil { print("悬停 \(module.rawValue) \(h)"); fflush(stdout) } }
            .padding(.top, -Self.strip)
    }
    private static let strip: CGFloat = 12
    private func button(_ s: String, _ t: String, _ act: @escaping () -> Void) -> some View {
        Button { Haptic.tap(.levelChange); withAnimation(LayoutStore.spring, act) } label: {
            Image(systemName: s).font(.system(size: 8.5, weight: .bold)).foregroundStyle(.white.opacity(0.85)).frame(width: 26, height: 15).contentShape(Rectangle())
        }.buttonStyle(.plain).help(t).accessibilityLabel(t)
    }
}

/// 栏与栏之间的竖线，可以左右拖；双击恢复默认宽度
struct ColumnDivider: View {
    let index: Int, widths: [CGFloat]
    let layout: LayoutStore
    @State private var start: [CGFloat]?
    @State private var hover = false
    var body: some View {
        let on = hover || start != nil
        Capsule().fill(Color.white.opacity(on ? 0.5 : 0.1)).frame(width: on ? 3 : 1).frame(width: 29).frame(maxHeight: .infinity).contentShape(Rectangle())
            .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h }; if h { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { g in let s = start ?? widths; if start == nil { start = s }; layout.drag(index, from: s, by: g.translation.width) }
                .onEnded { _ in start = nil; layout.saveWidths() })
            .simultaneousGesture(TapGesture(count: 2).onEnded { withAnimation(LayoutStore.spring) { layout.resetWidths() } })
            .help(T("左右拖动调整宽度，双击恢复", "Drag to resize, double-click to reset")).accessibilityLabel(T("调整栏宽", "Resize column"))
    }
}
