import AppKit
import SwiftUI

enum CalendarMode: String, CaseIterable {
    case week, month, day, list
    var title: String { switch self { case .week: T("周", "Week"); case .month: T("月", "Month"); case .day: T("当天时间线", "Day timeline"); case .list: T("列表", "List") } }
    var symbol: String { switch self { case .week: "calendar.day.timeline.left"; case .month: "calendar"; case .day: "clock"; case .list: "list.bullet" } }
}

/// 周视图里显示哪几天
enum CalendarRange: String, CaseIterable {
    case next7, around7, next3, today
    var title: String { switch self { case .next7: T("未来 7 天", "Next 7 days"); case .around7: T("前 3 天和后 3 天", "3 days either side"); case .next3: T("近 3 天", "Next 3 days"); case .today: T("只看今天", "Today only") } }
    var days: Range<Int> { switch self { case .next7: 0..<7; case .around7: -3..<4; case .next3: 0..<3; case .today: 0..<1 } }
}

struct CalendarCard: View {
    static var debugAdd = false
    @ObservedObject var store: CalendarStore
    let focus: () -> Void
    let close: () -> Void
    @AppStorage("useTickTick") private var tick = false
    @AppStorage("useSystemCalendar") private var sys = false
    @AppStorage("calendarRange") private var range = CalendarRange.next7
    @AppStorage("calendarMode") private var mode = CalendarMode.week
    @State private var day = Calendar.current.startOfDay(for: Date())
    @State private var month = Calendar.current.startOfDay(for: Date())
    @State private var opened = false        // 月视图里点开了某一天
    @State private var adding = false
    private var cal: Calendar { .current }
    private var today: Date { cal.startOfDay(for: Date()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            if !tick && !sys { connect }
            else if adding, mode != .week, !(mode == .month && opened) { AddForm(store: store, day: day, focus: focus) { adding = false } }
            else {
                switch mode {
                case .week: week(range.days.map { cal.date(byAdding: .day, value: $0, to: today)! })
                case .month:
                    if opened { week(monthRow) } else { MonthGrid(store: store, month: month, day: day) { d in withAnimation(.easeOut(duration: 0.18)) { day = d; opened = true } } }
                case .day: Timeline(store: store, day: day, row: row).id(day)
                case .list: agenda
                }
            }
        }
        .onChange(of: range) { day = today }
        .onChange(of: mode, initial: true) { adding = false; opened = false; day = today; month = today; loadMonth(); if Self.debugAdd { adding = true } }
        .onChange(of: month) { loadMonth() }
    }

    private func loadMonth() { store.showMonth(mode == .month ? month : nil) }

    // MARK: 顶上一行

