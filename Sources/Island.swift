import AppKit
import SwiftUI

@MainActor final class IslandModel: ObservableObject {
    @Published var page: Page = .home
    @Published var pinned = false
    enum Side { case airdrop, tray }
    @Published var dropSide: Side = .tray
    @Published var dropHasFiles = true
    var notch = CGSize(width: 180, height: 32)
    @Published var width: CGFloat = 780
}

final class IslandPanel: NSPanel {
    var onEscape: (() -> Void)?
    /// 返回 true 表示这次滚动已经当作手势处理，不再往下传
    var onScroll: ((NSEvent) -> Bool)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }   // 允许盖住菜单栏区域
    override func cancelOperation(_ sender: Any?) { onEscape?() }
    override func sendEvent(_ e: NSEvent) {
        if e.type == .scrollWheel, onScroll?(e) == true { return }
        super.sendEvent(e)
    }
    // 没有菜单栏，复制粘贴这些快捷键要自己转发给输入框
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        let flags = e.modifierFlags.intersection([.command, .shift, .option, .control])
        let map: [String: Selector] = ["x": #selector(NSText.cut(_:)), "c": #selector(NSText.copy(_:)),
                                       "v": #selector(NSText.paste(_:)), "a": #selector(NSText.selectAll(_:)), "z": Selector(("undo:"))]
        if let ch = e.charactersIgnoringModifiers?.lowercased() {
            if flags == .command, let s = map[ch], NSApp.sendAction(s, to: nil, from: self) { return true }
            if flags == [.command, .shift], ch == "z", NSApp.sendAction(Selector(("redo:")), to: nil, from: self) { return true }
        }
        return super.performKeyEquivalent(with: e)
    }
}

final class FirstMouseHosting<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - 每块屏幕一个岛

@MainActor final class IslandManager: NSObject {
    private(set) var islands: [CGDirectDisplayID: IslandController] = [:]
    private var wings = Wings()
    var isExpanded: Bool { islands.values.contains { $0.state == .expanded } }

    func start() {
        NotificationCenter.default.addObserver(self, selector: #selector(rebuild), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        rebuild()
    }

    /// 屏幕插拔、分辨率变化、或改了显示范围时调用
    @objc func rebuild() {
        let all = NSScreen.screens
        let main = all.first { $0.safeAreaInsets.top > 0 } ?? all.first
        let wanted = Pref.d.string(forKey: "screens") == "all" ? all : [main].compactMap { $0 }
        let ids = Set(wanted.map(\.displayID))
        for (id, c) in islands where !ids.contains(id) { c.shutdown(); islands[id] = nil }
        for s in wanted {
            if let c = islands[s.displayID] { c.relocate(to: s) }
            else { let c = IslandController(manager: self, screen: s); islands[s.displayID] = c; c.setWings(wings) }
        }
    }

    func recreate() { islands.values.forEach { $0.shutdown() }; islands = [:]; rebuild() }
    func willExpand(_ c: IslandController) { for o in islands.values where o !== c { o.collapse() } }
    func setWings(_ w: Wings) { wings = w; islands.values.forEach { $0.setWings(w) } }
    func dragMoved(to p: NSPoint) { islands.values.forEach { $0.dragMoved(to: p) } }
    func layoutChanged() { islands.values.forEach { $0.syncSize() } }
    /// 正显示的功能被关掉了，回到首页
    func closePages(_ off: Set<Module>) { islands.values.forEach { $0.closePage(off) } }
    func contentHeightChanged() { islands.values.forEach { $0.refreshHeight() } }
    var primary: IslandController? { islands.values.first { $0.hasNotch } ?? islands.values.first }
}

extension NSScreen {
    var displayID: CGDirectDisplayID { deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0 }
}

@MainActor final class IslandController: NSObject {
    enum State { case collapsed, hover, pulling, expanded }

    let model = IslandModel()
    private(set) var state: State = .collapsed
    private(set) var hasNotch = false
    private unowned let manager: IslandManager
    private var screen: NSScreen
    private let panel: IslandPanel
    private let container = ContainerView()
    private var header: NSView?
    private var body: NSView?
    private var wings = Wings(), flashing = false
    private var closeTimer: Timer?
    private var menuOpen = false
    private var generation = 0

