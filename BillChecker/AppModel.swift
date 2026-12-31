import BillCore
import Foundation
import SwiftUI

enum PriceMode: String, CaseIterable, Identifiable {
    case snapshot, online, off
    var id: String { rawValue }
}

struct ScannedDocument: Identifiable {
    let id = UUID()
    var name: String
    var rows: [String]
    var analysis: Analysis
}

@MainActor
final class AppModel: ObservableObject {
    @AppStorage("lang") var langCode: String = Lang.device.rawValue
    @AppStorage("priceMode") var priceModeRaw: String = PriceMode.snapshot.rawValue
    @AppStorage("selfPay") var selfPay = false
    @Published var gfeText = ""
    @Published var documents: [ScannedDocument] = []
    @Published var busy = false
    @Published var error: String?

    var lang: Lang { Lang(rawValue: langCode) ?? .en }
    var priceMode: PriceMode { PriceMode(rawValue: priceModeRaw) ?? .snapshot }
    func t(_ en: String, _ es: String) -> String { UI.t(en, es, lang) }
    func usd(_ d: Decimal) -> String { Money.format(d, locale: lang.locale) }

    lazy var snapshot: FixturePriceSource? = try? FixturePriceSource()
    lazy var live = MedicalCostMapClient(cacheDir: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("medical-cost-map"))

    var priceSource: PriceSource? { switch priceMode { case .off: nil; case .snapshot: snapshot; case .online: live } }
    var options: CheckOptions { CheckOptions(lang: lang, goodFaithEstimate: Money.parseUserInput(gfeText), selfPay: selfPay) }

    @discardableResult
    func open(url: URL, name: String? = nil) async -> UUID? {
        await readAndAdd(name: name ?? url.lastPathComponent, error: t("Couldn't read that file.", "No se pudo leer el archivo.")) {
            try TextReader.rows(fileAt: url)
        }
    }

    @discardableResult
    func open(imageData: Data, name: String) async -> UUID? {
        await readAndAdd(name: name, error: t("Couldn't read that photo.", "No se pudo leer la foto.")) {
            try TextReader.rows(imageData: imageData)
        }
    }

    @discardableResult
    func open(cgImages: [CGImage], name: String) async -> UUID? {
        await readAndAdd(name: name, error: t("Couldn't read that image.", "No se pudo leer la imagen.")) {
            try cgImages.flatMap { TextReader.rows(from: try TextReader.recognize(cgImage: $0)) }
        }
    }

    private func readAndAdd(name: String, error errorMessage: String, read: @escaping @Sendable () throws -> [String]) async -> UUID? {
        busy = true; defer { busy = false }
        do {
            let rows = try await Task.detached(priority: .userInitiated, operation: read).value
            let doc = ScannedDocument(name: name, rows: rows, analysis: await BillAnalyzer.analyze(rows: rows, options: options, prices: priceSource))
            documents.insert(doc, at: 0)
            return doc.id
        } catch {
            self.error = errorMessage
            return nil
        }
    }

    func reanalyze(_ id: UUID, hospitalCCN: String? = nil) async {
        guard let i = documents.firstIndex(where: { $0.id == id }) else { return }
        let doc = documents[i]
        let analysis = await BillAnalyzer.analyze(rows: doc.rows, options: options, prices: priceSource, hospitalCCN: hospitalCCN ?? doc.analysis.hospital?.ccn)
        if let idx = documents.firstIndex(where: { $0.id == id }) { documents[idx].analysis = analysis }
    }

    func crossFindings(for doc: ScannedDocument) -> [Finding] {
        guard doc.analysis.bill.kind != .eob else { return [] }
        return documents.filter { $0.analysis.bill.kind == .eob }.flatMap { BillChecks.crossCheck(bill: doc.analysis.bill, eob: $0.analysis.bill, lang: lang) }
    }

    func sampleURL(_ name: String) -> URL? {
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        return Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "samples") ?? Bundle.main.url(forResource: base, withExtension: ext)
    }
}

enum UI {
    static func t(_ en: String, _ es: String, _ lang: Lang) -> String { lang == .es ? es : en }
}