    private var header: some View {
        HStack(spacing: 2) {
            if mode == .month, opened {
                Button { withAnimation(.easeOut(duration: 0.18)) { opened = false; adding = false } } label: {
                    HStack(spacing: 3) { Image(systemName: "chevron.left").font(.system(size: 9, weight: .bold)); Text(T("\(cal.component(.month, from: month))月", "\(Clock.monthName(month))")) }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(T("回到月视图", "Back to month"))
            } else {
                Text(title).contentTransition(.identity)
            }
            Spacer(minLength: 2)
            if mode == .day || (mode == .month && !opened) {
                icon("chevron.left", mode == .day ? T("前一天", "Previous day") : T("上个月", "Previous month")) { step(-1) }
                icon("chevron.right", mode == .day ? T("后一天", "Next day") : T("下个月", "Next month")) { step(1) }
            }
            if tick || sys { icon(adding ? "xmark" : "plus", adding ? T("取消", "Cancel") : T("新增日程", "New event")) { adding.toggle() } }
            MenuIcon(symbol: mode.symbol, help: T("切换视图", "Change view"), size: 20, point: 11) {
                let m = NSMenu()
                for x in CalendarMode.allCases { let i = BlockItem(x.title, symbol: x.symbol) { mode = x }; i.state = x == mode ? .on : .off; m.addItem(i) }
                return m
            }.frame(width: 20, height: 18)
        }.font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.dim).lineLimit(1).frame(height: 18)
    }
    private var title: String {
        switch mode {
        case .month: let c = cal.dateComponents([.year, .month], from: month); return T("\(c.year!)年\(c.month!)月", "\(Clock.monthName(c.month!)) \(String(c.year!))")
        case .list: return T("接下来", "Up next")
        default: return day == today ? T("今天 \(Clock.short(day))", "Today, \(Clock.short(day))") : Clock.long(day)
        }
    }
    private func step(_ n: Int) {
        if mode == .day { day = cal.date(byAdding: .day, value: n, to: day)!; adding = false }
        else { month = cal.date(byAdding: .month, value: n, to: month)! }
    }
    private func icon(_ s: String, _ t: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: s).font(.system(size: 10, weight: .bold)).frame(width: 20, height: 18).contentShape(Rectangle()) }.buttonStyle(.plain).help(t).accessibilityLabel(t)
    }

    // MARK: 一排日期 + 当天列表（周视图，以及月视图点开某一天之后）

    private var monthRow: [Date] { let s = cal.dateInterval(of: .weekOfYear, for: day)!.start; return (0..<7).map { cal.date(byAdding: .day, value: $0, to: s)! } }

    @ViewBuilder private func week(_ days: [Date]) -> some View {
        if days.count > 1 {
            let busy = store.busyDays
            HStack(spacing: 0) {
                ForEach(days, id: \.self) { d in
                    // 第一次点是查看，再点同一天就是新增
                    Button { if d == day { adding.toggle() } else { day = d; adding = false } } label: { cell(d, busy.contains(d) || (d == today && busy.contains(.distantPast))) }
                        .buttonStyle(.plain).help(d == day ? T("再点一下，在这天新增日程", "Click again to add an event on this day") : "")
                }
            }
        }
        if adding { AddForm(store: store, day: day, focus: focus) { adding = false } } else { list(store.items(on: day), empty: day == today ? T("今天没有安排", "Nothing scheduled today") : T("这天没有安排", "Nothing scheduled")) }
    }

    private func cell(_ d: Date, _ busy: Bool) -> some View {
        let on = d == day
        return VStack(spacing: 2) {
            Text(d == today ? T("今天", "Today") : Clock.weekday(d)).font(.system(size: 9, weight: .medium)).foregroundStyle(Color.dim).fixedSize()
            Text("\(cal.component(.day, from: d))").font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(on ? .white : Color.dim)
                .frame(width: 24, height: 24).background(Circle().fill(on ? Color.accentColor : .clear))
            Circle().fill(busy ? Color.accentColor : .clear).frame(width: 4, height: 4)
        }.frame(maxWidth: .infinity).contentShape(Rectangle())
    }

    private var connect: some View {
        VStack(spacing: 8) {
            Button(T("连接滴答清单", "Connect TickTick")) { tick = true; store.refresh() }
            Button(T("连接苹果日历", "Connect Apple Calendar")) { store.connectSystem() }
        }.buttonStyle(PillButton()).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func list(_ items: [DayItem], empty: String) -> some View {
        if items.isEmpty { notice(empty) }
        else { ScrollView(.vertical, showsIndicators: false) { VStack(alignment: .leading, spacing: 5) { ForEach(items) { row($0) } } } }
    }
    private func notice(_ empty: String) -> some View {
        Group {
            if let e = store.error { Text(e).foregroundStyle(.orange) } else { Text(store.loading ? T("正在读取…", "Loading…") : empty).foregroundStyle(Color.dim) }
        }.font(.system(size: 12)).multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: 列表视图

    private var agenda: some View {
        let days = (0..<8).map { cal.date(byAdding: .day, value: $0, to: today)! }.map { ($0, store.items(on: $0)) }.filter { !$0.1.isEmpty }
        return Group {
            if days.isEmpty { notice(T("最近没有安排", "Nothing coming up")) } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(days, id: \.0) { d, items in
                            Text(d == today ? T("今天", "Today") : d == days.first(where: { $0.0 > today })?.0 && cal.isDateInTomorrow(d) ? T("明天", "Tomorrow") : Clock.short(d))
                                .font(.system(size: 10, weight: .semibold)).foregroundStyle(d == today ? Color.accentColor : Color.dim).padding(.top, d == days[0].0 ? 0 : 4)
                            ForEach(items) { row($0) }
                        }
                    }
                }
            }
        }
    }

    private func row(_ i: DayItem) -> some View {
        HStack(spacing: 7) {
            switch i.kind {
            case .task(let p):
                Button { store.complete(i) } label: {
                    Image(systemName: store.toggling.contains(i.id) ? "checkmark.circle.fill" : "circle").font(.system(size: 13))
                        .foregroundStyle(p >= 5 ? .red : p >= 3 ? .orange : p >= 1 ? .blue : Color.dim)
                }.buttonStyle(.plain).help(T("标记完成", "Mark as done")).accessibilityLabel(T("完成 \(i.title)", "Complete \(i.title)"))
            case .event(let c): Capsule().fill(Color(nsColor: c)).frame(width: 3, height: 14).padding(.horizontal, 5)
            }
            Text(i.title).font(.system(size: 12)).foregroundStyle(.white).lineLimit(1)
            Spacer(minLength: 4)
            if i.overdue { Text(T("过期", "Overdue")).font(.system(size: 10)).foregroundStyle(.red.opacity(0.9)) }
            else if !i.allDay { Text(Clock.time(i.start)).font(.system(size: 10)).monospacedDigit().foregroundStyle(Color.dim) }
        }
        .contentShape(Rectangle())
        .onTapGesture { openApp(bundleID: { if case .task = i.kind { return "com.TickTick.task.mac" } else { return "com.apple.iCal" } }()); close() }
    }
}