    init(manager: IslandManager, screen: NSScreen) {
        self.manager = manager; self.screen = screen
        panel = IslandPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(Int(CGWindowLevelForKey(.mainMenuWindow)) + 4)
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        // 明确设为 false 后整个窗口范围都接收鼠标，所以窗口尺寸始终贴着形状走
        panel.ignoresMouseEvents = Pref.testing
        if Pref.testing { panel.alphaValue = 0 }
        panel.onEscape = { [weak self] in self?.collapse() }
        panel.onScroll = { [weak self] in self?.scroll($0) ?? false }
        container.controller = self
        panel.contentView = container
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(menuBegan), name: NSMenu.didBeginTrackingNotification, object: nil)
        nc.addObserver(self, selector: #selector(menuEnded), name: NSMenu.didEndTrackingNotification, object: nil)
        nc.addObserver(self, selector: #selector(keyLost), name: NSWindow.didResignKeyNotification, object: panel)
        relocate(to: screen)
    }

    func shutdown() {
        closeTimer?.invalidate(); NotificationCenter.default.removeObserver(self)
        removeContent(); panel.orderOut(nil); panel.close()
    }

    func relocate(to s: NSScreen) {
        screen = s
        if s.safeAreaInsets.top > 0, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea {
            hasNotch = true
            // 系统报的高度比实物略短，两侧展开时下缘会差一线；默认补 1 点，可在设置里微调
            model.notch = CGSize(width: r.minX - l.maxX, height: s.safeAreaInsets.top + Pref.d.double(forKey: "notchExtra"))
        } else {
            hasNotch = false   // 没有刘海的屏幕：画一个同样贴着顶边的
            let bar = s.frame.maxY - s.visibleFrame.maxY
            model.notch = CGSize(width: 180, height: bar >= 20 && bar <= 40 ? bar : 28)
        }
        // 外接屏全屏看视频时不出现，免得挡画面；刘海屏全屏时那里本来就是黑的
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, hasNotch ? .fullScreenAuxiliary : .fullScreenNone]
        removeContent()
        generation += 1
        state = .collapsed
        container.applyWings(shownWings, notch: model.notch)
        panel.setFrame(frame(for: .collapsed), display: true)
        container.setShape(size(for: .collapsed), state: .collapsed, animated: false)
        panel.orderFrontRegardless()
    }

    // MARK: 几何

    private var shownWings: Wings { wings }
    private var expandedHeight: CGFloat { model.notch.height + AppServices.shared.layout.bodyHeight(model.page) }

    private func size(for s: State) -> CGSize {
        let n = model.notch, w = container.wingWidth
        switch s {
        case .collapsed: return CGSize(width: n.width + w * 2, height: n.height)
        case .hover: return CGSize(width: n.width + w * 2 + 14, height: n.height + 6)
        case .pulling: return CGSize(width: n.width + w * 2 + 70, height: n.height + 46)
        case .expanded: return CGSize(width: model.width, height: expandedHeight)
        }
    }

    private func frame(for s: State) -> NSRect { frame(size(for: s), flare: s == .expanded ? 14 : 8) }
    private func frame(_ sz: CGSize, flare: CGFloat) -> NSRect {
        let w = ((sz.width + flare * 2) / 2).rounded(.up) * 2
        var cx = screen.frame.midX
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea { cx = (l.maxX + r.minX) / 2 }
        return NSRect(x: cx - w / 2, y: screen.frame.maxY - sz.height, width: w, height: sz.height)
    }

    private var mouseInside: Bool { panel.frame.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) }

    // MARK: 状态切换

