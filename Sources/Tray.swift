import AppKit
import SwiftUI
import QuickLookThumbnailing
import UniformTypeIdentifiers

struct TrayItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var path: String
    var bookmark: Data?
    var url: URL { URL(fileURLWithPath: path) }
    /// 文件本体就存在托盘文件夹里（新建的、从网页拖来的），而不是指向别处的原文件
    var owned: Bool { path.hasPrefix(Paths.tray.path + "/") }
}

@MainActor final class TrayStore: ObservableObject {
    @Published private(set) var items: [TrayItem] = []
    @Published var selection: Set<UUID> = []
    @Published var renaming: UUID?
    @Published var message: String?
    @Published private(set) var thumbs: [UUID: NSImage] = [:]
    private let file = Paths.support.appendingPathComponent("tray.json")
    private lazy var promiseQueue: OperationQueue = { let q = OperationQueue(); q.qualityOfService = .userInitiated; return q }()

    init() {
        if let d = try? Data(contentsOf: file), let a = try? JSONDecoder().decode([TrayItem].self, from: d) { items = a }
        // 首次运行放入默认模板；之后用户可以自己增删
        if !Pref.bool("templatesSeeded"), let src = Bundle.main.url(forResource: "Templates", withExtension: nil) {
            for f in (try? FileManager.default.contentsOfDirectory(at: src, includingPropertiesForKeys: nil)) ?? [] {
                let n = f.lastPathComponent, en = ["Word 文档.docx": "Word Document.docx", "Excel 表格.xlsx": "Excel Workbook.xlsx", "PPT 演示文稿.pptx": "PowerPoint Presentation.pptx", "纯文本.txt": "Plain Text.txt"][n]
                try? FileManager.default.copyItem(at: f, to: Paths.templates.appendingPathComponent(T(n, en ?? n)))
            }
            Pref.d.set(true, forKey: "templatesSeeded")
        }
    }

    private func save() { if let d = try? JSONEncoder().encode(items) { try? d.write(to: file, options: .atomic) } }

    /// 展开时核对一遍：原文件改名或移动过就跟上，已经没了就移除
    func refresh() {
        var changed = false
        items = items.compactMap { i in
            if FileManager.default.fileExists(atPath: i.path) { return i }
            changed = true
            var stale = false
            guard let b = i.bookmark, let u = try? URL(resolvingBookmarkData: b, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &stale),
                  FileManager.default.fileExists(atPath: u.path), !u.path.contains("/.Trash/") else { return nil }
            var n = i; n.path = u.path; return n
        }
        if changed { save() }
    }

    func releaseThumbs() { thumbs.removeAll(); selection.removeAll(); renaming = nil; message = nil }

    @discardableResult func add(_ urls: [URL]) -> [TrayItem] {
        var new: [TrayItem] = []
        for u in urls where !items.contains(where: { $0.path == u.path }) && !new.contains(where: { $0.path == u.path }) {
            new.append(TrayItem(path: u.path, bookmark: try? u.bookmarkData(options: .minimalBookmark)))
        }
        items.append(contentsOf: new); save()
        return new
    }

