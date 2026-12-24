import AppKit
import SwiftUI
import ServiceManagement

@MainActor enum SettingsWindow {
    private static var window: NSWindow?
    private static var token: NSObjectProtocol?
    /// 换语言后原地重画
    static func reload() { guard let w = window else { return }; let f = w.frame; w.title = T("\(appTitle) 设置", "\(appTitle) Settings"); w.contentViewController = NSHostingController(rootView: SettingsView().environment(\.locale, Lang.locale).defaultAppStorage(Pref.d)); w.setFrame(f, display: true) }
    static func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: 520), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            w.title = T("\(appTitle) 设置", "\(appTitle) Settings"); w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: SettingsView().environment(\.locale, Lang.locale).defaultAppStorage(Pref.d))
            w.setContentSize(NSSize(width: 660, height: 520)); w.center()
            token = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
                MainActor.assumeIsolated { window?.contentViewController = nil; window = nil; token.map(NotificationCenter.default.removeObserver); token = nil }
            }
            window = w
        }
        NSApp.activate(); window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @ObservedObject private var layout = AppServices.shared.layout
    @AppStorage("haptics") private var haptics = true
    @AppStorage("musicOnNotch") private var music = false
    @AppStorage("useTickTick") private var tick = false
    @AppStorage("useSystemCalendar") private var sys = false
    @AppStorage("askModel") private var askModel = AskEngine.models[1].0
    @AppStorage("askSchedule") private var askSchedule = true
    @AppStorage("newsPrompt") private var newsPrompt = ""
    @AppStorage("newsMail") private var newsMail = true
    @AppStorage("newsMailDays") private var newsDays = 7
    @AppStorage("newsField") private var newsField = ""
    @AppStorage("askTickTick") private var askTick = true
    @AppStorage("askFolder") private var askFolder = ""
    @AppStorage("musicAnimated") private var animated = true
    @AppStorage("clockOnNotch") private var clock = false
    @AppStorage("batteryOnNotch") private var battery = false
    @AppStorage("theme") private var theme = "black"
    @AppStorage("notchExtra") private var extra = 1.0
    @AppStorage("screens") private var screens = "all"
    @AppStorage("remind") private var remind = true
    @AppStorage("remindLead") private var lead = 15
    @AppStorage("claudePrompt") private var claudePrompt = ""
    @AppStorage("chatgptPrompt") private var gptPrompt = ""
    @AppStorage("autoPaste") private var autoPaste = false
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var hooks = ClaudeHooks.installed()
    @State private var problem: String?

    enum Pane: String, CaseIterable, Identifiable {
        case features, layout, look, notch, player, calendar, launcher, news, ai, general
        var id: String { rawValue }
        var title: String { switch self { case .features: T("功能", "Features"); case .layout: T("布局", "Layout"); case .look: T("外观与屏幕", "Look & Displays"); case .notch: T("收起时显示", "By the Notch"); case .player: T("播放器", "Player"); case .calendar: T("日历", "Calendar"); case .launcher: T("快捷启动", "Launcher"); case .news: T("新闻", "News"); case .ai: "AI"; case .general: T("通用", "General") } }
        var symbol: String { switch self { case .features: "switch.2"; case .layout: "rectangle.split.3x1"; case .look: "paintbrush"; case .notch: "rectangle.topthird.inset.filled"; case .player: "music.note"; case .calendar: "calendar"; case .launcher: "square.grid.2x2"; case .news: "newspaper"; case .ai: "sparkles"; case .general: "gearshape" } }
    }
    @AppStorage("settingsPane") private var saved = Pane.features
    @AppStorage("newsBrief") private var brief = false
    @AppStorage("newsPapers") private var papers = false
    /// 关掉的功能，设置页也一起收起
    private var panes: [Pane] {
        let need: [Pane: Module] = [.player: .player, .calendar: .calendar, .launcher: .launcher, .news: .news, .ai: .ai]
        return Pane.allCases.filter { need[$0].map(layout.isOn) ?? true }
    }
    private var pane: Pane { panes.contains(saved) ? saved : .features }
    @AppStorage("calendarRange") private var range = CalendarRange.next7
    @AppStorage("calendarMode") private var mode = CalendarMode.week
    @AppStorage("launcherCount") private var count = 0

    var body: some View {
        HStack(spacing: 0) {
            List(panes, selection: Binding<Pane?>(get: { pane }, set: { if let p = $0 { saved = p } })) { p in Label(p.title, systemImage: p.symbol).tag(p) }
                .listStyle(.sidebar).frame(width: 168)
            Divider()
            Form {
                content
                if let problem { Text(problem).foregroundStyle(.red) }
            }.formStyle(.grouped).id(pane)
        }
    }

    @ViewBuilder private var content: some View {
        switch pane {
        case .features:
            aiSection
            Section { ForEach([Module.player, .calendar, .launcher, .tray, .snippets, .notes, .prompter, .mirror]) { feature($0) } } header: { Text(T("功能", "Features")) } footer: { Text(T("关掉的功能不出现，也不在后台运行；已经保存的内容会留着，再打开就回来。", "Anything you turn off disappears and stops running. What you've saved stays, and comes back when you turn it on again.")).foregroundStyle(.secondary) }
        case .layout:
            Section {
                ForEach(layout.entries.filter { $0.placement != .off }) { e in
                    HStack {
                        Label(e.module.title, systemImage: e.module.symbol)
                        Spacer()
                        Button { move(e, -1) } label: { Image(systemName: "chevron.up") }.buttonStyle(.borderless).disabled(e == shown.first).accessibilityLabel(T("\(e.module.title)上移", "Move \(e.module.title) up"))
                        Button { move(e, 1) } label: { Image(systemName: "chevron.down") }.buttonStyle(.borderless).disabled(e == shown.last).accessibilityLabel(T("\(e.module.title)下移", "Move \(e.module.title) down"))
                        Picker("", selection: Binding(get: { e.placement }, set: { p in if let i = layout.entries.firstIndex(where: { $0.id == e.id }) { layout.entries[i].placement = p } })) {
                            ForEach([Placement.home, .page, .button], id: \.self) { Text($0.title).tag($0) }
                        }.labelsHidden().frame(width: 120)
                    }
                }
            } header: { Text(T("模块", "Modules")) } footer: { Text(T("上下顺序就是显示顺序。顶部小按钮平时收着，点一下在主页多出一栏。不需要的在「功能」里关掉。", "They appear in this order. A small button stays tucked away until you click it, then adds a column to Home. Turn off what you don't need under Features.")).foregroundStyle(.secondary) }
            Section(T("栏宽", "Column widths")) {
                LabeledContent(T("拖动主页上的竖线可以调整", "Drag the lines on Home to resize")) { Button(T("恢复默认宽度", "Reset Widths")) { withAnimation(LayoutStore.spring) { layout.resetWidths() } }.disabled(!layout.customWidths) }
            }
        case .look:
            Section(T("外观", "Look")) {
                Picker(T("展开后的背景", "Background when open"), selection: $theme) { Text(T("纯黑", "Black")).tag("black"); Text(T("深色玻璃", "Dark glass")).tag("dark"); Text(T("深色玻璃，刘海处渐变为黑", "Dark glass, black at the notch")).tag("fade"); Text(T("透明玻璃", "Clear glass")).tag("glass") }
                Text(T("玻璃只在展开时出现，收起后仍是黑色，和刘海融在一起。", "Glass appears only when open. Collapsed, it stays black to blend in with the notch.")).font(.caption).foregroundStyle(.secondary)
            }
            Section(T("屏幕", "Displays")) {
                Picker(T("显示在", "Show on"), selection: $screens) { Text(T("只在带刘海的屏幕", "Display with a notch")).tag("notch"); Text(T("所有屏幕", "All displays")).tag("all") }
                    .onChange(of: screens) { AppServices.shared.island.rebuild() }
                Text(T("外接屏没有摄像头，会在顶部中间画一个同样的形状。外接屏全屏播放时自动隐藏。", "External displays have no notch, so the same shape is drawn at the top centre. It hides during full-screen playback.")).font(.caption).foregroundStyle(.secondary)
                Stepper(value: $extra, in: -2...5, step: 0.5) { LabeledContent(T("刘海下缘微调", "Notch height adjustment"), value: String(format: T("%+.1f 点", "%+.1f pt"), extra)) }
                    .onChange(of: extra) { AppServices.shared.island.rebuild() }
                Text(T("两侧有内容时，如果和实物刘海的下缘不齐，在这里调。", "Adjust this if content beside the notch doesn't line up with its bottom edge.")).font(.caption).foregroundStyle(.secondary)
            }
        case .notch:
            Section(T("收起时在刘海显示", "Show by the notch when collapsed")) {
                Toggle(T("日期和时间", "Date and time"), isOn: $clock).onChange(of: clock) { AppServices.shared.tick() }
                Toggle(T("电量", "Battery"), isOn: $battery).onChange(of: battery) { AppServices.shared.updateWings() }
                if layout.isOn(.player) { Toggle(T("正在播放", "Now playing"), isOn: $music).onChange(of: music) { AppServices.shared.updateWings() }
                Toggle(T("播放时的跳动图标", "Moving bars while playing"), isOn: $animated).disabled(!music).onChange(of: animated) { AppServices.shared.updateWings() }
                Text(T("点跳动图标暂停，点两个小竖杠继续播放。暂停后会一直留着，直到播放器退出。", "Click the bars to pause and the pause mark to resume. It stays while paused, until the player quits.")).font(.caption).foregroundStyle(.secondary) }
            }
            if layout.isOn(.calendar) { Section(T("日程倒计时", "Event countdown")) {
                Toggle(T("快开始时倒计时", "Count down before events"), isOn: $remind).onChange(of: remind) { AppServices.shared.tick() }
                Picker(T("提前多久", "How early"), selection: $lead) { ForEach(ReminderCenter.leads, id: \.self) { Text(T("\($0) 分钟", "\($0) min")).tag($0) } }.disabled(!remind).onChange(of: lead) { AppServices.shared.tick() }
            } }
        case .player:
            Section { AppListEditor(list: AppServices.shared.players) } header: { Text(T("常用播放器", "Players")) } footer: { Text(T("没有在播放时，播放器栏会显示这些软件。", "Shown in the player column when nothing is playing.")).foregroundStyle(.secondary) }
        case .calendar:
            Section(T("显示", "Display")) {
                Picker(T("视图", "View"), selection: $mode) { ForEach(CalendarMode.allCases, id: \.self) { Text($0.title).tag($0) } }
                Picker(T("周视图显示哪几天", "Days in week view"), selection: $range) { ForEach(CalendarRange.allCases, id: \.self) { Text($0.title).tag($0) } }
                Text(T("日历右上角的按钮也能切换视图。点一下日期查看当天，再点一下新增日程。", "The button at the top right of the calendar also changes the view. Click a date to see that day, and again to add an event.")).font(.caption).foregroundStyle(.secondary)
            }
            Section(T("来源", "Sources")) {
                Toggle(T("滴答清单", "TickTick"), isOn: $tick).onChange(of: tick) { AppServices.shared.calendar.refresh() }
                Toggle(T("苹果日历", "Apple Calendar"), isOn: Binding(get: { sys }, set: { on in if on { AppServices.shared.calendar.connectSystem() } else { sys = false; AppServices.shared.calendar.refresh() } }))
            }
        case .launcher:
            Section(T("显示", "Display")) { Picker(T("最多显示", "Show up to"), selection: $count) { Text(T("全部", "All")).tag(0); ForEach([1, 2, 3, 4, 5, 6, 8, 10, 12], id: \.self) { Text(T("\($0) 个", "\($0)")).tag($0) } } }
            Section { AppListEditor(list: AppServices.shared.launcher) } header: { Text(T("软件", "Apps")) } footer: { Text(T("排在前面的先显示。也可以把软件直接拖到刘海上添加。", "Apps at the top show first. You can also drag apps to the notch.")).foregroundStyle(.secondary) }
        case .news:
            Section {
                Picker(T("放在哪里", "Where it goes"), selection: Binding(get: { layout.placement(.news) }, set: { p in if let i = layout.entries.firstIndex(where: { $0.module == .news }) { layout.entries[i].placement = p } })) {
                    Text(T("主页的一栏", "A column on Home")).tag(Placement.home); Text(T("单独一页", "Its own page")).tag(Placement.page); Text(T("顶部小按钮，点了才出现", "A small button that opens it")).tag(Placement.button)
                }
                Text(T("新闻显示出来时才读取，平时后台不运行。", "News loads only while it's on screen. Nothing runs in the background.")).font(.caption).foregroundStyle(.secondary)
            }
            Section(T("新文献", "New Papers")) { Toggle(T("显示文渡里的新文献", "Show new papers from Waypost"), isOn: $papers); Text(T("文渡是同一作者的另一个软件，没有装就不用开。只读取，不会改动里面的内容和已读状态。", "Waypost is another app by the same author. Leave this off if you don't have it. Read-only: nothing in it changes, including what's marked as read.")).font(.caption).foregroundStyle(.secondary) }
            Section(T("Claude 简报", "Claude briefing")) {
                Toggle(T("使用简报", "Use the briefing"), isOn: $brief).onChange(of: brief) { _, on in if !on { AppServices.shared.news.stop() } }
            }
            if brief { Section {
                Picker(T("模型", "Model"), selection: $askModel) { ForEach(AskEngine.models, id: \.0) { Text($0.1).tag($0.0) } }
                Toggle(T("看「邮件」收件箱，找出要处理的事", "Read the Mail inbox for things that need doing"), isOn: $newsMail)
                Picker(T("看最近几天的邮件", "How far back"), selection: $newsDays) { ForEach([1, 3, 7, 14], id: \.self) { Text(T("\($0) 天", "\($0) \($0 == 1 ? "day" : "days")")).tag($0) } }.disabled(!newsMail)
                Text(T("点「生成」时，这几天邮件的发件人、标题和正文开头会发给 Claude。只读，不会标成已读，也不会回复或删除。天数越多越慢，3 天第一次大约要 50 秒，可以先收起来等。", "When you generate a briefing, the sender, subject and opening of these emails are sent to Claude. Read-only: nothing is marked as read, answered or deleted. More days take longer. Three days take about 50 seconds the first time, and you can collapse the panel meanwhile.")).font(.caption).foregroundStyle(.secondary)
                prompt(T("我的研究方向（可不填）", "My research interests (optional)"), $newsField)
                Text(T("开了文渡新文献时，留空就按文渡文献库里的分类和最近收藏来判断。", "If Waypost papers are on and this is empty, your Waypost collections and recent additions are used instead.")).font(.caption).foregroundStyle(.secondary)
                prompt(T("简报写什么（可不填）", "What the briefing covers (optional)"), $newsPrompt)
                Text(T("留空时：\(NewsStore.defaultPrompt)", "If empty: \(NewsStore.defaultPrompt)")).font(.caption).foregroundStyle(.secondary)
                Text(T("不联网。模型和「AI」共用一个设置。", "Doesn't go online for news. The model setting is shared with AI.")).font(.caption).foregroundStyle(.secondary)
            } }
        case .ai:
            Section {
                prompt("Claude", $claudePrompt)
                prompt("ChatGPT", $gptPrompt)
                Button(T("把 Claude 的指令也用于 ChatGPT", "Use Claude's Instructions for ChatGPT Too")) { gptPrompt = claudePrompt }.disabled(claudePrompt.isEmpty || claudePrompt == gptPrompt)
            } header: { Text(T("自定义指令", "Custom instructions")) } footer: { Text(T("每次提问都会带上，下一次提问起生效。可以把你在网页版里写的个人偏好粘过来。", "Sent with every question, starting with the next one. You can paste in the preferences you use on the web.")).foregroundStyle(.secondary) }
            Section("Claude") {
                Picker(T("模型", "Model"), selection: $askModel) { ForEach(AskEngine.models, id: \.0) { Text($0.1).tag($0.0) } }
                LabeledContent(T("项目文件夹", "Project folder")) {
                    HStack {
                        Text(askFolder.isEmpty ? T("默认", "Default") : (askFolder as NSString).lastPathComponent).foregroundStyle(.secondary).lineLimit(1)
                        Button(T("选择…", "Choose…"), action: chooseFolder)
                        if !askFolder.isEmpty { Button(T("恢复默认", "Reset")) { askFolder = "" } }
                    }
                }
                Toggle(T("问到日程时可以查看滴答清单和苹果日历", "Can read TickTick and Apple Calendar when you ask about your schedule"), isOn: $askSchedule)
                Toggle(T("允许新增、修改和完成滴答清单里的任务", "Can add, change and complete TickTick tasks"), isOn: $askTick)
                Text(T("用的是你 Claude 账号里已连接的滴答清单，不能删除任务。问到日程时才连接，第一次要多等几秒。", "Uses the TickTick connector in your Claude account, and can't delete tasks. It connects only when you ask about your schedule, so the first question takes a few seconds longer.")).font(.caption).foregroundStyle(.secondary)
                Button(T("编辑项目文件夹里的 CLAUDE.md", "Edit CLAUDE.md in the Project Folder")) { AskEngine.openInstructions() }
                Toggle(T("Claude Code 需要批准时在刘海提醒", "Alert by the notch when Claude Code needs approval"), isOn: Binding(get: { hooks }, set: setHooks))
                Text(T("会在 ~/.claude/settings.json 里加入 \(appTitle) 的钩子，原有钩子不变，并留一份备份。对之后新开的会话生效。", "Adds \(appTitle)'s hooks to ~/.claude/settings.json, keeps your existing hooks and saves a backup. Applies to sessions you start afterwards.")).font(.caption).foregroundStyle(.secondary)
            }
            Section(T("其他 AI 软件", "Other AI apps")) {
                AppListEditor(list: AppServices.shared.aiApps)
                Toggle(T("打开后自动粘贴问题", "Paste the question automatically"), isOn: $autoPaste).onChange(of: autoPaste) { _, on in
                    if on, !AXIsProcessTrusted() { AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
                }
                Text(T("需要辅助功能权限。只粘贴，不会替你发送。", "Needs Accessibility access. It only pastes, and never sends for you.")).font(.caption).foregroundStyle(.secondary)
            }
        case .general:
            Section {
                Picker("语言 / Language", selection: $language) { Text(T("跟随系统", "Same as System")).tag("system"); Text(verbatim: "简体中文").tag("zh"); Text(verbatim: "English").tag("en") }
                    .onChange(of: language) { DispatchQueue.main.async { AppServices.shared.languageChanged() } }
                Toggle(T("登录时启动", "Open at login"), isOn: Binding(get: { login }, set: setLogin))
                Toggle(T("触控板震动反馈", "Trackpad haptics"), isOn: $haptics)
                Button(T("打开新建文件的模板文件夹", "Open the New File Templates Folder")) { NSWorkspace.shared.open(Paths.templates) }
            }
        }
    }

    private func prompt(_ name: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name)
            TextEditor(text: text).font(.system(size: 12)).frame(height: 72).scrollContentBackground(.hidden).padding(4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06))).accessibilityLabel(T("\(name) 的自定义指令", "Custom instructions for \(name)"))
        }
    }

    private var shown: [LayoutStore.Entry] { layout.entries.filter { $0.placement != .off } }
    private func move(_ e: LayoutStore.Entry, _ n: Int) {
        guard let k = shown.firstIndex(of: e), shown.indices.contains(k + n), let i = layout.entries.firstIndex(of: e), let j = layout.entries.firstIndex(of: shown[k + n]) else { return }
        layout.entries.swapAt(i, j)
    }
    private func label(_ t: String, _ symbol: String, _ about: String) -> some View {
        Label { VStack(alignment: .leading, spacing: 2) { Text(t); Text(about).font(.caption).foregroundStyle(.secondary) } } icon: { Image(systemName: symbol) }
    }
    private var aiSection: some View {
        Section {
            feature(.ai); feature(.news)
            Toggle(isOn: $papers) { label(T("文渡新文献", "Waypost papers"), "books.vertical", T("显示文渡里订阅的期刊新文献。文渡是同一作者的另一个软件，没有装就不用开", "New papers from journals you follow in Waypost, another app by the same author. Leave this off if you don't have it")) }.disabled(!layout.isOn(.news))
            Toggle(isOn: $brief) { label(T("Claude 简报", "Claude briefing"), "doc.text.magnifyingglass", T("点「生成」时让 Claude 看收件箱和新文献，列出要处理的事。显示在新闻里", "When you ask for it, Claude goes through your inbox and new papers and lists what needs doing. Shown under News")) }
                .disabled(!layout.isOn(.news)).onChange(of: brief) { _, on in if !on { AppServices.shared.news.stop() } }
        } header: { Text(T("用到 AI 或读取其他软件的", "AI and news")) } footer: { Text(T("打开后，设置左边会多出对应的一页。AI 和简报用你自己的 Claude 或 ChatGPT 账号，内容会发给它们。", "Each one adds a page to the sidebar on the left. AI and the briefing use your own Claude or ChatGPT account and send content to it.")).foregroundStyle(.secondary) }
    }
    @AppStorage("language") private var language = "system"
    private func feature(_ m: Module) -> some View {
        Toggle(isOn: Binding(get: { layout.isOn(m) }, set: { layout.set(m, on: $0) })) { label(m.title, m.symbol, m.about) }
    }
    private func chooseFolder() {
        let o = NSOpenPanel(); o.canChooseDirectories = true; o.canChooseFiles = false; o.prompt = T("选择", "Choose")
        if o.runModal() == .OK, let u = o.url { askFolder = u.path }
    }
    private func setHooks(_ on: Bool) {
        do { try ClaudeHooks.set(on); hooks = on; problem = nil; on ? AppServices.shared.claude.start() : AppServices.shared.claude.stop() }
        catch { problem = T("没能修改 Claude 设置，文件未改动：\(error.localizedDescription)", "Couldn't change Claude's settings. The file is unchanged: \(error.localizedDescription)") }
    }
    private func setLogin(_ on: Bool) {
        do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister(); problem = nil } catch { problem = T("没能修改登录项：\(error.localizedDescription)", "Couldn't change the login item: \(error.localizedDescription)") }
        login = SMAppService.mainApp.status == .enabled
    }
}

struct AppListEditor: View {
    @ObservedObject var list: AppList
    var body: some View {
        ForEach(list.existing, id: \.self) { p in
            HStack {
                Image(nsImage: appIcon(p, 18)); Text(appName(p)); Spacer()
                Button { list.shift(p, by: -1) } label: { Image(systemName: "chevron.up") }.buttonStyle(.borderless).accessibilityLabel(T("\(appName(p))上移", "Move \(appName(p)) up"))
                Button { list.remove(p) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless).accessibilityLabel(T("移除\(appName(p))", "Remove \(appName(p))"))
            }
        }
        Button(T("添加…", "Add…")) { list.choose() }
    }
}
