import AppKit
import AVFoundation

/// The round webcam overlay, like Loom's. It is an ordinary on-screen window,
/// so it appears in the recording (the recorder keeps it in its filter while
/// leaving the rest of Mochi out). Drag it anywhere; double-click to switch
/// between two sizes.
@MainActor
final class CameraBubble {
    static let sizes: [CGFloat] = [176, 248]
    static let margin: CGFloat = 36

    private var panel: BubblePanel?
    private var session: AVCaptureSession?
    private var deviceID: String?
    private var sizeIndex = 0
    private let queue = DispatchQueue(label: "notch.recorder.camera")

    var isVisible: Bool { panel?.isVisible == true }
    /// For the recorder's content filter.
    var windowID: CGWindowID? { panel.map { CGWindowID($0.windowNumber) } }

    /// Shows the bubble (bottom-left of `screen` the first time) with `deviceID`'s camera.
    func show(deviceID: String?, on screen: NSScreen?) {
        if panel == nil {
            let side = Self.sizes[sizeIndex]
            let panel = BubblePanel(side: side)
            panel.onDoubleClick = { [weak self] in self?.toggleSize() }
            let frame = (screen ?? NSScreen.main)?.visibleFrame ?? .zero
            panel.setFrameOrigin(CGPoint(x: frame.minX + Self.margin, y: frame.minY + Self.margin))
            self.panel = panel
        }
        if session == nil || self.deviceID != deviceID {
            startSession(deviceID: deviceID)
        }
        panel?.orderFrontRegardless()
    }

    /// Moves the bubble into the bottom-left corner of `target` (AppKit
    /// screen coordinates) unless it is already inside, so the recording shows it.
    func keep(inside target: CGRect) {
        guard let panel, let origin = Self.origin(for: panel.frame, inside: target, inset: Self.margin / 2) else { return }
        panel.setFrameOrigin(origin)
    }

    /// Where `bubble` goes to sit inside `target`: nil when it already does,
    /// else `inset` in from the bottom-left corner (less in a small target).
    nonisolated static func origin(for bubble: CGRect, inside target: CGRect, inset: CGFloat) -> CGPoint? {
        guard !target.isEmpty, !target.contains(bubble) else { return nil }
        let x = min(inset, max(0, (target.width - bubble.width) / 2))
        let y = min(inset, max(0, (target.height - bubble.height) / 2))
        return CGPoint(x: target.minX + x, y: target.minY + y)
    }

    func hide() {
        panel?.orderOut(nil)
        stopSession()
    }

    private func toggleSize() {
        guard let panel else { return }
        sizeIndex = (sizeIndex + 1) % Self.sizes.count
        let side = Self.sizes[sizeIndex]
        let old = panel.frame
        // Grow or shrink around the centre, kept on screen.
        var frame = CGRect(x: old.midX - side / 2, y: old.midY - side / 2, width: side, height: side)
        if let visible = panel.screen?.visibleFrame {
            frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - side)
            frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - side)
        }
        panel.setFrame(frame, display: true, animate: true)
    }

    private func startSession(deviceID: String?) {
        stopSession()
        self.deviceID = deviceID
        let device = deviceID.flatMap { AVCaptureDevice(uniqueID: $0) } ?? AVCaptureDevice.default(for: .video)
        guard let device, let input = try? AVCaptureDeviceInput(device: device) else { return }
        let session = AVCaptureSession()
        session.beginConfiguration()
        // The input first: a camera that can't do the session's preset is
        // refused, so the preset is chosen for the camera, not the other way round.
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            return
        }
        session.addInput(input)
        // 720p is sharp for the largest bubble (248 pt, 496 px on Retina) and
        // costs far less than the camera's full resolution during a 60 fps
        // capture; cameras without it keep their own default.
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        session.commitConfiguration()
        self.session = session
        panel?.attach(session)
        nonisolated(unsafe) let running = session
        queue.async { running.startRunning() }
    }

    private func stopSession() {
        guard let session else { return }
        self.session = nil
        panel?.attach(nil)
        nonisolated(unsafe) let stopping = session
        queue.async { stopping.stopRunning() }
    }
}

/// A borderless round window holding the camera preview.
private final class BubblePanel: NSPanel {
    var onDoubleClick: (() -> Void)?
    private let preview = BubbleView()

    init(side: CGFloat) {
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: side, height: side),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        contentView = preview
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func attach(_ session: AVCaptureSession?) {
        preview.attach(session)
        invalidateShadow()
    }

    override func mouseUp(with event: NSEvent) {
        if event.clickCount == 2 { onDoubleClick?() }
        super.mouseUp(with: event)
    }
}

/// The circular preview: mirrored like a mirror, a soft rim on top.
private final class BubbleView: NSView {
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private let rim = CAShapeLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor(hex: 0x16151B).cgColor
        rim.fillColor = nil
        rim.strokeColor = NSColor.white.withAlphaComponent(0.22).cgColor
        rim.lineWidth = 2
        layer?.addSublayer(rim)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func attach(_ session: AVCaptureSession?) {
        previewLayer?.removeFromSuperlayer()
        previewLayer = nil
        guard let session else { return }
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        if let connection = preview.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        layer?.insertSublayer(preview, below: rim)
        previewLayer = preview
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let side = min(bounds.width, bounds.height)
        layer?.cornerRadius = side / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer?.frame = bounds
        rim.frame = bounds
        rim.path = CGPath(ellipseIn: bounds.insetBy(dx: 1, dy: 1), transform: nil)
        CATransaction.commit()
    }
}
