import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 小岛上的每个功能都是一个模块，放哪里由用户决定
enum Module: String, CaseIterable, Codable, Identifiable {
    case player, calendar, launcher, tray, snippets, ai, notes, prompter, mirror, news
    var id: String { rawValue }
    var title: String {
        switch self { case .player: T("播放器", "Player"); case .calendar: T("日历", "Calendar"); case .launcher: T("快捷启动", "Launcher"); case .tray: T("托盘", "Tray"); case .snippets: T("常用文本", "Snippets"); case .ai: "AI"; case .notes: T("便签", "Notes"); case .prompter: T("提词器", "Teleprompter"); case .mirror: T("镜子", "Mirror"); case .news: T("新闻", "News") }
    }
    /// 设置里的一句话说明
    var about: String {
        switch self {
        case .player: T("显示和控制正在播放的内容，也管刘海旁的播放动态", "Shows and controls what's playing, including the display by the notch")
        case .calendar: T("滴答清单和苹果日历的日程，也管快开始时的倒计时", "Events from TickTick and Apple Calendar, with a countdown before they start")
        case .launcher: T("点一下打开常用软件", "Open your favourite apps with one click")
        case .tray: T("把文件拖到刘海上暂存，或新建文件", "Drag files to the notch to keep them handy, or create new ones")
        case .snippets: T("常用的文字，点一下就复制", "Text you use often. Click to copy it")
        case .ai: T("直接问 Claude 或 ChatGPT，要先装好它们的命令行并登录。也管 Claude Code 等你批准时的提醒", "Ask Claude or ChatGPT. Needs their command line tool, signed in. Also alerts you when Claude Code is waiting for approval")
        case .notes: T("随手记几句", "Jot down a few lines")
        case .prompter: T("在摄像头下方滚动显示讲稿", "Scrolls your script right below the camera")
        case .mirror: T("用摄像头照一下，打开时才启动", "A quick look through the camera, which runs only while open")
        case .news: T("一个单独的页面，内容由下面两项决定", "A page of its own. The two options below decide what's on it")
        }
    }
    var symbol: String {
        switch self { case .player: "music.note"; case .calendar: "calendar"; case .launcher: "square.grid.2x2.fill"; case .tray: "tray.fill"; case .snippets: "text.quote"
        case .ai: "sparkles"; case .notes: "note.text"; case .prompter: "text.aligncenter"; case .mirror: "camera.fill"; case .news: "newspaper.fill" }
    }
    /// 放在主页时占的宽度
    var homeWidth: CGFloat {
        switch self { case .player: 290; case .calendar: 230; case .launcher: 148; case .tray: 250; case .snippets: 240; case .ai: 280; case .notes: 200; case .prompter: 300; case .mirror: 170; case .news: 290 }
    }
    /// 拖动分隔线时最窄能到多少
    var minWidth: CGFloat {
        switch self { case .player: 212; case .calendar: 172; case .launcher: 46; case .tray, .snippets: 160; case .ai, .prompter, .news: 220; case .notes, .mirror: 120 }
    }
    /// 聚焦时整个岛的宽度
    var focusWidth: CGFloat {
        switch self { case .player: 440; case .calendar, .launcher: 400; case .notes, .mirror: 440; case .tray, .snippets: 500; case .ai, .prompter, .news: 600 }
    }
    /// 单独打开时的内容高度。常用几页同高，来回切换时形状不用动
    var pageHeight: CGFloat {
        switch self { case .player, .launcher, .tray, .notes, .snippets: 178; case .calendar, .prompter: 240; case .mirror: 270; case .ai, .news: 340 }
    }
}

enum Placement: String, CaseIterable, Codable {
    case home, page, button, off
    var title: String { switch self { case .home: T("主页常驻", "Home column"); case .page: T("独立页面", "Own page"); case .button: T("顶部小按钮", "Small button"); case .off: T("关闭", "Off") } }
}

