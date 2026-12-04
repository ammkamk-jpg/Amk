import SwiftUI
import RoomPlan
import simd

/// Apple RoomPlan: walls, doors, windows, openings and furniture of one room.
final class RoomCaptureController: NSObject, ObservableObject, RoomCaptureViewDelegate {
    let captureView: RoomCaptureView
    @Published var room: CapturedRoom?
    @Published var processing = false
    @Published var scanning = false

    override init() {
        captureView = RoomCaptureView(frame: .zero)
        super.init()
        captureView.delegate = self
    }

    // RoomCaptureViewDelegate inherits NSCoding.
    required init?(coder: NSCoder) {
        captureView = RoomCaptureView(frame: .zero)
        super.init()
        captureView.delegate = self
    }
    func encode(with coder: NSCoder) {}

    func start() {
        room = nil
        scanning = true
        captureView.captureSession.run(configuration: RoomCaptureSession.Configuration())
    }

    func stop() {
        guard scanning else { return }
        scanning = false
        processing = true
        captureView.captureSession.stop()
    }

    func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool { true }

    func captureView(didPresent processedResult: CapturedRoom, error: Error?) {
        DispatchQueue.main.async {
            self.processing = false
            self.room = processedResult
        }
    }
}

struct RoomCaptureContainer: UIViewRepresentable {
    let view: RoomCaptureView
    func makeUIView(context: Context) -> RoomCaptureView { view }
    func updateUIView(_ uiView: RoomCaptureView, context: Context) {}
}

struct RoomScanView: View {
    @EnvironmentObject var library: ScanLibrary
    @Environment(\.dismiss) private var dismiss
    @StateObject private var controller = RoomCaptureController()
    @State private var error: String?
    @State private var showPlan = false