    /// 收起动画没结束时窗口还比较大，鼠标碰到空的地方不算碰到刘海
    func pointerEntered() { if state != .collapsed || frame(for: .hover).insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation) { mouseEntered() } }
    private func grow(_ f: NSRect) { if f.width > panel.frame.width || f.height > panel.frame.height { panel.setFrame(f.union(panel.frame), display: false) } }

    func mouseEntered() {
        closeTimer?.invalidate()
        guard state == .collapsed else { return }
        Haptic.tap(.alignment)
        grow(frame(for: .hover))
        settle(.hover)
    }

    func mouseExited() {
        switch state {
        case .hover, .pulling: if !mouseInside { settle(.collapsed) }
        case .expanded: scheduleClose()
        case .collapsed: break
        }
    }

    private func settle(_ s: State) {
        state = s
        generation += 1
        let g = generation
        container.setShape(size(for: s), state: s, animated: true) { [weak self] in
            guard let self, self.generation == g, self.state == s else { return }
            self.panel.setFrame(self.frame(for: s), display: true)
        }
    }

    /// 不指定页面时总是回到首页
    func expand(to page: Page? = nil) {
        closeTimer?.invalidate()
        if state == .expanded { if let page { select(page) }; return }
        manager.willExpand(self)
        let layout = AppServices.shared.layout
        model.page = page ?? layout.landing
        model.width = targetWidth
        generation += 1
        state = .expanded
        Haptic.tap(.levelChange)
        panel.setFrame(frame(for: .expanded), display: false)
        container.wingsHidden = true
        if let t = Pref.d.string(forKey: "theme"), t != "black" { container.showGlass(t, size: CGSize(width: hostWidth, height: model.notch.height + 400)) } else { container.hideGlass() }
        container.setShape(size(for: .expanded), state: .expanded, animated: true)
        CATransaction.flush()          // 形变先动起来，再花时间建内容
        AppServices.shared.islandWillOpen()

        let h = FirstMouseHosting(rootView: IslandHeader(controller: self).environmentObject(model).environment(\.locale, Lang.locale).defaultAppStorage(Pref.d))
        place(h, NSRect(x: 0, y: 0, width: hostWidth, height: model.notch.height))
        header = h
        body = makeBody(model.page)
        for v in [h, body!] { v.layoutSubtreeIfNeeded(); container.reveal(v, slide: 0, delay: 0.02) }
    }

    /// 内容视图固定用最大宽度、始终居中，岛变宽变窄时不用重建，由里面的界面自己做动画
    private var hostWidth: CGFloat { ((screen.frame.width - 60) / 2).rounded(.down) * 2 }
    private var targetWidth: CGFloat { AppServices.shared.layout.width(model.page, notch: model.notch.width, maxWidth: hostWidth) }

    /// 栏目增减、缩小、聚焦之后调整岛的大小
    func syncSize() {
        guard state == .expanded, let b = body else { return }
        if model.page == .home, !AppServices.shared.layout.hasHome { select(AppServices.shared.layout.landing); return }
        let w = targetWidth, h = AppServices.shared.layout.bodyHeight(model.page)
        guard w != model.width || h != b.frame.height else { return }
        if w != model.width { model.width = w }
        b.frame.size.height = h
        reshape(grace: 3)
    }

    private func place<V: View>(_ v: NSHostingView<V>, _ r: NSRect) {
        v.safeAreaRegions = []; v.sizingOptions = []
        v.frame = r
        v.autoresizingMask = []
        container.addSubview(v)
        container.center()
    }

    private func makeBody(_ p: Page) -> NSView {
        let v = FirstMouseHosting(rootView: IslandBody(controller: self, page: p).environmentObject(model).environment(\.locale, Lang.locale).defaultAppStorage(Pref.d))
        place(v, NSRect(x: 0, y: model.notch.height, width: hostWidth, height: AppServices.shared.layout.bodyHeight(p)))
        return v
    }

    /// slide：-1 / 1 表示横扫的方向，0 表示原地淡入
    func select(_ page: Page, slide: CGFloat = 0) {
        guard state == .expanded, model.page != page else { return }
        closeTimer?.invalidate()
        let oldHeight = expandedHeight
        model.page = page
        if page != .home, page != .drop { AppServices.shared.layout.closeMirror() }
        let w = targetWidth
        if w != model.width { withAnimation(LayoutStore.spring) { model.width = w } }
        let taller = expandedHeight > oldHeight
        if let old = body { container.dismiss(old, slide: slide) }
        body = nil
        reshape()
        CATransaction.flush()          // 旧页淡出和形变已经在系统渲染进程里跑，下面建新页不会让它们停顿
        let v = makeBody(page)
        body = v
        v.layoutSubtreeIfNeeded()      // 先排好版再开始淡入，淡入就不会被排版吃掉前几帧
        container.reveal(v, slide: slide, delay: taller ? 0.05 : 0)
    }

    /// 窗口只在需要时变高；变矮要等动画结束，且鼠标不在多出来的那块上
    private func reshape(grace: TimeInterval = 1.6) {
        generation += 1
        let g = generation
        grow(frame(for: .expanded))
        container.setShape(size(for: .expanded), state: .expanded, animated: true) { [weak self] in self?.trim(g, grace) }
    }
    private func trim(_ g: Int, _ grace: TimeInterval) {
        guard generation == g, state == .expanded else { return }
        let target = frame(for: .expanded)
        guard target.height < panel.frame.height || target.width < panel.frame.width else { return }
        if target.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) || !mouseInside { panel.setFrame(target, display: true); return }
        // 横扫到更矮的页面时鼠标会落在下方空处：先留着，方便继续扫；停下来再收
        closeTimer?.invalidate()
        closeTimer = Timer.scheduledTimer(withTimeInterval: grace, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.generation == g, self.state == .expanded else { return }
                self.panel.setFrame(self.frame(for: .expanded), display: true)
                self.scheduleClose()
            }
        }
    }

    /// 提醒横幅出现或消失时，展开高度跟着变
    func refreshHeight() {
        guard state == .expanded, let b = body else { return }
        b.frame.size.height = AppServices.shared.layout.bodyHeight(model.page)
        reshape()
    }

    func closePage(_ off: Set<Module>) { if case .module(let m) = model.page, off.contains(m) { select(AppServices.shared.layout.landing) } }

    // MARK: 拖入分流

    private var beforeDrop: Page?
    func dropEntered(hasFiles: Bool) {
        model.dropHasFiles = hasFiles
        if state == .expanded, model.page != .drop { beforeDrop = model.page; select(.drop) } else { expand(to: .drop) }
    }
    func dropMoved(x: CGFloat, width: CGFloat) {
        let s: IslandModel.Side = !AppServices.shared.layout.isOn(.tray) || (model.dropHasFiles && x < width / 2) ? .airdrop : .tray
        if s != model.dropSide { model.dropSide = s; Haptic.tap(.alignment) }
    }
    func dropLeft() {
        guard model.page == .drop else { return }
        if let b = beforeDrop { beforeDrop = nil; select(b) }
        scheduleClose(after: 0.2)
    }
    func dropped(_ pb: NSPasteboard) -> Bool {
        let layout = AppServices.shared.layout
        if model.dropSide == .airdrop, let u = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !u.isEmpty {
            beforeDrop = nil; collapse()
            DispatchQueue.main.async { AirDrop.send(u) }
            return true
        }
        guard layout.isOn(.tray) else { return false }
        let ok = AppServices.shared.tray.accept(pb)
        beforeDrop = nil; select(layout.page(for: .tray))
        return ok
    }

    func collapse() {
        closeTimer?.invalidate()
        guard state == .expanded else { return }
        generation += 1
        let g = generation
        state = .collapsed
        model.pinned = false
        beforeDrop = nil
        for v in [header, body].compactMap({ $0 }) { container.dismiss(v, slide: 0) }
        header = nil; body = nil
        let wasKey = panel.isKeyWindow
        container.darken()
        container.setShape(size(for: .collapsed), state: .collapsed, animated: true) { [weak self] in
            // 中途碰到刘海、切歌、时间跳动都会换成新的动画，但只要没有重新展开，收尾就必须做完
            guard let self, self.state != .expanded else { return }
            self.container.hideGlass()
            self.container.wingsHidden = false
            if self.generation == g { self.panel.setFrame(self.frame(for: self.state), display: true) }
            if wasKey { self.panel.orderOut(nil); self.panel.orderFrontRegardless() }   // 把键盘焦点还给原来的软件
            AppServices.shared.islandDidClose()
        }
    }

    private func removeContent() {
        header?.removeFromSuperview(); body?.removeFromSuperview(); header = nil; body = nil; container.wingsHidden = false; container.hideGlass()
    }

    func scheduleClose(after t: TimeInterval = 0.35) {
        closeTimer?.invalidate()
        closeTimer = Timer.scheduledTimer(withTimeInterval: t, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.state == .expanded, !self.mouseInside, !self.holdOpen else { return }
                self.collapse()
            }
        }
    }

    /// 文件被拖出小岛范围后立刻收起，不挡住要放的地方
    func dragMoved(to p: NSPoint) {
        if state == .expanded, !model.pinned, !panel.frame.insetBy(dx: -12, dy: -12).contains(p) { collapse() }
    }

    /// 固定、菜单打开、正在打字时不自动收起
    private var holdOpen: Bool {
        model.pinned || menuOpen || (panel.isKeyWindow && panel.firstResponder is NSTextView)
    }

    @objc private func menuBegan() { menuOpen = true }
    @objc private func menuEnded() { menuOpen = false; if state == .expanded { scheduleClose() } }
    @objc private func keyLost() { if state == .expanded { scheduleClose(after: 0.1) } }

    func focusKeyboard() { panel.makeKey() }

    // MARK: 手势

    private var acc = CGPoint.zero
    private enum Axis { case vertical, horizontal, passed }
    private var axis: Axis?
    private var fired = false

    private func scroll(_ e: NSEvent) -> Bool {
        let k: CGFloat = e.isDirectionInvertedFromDevice ? 1 : -1       // 统一成「手指往哪边走」
        let dx = e.scrollingDeltaX * k, dy = e.scrollingDeltaY * k
        if !e.momentumPhase.isEmpty { return axis != .passed }
        if e.phase.isEmpty {   // 普通鼠标滚轮
            if state == .expanded, model.page == .module(.prompter) || scrollable(e, horizontal: abs(dx) > abs(dy)) { return false }
            if dy > 0, state != .expanded { expand(to: attention) } else if dy < 0, state == .expanded { collapse() }
            return true
        }
        if e.phase.contains(.began) { acc = .zero; axis = nil; fired = false }
        if e.phase.contains(.changed) {
            acc.x += dx; acc.y += dy
            if axis == nil, max(abs(acc.x), abs(acc.y)) > 5 {
                let h = abs(acc.x) > abs(acc.y)
                axis = state == .expanded && scrollable(e, horizontal: h) ? .passed : h ? .horizontal : .vertical
            }
            // 提词器开着时不响应手势，免得误触把它关掉
            if state == .expanded, model.page == .module(.prompter) { return axis != .passed }
            switch axis {
            case .vertical where !fired: vertical()
            case .horizontal where !fired: horizontal()
            default: break
            }
            return axis != .passed
        }
        if e.phase.contains(.ended) || e.phase.contains(.cancelled) {
            if state == .pulling { settle(mouseInside ? .hover : .collapsed) }
        }
        return false
    }

    /// 鼠标下面有没有真的能滚动的列表；有就让给它
    private func scrollable(_ e: NSEvent, horizontal: Bool) -> Bool {
        var v = container.hitTest(container.superview?.convert(e.locationInWindow, from: nil) ?? e.locationInWindow)
        while let x = v {
            if let s = x as? NSScrollView, let d = s.documentView {
                let clip = s.contentView.bounds
                if horizontal ? d.frame.width > clip.width + 1 : d.frame.height > clip.height + 1 { return true }
            }
            v = x.superview
        }
        return false
    }

    private func vertical() {
        if state == .expanded {
            if acc.y < -45 { fired = true; collapse() }
            return
        }
        let p = max(0, min(1, acc.y / 70))
        if p >= 1 { fired = true; expand(to: attention) } else if p > 0 { pull(p) }
    }

    private func horizontal() {
        guard abs(acc.x) > 45 else { return }
        fired = true
        let forward = acc.x < 0      // 手指左滑 = 下一个，和翻页一致
        if state == .expanded {
            let layout = AppServices.shared.layout, pages = layout.swipePages
            if model.page == .home, layout.focused != nil { return }     // 聚焦时只看这一栏，不换页
            guard let i = pages.firstIndex(of: model.page) else { select(layout.landing, slide: forward ? 1 : -1); return }
            let n = i + (forward ? 1 : -1)
            if pages.indices.contains(n) { Haptic.tap(.alignment); select(pages[n], slide: forward ? 1 : -1) }
        } else if AppServices.shared.media.track != nil {
            Haptic.tap(.levelChange)
            AppServices.shared.media.send(forward ? "next" : "prev")
            flash(forward ? "forward.fill" : "backward.fill")
        }
    }

    private func pull(_ p: CGFloat) {
        if state != .pulling { generation += 1; state = .pulling; grow(frame(for: .pulling)) }
        let a = size(for: .hover), b = size(for: .pulling)
        container.setShape(CGSize(width: a.width + (b.width - a.width) * p, height: a.height + (b.height - a.height) * p),
                           state: .pulling, animated: false)
    }

    /// 有待批准或新回答时，展开直接到 AI
    private var attention: Page? {
        let a = AppServices.shared
        return a.layout.isOn(.ai) && (a.claude.waiting != nil || a.unread) ? a.layout.page(for: .ai) : nil
    }

    /// 点到两侧的播放图标：直接暂停或继续，不展开
    func clickedMedia() { Haptic.tap(.levelChange); AppServices.shared.media.toggle() }

    func clicked() { if state != .expanded { expand(to: attention) } }

    func contextMenu(_ e: NSEvent) {
        let m = NSMenu(), s = AppServices.shared
        if let r = s.reminder.current { m.addItem(BlockItem(T("不再提醒「\(r.title.prefix(16))」", "Dismiss “\(r.title.prefix(16))”"), symbol: "bell.slash") { s.reminder.dismiss(r) }); m.addItem(.separator()) }
        for (t, k) in [(T("在刘海显示时间", "Show Time by the Notch"), "clockOnNotch"), (T("在刘海显示电量", "Show Battery by the Notch"), "batteryOnNotch"), (T("在刘海显示正在播放", "Show Now Playing by the Notch"), "musicOnNotch")] where k != "musicOnNotch" || s.layout.isOn(.player) {
            let i = BlockItem(t) { Pref.d.set(!Pref.bool(k), forKey: k); s.tick() }
            i.state = Pref.bool(k) ? .on : .off; m.addItem(i)
        }
        m.addItem(.separator())
        let keep = BlockItem(T("暂时不黑屏", "Keep Screen Awake"), symbol: "cup.and.saucer") { s.system.setAwake(!s.system.awake) }
        keep.state = s.system.awake ? .on : .off; m.addItem(keep)
        m.addItem(BlockItem(T("设置…", "Settings…"), symbol: "gearshape") { SettingsWindow.show() })
        m.addItem(BlockItem(T("退出 \(appTitle)", "Quit \(appTitle)"), symbol: "power") { NSApp.terminate(nil) })
        NSMenu.popUpContextMenu(m, with: e, for: container)
    }

    // MARK: 刘海两侧

    func setWings(_ w: Wings) { guard w != wings else { return }; wings = w; if !flashing { showWings(w) } }

    private func showWings(_ w: Wings) {
        let old = container.wingWidth
        container.applyWings(w, notch: model.notch)
        guard container.wingWidth != old, state == .collapsed || state == .hover else { return }
        let f = frame(for: state)
        grow(f)
        settle(state)
    }

    /// 切歌时两侧闪一下箭头，让人知道滑到了
    private func flash(_ symbol: String) {
        flashing = true
        showWings(Wings(left: [.symbol(symbol, .white)], right: [.symbol(symbol, .white)]))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let self else { return }
            self.flashing = false; self.showWings(self.wings)
        }
    }

    // MARK: 测试用

    func debugSend(_ phase: Int64, _ dx: Double, _ dy: Double) {
        guard let c = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(-dy), wheel2: Int32(-dx), wheel3: 0) else { return }
        c.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        c.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        if let e = NSEvent(cgEvent: c) { panel.sendEvent(e) }
    }
    func debugLeave() { if state == .hover { settle(.collapsed) } }
    var debugGlass: String { "\(container.hasGlass) wingsHidden=\(container.wingsHidden) frame=\(Int(panel.frame.width))x\(Int(panel.frame.height))" }
    var debugMedia: String { "\(container.mediaHit.map { "\($0)" } ?? "-") bounds=\(container.bounds.width)" }
    /// 测试用：在展开的岛里按真实鼠标事件走一遍。坐标以左上角为原点
    func debugMouse(_ kind: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
        let at = NSPoint(x: x, y: panel.frame.height - y)
        if let e = NSEvent.mouseEvent(with: kind, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: kind == .mouseMoved ? 0 : 1, pressure: kind == .leftMouseDown ? 1 : 0) {
            if kind == .mouseMoved, let b = body {
                func walk(_ v: NSView) {      // 只有鼠标真的在里面的区域才算进入，其余算离开
                    let q = v.convert(at, from: nil)
                    for t in v.trackingAreas {
                        let r = t.options.contains(.inVisibleRect) ? v.visibleRect : t.rect, inside = r.contains(q)
                        if let n = NSEvent.enterExitEvent(with: inside ? .mouseEntered : .mouseExited, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, trackingNumber: unsafeBitCast(t, to: Int.self), userData: nil), let o = t.owner as? NSResponder {
                            inside ? o.mouseEntered(with: n) : o.mouseExited(with: n)
                        }
                    }
                    v.subviews.forEach(walk)
                }
                walk(b)
            } else { panel.sendEvent(e) }
        }
    }
    var debugPanelWidth: CGFloat { panel.frame.width }
    func debugClick(_ x: CGFloat) {
        if let e = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: x, y: 10), modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { container.mouseDown(with: e) }
    }
    func debugVisible(_ on: Bool) { panel.alphaValue = on ? 1 : 0 }
    var debugWindow: Int { panel.windowNumber }
    var debugInfo: String { "notch=\(hasNotch) state=\(state) page=\(model.page) frame=\(panel.frame) shape=\(size(for: state)) wing=\(container.wingWidth) subviews=\(container.subviews.count)" }
}

