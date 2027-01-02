import AVFoundation
import SwiftUI

/// The first screen: point the phone at the code on the computer.
///
/// finances runs on your own computer (a Mac, a Raspberry Pi) and never on a
/// server of anyone's. This app is a read-only window onto it over the home
/// Wi-Fi, opened by the key in that code.
struct ConnectView: View {
    @Environment(Store.self) private var store
    @State private var scanning = false
    @State private var link = ""
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("f")
                    .font(.fr(26, .light))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Theme.accentDeep, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityHidden(true)
                    .padding(.top, 24)

                ScreenHeader(title: store.refused ? "Scan the new code" : "Your money, from your own computer")

                Text(store.refused
                     ? (store.error ?? "")
                     : "finances runs on your computer and reads your statements there. This app shows the same numbers, read-only, over your home Wi-Fi.")
                    .font(.fr(17))
                    .foregroundStyle(Theme.ink2)

                VStack(alignment: .leading, spacing: 16) {
                    Step(n: 1, title: "Start finances on your computer",
                         text: "On a Mac or a Raspberry Pi: finances web --phone")
                    Step(n: 2, title: "Open the phone button",
                         text: "In the dashboard's header. It shows a code and a link.")
                    Step(n: 3, title: "Scan it here",
                         text: "This phone keeps the key. Turning the phone view off on the computer signs it out.")
                }
                .card()

                Button {
                    scanning = true
                } label: {
                    Label("Scan the code", systemImage: "qrcode.viewfinder")
                        .font(.fr(17, .semibold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .disabled(busy)

                VStack(alignment: .leading, spacing: 10) {
                    Text("Or paste the link").font(.label).foregroundStyle(Theme.ink2)
                    HStack(spacing: 8) {
                        TextField("The link", text: $link,
                                  prompt: Text(verbatim: "http://192.168.1.20:8787/?key=…").foregroundStyle(Theme.ink3))
                            .font(.fr(16))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .submitLabel(.go)
                            .onSubmit { open(link) }
                            .padding(.horizontal, 14)
                            .frame(height: 48)
                            .background(Theme.inset, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        Button("Open") { open(link) }
                            .font(.fr(16, .semibold))
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .controlSize(.large)
                            .disabled(busy || link.isEmpty)
                    }
                }
                .card()

                if busy {
                    HStack(spacing: 10) { ProgressView(); Text("Asking your computer…").font(.label) }
                        .foregroundStyle(Theme.ink3)
                }
                if let problem { Notice(text: problem) }

                if !store.refused {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("No computer set up yet?").font(.label).foregroundStyle(Theme.ink2)
                        Button {
                            Task { await store.startDemo() }
                        } label: {
                            Label("Try it with made-up data", systemImage: "sparkles")
                                .font(.fr(16, .semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .disabled(busy)
                        Text("A year of invented statements, kept in this app. Nothing is fetched.")
                            .font(.meta).foregroundStyle(Theme.ink3)
                    }
                    .card()
                }

                if store.refused {
                    Button("Forget this computer", role: .destructive) { store.disconnect() }
                        .font(.label)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Mist())
        .sheet(isPresented: $scanning) {
            ScannerSheet { found in
                scanning = false
                open(found)
            }
        }
    }

    private func open(_ text: String) {
        guard !busy else { return }
        busy = true
        problem = nil
        Task {
            problem = await store.connect(link: text)
            busy = false
        }
    }
}

private struct Step: View {
    let n: Int
    let title: String
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(n)")
                .font(.fr(14, .semibold))
                .foregroundStyle(Theme.accentText)
                .frame(width: 34, height: 34)
                .background(Theme.accentSoft, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title).foregroundStyle(Theme.ink)
                Text(text).font(.label).foregroundStyle(Theme.ink3)
            }
        }
    }
}

// MARK: - Scanner

private struct ScannerSheet: View {
    let onFound: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var allowed: Bool?

    var body: some View {
        NavigationStack {
            Group {
                switch allowed {
                case .some(true):
                    Scanner(onFound: onFound).ignoresSafeArea()
                case .some(false):
                    ContentUnavailableView("No camera to scan with",
                                           systemImage: "camera.slash",
                                           description: Text("Allow the camera in Settings, or paste the link instead."))
                case .none:
                    ProgressView()
                }
            }
            .navigationTitle("Scan the code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .task {
            guard AVCaptureDevice.default(for: .video) != nil else { allowed = false; return }
            allowed = await AVCaptureDevice.requestAccess(for: .video)
        }
    }
}

private struct Scanner: UIViewControllerRepresentable {
    let onFound: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let c = ScannerController()
        c.onFound = onFound
        return c
    }
    func updateUIViewController(_ controller: ScannerController, context: Context) {}
}

final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onFound: ((String) -> Void)?
    private let session = AVCaptureSession()
    private var preview: AVCaptureVideoPreviewLayer?
    private var done = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { return }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(layer)
        preview = layer
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        let session = session
        DispatchQueue.global(qos: .userInitiated).async { if !session.isRunning { session.startRunning() } }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        let session = session
        DispatchQueue.global(qos: .userInitiated).async { if session.isRunning { session.stopRunning() } }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        guard !done, let code = objects.compactMap({ $0 as? AVMetadataMachineReadableCodeObject }).first?.stringValue
        else { return }
        done = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onFound?(code)
    }
}