    func accept(_ pb: NSPasteboard) -> Bool {
        if let u = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !u.isEmpty { add(u); return true }
        if let r = pb.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver], !r.isEmpty {
            for p in r {
                p.receivePromisedFiles(atDestination: Paths.tray, options: [:], operationQueue: promiseQueue) { url, err in
                    if err == nil { Task { @MainActor in self.add([url]) } }
                }
            }
            return true
        }
        for (type, ext) in [(NSPasteboard.PasteboardType.png, "png"), (.tiff, "tiff")] {
            if let d = pb.data(forType: type) {
                let u = Self.free(Paths.tray, T("图片", "Image"), ext)
                if (try? d.write(to: u)) != nil { add([u]); return true }
            }
        }
        return false
    }

    // MARK: 新建文件

    var templates: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: Paths.templates, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    nonisolated static func free(_ dir: URL, _ name: String, _ ext: String) -> URL {
        var n = 1
        while true {
            var u = dir.appendingPathComponent(n == 1 ? name : "\(name) \(n)")
            if !ext.isEmpty { u = u.appendingPathExtension(ext) }
            if !FileManager.default.fileExists(atPath: u.path) { return u }
            n += 1
        }
    }

    /// 拷贝模板内容，创建时间记为现在
    nonisolated static func create(from t: URL, in dir: URL) throws -> URL {
        let u = free(dir, T("未命名", "Untitled"), t.pathExtension)
        try FileManager.default.copyItem(at: t, to: u)
        try? FileManager.default.setAttributes([.creationDate: Date(), .modificationDate: Date()], ofItemAtPath: u.path)
        return u
    }

    func newFile(_ t: URL) {
        do {
            let i = add([try Self.create(from: t, in: Paths.tray)])
            selection = Set(i.map(\.id)); renaming = i.first?.id
        } catch { message = T("没能新建文件：\(error.localizedDescription)", "Couldn't create the file: \(error.localizedDescription)") }
    }

    /// 直接建到访达最前面的窗口里；没有窗口时就是桌面
    func newFileInFinder(_ t: URL) {
        Task {
            do {
                let p = try await Script.run("tell application \"Finder\" to return POSIX path of (insertion location as alias)")
                let u = try Self.create(from: t, in: URL(fileURLWithPath: p, isDirectory: true))
                NSWorkspace.shared.activateFileViewerSelecting([u])
            } catch let e as Script.Failure {
                message = e.message.contains("-1743") ? T("请在 系统设置 › 隐私与安全性 › 自动化 里允许 \(appTitle) 控制访达", "Allow \(appTitle) to control Finder in System Settings › Privacy & Security › Automation") : T("拿不到访达的当前位置", "Couldn't get Finder's current location")
            } catch { message = T("没能在那里新建：\(error.localizedDescription)", "Couldn't create it there: \(error.localizedDescription)") }
        }
    }

    func rename(_ i: TrayItem, to raw: String) {
        renaming = nil
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-")
        guard !name.isEmpty, let k = items.firstIndex(where: { $0.id == i.id }) else { return }
        var dst = i.url.deletingLastPathComponent().appendingPathComponent(name)
        if !i.url.pathExtension.isEmpty { dst = dst.appendingPathExtension(i.url.pathExtension) }
        guard dst.path != i.path else { return }
        do {
            try FileManager.default.moveItem(at: i.url, to: dst)
            items[k].path = dst.path; items[k].bookmark = try? dst.bookmarkData(options: .minimalBookmark); save()
        } catch { message = T("改名失败：可能已有同名文件", "Couldn't rename. There may already be a file with that name.") }
    }

    /// 托盘自己存的文件移到废纸篓；指向别处的只取消引用，原文件不动
    func remove(_ list: [TrayItem]) {
        for i in list where i.owned { try? FileManager.default.trashItem(at: i.url, resultingItemURL: nil) }
        forget(list)
    }
    func forget(_ list: [TrayItem]) {
        let ids = Set(list.map(\.id))
        items.removeAll { ids.contains($0.id) }
        selection.subtract(ids); ids.forEach { thumbs[$0] = nil }; save()
    }

    func thumbnail(_ i: TrayItem) async {
        guard thumbs[i.id] == nil else { return }
        // 只有图片、视频、PDF 的缩略图有辨识度，其他直接用文件类型图标，也更省内存
        let type = UTType(filenameExtension: i.url.pathExtension)
        guard let type, [.image, .movie, .pdf].contains(where: { type.conforms(to: $0) }) else { thumbs[i.id] = appIcon(i.path, 60); return }
        let r = QLThumbnailGenerator.Request(fileAt: i.url, size: CGSize(width: 60, height: 60), scale: 2, representationTypes: .all)
        r.iconMode = true
        let img = (try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: r))?.nsImage
        thumbs[i.id] = img ?? appIcon(i.path, 60)
    }

    // MARK: 菜单

    private func templateMenu(_ act: @escaping (URL) -> Void) -> NSMenu {
        let m = NSMenu()
        for t in templates {
            let icon = NSWorkspace.shared.icon(forFile: t.path); icon.size = NSSize(width: 16, height: 16)
            m.addItem(BlockItem(t.deletingPathExtension().lastPathComponent, image: icon) { act(t) })
        }
        m.addItem(.separator())
        m.addItem(BlockItem(T("自定义模板…", "Edit Templates…"), symbol: "folder.badge.gearshape") { NSWorkspace.shared.open(Paths.templates) })
        return m
    }

    func backgroundMenu() -> NSMenu {
        let m = NSMenu()
        let a = NSMenuItem(title: T("新建文件", "New File"), action: nil, keyEquivalent: ""); a.submenu = templateMenu { [weak self] in self?.newFile($0) }
        a.image = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: nil)
        let b = NSMenuItem(title: T("新建到访达当前位置", "New File in Finder's Current Folder"), action: nil, keyEquivalent: ""); b.submenu = templateMenu { [weak self] in self?.newFileInFinder($0) }
        b.image = NSImage(systemSymbolName: "macwindow.badge.plus", accessibilityDescription: nil)
        m.addItem(a); m.addItem(b)
        if !items.isEmpty {
            m.addItem(.separator())
            m.addItem(BlockItem(T("清空托盘", "Clear Tray"), symbol: "trash") { [weak self] in guard let s = self else { return }; s.remove(s.items) })
        }
        return m
    }

    func itemMenu(_ i: TrayItem) -> NSMenu {
        let group = selection.contains(i.id) ? items.filter { selection.contains($0.id) } : [i]
        let m = NSMenu()
        m.addItem(BlockItem(T("打开", "Open"), symbol: "arrow.up.forward.app") { group.forEach { NSWorkspace.shared.open($0.url) } })
        if group.count == 1 { m.addItem(BlockItem(T("重命名", "Rename"), symbol: "pencil") { [weak self] in self?.renaming = i.id }) }
        m.addItem(BlockItem(T("拷贝", "Copy"), symbol: "doc.on.doc") { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects(group.map { $0.url as NSURL }) })
        m.addItem(BlockItem(T("隔空投送", "AirDrop"), symbol: "dot.radiowaves.left.and.right") { AirDrop.send(group.map(\.url)) })
        m.addItem(BlockItem(T("在访达中显示", "Show in Finder"), symbol: "folder") { NSWorkspace.shared.activateFileViewerSelecting(group.map(\.url)) })
        m.addItem(.separator())
        m.addItem(BlockItem(group.allSatisfy(\.owned) ? T("移到废纸篓", "Move to Trash") : T("从托盘移除", "Remove from Tray"), symbol: "minus.circle") { [weak self] in self?.remove(group) })
        m.addItem(.separator())
        for x in backgroundMenu().items { x.menu?.removeItem(x); m.addItem(x) }
        return m
    }
}

