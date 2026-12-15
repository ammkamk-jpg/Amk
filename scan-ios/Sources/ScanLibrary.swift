import Foundation
import SwiftUI

/// One saved scan file (OBJ mesh, USDZ model or PNG floor plan) in the app's Documents folder.
/// The folder is visible in the Files app ("Auf meinem iPhone" › LiDAR Scan).
struct ScanItem: Identifiable, Hashable {
    let url: URL
    let date: Date
    let size: Int64

    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }
    var ext: String { url.pathExtension.lowercased() }
    var kindLabel: String {
        switch ext {
        case "obj": return "LiDAR-Mesh"
        case "usdz": return "3D-Modell"
        case "png": return "Grundriss"
        case "json": return "Maße"
        default: return ext.uppercased()
        }
    }
    var symbol: String {
        switch ext {
        case "obj": return "cube.transparent"
        case "usdz": return "cube"
        case "png": return "square.split.bottomrightquarter"
        default: return "doc"
        }
    }
}

@MainActor
final class ScanLibrary: ObservableObject {
    @Published private(set) var items: [ScanItem] = []
    let folder: URL

    init() {
        folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        reload()
    }

    func reload() {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isDirectoryKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        items = urls.compactMap { url -> ScanItem? in
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true { return nil }
            return ScanItem(url: url, date: values?.contentModificationDate ?? .distantPast, size: Int64(values?.fileSize ?? 0))
        }
        .sorted { $0.date > $1.date }
    }

    /// "Raum 2026-12-04 14.05.33.usdz"
    func newURL(prefix: String, ext: String, stamp: String? = nil) -> URL {
        folder.appendingPathComponent("\(prefix) \(stamp ?? Self.stamp()).\(ext)")
    }

    static func stamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return f.string(from: Date())
    }

    func delete(_ item: ScanItem) {
        try? FileManager.default.removeItem(at: item.url)
        reload()
    }

    func rename(_ item: ScanItem, to newName: String) {
        let clean = newName.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-")
        guard !clean.isEmpty else { return }
        let target = folder.appendingPathComponent(clean).appendingPathExtension(item.ext)
        guard !FileManager.default.fileExists(atPath: target.path) else { return }
        try? FileManager.default.moveItem(at: item.url, to: target)
        reload()
    }

    /// Scratch space for photo captures (not shown in the library).
    func workFolder(_ name: String) -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
