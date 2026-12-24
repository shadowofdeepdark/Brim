import AppKit
import SwiftUI
import EventKit

struct DayItem: Identifiable, Equatable {
    enum Kind: Equatable { case task(priority: Int), event(color: NSColor) }
    var id: String, title: String, start: Date, days: ClosedRange<Date>, allDay: Bool, kind: Kind, overdue = false, end: Date? = nil
}

@MainActor final class CalendarStore: ObservableObject {
    @Published private(set) var tasks: [DayItem] = []
    @Published private(set) var events: [DayItem] = []
    /// 7 天以外的滴答清单任务，只有打开月视图时才读
    @Published private(set) var later: [DayItem] = []
    @Published private(set) var loading = false
    @Published var draft = ""
    private var month: Date?, laterFetched = Date.distantPast
    @Published var error: String?
    @Published private(set) var toggling: Set<String> = []
    private var fetched = Date.distantPast
    private lazy var ek = EKEventStore()
    private var poll: Timer?
    var onChange: (() -> Void)?

    /// 两边都有的同一件事只留一条
    var merged: [DayItem] {
        let ids = Set(tasks.map(\.id)), all = tasks + later.filter { !ids.contains($0.id) }
        let same = Set(all.map { "\($0.title)|\($0.start.timeIntervalSince1970)" })
        return events.filter { !same.contains("\($0.title)|\($0.start.timeIntervalSince1970)") } + all
    }
    /// 有安排的日子；有过期任务时另含 .distantPast
    var busyDays: Set<Date> {
        let cal = Calendar.current; var s = Set<Date>()
        for i in merged {
            if i.overdue { s.insert(.distantPast) }
            var d = i.days.lowerBound, n = 0
            while d <= i.days.upperBound, n < 62 { s.insert(d); d = cal.date(byAdding: .day, value: 1, to: d)!; n += 1 }
        }
        return s
    }
    /// 月视图的格子：从当月第一周到最后一周
    nonisolated static func grid(_ m: Date) -> [Date] {
        let cal = Calendar.current, i = cal.dateInterval(of: .month, for: m)!, first = cal.dateInterval(of: .weekOfYear, for: i.start)!.start
        let end = cal.dateInterval(of: .weekOfYear, for: i.end.addingTimeInterval(-1))!.end
        return (0..<cal.dateComponents([.day], from: first, to: end).day!).map { cal.date(byAdding: .day, value: $0, to: first)! }
    }
    func showMonth(_ m: Date?) {
        guard m != month else { return }
        month = m
        guard m != nil else { return }
        if Pref.bool("useSystemCalendar") { loadEvents() }
        loadLater()
    }
    private func loadLater(_ then: (() -> Void)? = nil) {
        guard Pref.bool("useTickTick"), Date().timeIntervalSince(laterFetched) > 300, !NSRunningApplication.runningApplications(withBundleIdentifier: "com.TickTick.task.mac").isEmpty else { return }
        laterFetched = Date()
        Task {
            guard let p = try? await Script.run("tell application id \"com.TickTick.task.mac\" to get projects"),
                  let list = try? JSONSerialization.jsonObject(with: Data(p.utf8)) as? [[String: Any]] else { laterFetched = .distantPast; return }
            let ids = list.filter { !($0["closed"] as? Bool ?? false) }.compactMap { $0["id"] as? String }
            guard let raw = try? await Script.run("""
                on run argv
                set out to {}
                tell application id "com.TickTick.task.mac"
                repeat with a in argv
                set end of out to (tasks in (a as text))
                end repeat
                end tell
                set AppleScript's text item delimiters to (character id 30)
                return out as text
                end run
                """, ids) else { laterFetched = .distantPast; return }
            later = await Task.detached { var seen = Set<String>(); return raw.split(separator: "\u{1e}").flatMap { Self.parse(String($0)) }.filter { seen.insert($0.id).inserted } }.value
            then?()
        }
    }

    // MARK: 给岛内 Claude 看的日程

