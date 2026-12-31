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

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(model.t("Check a medical bill before you pay it.", "Revise una factura médica antes de pagarla.")).font(.title2.bold())
                        Text(model.t("Scan an itemized bill or your insurer's explanation of benefits. Bill Checker reads it on this phone, explains each line, flags what looks wrong and writes the letters. Your bill is never uploaded.",
                                     "Escanee una factura detallada o la explicación de beneficios de su seguro. Bill Checker la lee en este teléfono, explica cada línea, señala lo que parece estar mal y escribe las cartas. Su factura nunca se sube a internet."))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                Section(model.t("Read a bill", "Leer una factura")) {
                    if VNDocumentCameraViewController.isSupported {
                        Button { showScanner = true } label: { Label(model.t("Scan with the camera", "Escanear con la cámara"), systemImage: "doc.viewfinder") }
                    }
                    let choosePhoto = model.t("Choose a photo", "Elegir una foto")
                    PhotosPicker(selection: $photoItem, matching: .images) { Label(choosePhoto, systemImage: "photo") }
                    Button { showFiles = true } label: { Label(model.t("Open a PDF", "Abrir un PDF"), systemImage: "doc.richtext") }
                }
                if !model.documents.isEmpty {
                    Section(model.t("Your documents (on this phone only)", "Sus documentos (solo en este teléfono)")) {
                        ForEach(model.documents) { doc in NavigationLink(value: doc.id) { DocumentRow(doc: doc) } }
                            .onDelete { model.documents.remove(atOffsets: $0) }
                    }
                }
                Section {
                    ForEach(samples, id: \.0) { file, en, es in
                        Button {
                            if let u = model.sampleURL(file) { open { await model.open(url: u, name: file) } }
                        } label: { Label(model.t(en, es), systemImage: "doc.text.magnifyingglass") }
                    }
                } header: { Text(model.t("Try a made-up sample", "Pruebe con un ejemplo inventado")) } footer: {
                    Text(model.t("Samples are synthetic: every name, account and amount is invented.", "Los ejemplos son sintéticos: todos los nombres, cuentas y montos son inventados."))
                }
                Section {
                    Text(model.t("Bill Checker flags things to ask about; it can't see your medical record, so a flag isn't proof of a mistake. It never contacts anyone for you. Free and open source, from the Useful AI Lab.",
                                 "Bill Checker señala cosas para preguntar; no puede ver su expediente médico, así que una señal no es prueba de un error. Nunca contacta a nadie por usted. Gratis y de código abierto, del Useful AI Lab."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Bill Checker")
            .navigationDestination(for: UUID.self) { ResultsView(docID: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel(model.t("Settings", "Ajustes"))
                }
            }
            .overlay { if model.busy { ProgressView(model.t("Reading on your phone…", "Leyendo en su teléfono…")).padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showScanner) {
                DocumentScanner { images in
                    showScanner = false
                    if !images.isEmpty { open { await model.open(cgImages: images, name: model.t("Scanned bill", "Factura escaneada")) } }
                }.ignoresSafeArea()
            }
            .fileImporter(isPresented: $showFiles, allowedContentTypes: [.pdf, .image]) { result in
                guard case .success(let url) = result else { return }
                open {
                    let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
                    return await model.open(url: url)
                }
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                open {
                    defer { photoItem = nil }
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        return await model.open(imageData: data, name: model.t("Photo of a bill", "Foto de una factura"))
                    }
                    model.error = model.t("Couldn't read that photo.", "No se pudo leer la foto.")
                    return nil
                }
            }
            .alert(model.error ?? "", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) { Button("OK") {} }
            .onAppear(perform: openDemo)
            .onChange(of: model.documents.count) { _, _ in openDemo() }
        }
    }

    private func open(_ work: @escaping () async -> UUID?) {
        Task { if let id = await work() { path.append(id) } }
    }

    private func openDemo() {
        if DemoLaunch.screen != nil, let id = model.documents.first?.id, path.isEmpty { path.append(id) }
    }

    let samples: [(String, String, String)] = [
        ("er-itemized-photo.jpg", "Emergency room itemized bill (photo)", "Factura detallada de emergencias (foto)"),
        ("eob-out-of-network-photo.jpg", "Insurer's explanation of benefits (photo)", "Explicación de beneficios del seguro (foto)"),
        ("clinic-professional.pdf", "Doctor's office bill (PDF)", "Factura de consultorio médico (PDF)"),
        ("summary-selfpay.pdf", "Summary bill, no insurance (PDF)", "Factura resumida, sin seguro (PDF)")
    ]
}

struct DocumentRow: View {
    @EnvironmentObject var model: AppModel
    let doc: ScannedDocument
    var body: some View {
        let a = doc.analysis, problems = a.findings.filter { $0.severity == .likelyProblem }.count
        VStack(alignment: .leading, spacing: 2) {
            Text(a.hospital.map { titleCase($0.name) } ?? providerTitle(a.bill.header).nonEmpty ?? doc.name).font(.headline).lineLimit(1)
            Text("\(kindName(a.bill.kind, model.lang)) · " + model.t("\(a.bill.lines.count) lines", "\(a.bill.lines.count) líneas")).font(.caption).foregroundStyle(.secondary)
            if problems > 0 { Text(model.t("\(problems) likely problems", "\(problems) problemas probables")).font(.caption.bold()).foregroundStyle(.red) }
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

struct DocumentScanner: UIViewControllerRepresentable {
    let done: ([CGImage]) -> Void
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController(); vc.delegate = context.coordinator; return vc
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