/// 拖出的来源对象单独存活，小岛中途收起也不会打断拖拽
final class TrayDrag: NSObject, NSDraggingSource {
    static let shared = TrayDrag()
    var dragged: [TrayItem] = []
    func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation {
        c == .outsideApplication ? [.copy, .move, .link, .generic] : []
    }
    func draggingSession(_ s: NSDraggingSession, movedTo p: NSPoint) {
        MainActor.assumeIsolated { AppServices.shared.island.dragMoved(to: p) }
    }
    func draggingSession(_ s: NSDraggingSession, endedAt p: NSPoint, operation: NSDragOperation) {
        let list = dragged; dragged = []
        MainActor.assumeIsolated {
            let tray = AppServices.shared.tray
            // 移动走了就从托盘消失；如果只是拷贝给别的软件（微信、网页上传），文件留在托盘
            if operation.contains(.move) { tray.forget(list) }
            else if !operation.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { tray.forget(list.filter { !FileManager.default.fileExists(atPath: $0.path) }) }
            }
        }
    }
}

/// 点选、双击、右键、拖出都用 AppKit 处理，这样能一次拖多个文件
struct TrayMouse: NSViewRepresentable {
    let item: TrayItem?
    let store: TrayStore
    func makeNSView(context: Context) -> V { V() }
    func updateNSView(_ v: V, context: Context) { v.item = item; v.store = store; v.toolTip = item?.url.lastPathComponent }

    final class V: NSView {
        var item: TrayItem?
        weak var store: TrayStore?
        private var down: NSPoint?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) {
            guard let store else { return }
            guard let item else { store.selection = []; store.renaming = nil; return }
            down = e.locationInWindow
            if e.clickCount == 2 { NSWorkspace.shared.open(item.url); return }
            if e.modifierFlags.contains(.command) || e.modifierFlags.contains(.shift) { store.selection.formSymmetricDifference([item.id]) }
            else if !store.selection.contains(item.id) { store.selection = [item.id] }
        }
        override func mouseUp(with e: NSEvent) {
            if let item, down != nil, e.clickCount == 1, !e.modifierFlags.contains(.command), !e.modifierFlags.contains(.shift) { store?.selection = [item.id] }
            down = nil
        }
        override func mouseDragged(with e: NSEvent) {
            guard let d = down, let store, let item, hypot(e.locationInWindow.x - d.x, e.locationInWindow.y - d.y) > 4 else { return }
            down = nil
            let list = store.selection.contains(item.id) ? store.items.filter { store.selection.contains($0.id) } : [item]
            let p = convert(e.locationInWindow, from: nil)
            let drags = list.enumerated().map { n, i -> NSDraggingItem in
                let di = NSDraggingItem(pasteboardWriter: i.url as NSURL)
                di.setDraggingFrame(NSRect(x: p.x - 28 + CGFloat(n * 6), y: p.y - 28 + CGFloat(n * 6), width: 56, height: 56),
                                    contents: store.thumbs[i.id] ?? NSWorkspace.shared.icon(forFile: i.path))
                return di
            }
            TrayDrag.shared.dragged = list
            beginDraggingSession(with: drags, event: e, source: TrayDrag.shared)
        }
        override func rightMouseDown(with e: NSEvent) {
            guard let store else { return }
            NSMenu.popUpContextMenu(item.map { store.itemMenu($0) } ?? store.backgroundMenu(), with: e, for: self)
        }
    }
}

