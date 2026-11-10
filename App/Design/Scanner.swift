import SwiftUI
import VisionKit

/// The barcode scanner: the camera when the device has one, else a field to
/// type the code. `found` gets the digits once.
struct Scanner: View {
    let found: (String) -> Void
    @State private var code = ""
    @State private var failed = false

    private var camera: Bool {
        !failed && DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    init(found: @escaping (String) -> Void) {
        self.found = found
    }

    var body: some View {
        if camera {
            CameraScanner(found: found) { failed = true }
                .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        } else {
            VStack(alignment: .leading, spacing: Space.l) {
                EmptyBlock(text: "Камера недоступна. Введи код: цифры под штрихкодом на упаковке.")
                TextField("Штрихкод", text: $code)
                    .keyboardType(.numberPad)
                    .font(Typo.number(20, .medium))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, Space.l)
                    .frame(minHeight: 54)
                    .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
                    .accessibilityLabel("Штрихкод")
                InkButton(title: "Добавить") { send() }
                    .opacity(valid ? 1 : 0.4)
                    .disabled(!valid)
            }
        }
    }

    private var valid: Bool { FoodModel.validCode(code) }

    private func send() {
        guard valid else { return }
        found(code)
    }
}

/// The sheet around the scanner, with the title and a way out.
struct ScannerSheet: View {
    let found: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            HStack {
                Text("Сканер штрихкода").font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.ink2)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Закрыть")
            }
            Scanner(found: found)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.edge)
        .padding(.top, Space.m)
        .background(Palette.fog.ignoresSafeArea())
        .presentationDetents([.large])
    }
}

/// Holds the scanner as a child: scanning starts once the view is on screen
/// (before that it can throw) and stops when it leaves.
private final class ScanHost: UIViewController {
    let scanner = DataScannerViewController(
        recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])],
        qualityLevel: .balanced, recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false)
    var failed: () -> Void = {}

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(scanner)
        scanner.view.frame = view.bounds
        scanner.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(scanner.view)
        scanner.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // A second appearance (a sheet over it went away) finds it running.
        guard !scanner.isScanning else { return }
        do {
            try scanner.startScanning()
        } catch {
            // The camera may still be held by the view leaving: once more,
            // a moment later, before falling back to typing the code.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, !self.scanner.isScanning else { return }
                do { try self.scanner.startScanning() } catch { self.failed() }
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        scanner.stopScanning()
    }
}

private struct CameraScanner: UIViewControllerRepresentable {
    let found: (String) -> Void
    let failed: () -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        let host = ScanHost()
        host.scanner.delegate = context.coordinator
        host.failed = failed
        return host
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(found: found) }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let found: (String) -> Void
        private var done = false

        init(found: @escaping (String) -> Void) {
            self.found = found
        }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            guard !done else { return }
            for case let .barcode(barcode) in items {
                if let code = barcode.payloadStringValue, FoodModel.validCode(code) {
                    done = true
                    scanner.stopScanning()
                    found(code)
                    return
                }
            }
        }
    }
}
