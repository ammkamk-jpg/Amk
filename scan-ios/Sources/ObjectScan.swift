import SwiftUI
import RealityKit

/// Apple Object Capture (iOS 17+): guided photo capture around an object, then on-device
/// photogrammetry into a textured USDZ model.
@MainActor
final class ObjectScanModel: ObservableObject {
    enum Step: Equatable { case capturing, reconstructing, done, failed(String) }

    @Published var session: ObjectCaptureSession?
    @Published var step: Step = .capturing
    @Published var stateText = "Starte…"
    @Published var passDone = false
    @Published var canDetect = false
    @Published var canCapture = false
    @Published var capturing = false
    @Published var progress: Double = 0
    @Published var shots = 0

    private var images: URL?
    private var checkpoint: URL?
    private var timer: Timer?
    private var reconstruction: Task<Void, Never>?
    var output: URL?

    func start(library: ScanLibrary) {
        let imgs = library.workFolder("capture-images")
        let cp = library.workFolder("capture-checkpoint")
        images = imgs
        checkpoint = cp
        let s = ObjectCaptureSession()
        var config = ObjectCaptureSession.Configuration()
        config.checkpointDirectory = cp
        s.start(imagesDirectory: imgs, configuration: config)
        session = s
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll(library: library) }
        }
    }

    private func poll(library: ScanLibrary) {
        guard let s = session else { return }
        passDone = s.userCompletedScanPass
        shots = s.numberOfShotsTaken
        canDetect = false; canCapture = false; capturing = false
        switch s.state {
        case .initializing: stateText = "Starte…"
        case .ready: stateText = "Objekt in die Mitte, dann „Erkennen“"; canDetect = true
        case .detecting: stateText = "Rahmen passt? Dann „Aufnahme starten“"; canCapture = true
        case .capturing: stateText = passDone ? "Runde fertig" : "Langsam einmal ums Objekt gehen"; capturing = true
        case .finishing: stateText = "Speichere Fotos…"
        case .completed:
            timer?.invalidate(); timer = nil
            if step == .capturing { reconstruct(library: library) }
        case .failed(let error):
            timer?.invalidate(); timer = nil
            step = .failed(error.localizedDescription)
        @unknown default: break
        }
    }

    private func reconstruct(library: ScanLibrary) {
        guard let images else { return }
        step = .reconstructing
        session = nil // frees the camera
        let out = library.newURL(prefix: "Objekt", ext: "usdz")
        let cp = checkpoint
        reconstruction = Task {
            do {
                var config = PhotogrammetrySession.Configuration()
                if let cp { config.checkpointDirectory = cp }
                let photo = try PhotogrammetrySession(input: images, configuration: config)
                try photo.process(requests: [.modelFile(url: out, detail: .reduced)])
                for try await event in photo.outputs {
                    switch event {
                    case .requestProgress(_, let fraction):
                        progress = fraction
                    case .requestError(_, let error):
                        step = .failed(error.localizedDescription)
                    case .processingComplete:
                        if case .reconstructing = step {
                            output = out
                            step = .done
                            library.reload()
                        }
                    case .processingCancelled:
                        step = .failed("Abgebrochen")
                    default:
                        break
                    }
                }
            } catch {
                step = .failed(error.localizedDescription)
            }
        }
    }

    func detect() { _ = session?.startDetecting() }
    func capture() { _ = session?.startCapturing() }
    func finish() { session?.finish() }
    func cancel() {
        timer?.invalidate(); timer = nil
        session?.cancel()
        reconstruction?.cancel()
    }
}

struct ObjectScanView: View {
    @EnvironmentObject var library: ScanLibrary
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = ObjectScanModel()

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            switch model.step {
            case .capturing:
                if let session = model.session {
                    ObjectCaptureView(session: session).ignoresSafeArea()
                }
                captureControls
            case .reconstructing:
                VStack(spacing: 16) {
                    ProgressView(value: model.progress).frame(maxWidth: 260)
                    Text("3D-Modell wird berechnet… \(Int(model.progress * 100)) %").monospacedDigit()
                    Text("Das dauert ein paar Minuten. App offen lassen.").font(.footnote).foregroundStyle(.secondary)
                    Button("Abbrechen", role: .cancel) { model.cancel(); dismiss() }.padding(.top, 10)
                }
            case .done:
                VStack(spacing: 16) {
                    if let url = model.output { ModelViewer(url: url).frame(maxHeight: 420).clipShape(RoundedRectangle(cornerRadius: 16)) }
                    Text("Gespeichert in „Meine Scans“").foregroundStyle(.secondary)
                    Button { dismiss() } label: { Text("Fertig").bold().frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                }.padding()
            case .failed(let why):
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundStyle(.orange)
                    Text("Hat nicht geklappt").font(.headline)
                    Text(why).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Schließen") { dismiss() }.buttonStyle(.bordered)
                }.padding()
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true; model.start(library: library) }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; if model.step != .done { model.cancel() } }
    }

    private var captureControls: some View {
        VStack(spacing: 12) {
            HStack {
                CircleButton(symbol: "xmark") { model.cancel(); dismiss() }
                Spacer()
                Pill(text: "\(model.shots) Fotos")
            }
            Spacer()
            Text(model.stateText).font(.footnote.weight(.semibold))
                .padding(10).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            if model.canDetect {
                Button { model.detect() } label: { Text("Erkennen").bold().frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
            } else if model.canCapture {
                Button { model.capture() } label: { Text("Aufnahme starten").bold().frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
            } else if model.capturing {
                Button { model.finish() } label: {
                    Text(model.passDone ? "Fertig, 3D berechnen" : "Jetzt beenden (\(model.shots) Fotos)").bold().frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(model.shots < 20)
            }
        }
        .padding()
    }
}