    var body: some View {
        ZStack {
            RoomCaptureContainer(view: controller.captureView).ignoresSafeArea()
            VStack {
                HStack {
                    CircleButton(symbol: "xmark") { controller.captureView.captureSession.stop(); dismiss() }
                    Spacer()
                    if let room = controller.room {
                        Pill(text: "\(room.walls.count) Wände · \(room.doors.count) Türen · \(room.windows.count) Fenster")
                    }
                }
                Spacer()
                if controller.processing {
                    ProgressView("Raum wird berechnet…").padding().background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                } else if controller.room != nil {
                    HStack(spacing: 10) {
                        Button { showPlan = true } label: { Text("Grundriss").frame(maxWidth: .infinity) }
                            .buttonStyle(.bordered).controlSize(.large)
                        Button { save() } label: { Text("Speichern").bold().frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                    }
                } else {
                    Button { controller.stop() } label: { Text("Fertig").bold().frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                }
            }
            .padding()
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true; controller.start() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .sheet(isPresented: $showPlan) {
            if let room = controller.room {
                NavigationStack {
                    FloorPlanView(plan: FloorPlan(room: room))
                        .navigationTitle("Grundriss")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { showPlan = false } } }
                }
            }
        }
        .alert("Speichern fehlgeschlagen", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    @MainActor private func save() {
        guard let room = controller.room else { return }
        let stamp = ScanLibrary.stamp()
        do {
            try room.export(to: library.newURL(prefix: "Raum", ext: "usdz", stamp: stamp))
            let plan = FloorPlan(room: room)
            if let png = plan.renderPNG() { try png.write(to: library.newURL(prefix: "Grundriss", ext: "png", stamp: stamp)) }
            library.reload()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - floor plan (top view, x/z plane, meters)

struct FloorPlan {
    enum Kind { case wall, door, window, opening }
    struct Segment: Identifiable {
        let id = UUID()
        let a: CGPoint, b: CGPoint
        let length: Float
        let kind: Kind
    }
    struct Box: Identifiable {
        let id = UUID()
        let corners: [CGPoint]
        let label: String
    }

    var segments: [Segment] = []
    var boxes: [Box] = []
    var area: Float = 0
    var height: Float = 0

    init(room: CapturedRoom) {
        func segment(_ s: CapturedRoom.Surface, _ kind: Kind) -> Segment {
            let t = s.transform
            let center = SIMD2<Float>(t.columns.3.x, t.columns.3.z)
            var dir = SIMD2<Float>(t.columns.0.x, t.columns.0.z)
            if simd_length(dir) > 0 { dir = simd_normalize(dir) }
            let half = dir * (s.dimensions.x / 2)
            let a = center - half, b = center + half
            return Segment(a: CGPoint(x: CGFloat(a.x), y: CGFloat(a.y)), b: CGPoint(x: CGFloat(b.x), y: CGFloat(b.y)), length: s.dimensions.x, kind: kind)
        }
        var segs: [Segment] = []
        for w in room.walls { segs.append(segment(w, .wall)) }
        for d in room.doors { segs.append(segment(d, .door)) }
        for w in room.windows { segs.append(segment(w, .window)) }
        for o in room.openings { segs.append(segment(o, .opening)) }
        segments = segs
        height = room.walls.map { $0.dimensions.y }.max() ?? 0

        boxes = room.objects.map { o -> Box in
            let t: simd_float4x4 = o.transform
            let c = SIMD2<Float>(t.columns.3.x, t.columns.3.z)
            var ax = SIMD2<Float>(t.columns.0.x, t.columns.0.z)
            var az = SIMD2<Float>(t.columns.2.x, t.columns.2.z)
            if simd_length(ax) > 0 { ax = simd_normalize(ax) }
            if simd_length(az) > 0 { az = simd_normalize(az) }
            let hx: SIMD2<Float> = ax * (o.dimensions.x / 2)
            let hz: SIMD2<Float> = az * (o.dimensions.z / 2)
            let p0: SIMD2<Float> = c - hx - hz
            let p1: SIMD2<Float> = c + hx - hz
            let p2: SIMD2<Float> = c + hx + hz
            let p3: SIMD2<Float> = c - hx + hz
            var pts: [CGPoint] = []
            for q in [p0, p1, p2, p3] { pts.append(CGPoint(x: CGFloat(q.x), y: CGFloat(q.y))) }
            return Box(corners: pts, label: FloorPlan.name(of: o.category))
        }

        // Floor area: the floor polygon (iOS 17); its corners lie in one plane of the floor's own
        // coordinates, so take the pair of axes that gives the largest area.
        var total: Float = 0
        for floor in room.floors {
            let p = floor.polygonCorners
            if p.count >= 3 {
                func shoelace(_ u: (SIMD3<Float>) -> Float, _ v: (SIMD3<Float>) -> Float) -> Float {
                    var s: Float = 0
                    for i in 0..<p.count { let j = (i + 1) % p.count; s += u(p[i]) * v(p[j]) - u(p[j]) * v(p[i]) }
                    return abs(s) / 2
                }
                total += max(shoelace({ $0.x }, { $0.y }), shoelace({ $0.x }, { $0.z }), shoelace({ $0.y }, { $0.z }))
            } else {
                total += floor.dimensions.x * floor.dimensions.y
            }
        }
        area = total
    }

    /// German label for a furniture category (by its case name, so new iOS categories still work).
    static func name(of c: CapturedRoom.Object.Category) -> String {
        let key = String(describing: c)
        let names: [String: String] = [
            "storage": "Schrank", "refrigerator": "Kühlschrank", "stove": "Herd", "bed": "Bett", "sink": "Spüle",
            "washerDryer": "Waschm.", "toilet": "WC", "bathtub": "Wanne", "oven": "Ofen", "dishwasher": "Spülm.",
            "table": "Tisch", "sofa": "Sofa", "chair": "Stuhl", "fireplace": "Kamin", "television": "TV", "stairs": "Treppe",
        ]
        return names[key] ?? key
    }

    var bounds: CGRect {
        let pts = segments.flatMap { [$0.a, $0.b] } + boxes.flatMap { $0.corners }
        guard let f = pts.first else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        var r = CGRect(origin: f, size: .zero)
        for p in pts { r = r.union(CGRect(origin: p, size: .zero)) }
        return r.insetBy(dx: -0.4, dy: -0.4)
    }

    /// White background, black lines: for printing / sending.
    @MainActor func renderPNG() -> Data? {
        let renderer = ImageRenderer(content: FloorPlanCanvas(plan: self, printStyle: true).frame(width: 1600, height: 1600))
        renderer.scale = 1
        return renderer.uiImage?.pngData()
    }
}

struct FloorPlanCanvas: View {
    let plan: FloorPlan
    var printStyle = false

    var body: some View {
        Canvas { ctx, size in
            let b = plan.bounds
            let pad: CGFloat = 70
            let scale = min((size.width - pad * 2) / max(b.width, 0.1), (size.height - pad * 2) / max(b.height, 0.1))
            let ox = (size.width - b.width * scale) / 2, oy = (size.height - b.height * scale) / 2
            func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: ox + (p.x - b.minX) * scale, y: oy + (p.y - b.minY) * scale) }
            let ink: Color = printStyle ? .black : .white
            let muted: Color = printStyle ? .gray : Color.white.opacity(0.45)
            if printStyle { ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white)) }
            let fontSize = max(11, size.width / 60)

            for box in plan.boxes {
                var path = Path(); path.addLines(box.corners.map(pt)); path.closeSubpath()
                ctx.stroke(path, with: .color(muted), lineWidth: 1.5)
                let c = box.corners.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x / 4, y: $0.y + $1.y / 4) }
                ctx.draw(Text(box.label).font(.system(size: fontSize * 0.8)).foregroundColor(muted), at: pt(c))
            }
            for s in plan.segments {
                var path = Path(); path.move(to: pt(s.a)); path.addLine(to: pt(s.b))
                switch s.kind {
                case .wall: ctx.stroke(path, with: .color(ink), style: StrokeStyle(lineWidth: max(4, size.width / 160), lineCap: .square))
                case .door: ctx.stroke(path, with: .color(printStyle ? .white : Theme.bg), lineWidth: max(5, size.width / 140))
                            ctx.stroke(path, with: .color(.orange), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                case .window: ctx.stroke(path, with: .color(Theme.accent), lineWidth: max(4, size.width / 170))
                case .opening: ctx.stroke(path, with: .color(printStyle ? .white : Theme.bg), lineWidth: max(5, size.width / 140))
                }
            }
            // wall lengths, pushed a little away from the room's center
            let center = CGPoint(x: b.midX, y: b.midY)
            for s in plan.segments where s.kind == .wall {
                let mid = CGPoint(x: (s.a.x + s.b.x) / 2, y: (s.a.y + s.b.y) / 2)
                var dx = mid.x - center.x, dy = mid.y - center.y
                let len = max(sqrt(dx * dx + dy * dy), 0.001); dx /= len; dy /= len
                let p = pt(mid)
                ctx.draw(Text(meters(s.length)).font(.system(size: fontSize, weight: .semibold)).foregroundColor(ink),
                         at: CGPoint(x: p.x + dx * fontSize * 1.6, y: p.y + dy * fontSize * 1.6))
            }
            var info = "Fläche ca. " + String(format: "%.1f", plan.area).replacingOccurrences(of: ".", with: ",") + " m²"
            if plan.height > 0 { info += " · Raumhöhe " + meters(plan.height) }
            ctx.draw(Text(info).font(.system(size: fontSize * 1.1, weight: .bold)).foregroundColor(ink), at: CGPoint(x: size.width / 2, y: size.height - pad / 2))
        }
    }
}

struct FloorPlanView: View {
    let plan: FloorPlan
    var body: some View {
        VStack(spacing: 12) {
            FloorPlanCanvas(plan: plan).aspectRatio(1, contentMode: .fit)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
            HStack(spacing: 14) {
                legend(.white, "Wand"); legend(.orange, "Tür"); legend(Theme.accent, "Fenster")
            }.font(.caption)
            Text("Maße aus dem LiDAR-Scan, ca. ±2–5 cm. Für exakte Planung mit dem Laser nachmessen.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Spacer()
        }
        .padding()
        .background(Theme.bg)
    }
    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 5) { RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 16, height: 4); Text(t) }
    }
}