// MARK: - 刘海两侧的内容

enum WingItem: Equatable { case cover(NSImage), symbol(String, NSColor), text(String, NSColor), battery(SystemStatus.Battery), bars, paused }
struct Wings: Equatable { var left: [WingItem] = [], right: [WingItem] = [] }

// MARK: - 容器：黑色形状图层 + 两侧图层；展开时才有 SwiftUI 内容

final class ContainerView: NSView {
    weak var controller: IslandController?
    private let shape = CAShapeLayer(), wingRoot = CALayer(), mask = CAShapeLayer(), cover = CALayer()
    private var glass: NSView?

    /// 展开后的背景。从下往上：黑色形状、玻璃、刘海周围的渐变、一层纯黑幕布。
    /// 幕布展开时淡出、收起时先盖回来，所以和黑色刘海之间没有跳变；玻璃大小固定，用同一条动画的遮罩裁切，换页不用重新布局。
    func showGlass(_ theme: String, size: CGSize) {
        hideGlass()
        let height = size.height, clip = NSView(frame: NSRect(origin: .zero, size: size)), veil = NSView(frame: clip.bounds)
        clip.wantsLayer = true; veil.wantsLayer = true
        let g: NSView
        func blur() -> NSView { let e = NSVisualEffectView(); e.material = .hudWindow; e.blendingMode = .behindWindow; e.state = .active; return e }
        #if compiler(>=6.2)     // 更早的开发工具里没有液态玻璃，用普通毛玻璃代替，保证能编译
        if #available(macOS 26.0, *) { let e = NSGlassEffectView(); e.cornerRadius = 0; e.style = .regular; g = e } else { g = blur() }
        #else
        g = blur()
        #endif
        g.frame = clip.bounds; clip.addSubview(g); clip.addSubview(veil)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if theme == "fade", let l = veil.layer {
            let f = CAGradientLayer(); f.type = .radial
            f.frame = CGRect(x: 0, y: height - 400, width: clip.bounds.width, height: 400)      // 这一层原点在左下角，贴着顶边放
            f.startPoint = CGPoint(x: 0.5, y: 1); f.endPoint = CGPoint(x: 0.5 + 390 / clip.bounds.width, y: 1 - 200.0 / 400)
            let k: [(CGFloat, CGFloat)] = [(0, 1), (0.3, 1), (0.42, 0.9), (0.55, 0.68), (0.7, 0.38), (0.85, 0.13), (1, 0)]
            f.colors = k.map { NSColor.black.withAlphaComponent($0.1).cgColor }; f.locations = k.map { NSNumber(value: Double($0.0)) }
            l.addSublayer(f)
        }
        cover.backgroundColor = NSColor.black.cgColor; cover.frame = clip.bounds; veil.layer?.addSublayer(cover)
        mask.fillColor = NSColor.black.cgColor
        mask.setAffineTransform(CGAffineTransform(scaleX: 1, y: -1))   // 遮罩的坐标原点在左下角，翻过来与形状对齐
        clip.layer?.mask = mask
        addSubview(clip, positioned: .below, relativeTo: nil)
        glass = clip
        shape.fillColor = NSColor.black.withAlphaComponent(theme == "glass" ? 0.5 : 1).cgColor   // 玻璃下面垫全黑，就是深色磨砂
        center()
        CATransaction.commit()
        fade(cover, to: 0, 0.28)
    }
    /// 随时可以调用，调用后一定是纯黑
    func hideGlass() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        shape.fillColor = NSColor.black.cgColor
        cover.removeFromSuperlayer(); cover.removeAllAnimations()
        glass?.removeFromSuperview(); glass = nil
        CATransaction.commit()
    }
    var hasGlass: Bool { glass != nil }
    func darken() { if glass != nil { fade(cover, to: 1, 0.12) } }
    private func fade(_ l: CALayer, to v: Float, _ d: CFTimeInterval) {
        let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = v == 0 ? 1 : l.presentation()?.opacity ?? l.opacity; a.toValue = v; a.duration = d
        CATransaction.begin(); CATransaction.setDisableActions(true); l.opacity = v; l.add(a, forKey: "fade"); CATransaction.commit()
    }
    private var notch = CGSize.zero
    private(set) var wingWidth: CGFloat = 0
    var wingsHidden = false { didSet { CATransaction.begin(); CATransaction.setDisableActions(true); wingRoot.isHidden = wingsHidden; CATransaction.commit(); updateBars() } }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        shape.fillColor = NSColor.black.cgColor
        layer!.addSublayer(shape); layer!.addSublayer(wingRoot)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        registerForDraggedTypes([.fileURL, .png, .tiff] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() { super.layout(); center() }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); center() }
    func center() {
        for v in subviews { let x = ((bounds.width - v.frame.width) / 2).rounded(); if v.frame.origin.x != x { v.frame.origin.x = x } }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        shape.position = CGPoint(x: bounds.midX, y: 0); wingRoot.position = shape.position; mask.position = CGPoint(x: bounds.midX - (glass?.frame.minX ?? 0), y: glass?.bounds.height ?? 0)
        CATransaction.commit()
    }

    // MARK: 内容进出（都是图层动画，由系统渲染进程执行）

    func reveal(_ v: NSView, slide: CGFloat, delay: CFTimeInterval) {
        guard let l = v.layer else { return }
        let now = l.convertTime(CACurrentMediaTime(), from: nil) + delay
        let o = CABasicAnimation(keyPath: "opacity"); o.fromValue = 0; o.toValue = 1; o.duration = 0.2
        o.beginTime = now; o.fillMode = .backwards; o.timingFunction = .init(name: .easeOut)
        l.add(o, forKey: "in")
        if slide != 0 {
            let t = CASpringAnimation(keyPath: "transform.translation.x"); t.fromValue = slide * 90; t.toValue = 0
            t.mass = 1; t.stiffness = 300; t.damping = 32; t.duration = 0.4; t.beginTime = now; t.fillMode = .backwards
            l.add(t, forKey: "slide")
        }
    }

    func dismiss(_ v: NSView, slide: CGFloat) {
        guard let l = v.layer else { v.removeFromSuperview(); return }
        CATransaction.begin()
        CATransaction.setCompletionBlock { v.removeFromSuperview() }
        let o = CABasicAnimation(keyPath: "opacity"); o.fromValue = l.presentation()?.opacity ?? 1; o.toValue = 0; o.duration = 0.1
        o.fillMode = .forwards; o.isRemovedOnCompletion = false
        l.add(o, forKey: "out")
        if slide != 0 {
            let t = CABasicAnimation(keyPath: "transform.translation.x"); t.toValue = -slide * 60; t.duration = 0.12
            t.fillMode = .forwards; t.isRemovedOnCompletion = false; t.timingFunction = .init(name: .easeIn)
            l.add(t, forKey: "slide")
        }
        CATransaction.commit()
    }

    // MARK: 两侧

    private static let side: CGFloat = 20, gap: CGFloat = 6, outer: CGFloat = 10, inner: CGFloat = 5

    func applyWings(_ w: Wings, notch n: CGSize) {
        notch = n
        CATransaction.begin(); CATransaction.setDisableActions(true)
        wingRoot.sublayers?.forEach { $0.removeFromSuperlayer() }
        let l = w.left.map(Self.layer), r = w.right.map(Self.layer)
        func total(_ x: [CALayer]) -> CGFloat { x.map(\.bounds.width).reduce(0, +) + CGFloat(max(0, x.count - 1)) * Self.gap }
        let widest = max(total(l), total(r))
        wingWidth = widest > 0 ? (widest + Self.outer + Self.inner).rounded(.up) : 0
        // 左侧靠外缘排，右侧也靠外缘排
        var x = -n.width / 2 - wingWidth + Self.outer
        for i in l { i.anchorPoint = CGPoint(x: 0, y: 0.5); i.position = CGPoint(x: x, y: n.height / 2); x += i.bounds.width + Self.gap; wingRoot.addSublayer(i) }
        x = n.width / 2 + wingWidth - Self.outer
        for i in r.reversed() { i.anchorPoint = CGPoint(x: 1, y: 0.5); i.position = CGPoint(x: x, y: n.height / 2); x -= i.bounds.width + Self.gap; wingRoot.addSublayer(i) }
        CATransaction.commit()
        updateBars()
    }

    private var barTimer: Timer?, barStep = 0
    private static let barHeights: [[CGFloat]] = [[5, 11, 7, 9], [9, 6, 12, 5], [12, 9, 5, 8], [7, 13, 9, 11], [4, 8, 13, 6], [10, 5, 8, 12]]
    /// 只有小柱真的露在外面时才计时
    private func updateBars() {
        let bars = wingsHidden ? nil : wingRoot.sublayers?.first { $0.name == "bars" }
        guard let bars else { barTimer?.invalidate(); barTimer = nil; return }
        guard barTimer == nil else { step(bars); return }
        step(bars)
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let b = self?.wingRoot.sublayers?.first(where: { $0.name == "bars" }) { self?.step(b) } }
        }
        t.tolerance = 0.05; RunLoop.main.add(t, forMode: .common); barTimer = t
    }
    private func step(_ bars: CALayer) {
        barStep = (barStep + 1) % Self.barHeights.count
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (l, h) in zip(bars.sublayers ?? [], Self.barHeights[barStep]) { l.bounds.size.height = h }
        CATransaction.commit()
    }

    private static func layer(_ i: WingItem) -> CALayer {
        let l = CALayer(); l.contentsScale = 2; l.contentsGravity = .resizeAspect
        func set(_ img: NSImage?, _ size: CGSize) { l.contents = img?.layerContents(forContentsScale: 2); l.bounds.size = size }
        switch i {
        case .cover(let c): set(c, CGSize(width: side, height: side)); l.contentsGravity = .resizeAspectFill; l.cornerRadius = 5; l.masksToBounds = true
        case .symbol(let n, let c):
            set(NSImage(systemSymbolName: n, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 13, weight: .semibold).applying(.init(paletteColors: [c]))), CGSize(width: 18, height: 16))
        case .text(let t, let c):
            let a = NSAttributedString(string: t, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold), .foregroundColor: c])
            let z = CGSize(width: a.size().width.rounded(.up), height: a.size().height.rounded(.up))
            set(NSImage(size: z, flipped: false) { a.draw(in: $0); return true }, z)
        case .battery(let b): let i = b.image(.white); set(i, i.size)
        case .paused:
            l.name = "paused"; l.bounds.size = CGSize(width: 17, height: 14)
            for x in [5.5, 11.5] {
                let b = CALayer(); b.backgroundColor = NSColor.white.cgColor; b.cornerRadius = 1.5
                b.bounds = CGRect(x: 0, y: 0, width: 3.5, height: 12); b.position = CGPoint(x: x, y: 7); l.addSublayer(b)
            }
        case .bars:
            // 连续动画会让系统合成进程一直满帧刷新（实测多占约 5% CPU），所以改为每秒跳几次
            l.name = "bars"; l.bounds.size = CGSize(width: 17, height: 14)
            for k in 0..<4 {
                let b = CALayer(); b.backgroundColor = NSColor.white.cgColor; b.cornerRadius = 1.25
                b.bounds = CGRect(x: 0, y: 0, width: 2.5, height: 6); b.position = CGPoint(x: 1.5 + CGFloat(k) * 4.6, y: 7)
                l.addSublayer(b)
            }
        }
        return l
    }

    // MARK: 形状

    private static func path(_ s: CGSize, top t: CGFloat, bottom b: CGFloat) -> CGPath {
        let p = CGMutablePath(), w = s.width / 2, h = s.height
        p.move(to: CGPoint(x: -w - t, y: 0))
        p.addQuadCurve(to: CGPoint(x: -w, y: t), control: CGPoint(x: -w, y: 0))
        p.addLine(to: CGPoint(x: -w, y: h - b))
        p.addCurve(to: CGPoint(x: -w + b, y: h), control1: CGPoint(x: -w, y: h - b * 0.38), control2: CGPoint(x: -w + b * 0.38, y: h))
        p.addLine(to: CGPoint(x: w - b, y: h))
        p.addCurve(to: CGPoint(x: w, y: h - b), control1: CGPoint(x: w - b * 0.38, y: h), control2: CGPoint(x: w, y: h - b * 0.38))
        p.addLine(to: CGPoint(x: w, y: t))
        p.addQuadCurve(to: CGPoint(x: w + t, y: 0), control: CGPoint(x: w, y: 0))
        p.closeSubpath()
        return p
    }

    func setShape(_ s: CGSize, state: IslandController.State, animated: Bool, done: (() -> Void)? = nil) {
        let big = state == .expanded
        let new = Self.path(s, top: big ? 12 : 6, bottom: big ? 26 : (state == .collapsed ? 10 : 14))
        let from = shape.presentation()?.path ?? shape.path
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock(done)
        if animated, let from {
            let a = CASpringAnimation(keyPath: "path")
            a.fromValue = from; a.toValue = new
            a.mass = 1; a.stiffness = 320
            a.damping = state == .collapsed ? 36 : 29
            a.duration = min(a.settlingDuration, 0.5)
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            a.fillMode = .backwards      // 动画开始前的那一帧也保持起始形状，不然会先闪一下终点
            shape.path = new; mask.path = new
            shape.add(a, forKey: "path"); mask.add(a, forKey: "path")
        } else {
            shape.removeAnimation(forKey: "path"); mask.removeAnimation(forKey: "path")
            shape.path = new; mask.path = new
        }
        CATransaction.commit()
    }

    // MARK: 事件

    override func mouseEntered(with event: NSEvent) { controller?.pointerEntered() }
    override func mouseExited(with event: NSEvent) { controller?.mouseExited() }
    /// 播放图标在两侧的横向范围
    var mediaHit: ClosedRange<CGFloat>? {
        guard !wingsHidden, let l = wingRoot.sublayers?.first(where: { $0.name == "bars" || $0.name == "paused" }) else { return nil }
        let x = wingRoot.position.x + l.frame.midX
        return (x - 15)...(x + 22)
    }
    override func mouseDown(with event: NSEvent) {
        if controller?.state != .expanded, let r = mediaHit, r.contains(convert(event.locationInWindow, from: nil).x) { controller?.clickedMedia() } else { controller?.clicked() }
    }
    override func rightMouseDown(with event: NSEvent) { controller?.contextMenu(event) }

    // MARK: 拖入

    private func apps(_ i: NSDraggingInfo) -> [URL] {
        let u = i.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return AppServices.shared.layout.isOn(.launcher) && !u.isEmpty && u.allSatisfy { $0.pathExtension == "app" } ? u : []
    }
    override func draggingEntered(_ i: NSDraggingInfo) -> NSDragOperation {
        guard !(i.draggingSource is TrayDrag) else { return [] }
        if apps(i).isEmpty {
            let files = i.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            guard files || AppServices.shared.layout.isOn(.tray) else { return [] }     // 托盘关了，就只剩隔空投送能收文件
            controller?.dropEntered(hasFiles: files)
            track(i)
        } else { controller?.expand(to: AppServices.shared.layout.page(for: .launcher)) }
        return .copy
    }
    private func track(_ i: NSDraggingInfo) { controller?.dropMoved(x: convert(i.draggingLocation, from: nil).x, width: bounds.width) }
    override func draggingUpdated(_ i: NSDraggingInfo) -> NSDragOperation {
        if i.draggingSource is TrayDrag { return [] }
        track(i); return .copy
    }
    override func draggingExited(_ i: NSDraggingInfo?) { controller?.dropLeft(); controller?.scheduleClose() }
    override func draggingEnded(_ i: NSDraggingInfo) { controller?.scheduleClose(after: 0.8) }
    override func performDragOperation(_ i: NSDraggingInfo) -> Bool {
        let a = apps(i)
        if !a.isEmpty { AppServices.shared.launcher.add(a); return true }
        track(i)
        return controller?.dropped(i.draggingPasteboard) ?? false
    }
}
