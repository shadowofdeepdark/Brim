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
            if on { CameraView().clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)) }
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
        AVCaptureDevice.requestAccess(for: .video) { ok in Task { @MainActor in on = ok; denied = !ok } }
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
