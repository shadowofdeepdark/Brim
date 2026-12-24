import AppKit
import SQLite3

/// 简报的资料：用户自己的文献库（判断研究方向）和「邮件」收件箱。都只读
enum Digest {
    struct Mail: Sendable { var id, from, subject, date, body: String; var read, replied, flagged: Bool }

    /// 从文渡的文献库里取分类名和最近收藏的标题，用来判断研究方向
    static func background() -> String {
        let path = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Yipai/library.sqlite").path
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard FileManager.default.fileExists(atPath: path), sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return "" }
        sqlite3_busy_timeout(db, 1500)
        func list(_ q: String) -> [String] {
            var s: OpaquePointer?, r: [String] = []
            defer { sqlite3_finalize(s) }
            guard sqlite3_prepare_v2(db, q, -1, &s, nil) == SQLITE_OK else { return [] }
            while sqlite3_step(s) == SQLITE_ROW { if let c = sqlite3_column_text(s, 0) { r.append(String(cString: c)) } }
            return r
        }
        let folders = list("select c.name || '（' || count(i.paper) || '）' from coll c join incoll i on i.coll=c.id group by c.id order by count(i.paper) desc limit 30")
        let recent = list("select substr(title,1,140) from paper where title<>'' and type in ('journalArticle','book','bookSection','thesis','preprint','conferencePaper') order by added desc limit 70")
        guard !recent.isEmpty else { return "" }
        return "文献库分类（篇数）：" + folders.joined(separator: "、") + "\n最近收藏的文献，新的在前：\n" + recent.map { "- " + $0 }.joined(separator: "\n")
    }

    static var mailRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.mail").isEmpty }

    @MainActor private static var reading: Process?, stopped = false
    /// 停止时不再向「邮件」要东西，免得占着它
    @MainActor static func cancel() { stopped = true; reading?.terminate(); reading = nil }
    private static let track: @Sendable (Process) -> Void = { p in DispatchQueue.main.async { MainActor.assumeIsolated { if stopped { p.terminate() } else { reading = p } } } }

    /// 读过的正文，只放内存，下次生成不用重读
    @MainActor private static var bodies: [String: String] = [:]

    /// 收件箱最近几天的邮件，新的在前。只读属性和正文开头，不改已读状态。
    /// 「邮件」每给一封正文要一秒左右，所以先读标题这些，再分批读正文，到时间就停，剩下的只给标题。
    @MainActor static func mails(days: Int, budget: Double = 30, progress: (Int, Int) -> Void) async throws -> [Mail] {
        stopped = false
        let raw = try await Script.run(headers, ["\(days)"], started: track)
        struct Spot { var mail: Mail, account: String, box: String, index: String }
        var spots: [Spot] = raw.split(separator: "\u{1E}").compactMap { r in
            let f = r.split(separator: "\u{1F}", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 10 else { return nil }
            return Spot(mail: Mail(id: f[3].trimmingCharacters(in: .whitespacesAndNewlines), from: f[4], subject: f[5], date: f[6], body: "", read: f[7] == "true", replied: f[8] == "true", flagged: f[9].hasPrefix("true")), account: f[0], box: f[1], index: f[2])
        }.sorted { $0.mail.date > $1.mail.date }
        spots = Array(spots.prefix(80))
        let ids = Set(spots.map(\.mail.id)); bodies = bodies.filter { ids.contains($0.key) }
        // 已回复的不读正文；人写来的先读，自动发送的放后面
        let robot = try! NSRegularExpression(pattern: "no-?reply|do-?not-?reply|newsletter|notification|mailer|marketing|promo|noreply", options: .caseInsensitive)
        let isRobot = { (m: Mail) in robot.firstMatch(in: m.from, range: NSRange(m.from.startIndex..., in: m.from)) != nil }
        let todo = spots.filter { !$0.mail.replied && bodies[$0.mail.id] == nil }, queue = todo.filter { !isRobot($0.mail) } + todo.filter { isRobot($0.mail) }
        let began = Date()
        for i in stride(from: 0, to: queue.count, by: 4) {
            if Date().timeIntervalSince(began) > budget || stopped { break }
            progress(i, queue.count)
            let batch = queue[i..<min(i + 4, queue.count)]
            guard let r = try? await Script.run(content, batch.flatMap { [$0.account, $0.box, $0.index] }, started: track) else { continue }
            for x in r.split(separator: "\u{1E}") {      // 用邮件自己的编号对上，读的时候来了新邮件也不会错位
                let f = x.split(separator: "\u{1F}", maxSplits: 1, omittingEmptySubsequences: false)
                if f.count == 2 { bodies[f[0].trimmingCharacters(in: .whitespacesAndNewlines)] = String(f[1].split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(600)) }
            }
        }
        return spots.map { var m = $0.mail; m.body = bodies[m.id] ?? ""; return m }
    }

    /// 每个账号的收件箱分开读：统一收件箱是一个账号接一个账号排的，取前几十封会漏掉后面的账号
    private static let headers = """
        on two(n)
        return text -2 thru -1 of ("0" & n)
        end two
        on run argv
        set fs to character id 31
        set rs to character id 30
        set cutoff to (current date) - ((item 1 of argv) as integer) * days
        set out to ""
        with timeout of 90 seconds
        tell application id "com.apple.mail"
        repeat with k from 1 to count of accounts
        set boxName to ""
        set ds to {}
        repeat with n in {"INBOX", "Inbox", "收件箱", "收件匣", "In"}
        try
        set b to mailbox (contents of n) of account k
        get name of b
        try
        set ds to date received of messages 1 thru 15 of b
        on error
        set ds to date received of messages of b
        end try
        set boxName to contents of n
        exit repeat
        end try
        end repeat
        if boxName is not "" and (count of ds) > 0 then
        set b to mailbox boxName of account k
        if (count of ds) = 15 and (item 15 of ds) > cutoff then
        try
        set ds to date received of messages 1 thru 60 of b
        on error
        set ds to date received of messages of b
        end try
        end if
        set c to 0
        repeat with d in ds
        if (contents of d) < cutoff then exit repeat
        set c to c + 1
        end repeat
        if c > 0 then
        set {ids, froms, subs, reads, reps, flags} to {message id, sender, subject, read status, was replied to, flagged status} of messages 1 thru c of b
        repeat with i from 1 to c
        set d to item i of ds
        set stamp to (year of d as text) & "-" & my two((month of d) as integer) & "-" & my two(day of d) & " " & my two(hours of d) & ":" & my two(minutes of d)
        set out to out & k & fs & boxName & fs & i & fs & (item i of ids) & fs & (item i of froms) & fs & (item i of subs) & fs & stamp & fs & (item i of reads) & fs & (item i of reps) & fs & (item i of flags) & rs
        end repeat
        end if
        end if
        end repeat
        end tell
        end timeout
        return out
        end run
        """
    private static let content = """
        on run argv
        set out to ""
        with timeout of 20 seconds
        tell application id "com.apple.mail"
        repeat with j from 1 to (count of argv) by 3
        try
        set m to message ((item (j + 2) of argv) as integer) of mailbox (item (j + 1) of argv) of account ((item j of argv) as integer)
        set t to content of m
        if (length of t) > 900 then set t to text 1 thru 900 of t
        set out to out & (message id of m) & (character id 31) & t & (character id 30)
        end try
        end repeat
        end tell
        end timeout
        return out
        end run
        """
    static func debugScripts() -> [String] { [headers, content] }
}