    static let snapshotFile = Paths.dir("AskContext").appendingPathComponent("日程.md")
    var connected: Bool { Pref.bool("useTickTick") || Pref.bool("useSystemCalendar") }
    /// 提问时写一份到本机文件，只有问到日程时 Claude 才会去读。先写手头的，再在后台补上 7 天以外的
    func writeSnapshot(more: Bool = true) {
        let cal = Calendar.current, today = cal.startOfDay(for: Date()), items = merged.sorted { $0.start < $1.start }
        func line(_ i: DayItem) -> String {
            let when = i.allDay ? "全天" : Clock.time(i.start) + (i.end.map { "–" + Clock.time($0) } ?? "")
            let level = { if case .task(let p) = i.kind { return p >= 5 ? "，高优先级" : p >= 3 ? "，中优先级" : "" } else { return "" } }()
            return "- \(Clock.long(i.start)) \(when)：\(i.title.replacingOccurrences(of: "\n", with: " "))（\({ if case .task = i.kind { return "滴答清单" } else { return "苹果日历" } }())\(level)）"
        }
        var t = "# 用户的日程\n\n现在是 \(cal.component(.year, from: Date()))年\(Clock.long(Date())) \(Clock.time(Date()))。\n来源：" + [Pref.bool("useTickTick") ? "滴答清单里有日期的未完成任务" : nil, Pref.bool("useSystemCalendar") ? "苹果日历最近 7 天" : nil].compactMap { $0 }.joined(separator: "、") + "。\n"
        if let error { t += "注意：\(error)，内容可能不全。\n" }
        for (name, list) in [("已过期未完成", items.filter(\.overdue)), ("今天", items.filter { !$0.overdue && $0.days.contains(today) }), ("以后", items.filter { !$0.overdue && $0.days.lowerBound > today })] {
            t += "\n## \(name)\n\n" + (list.isEmpty ? "（无）\n" : list.prefix(150).map(line).joined(separator: "\n") + "\n")
        }
        try? t.write(to: Self.snapshotFile, atomically: true, encoding: .utf8)
        if more { loadLater { [weak self] in self?.writeSnapshot(more: false) } }
    }

    // MARK: 新增

    /// 返回 nil 表示成功，否则是要给用户看的原因
    func add(_ title: String, start: Date, allDay: Bool, minutes: Int, tickTick: Bool) async -> String? {
        if tickTick {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd'T'HH:mm:sssZ"      // 滴答清单要求三位秒
            do {
                _ = try await Script.run("on run argv\ntell application id \"com.TickTick.task.mac\" to add task title (item 1 of argv) due date (item 2 of argv) is allday \(allDay)\nend run", [title, f.string(from: start)])
            } catch { return T("没能添加，请确认滴答清单正在运行", "Couldn't add it. Make sure TickTick is running.") }
            fetched = .distantPast; laterFetched = .distantPast; refresh(); if month != nil { loadLater() }
            return nil
        }
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess, let c = ek.defaultCalendarForNewEvents else { return T("没有可以写入的苹果日历", "There's no Apple calendar to write to") }
        let e = EKEvent(eventStore: ek)
        e.title = title; e.startDate = start; e.isAllDay = allDay; e.endDate = allDay ? start : start.addingTimeInterval(Double(minutes) * 60); e.calendar = c
        do { try ek.save(e, span: .thisEvent) } catch { return T("没能添加：\(error.localizedDescription)", "Couldn't add it: \(error.localizedDescription)") }
        loadEvents(); return nil
    }

