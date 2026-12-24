import AppKit
import SwiftUI
import AVFoundation

struct NotesCard: View {
    private static let file = Paths.support.appendingPathComponent("notes.txt")
    @State private var text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    @State private var saved = true
    var body: some View {
        TextEditor(text: $text)
            .font(.system(size: 13)).scrollContentBackground(.hidden).foregroundStyle(.white)
            .padding(.horizontal, 6).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
            .overlay(alignment: .topLeading) {
                if text.isEmpty { Text(T("随手记点什么", "Jot something down")).font(.system(size: 13)).foregroundStyle(Color.faint).padding(.leading, 11).padding(.top, 8).allowsHitTesting(false) }
            }
            .onChange(of: text) { saved = false }
            .task(id: text) { try? await Task.sleep(for: .seconds(0.6)); if !Task.isCancelled { save() } }
            .onDisappear { save() }
    }
    private func save() { if !saved { try? text.write(to: Self.file, atomically: true, encoding: .utf8); saved = true } }
}

/// 摄像头只在点了之后才打开，切走或收起立即关闭
struct MirrorCard: View {
    let autostart: Bool
    @State private var on = false
    @State private var denied = false
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card)
            if on, Pref.demo { DemoFace().clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)) }
            else if on { CameraView().clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)) }
            else {
                Button(action: start) {
                    VStack(spacing: 8) {
                        Image(systemName: "camera.fill").font(.system(size: 22))
                        Text(denied ? T("请在系统设置里允许 \(appTitle) 使用摄像头", "Allow \(appTitle) to use the camera in System Settings") : T("点一下打开镜子", "Click to turn on the mirror")).font(.system(size: 12, weight: .medium)).multilineTextAlignment(.center)
                    }.foregroundStyle(Color.dim).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .onAppear { if autostart { start() } }
    }
    private func start() {
        if Pref.demo { on = true; return }     // 演示时不碰摄像头
        AVCaptureDevice.requestAccess(for: .video) { ok in Task { @MainActor in on = ok; denied = !ok } }
    }
}

/// 演示时代替摄像头画面的插图
private struct DemoFace: View {
    var body: some View {
        Canvas { c, z in
            let w = z.width, h = z.height, r = min(w, h) * 0.27, x = w / 2, y = h * 0.47
            func oval(_ dx: CGFloat, _ dy: CGFloat, _ a: CGFloat, _ b: CGFloat) -> Path { Path(ellipseIn: CGRect(x: x + dx * r - a * r, y: y + dy * r - b * r, width: 2 * a * r, height: 2 * b * r)) }
            c.fill(Path(CGRect(origin: .zero, size: z)), with: .linearGradient(Gradient(colors: [Color(red: 0.55, green: 0.70, blue: 0.80), Color(red: 0.86, green: 0.80, blue: 0.72)]), startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
            let skin = Color(red: 0.96, green: 0.80, blue: 0.67), hair = Color(red: 0.25, green: 0.18, blue: 0.16)
            c.fill(oval(0, 2.25, 1.55, 1.15), with: .color(Color(red: 0.25, green: 0.42, blue: 0.62)))
            c.fill(oval(0, -0.16, 1.1, 1.12), with: .color(hair))
            c.fill(oval(0, 1.1, 0.32, 0.42), with: .color(Color(red: 0.88, green: 0.69, blue: 0.56)))
            c.fill(oval(0, 0.1, 0.9, 1), with: .color(skin))
            for d in [-0.34, 0.34] as [CGFloat] { c.fill(oval(d, 0.05, 0.08, 0.1), with: .color(hair)) }
            var m = Path(); m.move(to: CGPoint(x: x - r * 0.3, y: y + r * 0.45)); m.addQuadCurve(to: CGPoint(x: x + r * 0.3, y: y + r * 0.45), control: CGPoint(x: x, y: y + r * 0.72))
            c.stroke(m, with: .color(hair), style: StrokeStyle(lineWidth: r * 0.07, lineCap: .round))
        }
    }
}

struct CameraView: NSViewRepresentable {
    func makeNSView(context: Context) -> V { V() }
    func updateNSView(_ v: V, context: Context) {}
    static func dismantleNSView(_ v: V, coordinator: ()) { v.stop() }
    final class V: NSView {
        private let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "xiaodao.camera")
        init() {
            super.init(frame: .zero)
            wantsLayer = true
            let l = AVCaptureVideoPreviewLayer(session: session)
            l.videoGravity = .resizeAspectFill
            layer = l
            queue.async { [session] in
                guard let d = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .unspecified) ?? .default(for: .video),
                      let i = try? AVCaptureDeviceInput(device: d), session.canAddInput(i) else { return }
                session.beginConfiguration(); session.sessionPreset = .high; session.addInput(i); session.commitConfiguration()
                session.startRunning()
                DispatchQueue.main.async {
                    if let c = l.connection, c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = true }
                }
            }
        }
        required init?(coder: NSCoder) { fatalError() }
        func stop() { queue.async { [session] in session.stopRunning(); session.inputs.forEach(session.removeInput) } }
    }
}
