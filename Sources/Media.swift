import AppKit
import SwiftUI
import ImageIO

@MainActor final class MediaCenter: ObservableObject {
    struct Track: Equatable { var title = "", artist = "", album = "", duration = 0.0, bundle = "" }
    /// 系统里每个有内容的播放器各一份；岛上显示的是 current 那一个
    struct Player: Identifiable {
        let id: String                      // 系统登记的软件标识，发命令时用
        var track = Track(), artwork: NSImage?, playing = false
        fileprivate var base = 0.0, stamp = Date(), rate = 1.0, lastTS = -1.0
        var elapsed: Double {
            let e = playing ? base + Date().timeIntervalSince(stamp) * rate : base
            return max(0, track.duration > 0 ? min(e, track.duration) : e)
        }
    }
    private(set) var players: [Player] = []
    private var current: String?, pinned = false, active = ""
    private var player: Player? { players.first { $0.id == current } }
    var others: [Player] { players.filter { $0.id != current } }
    var track: Track? { player?.track }
    var artwork: NSImage? { player?.artwork }
    var playing: Bool { player?.playing ?? false }
    var elapsed: Double { player?.elapsed ?? 0 }

    /// 手动换到另一个播放器，之后就留在它上面
    func show(_ id: String) { objectWillChange.send(); current = id; pinned = true; onChange?() }
    private func edit(_ f: (inout Player) -> Void) { if let i = players.firstIndex(where: { $0.id == current }) { objectWillChange.send(); f(&players[i]) } }

    private var process: Process?
    private var stdin: FileHandle?
    private var buffer = Data()
    private var failures = 0
    var onChange: (() -> Void)?