// MARK: - 月视图

private struct MonthGrid: View {
    @ObservedObject var store: CalendarStore
    let month: Date, day: Date
    let pick: (Date) -> Void
    var body: some View {
        let cal = Calendar.current, today = cal.startOfDay(for: Date()), days = CalendarStore.grid(month), busy = store.busyDays
        VStack(spacing: 0) {
            HStack(spacing: 0) { ForEach(days.prefix(7), id: \.self) { Text(Clock.narrow($0)).font(.system(size: 9, weight: .medium)).foregroundStyle(Color.faint).frame(maxWidth: .infinity) } }.frame(height: 13)
            ForEach(0..<(days.count / 7), id: \.self) { w in
                HStack(spacing: 0) {
                    ForEach(days[(w * 7)..<(w * 7 + 7)], id: \.self) { d in
                        let mine = cal.isDate(d, equalTo: month, toGranularity: .month), now = d == today
                        Button { pick(d) } label: {
                            VStack(spacing: 0) {
                                Text("\(cal.component(.day, from: d))").font(.system(size: 11, weight: now ? .bold : .medium)).monospacedDigit()
                                    .foregroundStyle(now ? .white : mine ? Color.white.opacity(0.8) : Color.white.opacity(0.22)).frame(width: 20, height: 17).background(Capsule().fill(now ? Color.accentColor : .clear))
                                Circle().fill(busy.contains(d) && mine ? Color.accentColor : .clear).frame(width: 3, height: 3).padding(.top, 1)
                            }.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.frame(maxHeight: .infinity)
            }
        }.frame(maxHeight: .infinity)
    }
}

// MARK: - 当天时间线

private struct Timeline<Row: View>: View {
    @ObservedObject var store: CalendarStore
    let day: Date
    let row: (DayItem) -> Row
    private static var hour: CGFloat { 30 }

    struct Block { var item: DayItem, y: CGFloat, h: CGFloat, lane = 0, lanes = 1 }
    /// 时间重叠的并排放
    static func layout(_ items: [DayItem], _ day: Date) -> [Block] {
        var out: [Block] = [], group: [Int] = [], ends: [CGFloat] = []
        func flush() { for g in group { out[g].lanes = ends.count }; group = []; ends = [] }
        for i in items.sorted(by: { $0.start < $1.start }) {
            let a = max(0, i.start.timeIntervalSince(day) / 3600), b = min(24, max(a + 0.5, (i.end ?? i.start).timeIntervalSince(day) / 3600))
            let y = CGFloat(a) * hour, bottom = max(y + 17, CGFloat(b) * hour)
            if let m = ends.max(), y >= m { flush() }
            let lane = ends.firstIndex { $0 <= y } ?? ends.count
            if lane == ends.count { ends.append(bottom) } else { ends[lane] = bottom }
            group.append(out.count); out.append(Block(item: i, y: y, h: bottom - y, lane: lane))
        }
        flush(); return out
    }

    var body: some View {
        let items = store.items(on: day), whole = items.filter { $0.allDay || $0.overdue }
        let timed = items.filter { !$0.allDay && !$0.overdue }, blocks = Self.layout(timed, day), isToday = Calendar.current.isDateInToday(day)
        VStack(spacing: 5) {
            if !whole.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(whole) { i in
                            Text(i.title).font(.system(size: 10, weight: .medium)).foregroundStyle(i.overdue ? Color.red.opacity(0.95) : .white).lineLimit(1).frame(maxWidth: 110)
                                .fixedSize().padding(.horizontal, 7).frame(height: 17).background(Capsule().fill(color(i).opacity(0.25))).help(i.overdue ? T("过期：\(i.title)", "Overdue: \(i.title)") : T("全天：\(i.title)", "All day: \(i.title)"))
                        }
                    }
                }
            }
            ScrollViewReader { p in
                ScrollView(.vertical, showsIndicators: false) {
                    ZStack(alignment: .topLeading) {
                        VStack(spacing: 0) {
                            ForEach(0..<24, id: \.self) { h in
                                HStack(alignment: .top, spacing: 6) {
                                    Text("\(h):00").font(.system(size: 9)).monospacedDigit().foregroundStyle(Color.faint).frame(width: 28, alignment: .trailing).offset(y: -5)
                                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                                }.frame(height: Self.hour, alignment: .top).id(h)
                            }
                        }
                        GeometryReader { g in
                            let w = g.size.width - 36
                            ForEach(blocks, id: \.item.id) { b in
                                let lw = w / CGFloat(b.lanes)
                                HStack(alignment: .top, spacing: 4) {
                                    Text(b.item.title).foregroundStyle(.white).lineLimit(b.h > 32 ? 2 : 1)
                                    Spacer(minLength: 0)
                                    if b.lanes == 1 { Text(span(b.item)).foregroundStyle(.white.opacity(0.6)).monospacedDigit().fixedSize() }
                                }.font(.system(size: 10.5, weight: .medium)).padding(.horizontal, 6).padding(.top, 2).frame(width: lw - 2, height: b.h - 1, alignment: .topLeading)
                                    .background(RoundedRectangle(cornerRadius: 5).fill(color(b.item).opacity(0.38))).help("\(b.item.title)  \(span(b.item))")
                                    .offset(x: 36 + lw * CGFloat(b.lane), y: b.y)
                            }
                            if isToday {
                                TimelineView(.everyMinute) { c in
                                    HStack(spacing: 0) { Circle().fill(.red).frame(width: 5, height: 5); Rectangle().fill(.red).frame(height: 1) }.frame(width: w + 3)
                                        .offset(x: 33, y: CGFloat(c.date.timeIntervalSince(day) / 3600) * Self.hour - 2.5)
                                }
                            }
                        }
                    }.padding(.top, 6)
                }
                .onAppear {
                    let c = Calendar.current.component(.hour, from: isToday ? Date() : timed.first?.start ?? day.addingTimeInterval(9 * 3600))
                    p.scrollTo(max(0, c - 1), anchor: .top)
                }
            }
        }
    }
    private func span(_ i: DayItem) -> String { Clock.time(i.start) + (i.end.map { $0 > i.start ? "–" + Clock.time($0) : "" } ?? "") }
    private func color(_ i: DayItem) -> Color {
        switch i.kind { case .event(let c): Color(nsColor: c); case .task(let p): i.overdue ? .red : p >= 5 ? .red : p >= 3 ? .orange : .blue }
    }
}

