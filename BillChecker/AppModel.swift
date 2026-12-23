import BillCore
import Foundation
import SwiftUI

/// How the app gets prices to compare with. Off by default for the live site: like any web request it shows Medical Cost
/// Map's server your IP address, and the files requested show which billing codes and which 3-digit ZIP prefix (never the bill).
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

    lazy var snapshot: FixturePriceSource? = try? FixturePriceSource()
    lazy var live: MedicalCostMapClient = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("medical-cost-map")
        return MedicalCostMapClient(cacheDir: caches)
    }()

    var priceSource: PriceSource? {
        switch priceMode {
        case .off: return nil
        case .snapshot: return snapshot
        case .online: return live
        }
    }

    var options: CheckOptions {
        CheckOptions(lang: lang, goodFaithEstimate: Money.parse(gfeText.contains(".") ? gfeText : gfeText + ".00"), selfPay: selfPay)
    }

    /// Reads a file on the device (PDF or image), then analyzes it. Nothing leaves the phone except, in online price
    /// mode, the code lookups described above.
    func open(url: URL, name: String? = nil) async {
        busy = true
        defer { busy = false }
        do {
            let rows = try await Task.detached(priority: .userInitiated) { try TextReader.rows(fileAt: url) }.value
            await add(rows: rows, name: name ?? url.lastPathComponent)
        } catch {
            self.error = lang == .es ? "No se pudo leer el archivo." : "Couldn't read that file."
        }
    }

    func open(cgImages: [CGImage], name: String) async {
        busy = true
        defer { busy = false }
        do {
            let rows = try await Task.detached(priority: .userInitiated) { () -> [String] in
                var all: [String] = []
                for img in cgImages { all += TextReader.rows(from: try TextReader.recognize(cgImage: img)) }
                return all
            }.value
            await add(rows: rows, name: name)
        } catch {
            self.error = lang == .es ? "No se pudo leer la imagen." : "Couldn't read that image."
        }
    }

    func add(rows: [String], name: String) async {
        let analysis = await BillAnalyzer.analyze(rows: rows, options: options, prices: priceSource)
        documents.insert(ScannedDocument(name: name, rows: rows, analysis: analysis), at: 0)
    }

    /// Re-run after the user picks a different hospital or changes settings.
    func reanalyze(_ id: UUID, hospitalCCN: String? = nil) async {
        guard let i = documents.firstIndex(where: { $0.id == id }) else { return }
        let doc = documents[i]
        let ccn = hospitalCCN ?? doc.analysis.hospital?.ccn
        documents[i].analysis = await BillAnalyzer.analyze(rows: doc.rows, options: options, prices: priceSource, hospitalCCN: ccn)
    }

    /// Extra findings when a bill and an EOB for the same care are both open.
    func crossFindings(for doc: ScannedDocument) -> [Finding] {
        guard doc.analysis.bill.kind != .eob else { return [] }
        return documents.filter { $0.analysis.bill.kind == .eob }.flatMap { BillChecks.crossCheck(bill: doc.analysis.bill, eob: $0.analysis.bill, lang: lang) }
    }

    func sampleURL(_ name: String) -> URL? {
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        return Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "samples") ?? Bundle.main.url(forResource: base, withExtension: ext)
    }
}

/// UI words. The checks' and letters' wording is in BillCore (L10n); these are the screens'.
enum UI {
    static func t(_ en: String, _ es: String, _ lang: Lang) -> String { lang == .es ? es : en }
}
