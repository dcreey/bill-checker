import BillCore
import SwiftUI

struct LineDetailView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    let line: LineItem
    let analysis: Analysis

    var body: some View {
        let lang = model.lang
        let loc = lang.locale
        NavigationStack {
            List {
                Section(UI.t("As printed on your bill", "Como aparece en su factura", lang)) {
                    Text(line.raw).font(.callout.monospaced())
                }
                if let c = line.code {
                    let e = Codebook.shared.explain(c, lang: lang)
                    Section(UI.t("What code \(c.code) means", "Qué significa el código \(c.code)", lang)) {
                        Text(e.text)
                        if let t = e.typeOfService { LabeledContent(UI.t("Type of service", "Tipo de servicio", lang), value: t).font(.caption) }
                        if c.type == .hcpcs, let unit = Codebook.shared.hcpcsUnit(c.code) {
                            Text(UI.t("Billed per \(unit): \(formatUnits(line.units)) units on this line.", "Se cobra por \(unit): \(formatUnits(line.units)) unidades en esta línea.", lang)).font(.caption)
                        }
                        Text(sourceText(e.source, lang)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if let r = line.revenueCode, let d = RevenueCodes.describe(r, lang: lang) {
                    Section(UI.t("Hospital department (revenue code \(r))", "Departamento del hospital (código de ingresos \(r))", lang)) {
                        Text(d)
                        Text(UI.t("Our own words for the revenue-code group; the official wording is the American Hospital Association's.", "Nuestras propias palabras para el grupo de códigos de ingresos; la redacción oficial pertenece a la American Hospital Association.", lang))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Section(UI.t("Charge", "Cargo", lang)) {
                    LabeledContent(UI.t("Units", "Unidades", lang), value: formatUnits(line.units))
                    if let p = line.unitPrice { LabeledContent(UI.t("Price per unit", "Precio por unidad", lang), value: Money.format(p, locale: loc)) }
                    LabeledContent(UI.t("Line total", "Total de la línea", lang), value: Money.format(line.amount, locale: loc))
                    if let e = line.eob {
                        if let v = e.allowed { LabeledContent(UI.t("Allowed by plan", "Permitido por el plan", lang), value: Money.format(v, locale: loc)) }
                        if let v = e.planPaid { LabeledContent(UI.t("Plan paid", "Pagado por el plan", lang), value: Money.format(v, locale: loc)) }
                        if let v = e.youOwe { LabeledContent(UI.t("You owe", "Usted debe", lang), value: Money.format(v, locale: loc)) }
                    }
                }
                if let c = analysis.comparisons[line.id] {
                    Section {
                        PriceContext(c: c, compact: false)
                        if let h = c.hospital, let ins = h.products, !ins.isEmpty {
                            ForEach(ins.sorted { $0.key < $1.key }, id: \.key) { k, v in
                                LabeledContent(productName(k, lang), value: Money.format(Decimal(v), locale: loc)).font(.caption)
                            }
                        }
                        if c.areaCount > 0, let m = c.areaMedianNegotiated {
                            Text(UI.t("Across \(c.areaCount + (c.hospital == nil ? 0 : 1)) hospitals nearby, insurers' median: \(Money.format(Decimal(m), locale: loc))", "En \(c.areaCount + (c.hospital == nil ? 0 : 1)) hospitales cercanos, mediana de los seguros: \(Money.format(Decimal(m), locale: loc))", lang)).font(.caption)
                        }
                    } header: { Text(UI.t("Published prices (Medical Cost Map)", "Precios publicados (Medical Cost Map)", lang)) } footer: {
                        Text(UI.t("A list price is what the hospital charges before discounts. Insurers pay negotiated rates, usually far less. Paying yourself? Ask for the cash price.", "El precio de lista es lo que cobra el hospital antes de descuentos. Los seguros pagan tarifas negociadas, normalmente mucho menos. ¿Paga usted? Pida el precio en efectivo.", lang))
                    }
                }
                let flags = analysis.findings(forLine: line.id)
                if !flags.isEmpty {
                    Section(UI.t("Flags on this line", "Señales en esta línea", lang)) { ForEach(flags) { FindingRow(finding: $0, lines: analysis.bill.lines) } }
                }
            }
            .navigationTitle(line.code?.code ?? line.revenueCode ?? UI.t("Line", "Línea", lang))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(UI.t("Done", "Listo", lang)) { dismiss() } } }
        }
    }

    func sourceText(_ s: Codebook.Source, _ lang: Lang) -> String {
        switch s {
        case .cmsHCPCS: return UI.t("Source: CMS HCPCS Level II code list (\(Codebook.shared.hcpcsSource)), public domain.", "Fuente: lista de códigos HCPCS Nivel II de CMS (\(Codebook.shared.hcpcsSource)), dominio público.", lang)
        case .labLabel: return UI.t("Our own plain-language label (Useful AI Lab). The AMA's official CPT description isn't shown.", "Nuestra propia descripción en lenguaje sencillo (Useful AI Lab). No se muestra la descripción oficial CPT de la AMA.", lang)
        case .cmsRBCS: return UI.t("Type of service from CMS's BETOS classification. The AMA's official CPT description isn't shown.", "Tipo de servicio según la clasificación BETOS de CMS. No se muestra la descripción oficial CPT de la AMA.", lang)
        case .section: return UI.t("The part of the CPT code set this number is in, in our words.", "La parte del código CPT donde está este número, en nuestras palabras.", lang)
        case .dental, .unknown: return ""
        }
    }

    func productName(_ k: String, _ lang: Lang) -> String {
        switch k {
        case "commercial": return UI.t("Employer and individual plans (median)", "Planes de empleador e individuales (mediana)", lang)
        case "medicare_advantage": return UI.t("Medicare Advantage (median)", "Medicare Advantage (mediana)", lang)
        case "medicaid": return UI.t("Medicaid plans (median)", "Planes de Medicaid (mediana)", lang)
        case "marketplace": return UI.t("Marketplace plans (median)", "Planes del Mercado (mediana)", lang)
        case "medicare": return "Medicare"
        default: return k
        }
    }
}

struct LettersView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    let doc: ScannedDocument
    let findings: [Finding]
    @State private var kind = "dispute"
    @State private var state = ""
    @State private var text = ""

    var context: LetterContext {
        let a = doc.analysis
        let name = a.bill.header.billingProvider ?? a.hospital.map { titleCase($0.name) } ?? a.bill.header.providerLines.first?.components(separatedBy: "  ").first ?? UI.t("[Provider name]", "[Nombre del proveedor]", model.lang)
        return LetterContext(lang: model.lang, providerName: name, accountNumber: a.bill.header.accountNumber, serviceDates: a.bill.header.serviceDates,
                             statementDate: a.bill.header.statementDate, balance: a.bill.summary.balanceDue,
                             state: state.isEmpty ? a.hospital?.state : state, findings: findings, lines: a.bill.lines)
    }

    var body: some View {
        let lang = model.lang
        NavigationStack {
            Form {
                Picker(UI.t("Letter", "Carta", lang), selection: $kind) {
                    Text(UI.t("Dispute the charges", "Disputar los cargos", lang)).tag("dispute")
                    Text(UI.t("Ask for an itemized bill", "Pedir factura detallada", lang)).tag("itemized")
                }
                .pickerStyle(.segmented)
                TextField(UI.t("Provider's state (e.g. TX), for state-law notes", "Estado del proveedor (p. ej. TX), para notas de la ley estatal", lang), text: $state)
                    .textInputAutocapitalization(.characters)
                Section {
                    TextEditor(text: $text).font(.callout).frame(minHeight: 420)
                } footer: {
                    Text(UI.t("Fill in the bracketed parts. Send it yourself by mail, email or the provider's portal, and keep a copy. Bill Checker never sends anything. This isn't legal advice.",
                              "Complete las partes entre corchetes. Envíela usted por correo, correo electrónico o el portal del proveedor, y guarde una copia. Bill Checker nunca envía nada. Esto no es asesoría legal.", lang))
                }
            }
            .navigationTitle(UI.t("Letter", "Carta", lang))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(UI.t("Close", "Cerrar", lang)) { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: text, subject: Text(Letters.subject(kind: kind, provider: context.providerName, lang: lang))) { Label(UI.t("Share", "Compartir", lang), systemImage: "square.and.arrow.up") }
                }
            }
            .onAppear(perform: regenerate)
            .onChange(of: kind) { _, _ in regenerate() }
            .onChange(of: state) { _, _ in regenerate() }
        }
    }

    func regenerate() {
        text = kind == "itemized" ? Letters.itemizedBillRequest(context) : Letters.disputeLetter(context)
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    var body: some View {
        let lang = model.lang
        NavigationStack {
            Form {
                Picker(UI.t("Language", "Idioma", lang), selection: $model.langCode) {
                    Text("English").tag("en")
                    Text("Español").tag("es")
                }
                Section {
                    Picker(UI.t("Compare prices", "Comparar precios", lang), selection: $model.priceModeRaw) {
                        Text(UI.t("Bundled sample only", "Solo la muestra incluida", lang)).tag(PriceMode.snapshot.rawValue)
                        Text(UI.t("Online (Medical Cost Map)", "En línea (Medical Cost Map)", lang)).tag(PriceMode.online.rawValue)
                        Text(UI.t("Off", "Apagado", lang)).tag(PriceMode.off.rawValue)
                    }
                } footer: {
                    Text(UI.t("Online: the app downloads public price files from medical-costs.usefulailab.org. As with any website visit, the server sees your IP address, and it can tell which billing codes are looked up and the hospital's 3-digit ZIP prefix. It never gets your bill, the amounts, your name or your insurance. Files are kept on the phone so each is fetched once.",
                              "En línea: la app descarga archivos públicos de precios de medical-costs.usefulailab.org. Como en cualquier visita a un sitio web, el servidor ve su dirección IP y puede saber qué códigos se consultan y los 3 primeros dígitos del código postal del hospital. Nunca recibe su factura, los montos, su nombre ni su seguro. Los archivos se guardan en el teléfono para descargarlos una sola vez.", lang))
                }
                Section {
                    Toggle(UI.t("I'm paying without insurance", "Pago sin seguro", lang), isOn: $model.selfPay)
                    TextField(UI.t("Good-faith estimate total (optional)", "Total del estimado de buena fe (opcional)", lang), text: $model.gfeText).keyboardType(.decimalPad)
                } footer: {
                    Text(UI.t("If you're uninsured or self-pay, providers must give you a good-faith estimate for scheduled care. A bill $400 or more above it can be disputed.",
                              "Si no tiene seguro o paga usted, los proveedores deben darle un estimado de buena fe para la atención programada. Una factura $400 o más por encima puede disputarse.", lang))
                }
                Section {
                    Text(UI.t("Bill Checker is free and open source (MIT), from the Useful AI Lab: usefulailab.org/projects/bill-checker. No account, no ads, no tracking. Bills are read and kept on this phone and are gone when you close the app.",
                              "Bill Checker es gratis y de código abierto (MIT), del Useful AI Lab: usefulailab.org/projects/bill-checker. Sin cuenta, sin anuncios, sin rastreo. Las facturas se leen y se guardan en este teléfono y desaparecen al cerrar la app.", lang))
                        .font(.footnote)
                }
            }
            .navigationTitle(UI.t("Settings", "Ajustes", lang))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(UI.t("Done", "Listo", lang)) { Task { for d in model.documents { await model.reanalyze(d.id) } }; dismiss() } } }
        }
    }
}
