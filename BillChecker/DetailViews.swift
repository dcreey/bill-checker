import BillCore
import SwiftUI

struct LineDetailView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    let line: LineItem
    let analysis: Analysis

    static let products: [String: (String, String)] = [
        "commercial": ("Employer and individual plans (median)", "Planes de empleador e individuales (mediana)"),
        "medicare_advantage": ("Medicare Advantage (median)", "Medicare Advantage (mediana)"),
        "medicaid": ("Medicaid plans (median)", "Planes de Medicaid (mediana)"),
        "marketplace": ("Marketplace plans (median)", "Planes del Mercado (mediana)"),
        "medicare": ("Medicare", "Medicare")
    ]

    var body: some View {
        NavigationStack {
            List {
                Section(model.t("As printed on your bill", "Como aparece en su factura")) { Text(line.raw).font(.callout.monospaced()) }
                if let c = line.code {
                    let e = Codebook.shared.explain(c, lang: model.lang)
                    Section(model.t("What code \(c.code) means", "Qué significa el código \(c.code)")) {
                        Text(e.text)
                        if let t = e.typeOfService { LabeledContent(model.t("Type of service", "Tipo de servicio"), value: t).font(.caption) }
                        if c.type == .hcpcs, let unit = Codebook.shared.hcpcsUnit(c.code) {
                            Text(model.t("Billed per \(unit): \(formatUnits(line.units)) units on this line.", "Se cobra por \(unit): \(formatUnits(line.units)) unidades en esta línea.")).font(.caption)
                        }
                        Text(sourceText(e.source)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if let r = line.revenueCode, let d = RevenueCodes.describe(r, lang: model.lang) {
                    Section(model.t("Hospital department (revenue code \(r))", "Departamento del hospital (código de ingresos \(r))")) {
                        Text(d)
                        Text(model.t("Our own words for the revenue-code group; the official wording is the American Hospital Association's.", "Nuestras propias palabras para el grupo de códigos de ingresos; la redacción oficial pertenece a la American Hospital Association."))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Section(model.t("Charge", "Cargo")) {
                    LabeledContent(model.t("Units", "Unidades"), value: formatUnits(line.units))
                    if let p = line.unitPrice { LabeledContent(model.t("Price per unit", "Precio por unidad"), value: model.usd(p)) }
                    LabeledContent(model.t("Line total", "Total de la línea"), value: model.usd(line.amount))
                    if let e = line.eob {
                        if let v = e.allowed { LabeledContent(model.t("Allowed by plan", "Permitido por el plan"), value: model.usd(v)) }
                        if let v = e.planPaid { LabeledContent(model.t("Plan paid", "Pagado por el plan"), value: model.usd(v)) }
                        if let v = e.youOwe { LabeledContent(model.t("You owe", "Usted debe"), value: model.usd(v)) }
                    }
                }
                if let c = analysis.comparisons[line.id] {
                    Section {
                        PriceContext(c: c, compact: false)
                        if let ins = c.hospital?.products, !ins.isEmpty {
                            ForEach(ins.sorted { $0.key < $1.key }, id: \.key) { k, v in
                                LabeledContent(Self.products[k].map { model.t($0.0, $0.1) } ?? k, value: model.usd(Decimal(v))).font(.caption)
                            }
                        }
                        if c.areaNegotiatedCount > 0, let m = c.areaMedianNegotiated {
                            Text(model.t("Across \(c.areaNegotiatedCount) hospitals nearby, insurers' median: \(model.usd(Decimal(m)))", "En \(c.areaNegotiatedCount) hospitales cercanos, mediana de los seguros: \(model.usd(Decimal(m)))")).font(.caption)
                        }
                    } header: { Text(model.t("Published prices (Medical Cost Map)", "Precios publicados (Medical Cost Map)")) } footer: {
                        Text(model.t("A list price is what the hospital charges before discounts. Insurers pay negotiated rates, usually far less. Paying yourself? Ask for the cash price.", "El precio de lista es lo que cobra el hospital antes de descuentos. Los seguros pagan tarifas negociadas, normalmente mucho menos. ¿Paga usted? Pida el precio en efectivo."))
                    }
                }
                let flags = analysis.findings(forLine: line.id)
                if !flags.isEmpty {
                    Section(model.t("Flags on this line", "Señales en esta línea")) { ForEach(flags) { FindingRow(finding: $0) } }
                }
            }
            .navigationTitle(line.code?.code ?? line.revenueCode ?? model.t("Line", "Línea"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(model.t("Done", "Listo")) { dismiss() } } }
        }
    }

    func sourceText(_ s: Codebook.Source) -> String {
        switch s {
        case .cmsHCPCS: return model.t("Source: CMS HCPCS Level II code list (\(Codebook.shared.hcpcsSource)), public domain.", "Fuente: lista de códigos HCPCS Nivel II de CMS (\(Codebook.shared.hcpcsSource)), dominio público.")
        case .labLabel: return model.t("Our own plain-language label (Useful AI Lab). The AMA's official CPT description isn't shown.", "Nuestra propia descripción en lenguaje sencillo (Useful AI Lab). No se muestra la descripción oficial CPT de la AMA.")
        case .cmsRBCS: return model.t("Type of service from CMS's BETOS classification. The AMA's official CPT description isn't shown.", "Tipo de servicio según la clasificación BETOS de CMS. No se muestra la descripción oficial CPT de la AMA.")
        case .section: return model.t("The part of the CPT code set this number is in, in our words.", "La parte del código CPT donde está este número, en nuestras palabras.")
        case .dental, .unknown: return ""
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
        let name = a.bill.header.billingProvider ?? a.hospital.map { titleCase($0.name) } ?? providerTitle(a.bill.header).nonEmpty ?? model.t("[Provider name]", "[Nombre del proveedor]")
        return LetterContext(lang: model.lang, providerName: name, accountNumber: a.bill.header.accountNumber, serviceDates: a.bill.header.serviceDates,
                             statementDate: a.bill.header.statementDate, balance: a.bill.summary.balanceDue,
                             state: state.isEmpty ? a.hospital?.state : state, findings: findings, lines: a.bill.lines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker(model.t("Letter", "Carta"), selection: $kind) {
                    Text(model.t("Dispute the charges", "Disputar los cargos")).tag("dispute")
                    Text(model.t("Ask for an itemized bill", "Pedir factura detallada")).tag("itemized")
                }.pickerStyle(.segmented)
                TextField(model.t("Provider's state (e.g. TX), for state-law notes", "Estado del proveedor (p. ej. TX), para notas de la ley estatal"), text: $state)
                    .textInputAutocapitalization(.characters)
                Section {
                    TextEditor(text: $text).font(.callout).frame(minHeight: 420)
                } footer: {
                    Text(model.t("Fill in the bracketed parts. Send it yourself by mail, email or the provider's portal, and keep a copy. Bill Checker never sends anything. This isn't legal advice.",
                                 "Complete las partes entre corchetes. Envíela usted por correo, correo electrónico o el portal del proveedor, y guarde una copia. Bill Checker nunca envía nada. Esto no es asesoría legal."))
                }
            }
            .navigationTitle(model.t("Letter", "Carta"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(model.t("Close", "Cerrar")) { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: text, subject: Text(Letters.subject(kind: kind, provider: context.providerName, lang: model.lang))) { Label(model.t("Share", "Compartir"), systemImage: "square.and.arrow.up") }
                }
            }
            .task(id: "\(kind)|\(state)") { text = kind == "itemized" ? Letters.itemizedBillRequest(context) : Letters.disputeLetter(context) }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Picker(model.t("Language", "Idioma"), selection: $model.langCode) {
                    Text("English").tag("en")
                    Text("Español").tag("es")
                }
                Section {
                    Picker(model.t("Compare prices", "Comparar precios"), selection: $model.priceModeRaw) {
                        Text(model.t("Bundled sample only", "Solo la muestra incluida")).tag(PriceMode.snapshot.rawValue)
                        Text(model.t("Online (Medical Cost Map)", "En línea (Medical Cost Map)")).tag(PriceMode.online.rawValue)
                        Text(model.t("Off", "Apagado")).tag(PriceMode.off.rawValue)
                    }
                } footer: {
                    Text(model.t("Online: the app downloads public price files from medical-costs.usefulailab.org. As with any website visit, the server sees your IP address, and it can tell which billing codes are looked up and the hospital's 3-digit ZIP prefix. It never gets your bill, the amounts, your name or your insurance. Files are kept on the phone so each is fetched once.",
                                 "En línea: la app descarga archivos públicos de precios de medical-costs.usefulailab.org. Como en cualquier visita a un sitio web, el servidor ve su dirección IP y puede saber qué códigos se consultan y los 3 primeros dígitos del código postal del hospital. Nunca recibe su factura, los montos, su nombre ni su seguro. Los archivos se guardan en el teléfono para descargarlos una sola vez."))
                }
                Section {
                    Toggle(model.t("I'm paying without insurance", "Pago sin seguro"), isOn: $model.selfPay)
                    TextField(model.t("Good-faith estimate total (optional)", "Total del estimado de buena fe (opcional)"), text: $model.gfeText).keyboardType(.decimalPad)
                } footer: {
                    Text(model.t("If you're uninsured or self-pay, providers must give you a good-faith estimate for scheduled care. A bill $400 or more above it can be disputed.",
                                 "Si no tiene seguro o paga usted, los proveedores deben darle un estimado de buena fe para la atención programada. Una factura $400 o más por encima puede disputarse."))
                }
                Section {
                    Text(model.t("Bill Checker is free and open source (MIT), from the Useful AI Lab: usefulailab.org/projects/bill-checker. No account, no ads, no tracking. Bills are read and kept on this phone and are gone when you close the app.",
                                 "Bill Checker es gratis y de código abierto (MIT), del Useful AI Lab: usefulailab.org/projects/bill-checker. Sin cuenta, sin anuncios, sin rastreo. Las facturas se leen y se guardan en este teléfono y desaparecen al cerrar la app.")).font(.footnote)
                }
            }
            .navigationTitle(model.t("Settings", "Ajustes"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(model.t("Done", "Listo")) { Task { for d in model.documents { await model.reanalyze(d.id) } }; dismiss() } } }
        }
    }
}
