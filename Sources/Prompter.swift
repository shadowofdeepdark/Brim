import AppKit
import SwiftUI

@MainActor final class PrompterStore: ObservableObject {
    @Published var text: String { didSet { try? text.write(to: file, atomically: true, encoding: .utf8) } }
    @Published private(set) var lines: [String] = []
    @Published private(set) var index = 0
    @Published private(set) var playing = false
    @Published var editing: Bool
    /// 每分钟字数；英文一个单词按 1.6 个字算
    @Published var speed: Int { didSet { Pref.d.set(speed, forKey: "prompterSpeed") } }
    @Published var size: CGFloat { didSet { Pref.d.set(Double(size), forKey: "prompterSize"); relayout() } }
    private let file = Paths.support.appendingPathComponent("prompter.txt")
    private var run: Task<Void, Never>?
    var width: CGFloat = 600 { didSet { if width != oldValue { relayout() } } }

    init() {
        let t = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        text = t; editing = t.isEmpty
        speed = Pref.d.object(forKey: "prompterSpeed") as? Int ?? 220
        size = Pref.d.object(forKey: "prompterSize") as? Double ?? 20
    }

    /// 按加粗字体排版成一行一行，这样加粗时不会突然换行
    private func relayout() {
        let done = lines.prefix(index).joined().count
        lines = Self.split(text, size: size, width: width)
        var n = 0, i = 0
        while i < lines.count, n + lines[i].count <= done { n += lines[i].count; i += 1 }
        index = min(i, max(0, lines.count - 1))
        if playing { play() }
    }

    nonisolated static func split(_ text: String, size: CGFloat, width: CGFloat) -> [String] {
        let font = NSFont.systemFont(ofSize: size, weight: .bold)
        return text.components(separatedBy: .newlines).flatMap { p -> [String] in
            guard !p.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
            let a = NSAttributedString(string: p, attributes: [.font: font]), t = CTTypesetterCreateWithAttributedString(a), n = a.length
            var out: [String] = [], s = 0
            while s < n {
                let c = max(1, CTTypesetterSuggestLineBreak(t, s, Double(width)))
                out.append((p as NSString).substring(with: NSRange(location: s, length: min(c, n - s))).trimmingCharacters(in: .whitespaces)); s += c
            }
            return out.filter { !$0.isEmpty }
        }
    }

    nonisolated static func weight(_ l: String) -> Double {
        let cjk = l.unicodeScalars.filter { (0x3040...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value) || (0xAC00...0xD7AF).contains($0.value) }.count
        let words = l.split { !($0.isASCII && ($0.isLetter || $0.isNumber || $0 == "'")) }.count
        return max(1, Double(cjk) + Double(words) * 1.6)
    }
    func duration(_ i: Int) -> Double { lines.indices.contains(i) ? max(0.4, Self.weight(lines[i]) / Double(speed) * 60) : 0 }

    func begin() { index = 0; editing = false; relayout(); play() }
    func edit() { pause(); editing = true }
    func toggle() { playing ? pause() : play() }
    func pause() { run?.cancel(); run = nil; playing = false }
    func jump(_ i: Int) { guard lines.indices.contains(i) else { return }; index = i; if playing { play() } }

    func play() {
        run?.cancel()
        guard !lines.isEmpty else { playing = false; return }
        if index >= lines.count - 1, !playing { index = 0 }
        playing = true
        run = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(self.duration(self.index)))
                if Task.isCancelled { return }
                if self.index + 1 < self.lines.count { self.index += 1 } else { self.playing = false; return }
            }
        }
    }
}