    /// 倒计时需要提前知道日程：苹果日历有变化会主动通知；滴答清单没有通知，每 10 分钟看一次
    func start() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if Pref.bool("useSystemCalendar"), self?.on == true { self?.loadEvents() } }
        }
        let t = Timer(timeInterval: 600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if self?.on == true, Pref.bool("remind"), Pref.bool("useTickTick") || Pref.bool("useSystemCalendar") { self?.refresh() } }
        }
        t.tolerance = 90; RunLoop.main.add(t, forMode: .common); poll = t
    }

    /// 没有后台定时刷新：只在展开时、且数据超过两分钟才重取
    func refreshIfStale() { if Date().timeIntervalSince(fetched) > 120 { refresh() } }

    func reload() { laterFetched = .distantPast; refresh() }
    private var on: Bool { AppServices.shared.layout.isOn(.calendar) }
    func refresh() {
        guard on else { events = []; tasks = []; later = []; fetched = .distantPast; onChange?(); return }
        guard !loading, !Pref.demo else { return }
        fetched = Date()
        if month != nil { loadLater() }
        if Pref.bool("useSystemCalendar") { loadEvents() } else { events = []; onChange?() }
        guard Pref.bool("useTickTick") else { tasks = []; later = []; onChange?(); return }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.TickTick.task.mac").isEmpty else {
            error = T("滴答清单没有在运行", "TickTick isn't running"); fetched = .distantPast; return
        }
        loading = true
        Task {
            defer { loading = false; if !on { tasks = [] }; onChange?() }
            do {
                let raw = try await Script.run("tell application id \"com.TickTick.task.mac\" to get next7days tasks")
                var seen = Set<String>()
                tasks = Self.parse(raw).filter { seen.insert($0.id).inserted }
                error = nil
            } catch let e as Script.Failure {
                error = e.message.contains("-1743") ? T("请在 系统设置 › 隐私与安全性 › 自动化 里允许 \(appTitle) 读取滴答清单", "Allow \(appTitle) to control TickTick in System Settings › Privacy & Security › Automation") : T("读取滴答清单失败", "Couldn't read TickTick")
            } catch { self.error = T("读取滴答清单失败", "Couldn't read TickTick") }
        }
    }

    nonisolated static func parse(_ json: String) -> [DayItem] {
        guard let groups = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]] else { return [] }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
        let cal = Calendar.current, today = cal.startOfDay(for: Date())
        return groups.flatMap { $0["tasks"] as? [[String: Any]] ?? ($0["title"] != nil ? [$0] : []) }.compactMap { t in
            guard (t["status"] as? Int ?? 0) == 0, let id = t["id"] as? String, let title = t["title"] as? String,
                  let s = (t["startDate"] as? String ?? t["dueDate"] as? String).flatMap(f.date) else { return nil }
            let allDay = t["isAllDay"] as? Bool ?? false
            // 全天任务的时间是「任务时区的零点」，换算成本地的同一天，避免跨时区差一天
            func local(_ d: Date) -> Date {
                guard allDay, let tz = (t["timeZone"] as? String).flatMap(TimeZone.init(identifier:)) else { return d }
                var c = Calendar(identifier: .gregorian); c.timeZone = tz
                return cal.date(from: c.dateComponents([.year, .month, .day], from: d)) ?? d
            }
            let start = local(s), first = cal.startOfDay(for: start)
            var last = first, until: Date?
            if let due = (t["dueDate"] as? String).flatMap(f.date).map(local), due > start { last = cal.startOfDay(for: due.addingTimeInterval(-1)); until = due }
            return DayItem(id: id, title: title.isEmpty ? T("（无标题）", "(Untitled)") : title, start: start, days: first...max(first, last), allDay: allDay,
                           kind: .task(priority: t["priority"] as? Int ?? 0), overdue: max(first, last) < today, end: allDay ? nil : until)
        }
    }

    func complete(_ i: DayItem) {
        guard !toggling.contains(i.id) else { return }
        toggling.insert(i.id)
        Task {
            defer { toggling.remove(i.id) }
            do {
                _ = try await Script.run("on run argv\ntell application id \"com.TickTick.task.mac\" to toggle task (item 1 of argv)\nend run", [i.id])
                tasks.removeAll { $0.id == i.id }; later.removeAll { $0.id == i.id }; onChange?()
            } catch { self.error = T("没能完成这个任务", "Couldn't complete this task") }
        }
    }

    // MARK: 系统日历

    func connectSystem() {
        Task {
            let ok = (try? await ek.requestFullAccessToEvents()) ?? false
            Pref.d.set(ok, forKey: "useSystemCalendar")
            if ok { refresh() } else { error = T("请在 系统设置 › 隐私与安全性 › 日历 里允许 \(appTitle)", "Allow \(appTitle) in System Settings › Privacy & Security › Calendars") }
        }
    }

    private func loadEvents() {
        guard !Pref.demo, EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return }
        let ek = ek, days = month.map(Self.grid) ?? []
        Task {   // 查询放到后台，不占用界面
            events = await Task.detached {
                let cal = Calendar.current, now = cal.startOfDay(for: Date()), s = min(days.first ?? now, cal.date(byAdding: .day, value: -3, to: now)!), e = max(days.last.map { cal.date(byAdding: .day, value: 1, to: $0)! } ?? now, cal.date(byAdding: .day, value: 7, to: now)!)
                return ek.events(matching: ek.predicateForEvents(withStart: s, end: e, calendars: nil)).compactMap { v -> DayItem? in
                    if v.status == .canceled || v.attendees?.first(where: \.isCurrentUser)?.participantStatus == .declined { return nil }
                    let a = cal.startOfDay(for: v.startDate), b = cal.startOfDay(for: max(v.startDate, v.endDate.addingTimeInterval(-1)))
                    return DayItem(id: (v.eventIdentifier ?? v.title ?? "") + "\(v.startDate.timeIntervalSince1970)", title: v.title ?? "", start: v.startDate,
                                   days: a...max(a, b), allDay: v.isAllDay, kind: .event(color: v.calendar?.color ?? .systemBlue), end: v.endDate)
                }
            }.value
            if !on { events = [] }
            onChange?()
        }
    }
    func debugSet(_ t: [DayItem]) { tasks = t; fetched = .distantFuture; laterFetched = .distantFuture; onChange?() }

    func items(on day: Date) -> [DayItem] {
        let isToday = Calendar.current.isDateInToday(day)
        return merged.filter { $0.days.contains(day) || (isToday && $0.overdue) }
            .sorted { ($0.overdue ? 0 : 1, $0.allDay ? 0 : 1, $0.start) < ($1.overdue ? 0 : 1, $1.allDay ? 0 : 1, $1.start) }
    }
}

struct PillButton: ButtonStyle {
    var prominent = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 12, weight: .medium)).foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(prominent ? Color.accentColor : Color.white.opacity(0.14))).opacity(c.isPressed ? 0.6 : 1).contentShape(Capsule())
    }
}