struct TrayView: View {
    @ObservedObject var store: TrayStore
    let focus: () -> Void

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [7, 6]))
                .foregroundStyle(Color.white.opacity(store.items.isEmpty ? 0.2 : 0.1))
            TrayMouse(item: nil, store: store)
            if store.items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down").font(.system(size: 26)).foregroundStyle(Color.dim)
                    Text(T("把文件拖到这里，或右键新建", "Drag files here, or right-click to create one")).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.dim)
                }.allowsHitTesting(false)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) { ForEach(store.items) { TrayCell(item: $0, store: store, focus: focus) } }.padding(.horizontal, 14)
                }.frame(height: 112)
            }
            VStack {
                HStack { Spacer(); NewFileButton(store: store) }
                Spacer()
                if let m = store.message { Text(m).font(.system(size: 11)).foregroundStyle(.orange) }
            }.padding(8)
        }
    }
}

struct NewFileButton: NSViewRepresentable {
    let store: TrayStore
    func makeNSView(context: Context) -> B { B() }
    func updateNSView(_ v: B, context: Context) { v.store = store }
    func sizeThatFits(_ p: ProposedViewSize, nsView: B, context: Context) -> CGSize? { CGSize(width: 26, height: 26) }
    final class B: NSButton {
        weak var store: TrayStore?
        init() {
            super.init(frame: .zero)
            image = NSImage(systemSymbolName: "plus.circle.fill", accessibilityDescription: T("新建文件", "New File"))?
                .withSymbolConfiguration(.init(pointSize: 17, weight: .medium).applying(.init(paletteColors: [.white, NSColor(white: 0.25, alpha: 1)])))
            isBordered = false; toolTip = T("新建文件", "New File"); target = self; action = #selector(pop)
        }
        required init?(coder: NSCoder) { fatalError() }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        @objc func pop() { store?.backgroundMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.maxY + 4), in: self) }
    }
}

struct TrayCell: View {
    let item: TrayItem
    @ObservedObject var store: TrayStore
    let focus: () -> Void
    @State private var name = ""
    @FocusState private var editing: Bool

    var body: some View {
        let selected = store.selection.contains(item.id)
        VStack(spacing: 5) {
            Group {
                if let t = store.thumbs[item.id] { Image(nsImage: t).resizable().aspectRatio(contentMode: .fit) } else { Color.clear }
            }.frame(width: 58, height: 58)
            if store.renaming == item.id {
                TextField("", text: $name).textFieldStyle(.plain).font(.system(size: 11)).multilineTextAlignment(.center)
                    .padding(.vertical, 2).background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.18)))
                    .focused($editing)
                    .onSubmit { store.rename(item, to: name) }
                    .onExitCommand { store.renaming = nil }
                    .onChange(of: editing) { _, on in if !on, store.renaming == item.id { store.rename(item, to: name) } }
                    .onAppear { name = item.url.deletingPathExtension().lastPathComponent; focus(); DispatchQueue.main.async { editing = true } }
            } else {
                Text(item.url.lastPathComponent).font(.system(size: 11)).lineLimit(2).multilineTextAlignment(.center)
                    .truncationMode(.middle).foregroundStyle(selected ? .white : Color.white.opacity(0.75))
            }
        }
        .padding(6).frame(width: 92, height: 108, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected ? Color.white.opacity(0.14) : .clear))
        .overlay { if store.renaming != item.id { TrayMouse(item: item, store: store) } }
        .task(id: item.path) { await store.thumbnail(item) }
    }
}