    private var watching: NSObjectProtocol?
    private func watchQuit() {
        guard watching == nil else { return }
        watching = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let id = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { if let self, let id { self.appQuit(id) } }
        }
    }
    func appQuit(_ bundle: String) {
        guard players.contains(where: { $0.track.bundle == bundle || $0.id == bundle }) else { return }
        objectWillChange.send()
        players.removeAll { $0.track.bundle == bundle || $0.id == bundle }
        choose(started: []); onChange?()
    }

    func start() {
        guard !Pref.demo, process == nil, AppServices.shared.layout.isOn(.player) else { return }
        watchQuit()
        guard let res = Bundle.main.resourcePath else { return }
        let p = Process(), i = Pipe(), o = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [res + "/bridge.pl", res + "/MediaBridge.dylib"]
        p.standardInput = i; p.standardOutput = o; p.standardError = FileHandle.nullDevice
        o.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            Task { @MainActor [weak self] in if let self, self.stdin === i.fileHandleForWriting { self.feed(d) } }
        }
        let began = Date()
        p.terminationHandler = { _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.failures = Date().timeIntervalSince(began) > 60 ? 1 : self.failures + 1
                guard self.failures <= 5 else { return }     // 连续失败就停，不无限重启
                try? await Task.sleep(for: .seconds(2 * self.failures))
                self.buffer.removeAll(); self.process = nil; self.start()
            }
        }
        do { try p.run() } catch { return }
        process = p; stdin = i.fileHandleForWriting
    }

    func stop() { process?.terminationHandler = nil; process?.terminate(); process = nil; stdin = nil }
    /// 功能关掉时：停进程，也不留封面
    func shutdown() { stop(); objectWillChange.send(); players = []; current = nil; pinned = false; active = ""; buffer.removeAll(); onChange?() }

    var dryRun: [String]?      // 测试用：只记录，不真的发给播放器
    func debugPlaying(_ on: Bool) { edit { $0.base = $0.elapsed; $0.stamp = Date(); $0.playing = on }; onChange?() }
    func debugFeed(_ o: [String: Any]) { apply(o) }

    func send(_ cmd: String, _ value: Double? = nil, to id: String? = nil) {
        guard let id = id ?? current else { return }
        let line = [cmd, id, value.map { "\($0)" }].compactMap { $0 }.joined(separator: " ")
        if dryRun != nil { dryRun!.append(line); return }
        guard process?.isRunning == true else { return }
        try? stdin?.write(contentsOf: Data((line + "\n").utf8))
    }

    private var stayPausedUntil = Date.distantPast

    func toggle() { if Pref.demo { return debugPlaying(!playing) }; stayPausedUntil = .distantPast; send("toggle") }

    /// QQ 音乐在暂停时被拖动进度会自己开始播放，这里把它按回暂停
    func seek(_ t: Double) {
        if !playing { stayPausedUntil = Date().addingTimeInterval(1.5) }
        edit { $0.base = t; $0.stamp = Date() }; send("seek", t)
    }

    func debugClear() { objectWillChange.send(); players = []; current = nil }

    private func feed(_ d: Data) {
        buffer.append(d)
        while let nl = buffer.firstIndex(of: 10) {
            let line = buffer.subdata(in: buffer.startIndex..<nl)
            buffer.removeSubrange(buffer.startIndex...nl)
            if let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any] { apply(o) }
        }
        if buffer.isEmpty { buffer = Data() }   // 释放封面用过的缓冲
    }

    private func apply(_ o: [String: Any]) {
        let art = o["artwork"] as? [String: String] ?? [:]
        var started: [String] = [], next: [Player] = []
        for r in o["players"] as? [[String: Any]] ?? [] {
            guard let id = r["bundle"] as? String, let title = r["title"] as? String, !title.isEmpty else { continue }
            let old = players.first { $0.id == id }
            var p = old ?? Player(id: id)
            let track = Track(title: title, artist: r["artist"] as? String ?? "", album: r["album"] as? String ?? "",
                              duration: r["duration"] as? Double ?? 0, bundle: r["parent"] as? String ?? id)
            let now = r["playing"] as? Bool ?? false
            // 播放器已经退出，系统却还留着它的最后一首：不算
            if !now, appURL(track.bundle) != nil, NSRunningApplication.runningApplications(withBundleIdentifier: track.bundle).isEmpty { continue }
            let ts = r["timestamp"] as? Double ?? 0, speed = r["rate"] as? Double ?? 1
            if now, id == current, Date() < stayPausedUntil { stayPausedUntil = .distantPast; send("pause") }
            if ts != p.lastTS || title != p.track.title {
                // 播放器给了新的进度点
                p.lastTS = ts; p.rate = speed > 0 ? speed : 1; p.base = r["elapsed"] as? Double ?? 0
                p.stamp = ts > 0 && now ? Date(timeIntervalSince1970: ts) : Date()
            } else if p.playing != now {
                // 有些播放器（QQ 音乐）暂停/继续时不更新进度点，自己把当前位置接上
                p.base = p.elapsed; p.stamp = Date()
            }
            if now, old?.playing != true { started.append(id) }
            p.playing = now; p.track = track
            if let a = art[id] { p.artwork = Self.thumb(a) }
            next.append(p)
        }
        objectWillChange.send()
        players = next
        let before = active; active = o["active"] as? String ?? ""
        choose(started: started, newActive: active != before ? active : nil)
        onChange?()
    }

    /// 决定显示哪一个：正在看的那个在播放就不抢；它停着时，谁开始播放就显示谁
    private func choose(started: [String], newActive: String? = nil) {
        func first(_ f: (Player) -> Bool) -> String? { players.first(where: f)?.id }
        if player == nil {
            pinned = false
            current = first { $0.id == active && $0.playing } ?? first { $0.playing } ?? first { $0.id == active } ?? players.first?.id
        } else if !playing, let s = started.first(where: { $0 != current }) {
            current = s; pinned = false
        } else if !pinned, let a = newActive, first({ $0.id == a && $0.playing }) != nil {
            current = a
        }
    }

    private static func thumb(_ b64: String) -> NSImage? {
        guard let d = Data(base64Encoded: b64), let s = CGImageSourceCreateWithData(d as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let c = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 200, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
        return NSImage(cgImage: c, size: NSSize(width: c.width, height: c.height))
    }
}

struct PlayerCard: View {
    @ObservedObject var media: MediaCenter
    @ObservedObject var players: AppList
    let close: () -> Void
    @AppStorage("musicOnNotch") private var onNotch = false

    var body: some View {
        if let t = media.track { playing(t) } else { idle }
    }

