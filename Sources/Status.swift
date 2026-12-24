import AppKit
import SwiftUI

enum Clock {
    private static let week = ["日", "一", "二", "三", "四", "五", "六"]
    private static let weekEN = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"], monthEN = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    static func weekday(_ d: Date) -> String { let k = Calendar.current.component(.weekday, from: d) - 1; return T("周" + week[k], weekEN[k]) }
    /// 日历表头用的单个字
    static func narrow(_ d: Date) -> String { let k = Calendar.current.component(.weekday, from: d) - 1; return T(week[k], String(weekEN[k].prefix(1))) }
    static func monthName(_ m: Int) -> String { monthEN[m - 1] }
    static func monthName(_ d: Date) -> String { monthName(Calendar.current.component(.month, from: d)) }
    static func short(_ d: Date) -> String { let c = Calendar.current.dateComponents([.month, .day], from: d); return T("\(c.month!)/\(c.day!) \(weekday(d))", "\(weekday(d)) \(c.day!) \(monthName(d))") }
    static func long(_ d: Date) -> String { let c = Calendar.current.dateComponents([.month, .day], from: d); return T("\(c.month!)月\(c.day!)日 \(weekday(d))", "\(weekday(d)) \(c.day!) \(monthName(d))") }
    static func time(_ d: Date) -> String { let c = Calendar.current.dateComponents([.hour, .minute], from: d); return String(format: "%d:%02d", c.hour!, c.minute!) }
}

/// 日程快到时的倒计时。关闭只对这一条、这一次生效
@MainActor final class ReminderCenter: ObservableObject {
    @Published private(set) var current: DayItem?
    static let leads = [5, 10, 15, 30, 60]
    private var lead: TimeInterval { TimeInterval(max(1, Pref.d.integer(forKey: "remindLead")) * 60) }
    private func key(_ i: DayItem) -> String { "\(i.id)|\(Int(i.start.timeIntervalSince1970))" }
    private var dismissed: [String] { get { Pref.d.stringArray(forKey: "dismissed") ?? [] } set { Pref.d.set(Array(newValue.suffix(100)), forKey: "dismissed") } }

    func evaluate(_ items: [DayItem], now: Date = Date()) {
        var next: DayItem?
        if Pref.bool("remind") {
            let skip = Set(dismissed)
            next = items.filter { !$0.allDay && $0.start > now.addingTimeInterval(-120) && $0.start <= now.addingTimeInterval(lead) && !skip.contains(key($0)) }
                .min { $0.start < $1.start }
        }
        if next != current { let had = current != nil; current = next; if had != (next != nil) { AppServices.shared.island.contentHeightChanged() } }
    }
    /// 下一次需要亮起来的时刻；在那之前完全不用醒
    func nextWake(_ items: [DayItem], now: Date = Date()) -> Date? {
        guard Pref.bool("remind") else { return nil }
        let skip = Set(dismissed)
        return items.filter { !$0.allDay && !skip.contains(key($0)) }.map { $0.start.addingTimeInterval(-lead) }.filter { $0 > now }.min()
    }
    func dismiss(_ i: DayItem) { dismissed.append(key(i)); AppServices.shared.tick() }

    static func remaining(_ i: DayItem, now: Date = Date()) -> String {
        let m = Int((i.start.timeIntervalSince(now) / 60).rounded(.up))
        return m <= 0 ? T("现在", "now") : m >= 60 ? T("\(m / 60) 小时\(m % 60 == 0 ? "" : " \(m % 60) 分")", "\(m / 60) h\(m % 60 == 0 ? "" : " \(m % 60) min")") : T("\(m) 分钟", "\(m) min")
    }
}

struct ReminderBanner: View {
    @ObservedObject var center: ReminderCenter
    var body: some View {
        if let r = center.current {
            HStack(spacing: 8) {
                Image(systemName: "bell.fill").font(.system(size: 11)).foregroundStyle(.orange)
                Text(r.title).foregroundStyle(.white).lineLimit(1)
                TimelineView(.everyMinute) { c in
                    let t = ReminderCenter.remaining(r, now: c.date)
                    Text(t == T("现在", "now") ? T("现在开始", "Starting now") : T("\(t)后，\(Clock.time(r.start))", "In \(t), at \(Clock.time(r.start))")).foregroundStyle(.orange).fixedSize()
                }
                Spacer(minLength: 8)
                Button(T("不再提醒这条", "Dismiss")) { center.dismiss(r) }.buttonStyle(.plain).foregroundStyle(Color.dim).help(T("只关掉这一条，之后的日程照常提醒", "Dismisses only this one. Later events still count down."))
            }
            .font(.system(size: 12, weight: .medium)).padding(.horizontal, 12).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.14)))
        }
    }
}

/// 点一下，就把时间放到收起后的刘海两侧；再点一下取消
struct ClockChip: View {
    @AppStorage("clockOnNotch") private var on = false
    var body: some View {
        TimelineView(.everyMinute) { c in
            Button { on.toggle(); AppServices.shared.tick() } label: {
                ViewThatFits(in: .horizontal) { face(c.date, 2); face(c.date, 1); face(c.date, 0) }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(on ? T("取消在刘海显示时间", "Stop showing the time by the notch") : T("收起后在刘海显示日期和时间", "Show the date and time by the notch when collapsed")).accessibilityLabel(on ? T("取消在刘海显示时间", "Stop showing the time by the notch") : T("在刘海显示时间", "Show Time by the Notch"))
        }
    }
    /// 位置不够时先省掉标记，再省掉日期
    private func face(_ d: Date, _ detail: Int) -> some View {
        HStack(spacing: 5) {
            if detail > 0 { Text(Clock.short(d)).foregroundStyle(Color.dim) }
            Text(Clock.time(d)).foregroundStyle(.white)
            if detail > 1 { NotchMark(on: on) }
        }.font(.system(size: 12, weight: .semibold)).monospacedDigit().fixedSize().frame(height: 24)
    }
}

/// 「放到刘海上」的统一图标，时间和播放器共用
struct NotchMark: View {
    let on: Bool
    var body: some View { Image(systemName: "rectangle.topthird.inset.filled").font(.system(size: 11, weight: .semibold)).foregroundStyle(on ? Color.accentColor : Color.faint) }
}
