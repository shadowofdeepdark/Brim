import AppKit
import SwiftUI
import CoreWLAN
import IOKit.ps
import IOKit.pwr_mgt
import Network

/// 电量、蓝牙、网络和「不黑屏」。电量和网络等系统通知，蓝牙只在展开时读一次，都不轮询
@MainActor final class SystemStatus: ObservableObject {
    struct Battery: Equatable {
        var percent: Int, plugged: Bool, charging: Bool
/// 空心电池，数字写在里面；接着电源时数字前多一个小闪电
        func image(_ tint: NSColor) -> NSImage {
            let color: NSColor = low ? .systemRed : tint, h: CGFloat = 14
            let t = NSAttributedString(string: "\(percent)", attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .bold), .foregroundColor: color])
            let bolt = plugged ? NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 7, weight: .bold).applying(.init(paletteColors: [color]))) : nil
            let tw = t.size().width, bw = bolt.map { $0.size.width + 0.5 } ?? 0, body = max(24, (tw + bw + 8).rounded(.up))
            return NSImage(size: NSSize(width: body + 3, height: h), flipped: false) { _ in
                color.withAlphaComponent(color.alphaComponent * 0.75).set()
                let p = NSBezierPath(roundedRect: NSRect(x: 0.6, y: 0.6, width: body - 1.2, height: h - 1.2), xRadius: 4, yRadius: 4); p.lineWidth = 1.2; p.stroke()
                NSBezierPath(roundedRect: NSRect(x: body + 0.8, y: h / 2 - 2.2, width: 1.7, height: 4.4), xRadius: 0.8, yRadius: 0.8).fill()
                let x = (body - tw - bw) / 2
                if let bolt { bolt.draw(in: NSRect(x: x, y: (h - bolt.size.height) / 2, width: bolt.size.width, height: bolt.size.height)) }
                t.draw(at: NSPoint(x: x + bw, y: (h - t.size().height) / 2))
                return true
            }
        }
        var low: Bool { percent <= 20 && !plugged }
        var note: String { charging ? T("正在充电", "charging") : plugged ? T("已接电源，未在充电", "plugged in, not charging") : T("使用电池", "on battery") }
    }
    struct Device: Equatable { var name: String, kind: String, level: String?
        var symbol: String {
            switch kind {
            case "Headphones", "Headset": name.contains("AirPods Pro") ? "airpodspro" : name.contains("AirPods") ? "airpods" : "headphones"
            case "Speaker": "hifispeaker.fill"
            case "Mouse": "computermouse.fill"
            case "Keyboard": "keyboard.fill"
            case "Gamepad": "gamecontroller.fill"
            default: "dot.radiowaves.left.and.right"
            }
        }
    }
    @Published private(set) var battery: Battery?
    @Published private(set) var devices: [Device] = []
    @Published private(set) var netProblem: String?
    @Published private(set) var awake = false
    private var online = true, onWiFi = false
    private var assertion: IOPMAssertionID = 0
    private var reading = false, lastRead = Date.distantPast
    private let monitor = NWPathMonitor()
    private var source: CFRunLoopSource?
    private var frozen = false

    func start() {
        readBattery()
        source = IOPSNotificationCreateRunLoopSource({ _ in MainActor.assumeIsolated { AppServices.shared.system.readBattery() } }, nil)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        monitor.pathUpdateHandler = { p in
            let ok = p.status == .satisfied, wifi = p.usesInterfaceType(.wifi)
            DispatchQueue.main.async { MainActor.assumeIsolated { let s = AppServices.shared.system; s.online = ok; s.onWiFi = wifi; s.readNetwork() } }
        }
        monitor.start(queue: .global(qos: .utility))
    }

    /// 展开时调用
    func refresh() { readNetwork(); readDevices() }

    private func readBattery() {
        guard !frozen, let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return }
        var b: Battery?
        for s in list {
            guard let d = IOPSGetPowerSourceDescription(blob, s)?.takeUnretainedValue() as? [String: Any], d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = d[kIOPSCurrentCapacityKey] as? Int, let top = d[kIOPSMaxCapacityKey] as? Int, top > 0 else { continue }
            b = Battery(percent: now * 100 / top, plugged: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue, charging: d[kIOPSIsChargingKey] as? Bool ?? false)
        }
        guard b != battery else { return }
        battery = b
        if Pref.bool("batteryOnNotch") { AppServices.shared.updateWings() }
    }

    private func readNetwork() {
        guard !Pref.demo, !frozen else { return }
        var p: String?
        if !online {
            let w = CWWiFiClient.shared().interface()
            p = w?.powerOn() == false ? T("WiFi 已关闭", "Wi-Fi is off") : w?.wlanChannel() == nil ? T("没有连上 WiFi", "Not connected to Wi-Fi") : T("WiFi 已连上，但没有网络", "Connected to Wi-Fi, but no internet")
        } else if onWiFi, let r = CWWiFiClient.shared().interface()?.rssiValue(), r != 0, r < -78 { p = T("WiFi 信号弱", "Weak Wi-Fi signal") }
        if p != netProblem { netProblem = p }
    }

    /// 由系统自带的 system_profiler 读取，不需要给本软件蓝牙权限
    private func readDevices() {
        guard !Pref.demo, !frozen, !reading, Date().timeIntervalSince(lastRead) > 10 else { return }
        reading = true
        DispatchQueue.global(qos: .utility).async {
            let p = Process(), o = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler"); p.arguments = ["SPBluetoothDataType", "-json"]
            p.standardOutput = o; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
            var d = Data()
            if (try? p.run()) != nil { d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit() }
            let r = SystemStatus.parse(d)
            DispatchQueue.main.async { MainActor.assumeIsolated { let s = AppServices.shared.system; s.reading = false; s.lastRead = Date(); if let r, r != s.devices { s.devices = r } } }
        }
    }
    nonisolated static func parse(_ d: Data) -> [Device]? {
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let a = j["SPBluetoothDataType"] as? [[String: Any]] else { return nil }
        return a.flatMap { $0["device_connected"] as? [[String: Any]] ?? [] }.flatMap { $0 }.compactMap { name, v in
            // 手机、手表这类只有地址的是系统自己的连接，不算用户连上的设备
            guard let v = v as? [String: Any], let kind = v["device_minorType"] as? String else { return nil }
            let l = v["device_batteryLevelLeft"] as? String, r = v["device_batteryLevelRight"] as? String
            let level = v["device_batteryLevelMain"] as? String ?? (l != nil || r != nil ? [l.map { T("左 \($0)", "L \($0)") }, r.map { T("右 \($0)", "R \($0)") }].compactMap { $0 }.joined(separator: "  ") : nil)
            return Device(name: name, kind: kind, level: level)
        }.sorted { ($0.kind.hasPrefix("Head") ? 0 : 1, $0.name) < ($1.kind.hasPrefix("Head") ? 0 : 1, $1.name) }
    }

    /// 只挡住闲置黑屏；合上盖子、手动睡眠照常。软件退出时系统自动取消
    func setAwake(_ on: Bool) {
        guard on != awake else { return }
        if on {
            guard IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "\(appTitle) keep display awake" as CFString, &assertion) == kIOReturnSuccess else { NSSound.beep(); return }
        } else { IOPMAssertionRelease(assertion); assertion = 0 }
        awake = on
    }

    static func open(_ pane: String) { if let u = URL(string: "x-apple.systempreferences:" + pane) { NSWorkspace.shared.open(u) } }
    func debugSet(_ b: Battery?, _ d: [Device], _ n: String?) { frozen = true; battery = b; devices = d; netProblem = n; AppServices.shared.updateWings() }
}

