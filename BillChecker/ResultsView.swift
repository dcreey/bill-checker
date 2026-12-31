import BillCore
import SwiftUI

struct ResultsView: View {
    @EnvironmentObject var model: AppModel
    let docID: UUID
    @State private var showLetters = false
    @State private var showHospitalPicker = false
    @State private var selectedLine: LineItem?

    var body: some View {
        if let doc = model.documents.first(where: { $0.id == docID }) { content(doc) }
        else { Text(model.t("This document was closed.", "Este documento fue cerrado.")) }
    }

    func content(_ doc: ScannedDocument) -> some View {
        let a = doc.analysis, findings = Finding.sorted(model.crossFindings(for: doc) + a.findings)
        return List {
            Section { SummaryCard(analysis: a, findings: findings, onPickHospital: { showHospitalPicker = true }) }
            if !findings.isEmpty {
                Section(model.t("What to ask about", "Qué preguntar")) { ForEach(findings) { FindingRow(finding: $0) } }
            } else {
                Section { Label(model.t("Nothing stood out. That doesn't prove the bill is right: compare it with your insurer's explanation of benefits.", "Nada llamó la atención. Eso no prueba que la factura sea correcta: compárela con la explicación de beneficios de su seguro."), systemImage: "checkmark.seal") }
            }
            Section(model.t("Every line", "Todas las líneas")) {
                ForEach(a.bill.lines) { line in
                    Button { selectedLine = line } label: { LineRow(line: line, comparison: a.comparisons[line.id], flags: a.findings(forLine: line.id)) }.buttonStyle(.plain)
                }
                if a.bill.lines.isEmpty { Text(model.t("No charges were found. Try a clearer photo, flat and well lit.", "No se encontraron cargos. Intente con una foto más clara, plana y bien iluminada.")).foregroundStyle(.secondary) }
            }
            if !a.bill.unreadRows.isEmpty {
                Section {
                    ForEach(a.bill.unreadRows, id: \.self) { Text($0).font(.caption.monospaced()) }
                } header: { Text(model.t("Rows not read", "Filas no leídas")) } footer: {
                    Text(model.t("These rows had amounts but weren't understood as charges or totals. Check them yourself.", "Estas filas tenían montos pero no se entendieron como cargos ni totales. Revíselas usted."))
                }
            }
            Section { PriceSourceNote(analysis: a) }
        }
        .navigationTitle(kindName(a.bill.kind, model.lang))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button { showLetters = true } label: { Label(model.t("Write a letter", "Escribir una carta"), systemImage: "envelope").frame(maxWidth: .infinity).padding(.vertical, 6) }
                .buttonStyle(.borderedProminent).padding(.horizontal).padding(.bottom, 4)
        }
        .sheet(isPresented: $showLetters) { LettersView(doc: doc, findings: findings) }
        .sheet(item: $selectedLine) { LineDetailView(line: $0, analysis: a) }
        .sheet(isPresented: $showHospitalPicker) { HospitalPicker(doc: doc) }
        .onAppear {
            if DemoLaunch.screen == "letters" { showLetters = true }
            else if DemoLaunch.screen == "line" { selectedLine = a.bill.lines.first }
        }
    }
}