enum Page: Equatable { case home, module(Module), drop }

/// 主页由若干栏组成。「主页常驻」默认展开，「顶部小按钮」默认收着，两者都能随时缩到右上角或放回来
@MainActor final class LayoutStore: ObservableObject {
    struct Entry: Codable, Equatable, Identifiable { var module: Module; var placement: Placement; var id: String { module.rawValue } }
    static let spring = Animation.interpolatingSpring(mass: 1, stiffness: 320, damping: 29)     // 和小岛形变用同一条曲线

    @Published var entries: [Entry] { didSet { if let d = try? JSONEncoder().encode(entries) { Pref.d.set(d, forKey: "layout") }; changed() } }
    /// 用户手动展开或缩小过的栏
    @Published private var open: [String: Bool] { didSet { Pref.d.set(open, forKey: "openColumns"); changed() } }
    /// 镜子不记住展开状态，免得下次一展开就开摄像头
    @Published private var mirrorOpen = false { didSet { changed() } }
    @Published var focus: Module? { didSet { Pref.d.set(focus?.rawValue, forKey: "focus"); changed() } }
    @Published private var weights: [String: Double]

    static let defaults = before16.map { $0.module == .ai || $0.module == .news ? Entry(module: $0.module, placement: .off) : $0 }
    static let before16: [Entry] = [.init(module: .player, placement: .home), .init(module: .calendar, placement: .home), .init(module: .launcher, placement: .home),
                                    .init(module: .tray, placement: .page), .init(module: .snippets, placement: .page), .init(module: .ai, placement: .page), .init(module: .news, placement: .page),
                                    .init(module: .notes, placement: .button), .init(module: .prompter, placement: .button), .init(module: .mirror, placement: .button)]
    init() {
        var e = Pref.d.data(forKey: "layout").flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? Self.defaults
        for x in Self.defaults where !e.contains(where: { $0.module == x.module }) { e.append(x) }
        entries = e
        open = Pref.d.dictionary(forKey: "openColumns") as? [String: Bool] ?? [:]
        weights = Pref.d.dictionary(forKey: "columnWidths") as? [String: Double] ?? [:]
        focus = Pref.d.string(forKey: "focus").flatMap(Module.init)
        ready = true
    }
    private var ready = false       // 初始化期间不能回头去找 AppServices
    private func changed() { guard ready else { return }; AppServices.shared.island.layoutChanged(); AppServices.shared.applyFeatures() }

    func isOn(_ m: Module) -> Bool { placement(m) != .off }
    /// 开关功能。关掉时记住原来的位置，再打开就回到那里
    func set(_ m: Module, on: Bool) {
        guard on != isOn(m), let i = entries.firstIndex(where: { $0.module == m }) else { return }
        var last = Pref.d.dictionary(forKey: "lastPlacement") as? [String: String] ?? [:]
        if !on { last[m.rawValue] = entries[i].placement.rawValue; Pref.d.set(last, forKey: "lastPlacement") }
        entries[i].placement = on ? last[m.rawValue].flatMap(Placement.init) ?? Self.before16.first { $0.module == m }?.placement ?? .page : .off
    }

    func modules(_ p: Placement) -> [Module] { entries.filter { $0.placement == p }.map(\.module) }
    func placement(_ m: Module) -> Placement { entries.first { $0.module == m }?.placement ?? .off }

    // MARK: 主页的栏