struct PrompterCard: View {
    @ObservedObject var store: PrompterStore
    @EnvironmentObject var model: IslandModel
    let focus: () -> Void
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 8) {
            if store.editing { editor } else { reader; controls }
        }
        .onAppear { model.pinned = true; store.width = min(620, model.width - 130) }   // 打开就固定，不会因为鼠标移开而收起
        .onDisappear { store.pause(); model.pinned = false }
    }

    private var editor: some View {
        VStack(spacing: 8) {
            TextEditor(text: $store.text).font(.system(size: 14)).scrollContentBackground(.hidden).foregroundStyle(.white).focused($typing)
                .padding(6).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.card))
                .overlay { if store.text.isEmpty { Text(T("把讲稿粘贴到这里", "Paste your script here")).font(.system(size: 13)).foregroundStyle(Color.faint).allowsHitTesting(false) } }
            HStack {
                Text(T("约 \(duration)", "About \(duration)")).font(.system(size: 11)).monospacedDigit().foregroundStyle(Color.dim).opacity(store.text.isEmpty ? 0 : 1)
                Spacer()
                speed
                Button(T("开始", "Start")) { typing = false; store.begin() }.buttonStyle(PillButton(prominent: true)).disabled(store.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.onAppear { focus(); DispatchQueue.main.async { typing = true } }
    }

    private var duration: String { let s = Int(PrompterStore.weight(store.text) / Double(store.speed) * 60); return T("\(s / 60) 分 \(s % 60) 秒", "\(s / 60) min \(s % 60) s") }

    private var reader: some View {
        let h = (store.size * 1.5).rounded()
        return GeometryReader { g in
            // 当前行停在上方三分之一处，靠近摄像头；读这一行的时间里匀速滚到下一行
            VStack(spacing: 0) {
                ForEach(Array(store.lines.enumerated()), id: \.offset) { i, l in
                    Text(l).font(.system(size: store.size, weight: i == store.index ? .bold : .regular)).lineLimit(1).fixedSize()
                        .foregroundStyle(i == store.index ? .white : Color.white.opacity(i < store.index ? 0.22 : 0.45))
                        .animation(.easeOut(duration: 0.18), value: store.index)   // 加粗要立刻切换，不跟着滚动慢慢变
                        .frame(width: store.width, height: h).contentShape(Rectangle()).onTapGesture { store.jump(i) }
                }
            }
            .frame(width: g.size.width)
            .offset(y: g.size.height * 0.34 - CGFloat(store.index) * h - (store.playing ? h : 0))
            .animation(store.playing ? .linear(duration: store.duration(store.index)) : .easeOut(duration: 0.25), value: store.index)
            .animation(store.playing ? .linear(duration: store.duration(store.index)) : .easeOut(duration: 0.25), value: store.playing)
        }
        .clipped()
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1), .init(color: .black, location: 0.8), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
    }

    private var speed: some View {
        HStack(spacing: 2) {
            btn("minus", T("慢一点", "Slower")) { store.speed = max(60, store.speed - 20) }
            Text(T("\(store.speed) 字/分", "\(store.speed)/min")).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(Color.dim).frame(width: 66)
            btn("plus", T("快一点", "Faster")) { store.speed = min(600, store.speed + 20) }
        }
    }

    private var controls: some View {
        HStack(spacing: 6) {
            btn("square.and.pencil", T("修改讲稿", "Edit script")) { store.edit() }
            Spacer()
            btn("backward.end.fill", T("回到开头", "Back to start")) { store.jump(0) }
            btn(store.playing ? "pause.fill" : "play.fill", store.playing ? T("暂停", "Pause") : T("开始滚动", "Start scrolling"), 15) { store.toggle() }
            speed
            Spacer()
            btn("textformat.size.smaller", T("字小一点", "Smaller text")) { store.size = max(14, store.size - 2) }
            btn("textformat.size.larger", T("字大一点", "Larger text")) { store.size = min(34, store.size + 2) }
        }
    }

    private func btn(_ s: String, _ t: String, _ size: CGFloat = 12, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: s).font(.system(size: size, weight: .medium)).frame(width: 28, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(.white).help(t).accessibilityLabel(t)
    }
}
