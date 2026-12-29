import AVFoundation
import PhotosUI
import SwiftUI
import Vision

struct QRLoginView: View {
    @EnvironmentObject var api: APIClient
    @Environment(\.dismiss) var dismiss

    @State private var qrJSON: String = ""
    @State private var pin: String = ""
    @State private var showScanner = false
    @State private var statusMessage: String?
    @State private var serverMessage: String?
    @State private var testingServer = false
    @State private var isSubmitting = false
    @State private var selectedPhoto: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            Form {
                Section("Serveur Android (Tailscale)") {
                    TextField("URL du serveur Android", text: $api.serverURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Clé API (API_TOKEN)", text: $api.apiToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Tester la connexion au serveur") {
                        Task {
                            testingServer = true
                            defer { testingServer = false }
                            await api.checkStatus()
                            serverMessage = api.isConnected
                                ? "Compte Pronote connecté."
                                : (api.lastError ?? "Serveur accessible. Connectez votre compte Pronote.")
                        }
                    }
                    .disabled(testingServer)
                    Text("Exemple d’adresse : http://100.64.1.2:8765")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("La clé est la valeur API_TOKEN du fichier .env dans Termux.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if let serverMessage {
                        Text(serverMessage).font(.footnote)
                    }
                }

                Section("Connexion Pronote par QR Code") {
                    Button {
                        showScanner = true
                    } label: {
                        Label("Scanner le QR code Pronote", systemImage: "qrcode.viewfinder")
                    }
                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        Label("Lire un QR depuis une image", systemImage: "photo")
                    }
                    .onChange(of: selectedPhoto) { photo in
                        Task { await readPhoto(photo) }
                    }

                    TextField("Ou coller le JSON du QR code", text: $qrJSON, axis: .vertical)
                        .lineLimit(3...5)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    SecureField("Code PIN à 4 chiffres", text: $pin)
                        .keyboardType(.numberPad)

                    if !api.hasServerConfiguration {
                        Text("Configure et teste d’abord le serveur Android ci-dessus.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            Text("Connecter Pronote")
                        }
                    }
                    .disabled(!api.hasServerConfiguration || qrJSON.isEmpty || pin.count != 4 || isSubmitting)
                }

                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Configuration")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") { dismiss() }
                }
            }
            .sheet(isPresented: $showScanner) {
                QRScannerSheet { code in
                    qrJSON = code
                    showScanner = false
                }
            }
        }
    }

    private func submit() async {
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await api.loginWithQR(qrJSON: qrJSON, pin: pin)
            statusMessage = "Connecté avec succès !"
            dismiss()
        } catch {
            statusMessage = "Erreur : \(error.localizedDescription)"
        }
    }

    private func readPhoto(_ photo: PhotosPickerItem?) async {
        do {
            guard let data = try await photo?.loadTransferable(type: Data.self) else { return }
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr]
            try VNImageRequestHandler(data: data).perform([request])
            guard let code = request.results?.compactMap(\.payloadStringValue).first else {
                statusMessage = "Aucun QR code détecté dans cette image."
                return
            }
            qrJSON = code
            statusMessage = "QR code lu. Saisissez le code PIN Pronote."
        } catch {
            statusMessage = "Impossible de lire cette image."
        }
    }
}

struct QRScannerSheet: UIViewControllerRepresentable {
    var onScan: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerViewController {
        let vc = ScannerViewController()
        vc.onScan = onScan
        return vc
    }

    func updateUIViewController(_ uiViewController: ScannerViewController, context: Context) {}
}

final class ScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onScan: ((String) -> Void)?
    private var captureSession: AVCaptureSession?

    override func viewDidLoad() {
        super.viewDidLoad()
        let session = AVCaptureSession()
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }

        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
        }

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.frame = view.layer.bounds
        preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(preview)

        captureSession = session
        DispatchQueue.global(qos: .userInitiated).async {
            session.startRunning()
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = obj.stringValue else { return }
        captureSession?.stopRunning()
        onScan?(value)
    }
}