struct SummaryCard: View {
    @EnvironmentObject var model: AppModel
    let analysis: Analysis
    let findings: [Finding]
    let onPickHospital: () -> Void
    var body: some View {
        let a = analysis
        let likely = findings.filter { $0.severity == .likelyProblem }
        let asks = findings.filter { $0.severity == .worthAsking }.count
        let stake = Finding.totalAtStake(likely)
        VStack(alignment: .leading, spacing: 10) {
            Text(a.hospital.map { titleCase($0.name) } ?? providerTitle(a.bill.header)).font(.headline).lineLimit(2)
            if a.bill.kind != .eob {
                HStack {
                    Image(systemName: "building.2")
                    if let h = a.hospital {
                        Text(model.t("Prices from: \(titleCase(h.name))", "Precios de: \(titleCase(h.name))")).font(.subheadline)
                    } else {
                        Text(model.t("Hospital not found in the price data", "Hospital no encontrado en los datos de precios")).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(model.t("Change", "Cambiar"), action: onPickHospital).font(.subheadline)
                }
            }
            HStack(spacing: 16) {
                stat("\(likely.count)", model.t("likely problems", "problemas probables"), likely.isEmpty ? .secondary : .red)
                stat("\(asks)", model.t("worth asking", "para preguntar"), asks > 0 ? .orange : .secondary)
                if let bal = a.bill.summary.balanceDue { stat(model.usd(bal), model.t("balance due", "saldo"), .primary) }
            }
            if stake > 0 {
                Text(model.t("Up to \(model.usd(stake)) may be wrong.", "Hasta \(model.usd(stake)) podría estar mal.")).font(.subheadline.bold())
            }
        }
        .padding(.vertical, 4)
    }
    func stat(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading) {
            Text(value).font(.title3.bold()).foregroundStyle(color)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

extension Finding.Severity {
    var icon: String { self == .likelyProblem ? "exclamationmark.triangle.fill" : self == .worthAsking ? "questionmark.circle.fill" : "info.circle" }
    var color: Color { self == .likelyProblem ? .red : self == .worthAsking ? .orange : .blue }
}

struct FindingRow: View {
    @EnvironmentObject var model: AppModel
    let finding: Finding
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: finding.severity.icon).foregroundStyle(finding.severity.color).font(.title3).frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(finding.title).font(.subheadline.bold())
                Text(finding.detail).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let a = finding.amountAtStake, a > 0 {
                    Text(model.t("Amount in question: \(model.usd(a))", "Monto en cuestión: \(model.usd(a))")).font(.caption.bold())
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

struct LineRow: View {
    @EnvironmentObject var model: AppModel
    let line: LineItem
    let comparison: PriceComparison?
    let flags: [Finding]
    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if let c = line.code { Text(c.code).font(.caption.monospaced().bold()).padding(.horizontal, 4).background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 4)) }
                    if let r = line.revenueCode { Text(r).font(.caption.monospaced()).foregroundStyle(.secondary) }
                    if let d = line.date { Text(d).font(.caption).foregroundStyle(.secondary) }
                }
                Text(plainName(line, model.lang)).font(.subheadline)
                if !line.description.isEmpty { Text(line.description).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                if let c = comparison { PriceContext(c: c, compact: true) }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(model.usd(line.amount)).font(.subheadline.monospacedDigit().bold())
                if line.units != 1 { Text("× \(formatUnits(line.units))").font(.caption).foregroundStyle(.secondary) }
                if let worst = flags.map(\.severity).max() { Image(systemName: worst.icon).foregroundStyle(worst.color) }
            }
        }
        .contentShape(Rectangle())
    }
}

func plainName(_ line: LineItem, _ lang: Lang) -> String {
    if let c = line.code { return Codebook.shared.explain(c, lang: lang).text }
    if let r = line.revenueCode, let d = RevenueCodes.describe(r, lang: lang) { return d }
    return line.eob?.allowed != nil ? UI.t("Service", "Servicio", lang) : line.description
}

struct PriceContext: View {
    @EnvironmentObject var model: AppModel
    let c: PriceComparison
    var compact: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let h = c.hospital {
                if let list = h.listCeiling {
                    Text(model.t("Hospital's published list price: up to \(model.usd(Decimal(list)))", "Precio de lista publicado por el hospital: hasta \(model.usd(Decimal(list)))"))
                        .foregroundStyle(c.verdict == .aboveListPrice ? .red : .secondary)
                }
                if let neg = h.neg_median {
                    Text(model.t("Insurers typically pay here: \(model.usd(Decimal(neg)))", "Lo que suelen pagar los seguros aquí: \(model.usd(Decimal(neg)))")).foregroundStyle(.secondary)
                }
                if !compact, let cash = h.cash {
                    Text(model.t("Cash price: \(model.usd(Decimal(cash)))", "Precio en efectivo: \(model.usd(Decimal(cash)))")).foregroundStyle(.secondary)
                }
            } else if let m = c.areaMedianList, c.areaListCount > 0 {
                Text(model.t("Nearby hospitals' list price (median of \(c.areaListCount)): \(model.usd(Decimal(m)))", "Precio de lista de hospitales cercanos (mediana de \(c.areaListCount)): \(model.usd(Decimal(m)))"))
                    .foregroundStyle(c.verdict == .aboveAreaPrices ? .orange : .secondary)
            }
            if c.units > 1 { Text(model.t("per unit; billed \(model.usd(c.billedPerUnit)) per unit", "por unidad; cobrado \(model.usd(c.billedPerUnit)) por unidad")).foregroundStyle(.secondary) }
        }
        .font(.caption)
    }
}