// MARK: - 新增日程

struct AddForm: View {
    @ObservedObject var store: CalendarStore
    let day: Date
    let focus: () -> Void
    let done: () -> Void
    @AppStorage("useTickTick") private var tick = false
    @AppStorage("useSystemCalendar") private var sys = false
    @AppStorage("addTarget") private var target = "ticktick"
    @State private var allDay = false
    @State private var time = Date()
    @State private var minutes = 60
    @State private var problem: String?
    @State private var saving = false
    @FocusState private var typing: Bool
    private var toTick: Bool { tick && (target == "ticktick" || !sys) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            TextField("", text: $store.draft, prompt: Text(T("\(Clock.short(day)) 做什么", "What's on \(Clock.short(day))?")).foregroundStyle(Color.faint)).textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(.white).focused($typing)
                .padding(.horizontal, 9).frame(height: 27).background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.card)).onSubmit(save)
            HStack(spacing: 6) {
                Button { allDay.toggle() } label: { Text(T("全天", "All day")).pill(allDay) }.buttonStyle(.plain)
                if !allDay {
                    DatePicker("", selection: $time, displayedComponents: .hourAndMinute).datePickerStyle(.field).labelsHidden().fixedSize()
                    if !toTick {
                        Button { minutes = [30: 60, 60: 90, 90: 120, 120: 30][minutes] ?? 60 } label: { Text(minutes < 60 ? T("30 分", "30 min") : T("\(minutes % 60 == 0 ? "\(minutes / 60)" : "1.5") 小时", "\(minutes % 60 == 0 ? "\(minutes / 60)" : "1.5") h")).pill(false) }.buttonStyle(.plain).help(T("时长，点一下切换", "Duration. Click to change."))
                    }
                }
                Spacer(minLength: 0)
            }.frame(height: 22)
            HStack(spacing: 6) {
                if tick, sys { Button { target = toTick ? "apple" : "ticktick" } label: { Label(toTick ? T("滴答清单", "TickTick") : T("苹果日历", "Apple Calendar"), systemImage: "arrow.left.arrow.right").labelStyle(.titleAndIcon).pill(false) }.buttonStyle(.plain).help(T("点一下切换存到哪里", "Click to change where it's saved")) }
                Spacer(minLength: 0)
                Button(saving ? T("正在添加", "Adding") : T("添加", "Add"), action: save).buttonStyle(PillButton(prominent: true)).disabled(saving || store.draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let problem { Text(problem).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(2) }
            Spacer(minLength: 0)
        }
        .onAppear {
            // 默认下一个整点；其他日子默认早上 9 点
            let c = Calendar.current, h = c.isDateInToday(day) ? min(23, c.component(.hour, from: Date()) + 1) : 9
            time = c.date(bySettingHour: h, minute: 0, second: 0, of: day) ?? day
            focus(); DispatchQueue.main.async { typing = true }
        }
    }
    private func save() {
        let t = store.draft.trimmingCharacters(in: .whitespaces); guard !t.isEmpty, !saving else { return }
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        let start = allDay ? day : Calendar.current.date(bySettingHour: c.hour!, minute: c.minute!, second: 0, of: day) ?? day
        saving = true; problem = nil
        Task {
            problem = await store.add(t, start: start, allDay: allDay, minutes: minutes, tickTick: toTick); saving = false
            if problem == nil { store.draft = ""; Haptic.tap(.levelChange); done() }
        }
    }
}

private extension View {
    func pill(_ on: Bool) -> some View {
        font(.system(size: 11, weight: .medium)).foregroundStyle(on ? .white : Color.white.opacity(0.75)).lineLimit(1).padding(.horizontal, 9).frame(height: 22)
            .background(Capsule().fill(on ? Color.accentColor : Color.white.opacity(0.12))).contentShape(Capsule())
    }
}
