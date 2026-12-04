import SwiftUI
import ARKit
import RealityKit
import Metal

/// LiDAR mesh scan: ARKit scene reconstruction, the live mesh drawn over the camera image.
final class LidarScanner: NSObject, ObservableObject, ARSessionDelegate {
    let arView = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
    @Published var faceCount = 0
    @Published var tracking = "Starte…"
    private var meshAnchors: [UUID: ARMeshAnchor] = [:]

    func start() {
        let config = ARWorldTrackingConfiguration()
        config.sceneReconstruction = .mesh
        config.environmentTexturing = .none
        arView.session.delegate = self
        arView.debugOptions.insert(.showSceneUnderstanding)
        meshAnchors.removeAll()
        faceCount = 0
        arView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
    }

    func pause() { arView.session.pause() }

    func meshes() -> [ARMeshAnchor] { Array(meshAnchors.values) }

    // ARSessionDelegate (called on the main queue)
    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) { take(anchors) }
    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) { take(anchors) }
    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        anchors.forEach { meshAnchors.removeValue(forKey: $0.identifier) }
        recount()
    }
    func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
        switch camera.trackingState {
        case .normal: tracking = "Scannt"
        case .notAvailable: tracking = "Kein Tracking"
        case .limited(let reason):
            switch reason {
            case .excessiveMotion: tracking = "Langsamer bewegen"
            case .insufficientFeatures: tracking = "Zu wenig Details, mehr Licht"
            case .initializing, .relocalizing: tracking = "Starte…"
            @unknown default: tracking = "Eingeschränkt"
            }
        }
    }

    private func take(_ anchors: [ARAnchor]) {
        var changed = false
        for case let mesh as ARMeshAnchor in anchors {
            meshAnchors[mesh.identifier] = mesh
            changed = true
        }
        if changed { recount() }
    }

    private func recount() {
        faceCount = meshAnchors.values.reduce(0) { $0 + $1.geometry.faces.count }
    }
}

enum MeshExport {
    /// Writes all mesh anchors as one Wavefront OBJ in world coordinates (meters).
    /// Returns (vertices, faces).
    static func writeOBJ(_ anchors: [ARMeshAnchor], to url: URL) throws -> (Int, Int) {
        guard FileManager.default.createFile(atPath: url.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: url) else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { try? handle.close() }
        var chunk = "# TangaScan LiDAR mesh, units: meters\n"
        func flush(_ force: Bool = false) throws {
            if force || chunk.utf8.count > 1_000_000 {
                try handle.write(contentsOf: Data(chunk.utf8))
                chunk = ""
            }
        }
        var base = 0, vertexTotal = 0, faceTotal = 0
        for (n, anchor) in anchors.enumerated() {
            let geometry = anchor.geometry
            let vertices = geometry.vertices
            let transform = anchor.transform
            let vBytes = vertices.buffer.contents()
            chunk += "o part\(n)\n"
            for i in 0..<vertices.count {
                let p = vBytes.advanced(by: vertices.offset + vertices.stride * i).assumingMemoryBound(to: Float.self)
                let world = transform * SIMD4<Float>(p[0], p[1], p[2], 1)
                chunk += "v \(world.x) \(world.y) \(world.z)\n"
                try flush()
            }
            let faces = geometry.faces
            let fBytes = faces.buffer.contents()
            let perFace = faces.indexCountPerPrimitive
            for i in 0..<faces.count {
                chunk += "f"
                for j in 0..<perFace {
                    let at = (i * perFace + j) * faces.bytesPerIndex
                    let index = faces.bytesPerIndex == 4
                        ? Int(fBytes.load(fromByteOffset: at, as: UInt32.self))
                        : Int(fBytes.load(fromByteOffset: at, as: UInt16.self))
                    chunk += " \(base + index + 1)"
                }
                chunk += "\n"
                try flush()
            }
            base += vertices.count
            vertexTotal += vertices.count
            faceTotal += faces.count
        }
        try flush(true)
        return (vertexTotal, faceTotal)
    }
}

struct ARViewContainer: UIViewRepresentable {
    let arView: ARView
    func makeUIView(context: Context) -> ARView { arView }
    func updateUIView(_ uiView: ARView, context: Context) {}
}

struct LidarScanView: View {
    @EnvironmentObject var library: ScanLibrary
    @Environment(\.dismiss) private var dismiss
    @StateObject private var scanner = LidarScanner()
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        ZStack {
            ARViewContainer(arView: scanner.arView).ignoresSafeArea()
            VStack(spacing: 12) {
                HStack {
                    CircleButton(symbol: "xmark") { scanner.pause(); dismiss() }
                    Spacer()
                    Pill(text: scanner.tracking)
                    Pill(text: "\(scanner.faceCount.formatted()) Flächen")
                }
                Spacer()
                Text("Langsam bewegen. Wände, Boden, Decke und Ecken abfahren, bis alles bedeckt ist.")
                    .font(.footnote).multilineTextAlignment(.center)
                    .padding(10).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                HStack(spacing: 10) {
                    Button { scanner.start() } label: { Text("Neu starten").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered).controlSize(.large)
                    Button { save() } label: {
                        Text(saving ? "Speichere…" : "Fertig & speichern").bold().frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(saving || scanner.faceCount == 0)
                }
            }
            .padding()
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true; scanner.start() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; scanner.pause() }
        .alert("Speichern fehlgeschlagen", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    private func save() {
        saving = true
        let anchors = scanner.meshes()
        scanner.pause()
        let url = library.newURL(prefix: "LiDAR", ext: "obj")
        Task {
            do {
                _ = try await Task.detached(priority: .userInitiated) { try MeshExport.writeOBJ(anchors, to: url) }.value
                library.reload()
                dismiss()
            } catch {
                self.error = error.localizedDescription
                saving = false
            }
        }
    }
}

struct CircleButton: View {
    let symbol: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .bold))
                .frame(width: 42, height: 42)
                .background(.ultraThinMaterial, in: Circle())
        }
        .foregroundStyle(.white)
    }
}

struct Pill: View {
    let text: String
    var body: some View {
        Text(text).font(.footnote.weight(.semibold)).monospacedDigit()
            .padding(.horizontal, 11).padding(.vertical, 7)
            .background(.ultraThinMaterial, in: Capsule())
    }
}
