import BillCore
import SwiftUI

struct ResultsView: View {
    @EnvironmentObject var model: AppModel
    let docID: UUID
    @State private var showLetters = false
    @State private var showHospitalPicker = false
    @State private var selectedLine: LineItem?

    var lang: Lang { model.lang }

    var body: some View {
        if let doc = model.documents.first(where: { $0.id == docID }) {
            content(doc)
        } else {
            Text(UI.t("This document was closed.", "Este documento fue cerrado.", lang))
        }
    }

    func content(_ doc: ScannedDocument) -> some View {
        let a = doc.analysis
        let findings = (model.crossFindings(for: doc) + a.findings).sorted { $0.severity > $1.severity }
        return List {
            Section { SummaryCard(analysis: a, findings: findings, onPickHospital: { showHospitalPicker = true }) }
            if !findings.isEmpty {
                Section(UI.t("What to ask about", "Qué preguntar", lang)) {
                    ForEach(findings) { f in FindingRow(finding: f, lines: a.bill.lines) }
                }
            } else {
                Section { Label(UI.t("Nothing stood out. That doesn't prove the bill is right: compare it with your insurer's explanation of benefits.", "Nada llamó la atención. Eso no prueba que la factura sea correcta: compárela con la explicación de beneficios de su seguro.", lang), systemImage: "checkmark.seal") }
            }
            Section(UI.t("Every line", "Todas las líneas", lang)) {
                ForEach(a.bill.lines) { line in
                    Button { selectedLine = line } label: { LineRow(line: line, comparison: a.comparisons[line.id], flags: a.findings(forLine: line.id)) }
                        .buttonStyle(.plain)
                }
                if a.bill.lines.isEmpty { Text(UI.t("No charges were found. Try a clearer photo, flat and well lit.", "No se encontraron cargos. Intente con una foto más clara, plana y bien iluminada.", lang)).foregroundStyle(.secondary) }
            }
            if !a.bill.unreadRows.isEmpty {
                Section {
                    ForEach(a.bill.unreadRows, id: \.self) { Text($0).font(.caption.monospaced()) }
                } header: { Text(UI.t("Rows not read", "Filas no leídas", lang)) } footer: {
                    Text(UI.t("These rows had amounts but weren't understood as charges or totals. Check them yourself.", "Estas filas tenían montos pero no se entendieron como cargos ni totales. Revíselas usted.", lang))
                }
            }
            Section {
                PriceSourceNote(analysis: a)
            }
        }
        .navigationTitle(kindName(a.bill.kind, lang))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button { showLetters = true } label: {
                Label(UI.t("Write a letter", "Escribir una carta", lang), systemImage: "envelope").frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal).padding(.bottom, 4)
        }
        .sheet(isPresented: $showLetters) { LettersView(doc: doc, findings: findings) }
        .sheet(item: $selectedLine) { line in LineDetailView(line: line, analysis: a) }
        .sheet(isPresented: $showHospitalPicker) { HospitalPicker(doc: doc) }
        .onAppear {
            switch DemoLaunch.screen {
            case "letters": showLetters = true
            case "line": selectedLine = a.bill.lines.first
            default: break
            }
        }
    }
}

