import AppKit
import SwiftUI
import CoreAudio

// MARK: - 播放设备

enum AudioOutput {
    struct Device: Equatable { let id: AudioObjectID, name: String, transport: UInt32
        var symbol: String {
            switch transport {
            case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: "headphones"
            case kAudioDeviceTransportTypeAirPlay: "airplayaudio"
            case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: "display"
            case kAudioDeviceTransportTypeBuiltIn: "laptopcomputer"
            default: "hifispeaker"
            }
        }
    }
    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static func number(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32 {
        var a = address(s, scope), v: UInt32 = 0, n = UInt32(4)
        return AudioObjectGetPropertyData(o, &a, 0, nil, &n, &v) == noErr ? v : 0
    }
    private static func name(_ o: AudioObjectID) -> String {
        var a = address(kAudioObjectPropertyName), n = UInt32(MemoryLayout<CFString?>.size), v: Unmanaged<CFString>?
        return AudioObjectGetPropertyData(o, &a, 0, nil, &n, &v) == noErr ? (v?.takeRetainedValue() as String? ?? "") : ""
    }
    static var current: AudioObjectID { number(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice) }
    static func devices() -> [Device] {
        var a = address(kAudioHardwarePropertyDevices), n: UInt32 = 0
        let sys = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &n) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(n) / 4)
        guard AudioObjectGetPropertyData(sys, &a, 0, nil, &n, &ids) == noErr else { return [] }
        return ids.filter { number($0, kAudioDevicePropertyDeviceCanBeDefaultDevice, kAudioDevicePropertyScopeOutput) == 1 && number($0, kAudioDevicePropertyIsHidden) == 0 }
            .map { Device(id: $0, name: name($0), transport: number($0, kAudioDevicePropertyTransportType)) }
    }
    @discardableResult static func select(_ id: AudioObjectID) -> Bool {
        var a = address(kAudioHardwarePropertyDefaultOutputDevice), v = id
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, 4, &v) == noErr
    }
    static func menu() -> NSMenu {
        let m = NSMenu(), now = current
        for d in devices() {
            let i = BlockItem(d.name, symbol: d.symbol) { select(d.id) }
            i.state = d.id == now ? .on : .off; m.addItem(i)
        }
        m.addItem(.separator())
        // 系统不向第三方开放 AirPlay 接收设备列表，只能带用户去声音设置里选
        m.addItem(BlockItem(T("选择 AirPlay 设备…", "Choose AirPlay Device…"), symbol: "airplayaudio") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension")!) })
        return m
    }
}

/// 点一下弹出原生菜单的图标按钮
struct MenuIcon: NSViewRepresentable {
    let symbol: String, help: String
    var size: CGFloat = 28, point: CGFloat = 13
    let menu: () -> NSMenu
    func makeNSView(context: Context) -> B { B() }
    func updateNSView(_ v: B, context: Context) {
        v.make = menu; v.toolTip = help
        v.image = NSImage(systemSymbolName: symbol, accessibilityDescription: help)?.withSymbolConfiguration(.init(pointSize: point, weight: .medium).applying(.init(paletteColors: [NSColor(white: 1, alpha: 0.6)])))
    }
    func sizeThatFits(_ p: ProposedViewSize, nsView: B, context: Context) -> CGSize? { CGSize(width: size, height: size) }
    final class B: NSButton {
        var make: (() -> NSMenu)?
        init() { super.init(frame: .zero); isBordered = false; target = self; action = #selector(pop) }
        required init?(coder: NSCoder) { fatalError() }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        @objc func pop() { make?().popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.maxY + 4), in: self) }
    }
}

// MARK: - 隔空投送

@MainActor enum AirDrop {
    static func send(_ urls: [URL]) {
        guard !urls.isEmpty, let s = NSSharingService(named: .sendViaAirDrop), s.canPerform(withItems: urls) else { NSSound.beep(); return }
        NSApp.activate()
        s.perform(withItems: urls)
    }
}