struct PriceSourceNote: View {
    @EnvironmentObject var model: AppModel
    let analysis: Analysis
    var body: some View {
        let build = analysis.priceBuild?.nonEmpty
        VStack(alignment: .leading, spacing: 4) {
            switch model.priceMode {
            case .off:
                Text(model.t("Price comparison is off (Settings).", "La comparación de precios está apagada (Ajustes)."))
            case .snapshot:
                Text(model.t("Prices: Medical Cost Map's bundled sample (a few hospitals near Pittsburgh\(build.map { ", build \($0)" } ?? "")). Turn on online prices in Settings for other hospitals.",
                             "Precios: muestra incluida de Medical Cost Map (algunos hospitales cerca de Pittsburgh\(build.map { ", versión \($0)" } ?? "")). Active los precios en línea en Ajustes para otros hospitales."))
            case .online:
                Text(model.t("Prices: Medical Cost Map (medical-costs.usefulailab.org), from prices hospitals must publish.\(build.map { " Build \($0)." } ?? "")",
                             "Precios: Medical Cost Map (medical-costs.usefulailab.org), de los precios que los hospitales deben publicar.\(build.map { " Versión \($0)." } ?? "")"))
            }
            if let e = analysis.priceError { Text(model.t("Couldn't get prices: \(e)", "No se pudieron obtener precios: \(e)")).foregroundStyle(.orange) }
            Text(model.t("CPT codes are shown by number with our own plain words; the AMA's official descriptions aren't shown. HCPCS descriptions are CMS's.",
                         "Los códigos CPT se muestran por número con nuestras propias palabras; no se muestran las descripciones oficiales de la AMA. Las descripciones HCPCS son de CMS."))
        }
        .font(.caption).foregroundStyle(.secondary)
    }
}

struct HospitalPicker: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    let doc: ScannedDocument
    @State private var all: [Hospital] = []
    @State private var query = ""
    var body: some View {
        NavigationStack {
            List {
                if !doc.analysis.hospitalCandidates.isEmpty && query.isEmpty {
                    Section(model.t("Best matches", "Mejores coincidencias")) { ForEach(doc.analysis.hospitalCandidates) { row($0) } }
                }
                Section(model.t("All hospitals in the price data", "Todos los hospitales en los datos de precios")) {
                    ForEach(all.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || ($0.city ?? "").localizedCaseInsensitiveContains(query) || ($0.zip ?? "").hasPrefix(query) }.prefix(200)) { row($0) }
                }
            }
            .searchable(text: $query, prompt: model.t("Name, city or ZIP", "Nombre, ciudad o código postal"))
            .navigationTitle(model.t("Which hospital?", "¿Qué hospital?"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(model.t("Cancel", "Cancelar")) { dismiss() } } }
            .task { all = ((try? await model.priceSource?.hospitals()) ?? []).sorted { $0.name < $1.name } }
        }
    }
    func row(_ h: Hospital) -> some View {
        Button { Task { await model.reanalyze(doc.id, hospitalCCN: h.ccn); dismiss() } } label: {
            VStack(alignment: .leading) {
                Text(titleCase(h.name))
                Text([h.city?.capitalized, h.state, h.zip].compactMap { $0 }.joined(separator: " ")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

func providerTitle(_ h: BillHeader) -> String {
    ["ITEMIZED STATEMENT", "EXPLANATION OF BENEFITS", "PATIENT STATEMENT", "STATEMENT", "INVOICE"]
        .reduce(h.providerLines.first ?? "") { $0.replacingOccurrences(of: $1, with: "", options: .caseInsensitive) }
        .trimmingCharacters(in: .whitespaces)
}