    /// 没在播放时，这里就是一排播放器的小 Dock
    private var idle: some View {
        VStack(spacing: 10) {
            Text(T("打开播放器", "Open a player")).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.dim)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 10)], spacing: 8) {
                ForEach(players.existing.prefix(8), id: \.self) { p in
                    AppIconButton(path: p, size: 44, list: players) { openApp(URL(fileURLWithPath: p)); close() }
                }
                Button { close(); players.choose() } label: {
                    Image(systemName: "plus").font(.system(size: 14, weight: .medium)).foregroundStyle(Color.dim)
                        .frame(width: 38, height: 38).background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.card)).frame(width: 44, height: 44).padding(.bottom, 5)
                }.buttonStyle(.plain).help(T("添加播放器", "Add a player"))
            }.frame(maxWidth: 230)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func playing(_ t: MediaCenter.Track) -> some View {
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Button { openApp(bundleID: t.bundle); close() } label: { cover(t) }
                    .buttonStyle(.plain).help(T("打开播放器", "Open a player"))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(t.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                        if !media.others.isEmpty { Spacer(minLength: 0); ForEach(media.others.prefix(3)) { switcher($0) } }
                    }
                    if !t.album.isEmpty { Text(t.album).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.dim) }
                    if !t.artist.isEmpty { Text(t.artist).font(.system(size: 12)).foregroundStyle(Color.faint) }
                    Spacer(minLength: 0)
                    HStack(spacing: 6) {
                        control("backward.fill", 13, T("上一首", "Previous")) { media.send("prev") }
                        control(media.playing ? "pause.fill" : "play.fill", 18, media.playing ? T("暂停", "Pause") : T("播放", "Play")) { media.toggle() }
                        control("forward.fill", 13, T("下一首", "Next")) { media.send("next") }
                        ViewThatFits(in: .horizontal) {      // 栏拖得很窄时，先让出右边这两个
                            HStack(spacing: 6) {
                                Spacer(minLength: 0)
                                MenuIcon(symbol: "airplayaudio", help: T("选择播放设备", "Choose output device")) { AudioOutput.menu() }
                                Button { onNotch.toggle(); AppServices.shared.updateWings() } label: { NotchMark(on: onNotch).frame(width: 28, height: 28).contentShape(Rectangle()) }
                                    .buttonStyle(.plain).help(onNotch ? T("取消在刘海显示", "Stop showing by the notch") : T("收起后在刘海显示", "Show by the notch when collapsed")).accessibilityLabel(onNotch ? T("取消在刘海显示播放", "Stop showing playback by the notch") : T("收起后在刘海显示播放", "Show playback by the notch when collapsed"))
                            }
                            Color.clear.frame(width: 0, height: 1)
                        }
                    }
                }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 88)
            if t.duration > 0 {
                // 只有面板开着并且正在播放时，才每秒刷新一次进度
                TimelineView(.periodic(from: .now, by: media.playing ? 1 : 3600)) { _ in
                    SeekBar(value: media.elapsed, total: t.duration) { media.seek($0) }
                }
            }
        }
    }

    /// 另一个播放器：图标加播放状态，点一下就换过去
    private func switcher(_ p: MediaCenter.Player) -> some View {
        Button { Haptic.tap(.levelChange); media.show(p.id) } label: {
            HStack(spacing: 3) {
                if let u = appURL(p.track.bundle) { Image(nsImage: appIcon(u.path, 16)) } else { Image(systemName: "music.note").font(.system(size: 10)) }
                Image(systemName: p.playing ? "waveform" : "pause.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(p.playing ? .green : Color.dim)
            }.padding(.horizontal, 6).frame(height: 22).background(Capsule().fill(Color.white.opacity(0.13))).contentShape(Capsule())
        }.buttonStyle(.plain).fixedSize().padding(.vertical, -3)
            .help(T("切换到：\(p.track.title)", "Switch to: \(p.track.title)")).accessibilityLabel(T("切换到\(p.track.title)，\(p.playing ? "正在播放" : "已暂停")", "Switch to \(p.track.title), \(p.playing ? "playing" : "paused")"))
    }

    private func cover(_ t: MediaCenter.Track) -> some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let a = media.artwork { Image(nsImage: a).resizable().aspectRatio(contentMode: .fill) }
                else { ZStack { Color.card; Image(systemName: "music.note").font(.system(size: 28)).foregroundStyle(Color.faint) } }
            }.frame(width: 88, height: 88).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            if let u = appURL(t.bundle) { Image(nsImage: appIcon(u.path, 22)).offset(x: 5, y: 4) }
        }
    }

    private func control(_ s: String, _ size: CGFloat, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: s).font(.system(size: size)).frame(width: 32, height: 28).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(.white).help(label).accessibilityLabel(label)
    }
}

struct SeekBar: View {
    let value: Double, total: Double
    let seek: (Double) -> Void
    @State private var drag: Double?
    private func fmt(_ s: Double) -> String { let i = Int(s); return i >= 3600 ? String(format: "%d:%02d:%02d", i/3600, i/60%60, i%60) : String(format: "%d:%02d", i/60, i%60) }
    var body: some View {
        let v = drag ?? value
        VStack(spacing: 3) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.18))
                    Capsule().fill(.white).frame(width: max(5, g.size.width * v / total))
                }.frame(height: drag == nil ? 5 : 8).frame(maxHeight: .infinity).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { drag = max(0, min(1, $0.location.x / g.size.width)) * total }
                        .onEnded { _ in if let d = drag { seek(d) }; drag = nil })
            }.frame(height: 12)
            HStack { Text(fmt(v)); Spacer(); Text(fmt(total)) }
                .font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(Color.dim)
        }
    }
}