/// 展开后刘海右侧：电量常驻；连了蓝牙设备、网络有问题时才多出图标
struct StatusChips: View {
    @ObservedObject var system: SystemStatus
    let close: () -> Void
    @AppStorage("batteryOnNotch") private var on = false
    var body: some View {
        HStack(spacing: 4) {
            if let b = system.battery {
                // 和旁边的图标同一套：平时灰色，放到刘海上以后变亮并带底色
                Button { on.toggle(); Haptic.tap(.levelChange); AppServices.shared.updateWings() } label: {
                    Image(nsImage: b.image(NSColor(white: 1, alpha: on ? 1 : 0.55))).padding(.horizontal, 5).frame(height: 24)
                        .background(Capsule().fill(Color.white.opacity(on ? 0.16 : 0))).contentShape(Rectangle())
                }.buttonStyle(.plain).help(T("\(b.percent)%，\(b.note)。\(on ? "点一下取消在刘海显示" : "点一下，收起后也显示")", "\(b.percent)%, \(b.note). \(on ? "Click to stop showing it by the notch" : "Click to keep it by the notch when collapsed")")).accessibilityLabel(T("电量 \(b.percent)%，\(on ? "取消在刘海显示" : "在刘海显示")", "Battery \(b.percent)%, \(on ? "stop showing by the notch" : "show by the notch")"))
            }
            if let d = system.devices.first {
                chip(d.symbol, .dim, system.devices.map { $0.name + ($0.level.map { "  \($0)" } ?? "") }.joined(separator: "\n"), "com.apple.BluetoothSettings")
            }
            if let p = system.netProblem { chip(p.contains(T("弱", "Weak")) ? "wifi.exclamationmark" : "wifi.slash", .orange, p, "com.apple.wifi-settings-extension") }
        }.fixedSize()
    }
    private func chip(_ sym: String, _ c: Color, _ t: String, _ pane: String) -> some View {
        Button { close(); SystemStatus.open(pane) } label: { Image(systemName: sym).font(.system(size: 12, weight: .semibold)).foregroundStyle(c).frame(width: 20, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(t + T("\n点一下打开系统设置", "\nClick to open System Settings")).accessibilityLabel(t)
    }
}

struct AwakeButton: View {
    @ObservedObject var system: SystemStatus
    var body: some View {
        Button { system.setAwake(!system.awake); Haptic.tap(.levelChange) } label: {
            Image(systemName: system.awake ? "cup.and.saucer.fill" : "cup.and.saucer").font(.system(size: 12, weight: .semibold)).frame(width: 26, height: 24)
                .background(Capsule().fill(system.awake ? Color.orange.opacity(0.25) : .clear)).foregroundStyle(system.awake ? .orange : Color.dim).contentShape(Rectangle())
        }.buttonStyle(.plain).help(system.awake ? T("正在保持屏幕常亮，点一下恢复", "Keeping the screen awake. Click to stop.") : T("暂时不黑屏", "Keep Screen Awake")).accessibilityLabel(system.awake ? T("恢复正常黑屏", "Let the screen sleep") : T("暂时不黑屏", "Keep Screen Awake"))
    }
}