/// 拖着文件时显示的左右两格
struct DropZones: View {
    @EnvironmentObject var model: IslandModel
    var body: some View {
        HStack(spacing: 14) {
            if model.dropHasFiles { zone(T("隔空投送", "AirDrop"), "dot.radiowaves.left.and.right", .blue, on: model.dropSide == .airdrop) }
            if AppServices.shared.layout.isOn(.tray) { zone(T("放进托盘", "Keep in Tray"), "tray.and.arrow.down.fill", .accentColor, on: model.dropSide == .tray) }
        }
    }
    private func zone(_ t: String, _ sym: String, _ c: Color, on: Bool) -> some View {
        VStack(spacing: 10) {
            Image(systemName: sym).font(.system(size: 28, weight: .medium))
            Text(t).font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(on ? .white : Color.dim).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(on ? c.opacity(0.35) : Color.white.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(on ? c : Color.white.opacity(0.2), style: StrokeStyle(lineWidth: 1.5, dash: on ? [] : [7, 6])))
        .animation(.easeOut(duration: 0.12), value: on)
    }
}

// MARK: - 常用文本

struct Snippet: Codable, Identifiable, Equatable { var id = UUID(); var text: String }

@MainActor final class SnippetStore: ObservableObject {
    @Published var items: [Snippet] = [] { didSet { if let d = try? JSONEncoder().encode(items) { try? d.write(to: file, options: .atomic) } } }
    private let file = Paths.support.appendingPathComponent("snippets.json")
    init() { if let d = try? Data(contentsOf: file), let a = try? JSONDecoder().decode([Snippet].self, from: d) { items = a } }
    func add(_ t: String) {
        let t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty, !items.contains(where: { $0.text == t }) { items.append(Snippet(text: t)) }
    }
    func update(_ id: UUID, _ t: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { add(t); return }
        if t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { items.remove(at: i) } else { items[i].text = t }
    }
    func shift(_ s: Snippet, _ n: Int) { if let i = items.firstIndex(of: s), items.indices.contains(i + n) { items.swapAt(i, i + n) } }
    static func copy(_ t: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(t, forType: .string) }
}

struct SnippetsCard: View {
    @ObservedObject var store: SnippetStore
    @EnvironmentObject var model: IslandModel
    let focus: () -> Void
    let close: () -> Void
    @State private var copied: UUID?
    @State private var editing: UUID?
    @State private var draft = ""
    @FocusState private var typing: Bool

    var body: some View {
        if editing != nil { editor } else { grid }
    }

    private var grid: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                ForEach(store.items) { card($0) }
                HStack(spacing: 8) {
                    add("square.and.pencil", T("新写一条", "New snippet")) { begin(UUID(), "") }
                    add("doc.on.clipboard", T("把刚复制的文字存下来", "Save the text you just copied")) { store.add(NSPasteboard.general.string(forType: .string) ?? "") }
                }
            }
        }
        .overlay { if store.items.isEmpty { Text(T("存几段常用文字，点一下就复制", "Save text you use often, then click to copy it")).font(.system(size: 12)).foregroundStyle(Color.faint).allowsHitTesting(false) } }
    }

    private func card(_ s: Snippet) -> some View {
        let done = copied == s.id
        return Button {
            SnippetStore.copy(s.text); Haptic.tap(.levelChange); copied = s.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { if copied == s.id { copied = nil; if !model.pinned { close() } } }
        } label: {
            Text(s.text).font(.system(size: 12)).lineLimit(2).multilineTextAlignment(.leading).foregroundStyle(.white).opacity(done ? 0.15 : 1)
                .frame(maxWidth: .infinity, minHeight: 32, maxHeight: 32, alignment: .topLeading).padding(.horizontal, 10).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(done ? 0.16 : 0.08)))
                .overlay { if done { Label(T("已复制", "Copied"), systemImage: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(String(s.text.prefix(300)))
        .contextMenu {
            Button(T("编辑", "Edit")) { begin(s.id, s.text) }
            Button(T("前移", "Move Earlier")) { store.shift(s, -1) }
            Button(T("后移", "Move Later")) { store.shift(s, 1) }
            Divider()
            Button(T("删除", "Delete")) { store.items.removeAll { $0.id == s.id } }
        }
    }

    private func add(_ sym: String, _ t: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: sym).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.dim).frame(maxWidth: .infinity, minHeight: 48, maxHeight: 48)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white.opacity(0.2), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))).contentShape(Rectangle())
        }.buttonStyle(.plain).help(t).accessibilityLabel(t)
    }

    private func begin(_ id: UUID, _ t: String) { draft = t; editing = id; focus(); DispatchQueue.main.async { typing = true } }

    private var editor: some View {
        VStack(spacing: 8) {
            TextEditor(text: $draft).font(.system(size: 13)).scrollContentBackground(.hidden).foregroundStyle(.white).focused($typing)
                .padding(6).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.card))
            HStack {
                Spacer()
                Button(T("取消", "Cancel")) { editing = nil }.buttonStyle(PillButton())
                Button(T("保存", "Save")) { if let e = editing { store.update(e, draft) }; editing = nil }.buttonStyle(PillButton(prominent: true)).keyboardShortcut(.return, modifiers: .command)
            }
        }
    }
}
