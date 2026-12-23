import BillCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @State private var photoItem: PhotosPickerItem?
    @State private var showFiles = false
    @State private var showScanner = false
    @State private var showSettings = false
    @State private var path = NavigationPath()

    var lang: Lang { model.lang }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(UI.t("Check a medical bill before you pay it.", "Revise una factura médica antes de pagarla.", lang))
                            .font(.title2.bold())
                        Text(UI.t("Scan an itemized bill or your insurer's explanation of benefits. Bill Checker reads it on this phone, explains each line, flags what looks wrong and writes the letters. Your bill is never uploaded.",
                                  "Escanee una factura detallada o la explicación de beneficios de su seguro. Bill Checker la lee en este teléfono, explica cada línea, señala lo que parece estar mal y escribe las cartas. Su factura nunca se sube a internet.", lang))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                Section(UI.t("Read a bill", "Leer una factura", lang)) {
                    if VNDocumentCameraViewController.isSupported {
                        Button { showScanner = true } label: { Label(UI.t("Scan with the camera", "Escanear con la cámara", lang), systemImage: "doc.viewfinder") }
                    }
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label(UI.t("Choose a photo", "Elegir una foto", lang), systemImage: "photo")
                    }
                    Button { showFiles = true } label: { Label(UI.t("Open a PDF", "Abrir un PDF", lang), systemImage: "doc.richtext") }
                }
                if !model.documents.isEmpty {
                    Section(UI.t("Your documents (on this phone only)", "Sus documentos (solo en este teléfono)", lang)) {
                        ForEach(model.documents) { doc in
                            NavigationLink(value: doc.id) { DocumentRow(doc: doc) }
                        }
                        .onDelete { model.documents.remove(atOffsets: $0) }
                    }
                }
                Section {
                    ForEach(samples, id: \.0) { file, en, es in
                        Button { Task { if let u = model.sampleURL(file) { await model.open(url: u, name: file); if let id = model.documents.first?.id { path.append(id) } } } } label: {
                            Label(UI.t(en, es, lang), systemImage: "doc.text.magnifyingglass")
                        }
                    }
                } header: {
                    Text(UI.t("Try a made-up sample", "Pruebe con un ejemplo inventado", lang))
                } footer: {
                    Text(UI.t("Samples are synthetic: every name, account and amount is invented.", "Los ejemplos son sintéticos: todos los nombres, cuentas y montos son inventados.", lang))
                }
                Section {
                    Text(UI.t("Bill Checker flags things to ask about; it can't see your medical record, so a flag isn't proof of a mistake. It never contacts anyone for you. Free and open source, from the Useful AI Lab.",
                              "Bill Checker señala cosas para preguntar; no puede ver su expediente médico, así que una señal no es prueba de un error. Nunca contacta a nadie por usted. Gratis y de código abierto, del Useful AI Lab.", lang))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Bill Checker")
            .navigationDestination(for: UUID.self) { id in ResultsView(docID: id) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel(UI.t("Settings", "Ajustes", lang))
                }
            }
            .overlay { if model.busy { ProgressView(UI.t("Reading on your phone…", "Leyendo en su teléfono…", lang)).padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showScanner) {
                DocumentScanner { images in
                    showScanner = false
                    guard !images.isEmpty else { return }
                    Task { await model.open(cgImages: images, name: UI.t("Scanned bill", "Factura escaneada", lang)); if let id = model.documents.first?.id { path.append(id) } }
                }
                .ignoresSafeArea()
            }
            .fileImporter(isPresented: $showFiles, allowedContentTypes: [.pdf, .image]) { result in
                guard case .success(let url) = result else { return }
                Task {
                    let ok = url.startAccessingSecurityScopedResource()
                    defer { if ok { url.stopAccessingSecurityScopedResource() } }
                    await model.open(url: url)
                    if let id = model.documents.first?.id { path.append(id) }
                }
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let src = CGImageSourceCreateWithData(data as CFData, nil),
                       let img = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldAllowFloat: false] as CFDictionary) {
                        await model.open(cgImages: [orientedImage(img, source: src)], name: UI.t("Photo of a bill", "Foto de una factura", lang))
                        if let id = model.documents.first?.id { path.append(id) }
                    }
                    photoItem = nil
                }
            }
            .alert(model.error ?? "", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) { Button("OK") {} }
            .onAppear {
                if DemoLaunch.screen != nil, let id = model.documents.first?.id, path.isEmpty { path.append(id) }
            }
            .onChange(of: model.documents.count) { _, _ in
                if DemoLaunch.screen != nil, let id = model.documents.first?.id, path.isEmpty { path.append(id) }
            }
        }
    }

    let samples: [(String, String, String)] = [
        ("er-itemized-photo.jpg", "Emergency room itemized bill (photo)", "Factura detallada de emergencias (foto)"),
        ("eob-out-of-network-photo.jpg", "Insurer's explanation of benefits (photo)", "Explicación de beneficios del seguro (foto)"),
        ("clinic-professional.pdf", "Doctor's office bill (PDF)", "Factura de consultorio médico (PDF)"),
        ("summary-selfpay.pdf", "Summary bill, no insurance (PDF)", "Factura resumida, sin seguro (PDF)")
    ]

    /// Photos carry an EXIF orientation; Vision needs the pixels upright.
    func orientedImage(_ img: CGImage, source: CGImageSource) -> CGImage {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let raw = props[kCGImagePropertyOrientation] as? UInt32, raw != 1,
              let orientation = CGImagePropertyOrientation(rawValue: raw) else { return img }
        let ci = CIImage(cgImage: img).oriented(orientation)
        return CIContext().createCGImage(ci, from: ci.extent) ?? img
    }
}

struct DocumentRow: View {
    @EnvironmentObject var model: AppModel
    let doc: ScannedDocument
    var body: some View {
        let a = doc.analysis
        let problems = a.findings.filter { $0.severity == .likelyProblem }.count
        VStack(alignment: .leading, spacing: 2) {
            Text(a.hospital?.name ?? a.bill.header.providerLines.first ?? doc.name).font(.headline).lineLimit(1)
            Text("\(kindName(a.bill.kind, model.lang)) · " + UI.t("\(a.bill.lines.count) lines", "\(a.bill.lines.count) líneas", model.lang))
                .font(.caption).foregroundStyle(.secondary)
            if problems > 0 {
                Text(UI.t("\(problems) likely problems", "\(problems) problemas probables", model.lang)).font(.caption.bold()).foregroundStyle(.red)
            }
        }
    }
}

func kindName(_ k: DocumentKind, _ lang: Lang) -> String {
    switch k {
    case .hospitalItemized: return UI.t("Hospital itemized bill", "Factura detallada del hospital", lang)
    case .professional: return UI.t("Doctor's bill", "Factura del médico", lang)
    case .summaryStatement: return UI.t("Summary bill (no codes)", "Factura resumida (sin códigos)", lang)
    case .eob: return UI.t("Explanation of benefits", "Explicación de beneficios", lang)
    }
}

/// VisionKit's document camera: finds the page edges and straightens it, on the device.
struct DocumentScanner: UIViewControllerRepresentable {
    let done: ([CGImage]) -> Void
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }
    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: ([CGImage]) -> Void
        init(done: @escaping ([CGImage]) -> Void) { self.done = done }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            done((0..<scan.pageCount).compactMap { scan.imageOfPage(at: $0).cgImage })
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { done([]) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { done([]) }
    }
}