struct SummaryCard: View {
    @EnvironmentObject var model: AppModel
    let analysis: Analysis
    let findings: [Finding]
    let onPickHospital: () -> Void
    var body: some View {
        let lang = model.lang
        let a = analysis
        let problems = findings.filter { $0.severity == .likelyProblem }.count
        let asks = findings.filter { $0.severity == .worthAsking }.count
        VStack(alignment: .leading, spacing: 10) {
            Text(a.hospital.map { titleCase($0.name) } ?? providerTitle(a.bill.header)).font(.headline).lineLimit(2)
            if a.bill.kind != .eob {
                HStack {
                    Image(systemName: "building.2")
                    if let h = a.hospital {
                        Text(UI.t("Prices from: \(titleCase(h.name))", "Precios de: \(titleCase(h.name))", lang)).font(.subheadline)
                    } else {
                        Text(UI.t("Hospital not found in the price data", "Hospital no encontrado en los datos de precios", lang)).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(UI.t("Change", "Cambiar", lang), action: onPickHospital).font(.subheadline)
                }
            }
            HStack(spacing: 16) {
                stat("\(problems)", UI.t("likely problems", "problemas probables", lang), problems > 0 ? .red : .secondary)
                stat("\(asks)", UI.t("worth asking", "para preguntar", lang), asks > 0 ? .orange : .secondary)
                if let bal = a.bill.summary.balanceDue {
                    stat(Money.format(bal, locale: lang.locale), UI.t("balance due", "saldo", lang), .primary)
                }
            }
            let stake = a.amountAtStake + model.crossFindings(for: ScannedDocument(name: "", rows: [], analysis: a)).compactMap(\.amountAtStake).reduce(0, +)
            if stake > 0 {
                Text(UI.t("Up to \(Money.format(stake, locale: lang.locale)) may be wrong.", "Hasta \(Money.format(stake, locale: lang.locale)) podría estar mal.", lang))
                    .font(.subheadline.bold())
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

struct FindingRow: View {
    @EnvironmentObject var model: AppModel
    let finding: Finding
    let lines: [LineItem]
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(color).font(.title3).frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(finding.title).font(.subheadline.bold())
                Text(finding.detail).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let a = finding.amountAtStake, a > 0 {
                    Text(UI.t("Amount in question: \(Money.format(a, locale: model.lang.locale))", "Monto en cuestión: \(Money.format(a, locale: model.lang.locale))", model.lang))
                        .font(.caption.bold())
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
    var icon: String {
        switch finding.severity {
        case .likelyProblem: return "exclamationmark.triangle.fill"
        case .worthAsking: return "questionmark.circle.fill"
        case .info: return "info.circle"
        }
    }
    var color: Color {
        switch finding.severity {
        case .likelyProblem: return .red
        case .worthAsking: return .orange
        case .info: return .blue
        }
    }
}

struct LineRow: View {
    @EnvironmentObject var model: AppModel
    let line: LineItem
    let comparison: PriceComparison?
    let flags: [Finding]
    var body: some View {
        let lang = model.lang
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if let c = line.code { Text(c.code).font(.caption.monospaced().bold()).padding(.horizontal, 4).background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 4)) }
                    if let r = line.revenueCode { Text(r).font(.caption.monospaced()).foregroundStyle(.secondary) }
                    if let d = line.date { Text(d).font(.caption).foregroundStyle(.secondary) }
                }
                Text(plainName(line, lang)).font(.subheadline)
                if !line.description.isEmpty { Text(line.description).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                if let c = comparison { PriceContext(c: c, compact: true) }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(Money.format(line.amount, locale: lang.locale)).font(.subheadline.monospacedDigit().bold())
                if line.units != 1 { Text("× \(formatUnits(line.units))").font(.caption).foregroundStyle(.secondary) }
                if let worst = flags.map(\.severity).max() {
                    Image(systemName: worst == .likelyProblem ? "exclamationmark.triangle.fill" : worst == .worthAsking ? "questionmark.circle.fill" : "info.circle")
                        .foregroundStyle(worst == .likelyProblem ? .red : worst == .worthAsking ? .orange : .blue)
                }
            }
        }
        .contentShape(Rectangle())
    }
}

func formatUnits(_ u: Double) -> String { u == u.rounded() ? String(Int(u)) : String(format: "%.2f", u) }

/// The best plain-language name the app may show for a line.
func plainName(_ line: LineItem, _ lang: Lang) -> String {
    if let c = line.code { return Codebook.shared.explain(c, lang: lang).text }
    if let r = line.revenueCode, let d = RevenueCodes.describe(r, lang: lang) { return d }
    if let e = line.eob, e.allowed != nil { return UI.t("Service", "Servicio", lang) }
    return line.description
}

struct PriceContext: View {
    @EnvironmentObject var model: AppModel
    let c: PriceComparison
    var compact: Bool
    var body: some View {
        let lang = model.lang
        let loc = lang.locale
        VStack(alignment: .leading, spacing: 2) {
            if let h = c.hospital {
                if let list = h.listCeiling {
                    Text(UI.t("Hospital's published list price: up to \(Money.format(Decimal(list), locale: loc))", "Precio de lista publicado por el hospital: hasta \(Money.format(Decimal(list), locale: loc))", lang))
                        .foregroundStyle(c.verdict == .aboveListPrice ? .red : .secondary)
                }
                if let neg = h.neg_median {
                    Text(UI.t("Insurers typically pay here: \(Money.format(Decimal(neg), locale: loc))", "Lo que suelen pagar los seguros aquí: \(Money.format(Decimal(neg), locale: loc))", lang)).foregroundStyle(.secondary)
                }
                if !compact, let cash = h.cash {
                    Text(UI.t("Cash price: \(Money.format(Decimal(cash), locale: loc))", "Precio en efectivo: \(Money.format(Decimal(cash), locale: loc))", lang)).foregroundStyle(.secondary)
                }
            } else if let m = c.areaMedianList, c.areaCount > 0 {
                Text(UI.t("Nearby hospitals' list price (median of \(c.areaCount)): \(Money.format(Decimal(m), locale: loc))", "Precio de lista de hospitales cercanos (mediana de \(c.areaCount)): \(Money.format(Decimal(m), locale: loc))", lang))
                    .foregroundStyle(c.verdict == .aboveAreaPrices ? .orange : .secondary)
            }
            if c.units > 1 { Text(UI.t("per unit; billed \(Money.format(c.billedPerUnit, locale: loc)) per unit", "por unidad; cobrado \(Money.format(c.billedPerUnit, locale: loc)) por unidad", lang)).foregroundStyle(.secondary) }
        }
        .font(.caption)
    }
}

struct PriceSourceNote: View {
    @EnvironmentObject var model: AppModel
    let analysis: Analysis
    var body: some View {
        let lang = model.lang
        VStack(alignment: .leading, spacing: 4) {
            switch model.priceMode {
            case .off:
                Text(UI.t("Price comparison is off (Settings).", "La comparación de precios está apagada (Ajustes).", lang))
            case .snapshot:
                Text(UI.t("Prices: Medical Cost Map's bundled sample (a few hospitals near Pittsburgh, build \(analysis.priceBuild ?? "")). Turn on online prices in Settings for other hospitals.",
                          "Precios: muestra incluida de Medical Cost Map (algunos hospitales cerca de Pittsburgh, versión \(analysis.priceBuild ?? "")). Active los precios en línea en Ajustes para otros hospitales.", lang))
            case .online:
                Text(UI.t("Prices: Medical Cost Map (medical-costs.usefulailab.org), from prices hospitals must publish. Build \(analysis.priceBuild ?? "").",
                          "Precios: Medical Cost Map (medical-costs.usefulailab.org), de los precios que los hospitales deben publicar. Versión \(analysis.priceBuild ?? "").", lang))
            }
            if let e = analysis.priceError { Text(UI.t("Couldn't get prices: \(e)", "No se pudieron obtener precios: \(e)", lang)).foregroundStyle(.orange) }
            Text(UI.t("CPT codes are shown by number with our own plain words; the AMA's official descriptions aren't shown. HCPCS descriptions are CMS's.",
                      "Los códigos CPT se muestran por número con nuestras propias palabras; no se muestran las descripciones oficiales de la AMA. Las descripciones HCPCS son de CMS.", lang))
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
        let lang = model.lang
        NavigationStack {
            List {
                if !doc.analysis.hospitalCandidates.isEmpty && query.isEmpty {
                    Section(UI.t("Best matches", "Mejores coincidencias", lang)) { ForEach(doc.analysis.hospitalCandidates) { row($0) } }
                }
                Section(UI.t("All hospitals in the price data", "Todos los hospitales en los datos de precios", lang)) {
                    ForEach(all.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || ($0.city ?? "").localizedCaseInsensitiveContains(query) || ($0.zip ?? "").hasPrefix(query) }.prefix(200)) { row($0) }
                }
            }
            .searchable(text: $query, prompt: UI.t("Name, city or ZIP", "Nombre, ciudad o código postal", lang))
            .navigationTitle(UI.t("Which hospital?", "¿Qué hospital?", lang))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(UI.t("Cancel", "Cancelar", lang)) { dismiss() } } }
            .task { all = ((try? await model.priceSource?.hospitals()) ?? []).sorted { $0.name < $1.name } }
        }
    }
    func row(_ h: Hospital) -> some View {
        Button {
            Task { await model.reanalyze(doc.id, hospitalCCN: h.ccn); dismiss() }
        } label: {
            VStack(alignment: .leading) {
                Text(titleCase(h.name))
                Text([h.city?.capitalized, h.state, h.zip].compactMap { $0 }.joined(separator: " ")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// The provider's name from the top line, without the document title printed beside it.
func providerTitle(_ h: BillHeader) -> String {
    var s = h.providerLines.first ?? ""
    for t in ["ITEMIZED STATEMENT", "EXPLANATION OF BENEFITS", "PATIENT STATEMENT", "STATEMENT", "INVOICE"] {
        s = s.replacingOccurrences(of: t, with: "", options: .caseInsensitive)
    }
    return s.trimmingCharacters(in: .whitespaces)
}
