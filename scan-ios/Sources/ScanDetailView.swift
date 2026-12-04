import SwiftUI
import SceneKit
import SceneKit.ModelIO
import ModelIO
import QuickLook

struct ScanDetailView: View {
    let item: ScanItem
    @State private var quickLook: URL?
    @State private var stats = ""

    var body: some View {
        VStack(spacing: 14) {
            switch item.ext {
            case "png":
                if let img = UIImage(contentsOfFile: item.url.path) {
                    ScrollView([.horizontal, .vertical]) {
                        Image(uiImage: img).resizable().scaledToFit().frame(minWidth: 340, minHeight: 340)
                    }
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 14))
                }
            case "obj", "usdz", "usda", "usdc":
                ModelViewer(url: item.url)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                Text("Ein Finger: drehen · zwei Finger: verschieben · zusammenziehen: zoomen")
                    .font(.caption).foregroundStyle(.secondary)
            default:
                Text("Vorschau nicht möglich").foregroundStyle(.secondary).frame(maxHeight: .infinity)
            }
            if !stats.isEmpty { Text(stats).font(.footnote).foregroundStyle(.secondary) }
            HStack(spacing: 10) {
                ShareLink(item: item.url) { Label("Teilen / Exportieren", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                if item.ext == "usdz" {
                    Button { quickLook = item.url } label: { Label("AR", systemImage: "arkit").frame(maxWidth: 90) }
                        .buttonStyle(.bordered).controlSize(.large)
                }
            }
        }
        .padding()
        .background(Theme.bg)
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .quickLookPreview($quickLook)
        .task { stats = await Self.describe(item) }
    }

    /// Size info for OBJ meshes (vertex / face count and bounding box).
    static func describe(_ item: ScanItem) async -> String {
        guard item.ext == "obj" else { return "" }
        let url = item.url
        return await Task.detached(priority: .utility) { () -> String in
            let asset = MDLAsset(url: url)
            var vertices = 0
            for i in 0..<asset.count {
                if let mesh = asset.object(at: i) as? MDLMesh { vertices += mesh.vertexCount }
            }
            let box = asset.boundingBox
            let size = box.maxBounds - box.minBounds
            guard vertices > 0 else { return "" }
            return "\(vertices.formatted()) Punkte · ca. \(meters(size.x)) × \(meters(size.z)) × \(meters(size.y)) (B × T × H)"
        }.value
    }
}

/// 3D viewer (SceneKit). OBJ meshes from the LiDAR scan have no normals, so they are added
/// here, otherwise the mesh renders as a flat silhouette.
struct ModelViewer: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = UIColor(red: 0.09, green: 0.11, blue: 0.15, alpha: 1)
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.antialiasingMode = .multisampling4X
        view.scene = Self.load(url)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {}

    static func load(_ url: URL) -> SCNScene? {
        if url.pathExtension.lowercased() == "obj" {
            let asset = MDLAsset(url: url)
            for i in 0..<asset.count {
                if let mesh = asset.object(at: i) as? MDLMesh {
                    mesh.addNormals(withAttributeNamed: MDLVertexAttributeNormal, creaseThreshold: 0.6)
                }
            }
            let scene = SCNScene(mdlAsset: asset)
            let material = SCNMaterial()
            material.diffuse.contents = UIColor(white: 0.85, alpha: 1)
            material.lightingModel = .physicallyBased
            material.isDoubleSided = true
            scene.rootNode.enumerateChildNodes { node, _ in node.geometry?.materials = [material] }
            return scene
        }
        return try? SCNScene(url: url, options: nil)
    }
}
