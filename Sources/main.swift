import AppKit
import SwiftUI

@MainActor final class AppServices {
    static let shared = AppServices()
    let island = IslandManager()
    let layout = LayoutStore()
    let media = MediaCenter()
    let tray = TrayStore()
    let calendar = CalendarStore()
    let reminder = ReminderCenter()
    let system = SystemStatus()
    let snippets = SnippetStore()
    let news = NewsStore()
    let prompter = PrompterStore()
    let claudeAsk = AskEngine(.claude)
    let gptAsk = AskEngine(.chatgpt)
    let claude = ClaudeStatus()
    let launcher = AppList(key: "launcher")
    let players = AppList(key: "players", defaults: ["com.apple.Music", "com.spotify.client", "com.netease.163music", "com.tencent.QQMusicMac", "com.bilibili.bilibiliPC"])
    let aiApps = AppList(key: "aiApps", defaults: ["com.meta.endo"])
    private var timer: Timer?
    var unread: Bool { claudeAsk.unread || gptAsk.unread }

    func start() {
        island.start(); system.start()
        let update = { [weak self] in self?.updateWings() ?? () }
        media.onChange = update; claudeAsk.onChange = update; gptAsk.onChange = update; claude.onChange = update
        calendar.onChange = { [weak self] in self?.tick() }
        calendar.start(); applyFeatures()
        for n in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { _ in MainActor.assumeIsolated { AppServices.shared.tick() } }
        }
        NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { _ in MainActor.assumeIsolated { AppServices.shared.tick() } }
        tick()
    }
    func languageChanged() { Lang.reload(); delegate.installMenu(); SettingsWindow.reload(); island.recreate(); tick() }

    // MARK: 功能开关

    private var running: Set<Module> = []
    /// 关掉的功能不留后台：停进程、断连接、清掉已读进内存的内容。用户存下来的数据不动
    func applyFeatures() {
        let now = Set(Module.allCases.filter(layout.isOn)), started = now.subtracting(running), stopped = running.subtracting(now)
        guard !started.isEmpty || !stopped.isEmpty else { return }
        running = now
        if started.contains(.player) { media.start() }
        if stopped.contains(.player) { media.shutdown() }
        if started.contains(.calendar) || stopped.contains(.calendar) { calendar.refresh() }
        if started.contains(.ai) { claude.start() }
        if stopped.contains(.ai) { claudeAsk.sleep(); gptAsk.sleep(); claude.stop() }
        if stopped.contains(.news) { news.stop() }
        island.closePages(stopped)
        tick()
    }

    func islandWillOpen() { system.refresh(); if layout.isOn(.tray) { tray.refresh() }; if layout.isOn(.calendar) { calendar.refreshIfStale() }; claude.prune() }
    func islandDidClose() { layout.closeMirror(); if !island.isExpanded { tray.releaseThumbs() } }

    /// 时间相关的显示都从这里走。没有东西要显示时不设定时器，直接睡到下一个日程快开始
    func tick() {
        let items = calendar.merged
        reminder.evaluate(items)
        updateWings()
        timer?.invalidate(); timer = nil
        let now = Date()
        let fire = Pref.bool("clockOnNotch") || reminder.current != nil
            ? Calendar.current.nextDate(after: now, matching: DateComponents(second: 0), matchingPolicy: .nextTime)
            : reminder.nextWake(items)
        guard let fire else { return }
        let t = Timer(fire: fire.addingTimeInterval(0.02), interval: 0, repeats: false) { _ in MainActor.assumeIsolated { AppServices.shared.tick() } }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common); timer = t
    }

    /// 刘海两侧显示什么：待批准 > 日程倒计时 > 新回答 > 播放与时间
    func updateWings() {
        var w = Wings()
        if claude.waiting != nil {
            w = Wings(left: [.symbol("hand.raised.fill", .systemOrange)], right: [.text(T("待批准", "Approve"), .systemOrange)])
        } else if let r = reminder.current {
            let t = r.title.count > 7 ? r.title.prefix(6) + "…" : Substring(r.title)
            w = Wings(left: [.symbol("bell.fill", .systemOrange), .text(String(t), .white)], right: [.text(ReminderCenter.remaining(r), .systemOrange)])
        } else if unread {
            w = Wings(left: [.symbol("sparkle", .systemOrange)], right: [.text(T("已回答", "Answered"), .white)])
        } else {
            // 暂停后仍留在岛上，直到播放器退出或用户关掉这项显示
            if Pref.bool("musicOnNotch"), media.track != nil {
                w.left.append(media.artwork.map { .cover($0) } ?? .symbol("music.note", .white))
                if !media.playing { w.right.append(.paused) } else if Pref.bool("musicAnimated") { w.right.append(.bars) }
            }
            if Pref.bool("clockOnNotch") {
                let now = Date()
                w.left.append(.text(Clock.short(now), .white)); w.right.insert(.text(Clock.time(now), .white), at: 0)
            }
            if Pref.bool("batteryOnNotch"), let b = system.battery {
                w.right.insert(.battery(b), at: 0)
            }
        }
        island.setWings(w)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// 没有菜单栏的软件也要有「编辑」菜单，⌘C、⌘V 这些快捷键才会在设置窗口里生效
    func installMenu() {
        let bar = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String)]) {
            let top = NSMenuItem(), m = NSMenu(title: title)
            for (t, s, k) in items { m.addItem(withTitle: t, action: s, keyEquivalent: k) }
            top.submenu = m; bar.addItem(top)
        }
        add(appTitle, [(T("关闭窗口", "Close Window"), #selector(NSWindow.performClose(_:)), "w")])
        add(T("编辑", "Edit"), [(T("撤销", "Undo"), Selector(("undo:")), "z"), (T("重做", "Redo"), Selector(("redo:")), "Z"), (T("剪切", "Cut"), #selector(NSText.cut(_:)), "x"), (T("拷贝", "Copy"), #selector(NSText.copy(_:)), "c"),
                    (T("粘贴", "Paste"), #selector(NSText.paste(_:)), "v"), (T("全选", "Select All"), #selector(NSText.selectAll(_:)), "a")])
        NSApp.mainMenu = bar
    }
    func applicationDidFinishLaunching(_ n: Notification) {
        installMenu()
        MainActor.assumeIsolated { AppServices.shared.start(); if Pref.testing { DebugServer.start() } }
    }
    func applicationWillTerminate(_ n: Notification) {
        MainActor.assumeIsolated { let s = AppServices.shared; s.media.stop(); s.claudeAsk.stop(); s.gptAsk.stop(); s.news.stop(); s.claude.stop() }
    }
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool { MainActor.assumeIsolated { SettingsWindow.show() }; return false }
}

Pref.registerDefaults(); Lang.reload()
MainActor.assumeIsolated { Pref.migrate() }
let args = CommandLine.arguments
if args.count == 3, ["--install-hooks", "--uninstall-hooks"].contains(args[1]) {   // 供测试：对指定文件增删钩子
    do { try ClaudeHooks.set(args[1] == "--install-hooks", URL(fileURLWithPath: args[2])); exit(0) } catch { print(error); exit(1) }
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