    private func isOpen(_ e: Entry) -> Bool {
        switch e.placement {
        case .home: open[e.id] ?? true
        case .button: e.module == .mirror ? mirrorOpen : e.module != .prompter && open[e.id] ?? false     // 提词器要整页，不当一栏
        default: false
        }
    }
    private var opened: [Module] { entries.filter(isOpen).map(\.module) }
    /// 正在聚焦的栏；它被关掉或挪走后自动失效
    var focused: Module? { focus.flatMap { opened.contains($0) ? $0 : nil } }
    var columns: [Module] { focused.map { [$0] } ?? opened }
    /// 右上角的图标：顶部小按钮，加上被缩小的栏
    var dock: [Module] { entries.filter { $0.placement == .button || ($0.placement == .home && !isOpen($0)) }.map(\.module) }
    var hasHome: Bool { !opened.isEmpty }
    /// 主页至少留一栏
    func canFold(_ m: Module) -> Bool { opened.count > 1 || modules(.home).isEmpty }
    func toggle(_ m: Module) {
        if opened.contains(m), !canFold(m) { return }
        if m == .mirror, placement(m) == .button { mirrorOpen.toggle() } else { open[m.rawValue] = !opened.contains(m) }
    }
    func closeMirror() { if mirrorOpen { mirrorOpen = false } }

    // MARK: 栏宽

    /// 把可用宽度按比例分给各栏，谁都不小于自己的最小宽度
    func widths(_ avail: CGFloat) -> [CGFloat] {
        let ms = columns
        if ms.count == 1 { return [min(avail, ms[0] == .player ? 520 : ms[0] == .mirror ? 420 : avail)] }
        let want = ms.map { CGFloat(weights[$0.rawValue] ?? Double($0.homeWidth)) }
        var out = [CGFloat](repeating: 0, count: ms.count), fixed = Set<Int>()
        while true {
            let left = avail - fixed.map { ms[$0].minWidth }.reduce(0, +), sum = want.indices.filter { !fixed.contains($0) }.map { want[$0] }.reduce(0, +)
            var again = false
            for i in ms.indices where !fixed.contains(i) {
                out[i] = left * want[i] / max(1, sum)
                if out[i] < ms[i].minWidth, fixed.count < ms.count - 1 { fixed.insert(i); again = true }
            }
            for i in fixed { out[i] = ms[i].minWidth }
            if !again { return out }
        }
    }
    /// 拖动第 i 条分隔线
    func drag(_ i: Int, from start: [CGFloat], by dx: CGFloat) {
        let ms = columns
        guard ms.count == start.count, ms.indices.contains(i + 1) else { return }
        let d = max(ms[i].minWidth - start[i], min(start[i + 1] - ms[i + 1].minWidth, dx))
        var w = weights
        for (k, m) in ms.enumerated() { w[m.rawValue] = Double(start[k] + (k == i ? d : k == i + 1 ? -d : 0)) }
        weights = w
    }
    func saveWidths() { Pref.d.set(weights, forKey: "columnWidths") }
    func resetWidths() { weights = [:]; saveWidths() }
    var customWidths: Bool { !weights.isEmpty }

    // MARK: 页面

    func page(for m: Module) -> Page { columns.contains(m) ? .home : .module(m) }
    /// 主页一栏都没有时，第一个页面当首页
    var landing: Page { hasHome ? .home : modules(.page).first.map { .module($0) } ?? .home }

    /// 横扫经过的页面。顶部小按钮不参与，免得扫到镜子时误开摄像头
    var swipePages: [Page] { (hasHome ? [.home] : []) + modules(.page).map { .module($0) } }

    /// 除了聚焦，所有页面同宽，换页时标签不会从鼠标底下跑掉
    func width(_ p: Page, notch: CGFloat, maxWidth: CGFloat) -> CGFloat {
        func even(_ x: CGFloat) -> CGFloat { (min(maxWidth, x) / 2).rounded(.up) * 2 }
        if let f = focused, p == .home || p == .drop { return even(max(f.focusWidth, notch + 224)) }
        let ms = opened
        let home = ms.map(\.homeWidth).reduce(0, +) + CGFloat(max(0, ms.count - 1)) * 29 + 48
        let left = CGFloat(modules(.page).count) * 36 + (Lang.en ? 236 : 208), right = CGFloat(dock.count) * 28 + 152      // 窄的时候日期会自动省掉
        return even(max(home, 640, notch + 2 * max(left, right)))
    }
    func bodyHeight(_ p: Page) -> CGFloat {
        let banner: CGFloat = AppServices.shared.reminder.current == nil ? 0 : 40
        switch p {
        case .module(let m): return m.pageHeight + banner
        case .drop: return 178 + banner
        case .home: return (focused?.pageHeight ?? (opened.contains(.ai) ? 250 : 178)) + banner
        }
    }
}

