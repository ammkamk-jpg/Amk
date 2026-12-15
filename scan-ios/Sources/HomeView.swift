import SwiftUI
import ARKit
import RoomPlan
import RealityKit

enum ScanMode: String, Identifiable {
    case room, lidar, object
    var id: String { rawValue }
}

struct HomeView: View {
    @EnvironmentObject var library: ScanLibrary
    @State private var mode: ScanMode?
    @State private var renaming: ScanItem?
    @State private var newName = ""

    private var roomOK: Bool { RoomCaptureSession.isSupported }
    private var lidarOK: Bool { ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) }
    private var objectOK: Bool { ObjectCaptureSession.isSupported }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    modeCard(.room, title: "Raum & Grundriss", text: "Wände, Türen, Fenster erkennen. Ergebnis: 3D-Raum + Grundriss mit Maßen.", symbol: "square.split.bottomrightquarter", ok: roomOK)
                    modeCard(.lidar, title: "LiDAR-Scan", text: "Alles scannen, was die Kamera sieht. Ergebnis: 3D-Mesh (OBJ) für Blender, SketchUp, CAD.", symbol: "cube.transparent", ok: lidarOK)
                    modeCard(.object, title: "Objekt (Fotos → 3D)", text: "Um ein Objekt herumgehen. Das iPhone rechnet daraus ein texturiertes 3D-Modell (USDZ).", symbol: "camera.viewfinder", ok: objectOK)
                } header: {
                    Text("Neuer Scan")
                } footer: {
                    if !(roomOK && lidarOK) {
                        Text("Raum und LiDAR brauchen ein iPhone/iPad mit LiDAR (Pro-Modelle ab iPhone 12 Pro).")
                    }
                }

                Section("Meine Scans") {
                    if library.items.isEmpty {
                        Text("Noch keine Scans.").foregroundStyle(.secondary)
                    }
                    ForEach(library.items) { item in
                        NavigationLink(value: item) { row(item) }
                            .swipeActions {
                                Button(role: .destructive) { library.delete(item) } label: { Label("Löschen", systemImage: "trash") }
                                Button { newName = item.name; renaming = item } label: { Label("Umbenennen", systemImage: "pencil") }
                            }
                            .contextMenu {
                                ShareLink(item: item.url) { Label("Teilen", systemImage: "square.and.arrow.up") }
                                Button { newName = item.name; renaming = item } label: { Label("Umbenennen", systemImage: "pencil") }
                                Button(role: .destructive) { library.delete(item) } label: { Label("Löschen", systemImage: "trash") }
                            }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("LiDAR Scan")
            .navigationDestination(for: ScanItem.self) { ScanDetailView(item: $0) }
            .refreshable { library.reload() }
            .onAppear { library.reload() }
            .fullScreenCover(item: $mode) { mode in
                switch mode {
                case .room: RoomScanView()
                case .lidar: LidarScanView()
                case .object: ObjectScanView()
                }
            }
            .alert("Umbenennen", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $newName)
                Button("Abbrechen", role: .cancel) { renaming = nil }
                Button("Speichern") { if let r = renaming { library.rename(r, to: newName) }; renaming = nil }
            }
        }
    }

    private func modeCard(_ m: ScanMode, title: String, text: String, symbol: String, ok: Bool) -> some View {
        Button { mode = m } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .semibold))
                    .frame(width: 48, height: 48)
                    .background(Theme.accent.opacity(ok ? 0.16 : 0.06), in: RoundedRectangle(cornerRadius: 13))
                    .foregroundStyle(ok ? Theme.accent : .secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(ok ? .primary : .secondary)
                    Text(ok ? text : "Auf diesem Gerät nicht verfügbar.").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(.vertical, 6)
        }
        .disabled(!ok)
        .listRowBackground(Theme.card)
    }

    private func row(_ item: ScanItem) -> some View {
        HStack(spacing: 12) {
            Image(systemName: item.symbol)
                .frame(width: 36, height: 36)
                .background(Theme.card2, in: RoundedRectangle(cornerRadius: 9))
                .foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).lineLimit(1)
                Text("\(item.kindLabel) · \(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .listRowBackground(Theme.card)
    }
}
