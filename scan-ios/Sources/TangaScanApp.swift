import SwiftUI

@main
struct TangaScanApp: App {
    @StateObject private var library = ScanLibrary()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(library)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}

enum Theme {
    static let accent = Color(red: 0.35, green: 0.78, blue: 0.96)
    static let card = Color(red: 0.09, green: 0.11, blue: 0.15)
    static let card2 = Color(red: 0.13, green: 0.16, blue: 0.21)
    static let bg = Color(red: 0.05, green: 0.07, blue: 0.09)
    static let ok = Color(red: 0.29, green: 0.87, blue: 0.50)
}

/// "3,42 m" / "86 cm"
func meters(_ value: Float) -> String {
    if value < 1 { return "\(Int((value * 100).rounded())) cm" }
    let f = NumberFormatter()
    f.locale = Locale(identifier: "de_DE")
    f.minimumFractionDigits = 2
    f.maximumFractionDigits = 2
    return (f.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)) + " m"
}