/// 一组应用：快捷启动、常用播放器、AI 软件共用
@MainActor final class AppList: ObservableObject {
    @Published var paths: [String] { didSet { Pref.d.set(paths, forKey: key) } }
    private let key: String
    init(key: String, defaults ids: [String] = []) {
        self.key = key
        paths = Pref.d.stringArray(forKey: key) ?? ids.compactMap { appURL($0)?.path }
    }
    var existing: [String] { paths.filter { FileManager.default.fileExists(atPath: $0) } }
    func add(_ urls: [URL]) { for u in urls where !paths.contains(u.path) { paths.append(u.path) } }
    func remove(_ p: String) { paths.removeAll { $0 == p } }
    func shift(_ p: String, by n: Int) {
        guard let i = paths.firstIndex(of: p), paths.indices.contains(i + n) else { return }
        paths.swapAt(i, i + n)
    }
    func choose() {
        let o = NSOpenPanel()
        o.directoryURL = URL(fileURLWithPath: "/Applications"); o.allowedContentTypes = [.application]; o.allowsMultipleSelection = true
        o.prompt = T("添加", "Add"); o.level = .modalPanel
        NSApp.activate()
        if o.runModal() == .OK { add(o.urls) }
    }
}

func appName(_ p: String) -> String { (FileManager.default.displayName(atPath: p) as NSString).deletingPathExtension }

struct AppIconButton: View {
    let path: String, size: CGFloat
    var running = false
    var list: AppList?
    let act: () -> Void
    @State private var icon: NSImage?
    @State private var hover = false
    var body: some View {
        Button(action: act) {
            VStack(spacing: 2) {
                Group { if let icon { Image(nsImage: icon) } else { Color.clear } }.frame(width: size, height: size).scaleEffect(hover ? 1.08 : 1)
                Circle().fill(running ? Color.white.opacity(0.7) : .clear).frame(width: 3, height: 3)
            }
        }
        .buttonStyle(.plain).help(appName(path)).accessibilityLabel(appName(path))
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .onAppear { icon = appIcon(path, size) }
        .contextMenu {
            if let list {
                Button(T("左移", "Move Left")) { list.shift(path, by: -1) }
                Button(T("右移", "Move Right")) { list.shift(path, by: 1) }
                Divider()
                Button(T("移除", "Remove")) { list.remove(path) }
            }
        }
    }
}

struct LauncherCard: View {
    @ObservedObject var list: AppList
    let close: () -> Void
    @State private var running: Set<String> = []
    @AppStorage("launcherCount") private var count = 0      // 0 = 全部
    var body: some View {
        let all = list.existing, shown = count > 0 ? Array(all.prefix(count)) : all
        ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 8)], spacing: 6) {
                ForEach(shown, id: \.self) { p in
                    AppIconButton(path: p, size: 38, running: running.contains(p), list: list) { openApp(URL(fileURLWithPath: p)); close() }
                }
                if count == 0 || all.count < count { Button { close(); list.choose() } label: {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                        .foregroundStyle(Color.faint).frame(width: 34, height: 34)
                        .overlay(Image(systemName: "plus").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.dim))
                        .frame(width: 38, height: 38).padding(.bottom, 5).contentShape(Rectangle())
                }.buttonStyle(.plain).help(T("添加软件，也可以把软件直接拖到刘海上", "Add an app. You can also drag apps to the notch")) }
            }
        }
        .onAppear { running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.path }) }
    }
}
