import AppKit
import SwiftUI

enum Paths {
    static let support: URL = {
        // 自动测试时用独立的文件夹，不碰真实数据
        let base = Pref.testHome.map { URL(fileURLWithPath: $0).appendingPathComponent("Library/Application Support") }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let u = base.appendingPathComponent("Xiaodao", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    static func dir(_ name: String) -> URL {
        let u = support.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static var tray: URL { dir("Tray") }
    static var templates: URL { dir("Templates") }
    static var askProject: URL { dir("AskProject") }
    static let claudeEvents = support.appendingPathComponent("claude-events", isDirectory: true)
    static let claudeHook = support.appendingPathComponent("claude-hook.sh")
}

enum Pref {
    static let testHome = ProcessInfo.processInfo.environment["XIAODAO_TEST_HOME"]
    static var testing: Bool { testHome != nil }
    /// 演示模式：不读真实的播放、日程和设备，用来截图和录动图
    static let demo = testing && ProcessInfo.processInfo.environment["XIAODAO_DEMO"] == "1"
    static let d = testing ? UserDefaults(suiteName: "local.xiaodao.test")! : UserDefaults.standard
    /// 新安装时 AI、新闻、文渡和简报默认关闭。1.5 以前没有功能开关，升级上来的保持原样，不替用户关掉在用的东西
    @MainActor static func migrate() {
        guard d.integer(forKey: "setup") < 1 else { return }
        if bool("templatesSeeded") {
            if d.data(forKey: "layout") == nil, let e = try? JSONEncoder().encode(LayoutStore.before16) { d.set(e, forKey: "layout") }
            d.set(true, forKey: "newsBrief"); d.set(true, forKey: "newsPapers")
        }
        d.set(1, forKey: "setup")
    }
    static func registerDefaults() {
        d.register(defaults: ["language": "system", "haptics": true, "musicOnNotch": false, "useTickTick": false, "useSystemCalendar": false,
                              "remind": true, "remindLead": 15, "clockOnNotch": false, "batteryOnNotch": false, "musicAnimated": true, "screens": "all", "notchExtra": 1.0, "theme": "black",
                              "askSchedule": true, "askTickTick": true, "newsBrief": false, "newsPapers": false, "newsMail": true, "newsMailDays": 3, "askModel": "claude-sonnet-5-6", "autoPaste": false])
    }
    static func bool(_ k: String) -> Bool { d.bool(forKey: k) }
}

/// 在后台跑一小段 AppleScript。参数走 argv，不拼进脚本文本。
enum Script {
    struct Failure: Error { let message: String }
    static func run(_ source: String, _ args: [String] = [], started: (@Sendable (Process) -> Void)? = nil) async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process(), out = Pipe(), err = Pipe()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                p.arguments = ["-e", source] + args
                p.standardOutput = out; p.standardError = err
                p.standardInput = FileHandle.nullDevice
                do { try p.run() } catch { cont.resume(throwing: error); return }
                started?(p)
                // stderr 只有一两行，先读完 stdout 不会互相堵住
                let o = out.fileHandleForReading.readDataToEndOfFile()
                let e = err.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                if p.terminationStatus == 0 {
                    cont.resume(returning: String(decoding: o, as: UTF8.self).trimmingCharacters(in: .newlines))
                } else {
                    cont.resume(throwing: Failure(message: String(decoding: e, as: UTF8.self).trimmingCharacters(in: .newlines)))
                }
            }
        }
    }
}

let appTitle = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Brim"

enum Haptic {
    static func tap(_ p: NSHapticFeedbackManager.FeedbackPattern = .generic) {
        guard Pref.bool("haptics") else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(p, performanceTime: .now)
    }
}

/// 直接用代码块响应的菜单项
final class BlockItem: NSMenuItem {
    private let block: () -> Void
    init(_ title: String, symbol: String? = nil, image: NSImage? = nil, _ block: @escaping () -> Void) {
        self.block = block
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        if let symbol { self.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        if let image { self.image = image }
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { block() }
}

func appURL(_ bundleID: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

func openApp(_ url: URL) {
    NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, _ in }
}
func openApp(bundleID: String) { if let u = appURL(bundleID) { openApp(u) } }

/// 只保留显示需要的尺寸，避免 1024px 图标常驻内存
private let iconCache: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.countLimit = 80; return c }()
func appIcon(_ path: String, _ size: CGFloat) -> NSImage {
    let key = "\(Int(size))|\(path)" as NSString
    if let i = iconCache.object(forKey: key) { return i }
    let i = drawIcon(path, size); iconCache.setObject(i, forKey: key); return i
}
private func drawIcon(_ path: String, _ size: CGFloat) -> NSImage {
    let src = NSWorkspace.shared.icon(forFile: path)
    let px = Int(size * 2)
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    else { return src }
    rep.size = NSSize(width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    src.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
    NSGraphicsContext.restoreGraphicsState()
    let img = NSImage(size: rep.size); img.addRepresentation(rep)
    return img
}

extension Color {
    static let dim = Color.white.opacity(0.55)
    static let faint = Color.white.opacity(0.32)
    static let card = Color.white.opacity(0.08)
}
