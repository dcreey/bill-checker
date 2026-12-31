import Foundation

public struct LetterContext: Sendable {
    public var lang: Lang
    public var providerName: String
    public var accountNumber, serviceDates, statementDate, state: String?
    public var balance: Decimal?
    public var findings: [Finding]
    public var lines: [LineItem]
    public var today: Date
    public init(lang: Lang = .en, providerName: String, accountNumber: String? = nil, serviceDates: String? = nil, statementDate: String? = nil,
                balance: Decimal? = nil, state: String? = nil, findings: [Finding] = [], lines: [LineItem] = [], today: Date = Date()) {
        self.lang = lang; self.providerName = providerName; self.accountNumber = accountNumber; self.serviceDates = serviceDates
        self.statementDate = statementDate; self.balance = balance; self.state = state; self.findings = findings; self.lines = lines; self.today = today
    }
}

public enum Letters {
    // Only state statutes checked directly against statutory text (SOURCES.md).
    static let stateNotes: [String: (en: String, es: String)] = [
        "TX": ("Texas law (Health and Safety Code chapter 185) requires a provider to send an itemized bill before pursuing collection of a medical debt.",
               "La ley de Texas (Código de Salud y Seguridad, capítulo 185) exige que el proveedor envíe una factura detallada antes de intentar cobrar una deuda médica."),
        "FL": ("Florida law (section 395.301, Florida Statutes) requires a hospital to provide an itemized statement within 7 days of a request, and to respond to billing questions within 7 business days.",
               "La ley de Florida (sección 395.301 de los Estatutos de Florida) exige que el hospital entregue un estado de cuenta detallado dentro de 7 días de la solicitud y responda preguntas sobre la factura dentro de 7 días hábiles."),
        "IL": ("Illinois's Fair Patient Billing Act (210 ILCS 88) gives patients the right to an itemized bill and limits collection before the patient has had a chance to review it.",
               "La Ley de Facturación Justa al Paciente de Illinois (210 ILCS 88) da a los pacientes el derecho a una factura detallada y limita el cobro antes de que el paciente haya podido revisarla."),
        "NC": ("North Carolina law (G.S. 131E-91) gives patients the right to request an itemized bill free of charge.",
               "La ley de Carolina del Norte (G.S. 131E-91) da a los pacientes el derecho a solicitar una factura detallada sin costo.")
    ]

    private static func pick(_ es: Bool, _ en: String, _ esText: String) -> String { es ? esText : en }

    private static func formatLetter(_ c: LetterContext, subject: String, body: [String]) -> String {
        let es = c.lang == .es
        let df = DateFormatter(); df.locale = c.lang.locale; df.dateStyle = .long
        let provider = c.providerName.nonEmpty ?? pick(es, "[Provider name]", "[Nombre del proveedor]")
        let account = c.accountNumber?.nonEmpty ?? pick(es, "[account number]", "[número de cuenta]")
        var meta = [
            pick(es, "Patient: [Patient name]   Date of birth: [date]", "Paciente: [Nombre del paciente]   Fecha de nacimiento: [fecha]"),
            pick(es, "Account number: ", "Número de cuenta: ") + account
        ]
        if let d = c.serviceDates?.nonEmpty { meta.append(pick(es, "Dates of service: ", "Fechas de servicio: ") + d) }
        let blocks = [
            pick(es, "[Your name]\n[Your address]\n[Your phone or email]", "[Su nombre]\n[Su dirección]\n[Su teléfono o correo electrónico]"),
            df.string(from: c.today),
            pick(es, "Billing Department\n\(provider)\n[Billing address from the bill]", "Departamento de facturación\n\(provider)\n[Dirección de facturación que aparece en la factura]"),
            meta.joined(separator: "\n"),
            subject,
            pick(es, "To whom it may concern:", "A quien corresponda:")
        ] + body + [pick(es, "Sincerely,\n\n[Your name]", "Atentamente,\n\n[Su nombre]")]
        return blocks.joined(separator: "\n\n") + "\n"
    }

    public static func itemizedBillRequest(_ c: LetterContext) -> String {
        let es = c.lang == .es
        var body = [
            pick(es,
                 "I am requesting a fully itemized bill for the account above. For every charge, please include the date of service, revenue code, CPT or HCPCS code and modifiers, a plain-language description, the number of units, the price per unit and the total. Please also include every payment, adjustment and discount applied, and the claim as submitted to my insurer.",
                 "Solicito una factura completamente detallada de la cuenta indicada arriba. Por favor incluya, para cada cargo: la fecha de servicio, el código de ingresos, el código CPT o HCPCS y sus modificadores, una descripción en lenguaje sencillo, el número de unidades, el precio por unidad y el total. Incluya también todos los pagos, ajustes y descuentos aplicados, y el código de facturación que se envió a mi seguro."),
            pick(es,
                 "Under the HIPAA Privacy Rule (45 CFR 164.524), I have a right to access my billing records, which are part of my designated record set. The rule generally requires a response within 30 days.",
                 "Según la Regla de Privacidad de HIPAA (45 CFR 164.524), tengo derecho a acceder a mis registros de facturación, que forman parte de mi conjunto designado de registros. Esa regla generalmente exige una respuesta dentro de 30 días.")
        ]
        if let st = c.state?.uppercased(), let note = stateNotes[st] { body.append(es ? note.es : note.en) }
        body.append(pick(es,
                         "While I review the bill, please do not send this account to a collection agency or report it to the credit bureaus. Please send the itemized bill to the address above.",
                         "Mientras reviso la factura, le pido que no envíe esta cuenta a una agencia de cobranza ni la reporte a las agencias de crédito. Por favor envíe la factura detallada a la dirección indicada arriba."))
        return formatLetter(c, subject: pick(es, "Re: Request for an itemized bill and billing records", "Asunto: Solicitud de factura detallada y registros de facturación"), body: body)
    }

    public static func disputeLetter(_ c: LetterContext) -> String {
        let es = c.lang == .es
        let stmtDate = c.statementDate?.nonEmpty
        let bal = c.balance.map { Money.format($0, locale: c.lang.locale) }
        var body = [pick(es,
                         "I reviewed the bill" + (stmtDate.map { " dated \($0)" } ?? "") + (bal.map { " with a balance of \($0)" } ?? "") + " and found the following charges, which I ask you to review and correct:",
                         "Revisé la factura" + (stmtDate.map { " con fecha \($0)" } ?? "") + (bal.map { " por un saldo de \($0)" } ?? "") + " y encontré los siguientes cargos que le pido revisar y corregir:")]
        let relevant = c.findings.filter { $0.severity >= .worthAsking }
        if relevant.isEmpty {
            body.append(pick(es, "1. [Describe the charge you're disputing and why]", "1. [Describa el cargo que disputa y por qué]"))
        } else {
            body += relevant.enumerated().map { i, f in
                let rawLines = f.lineIDs.compactMap { id in c.lines.first { $0.id == id }.map { "   - \($0.raw)" } }
                return (["\(i + 1). \(f.title)"] + rawLines + ["   \(f.detail)"]).joined(separator: "\n")
            }
        }
        let stake = Finding.totalAtStake(relevant)
        if stake > 0 {
            let amt = Money.format(stake, locale: c.lang.locale)
            body.append(pick(es, "Together these items come to as much as \(amt).", "En total, estos puntos suman hasta \(amt)."))
        }
        if c.findings.contains(where: { $0.kind == .surpriseBill }) {
            body.append(pick(es,
                             "I also believe this bill may be protected by the No Surprises Act. Please confirm whether this was emergency care or care at an in-network facility and, if so, limit what you bill me to my in-network cost sharing.",
                             "Además, creo que esta factura puede estar protegida por la Ley Sin Sorpresas (No Surprises Act). Le pido confirmar si la atención fue de emergencia o en un centro dentro de la red y, de ser así, limitar el cobro a mi parte de costo compartido dentro de la red."))
        }
        if c.findings.contains(where: { $0.kind == .gfeOver400 }) {
            body.append(pick(es,
                             "The bill is $400 or more above the good-faith estimate I received. I intend to start the federal patient-provider dispute resolution process if it isn't corrected.",
                             "La factura supera en $400 o más el estimado de buena fe que recibí. Tengo la intención de iniciar el proceso federal de resolución de disputas entre paciente y proveedor si no se corrige."))
        }
        body.append(pick(es,
                         "Please send me a corrected bill and a written explanation. While this dispute is open, please put the account on hold and do not send it to collections or report it to the credit bureaus. If any of these charges is correct, please send the medical record that supports it.",
                         "Por favor envíeme una factura corregida y una explicación por escrito. Mientras esta disputa esté abierta, le pido que suspenda la cuenta y no la envíe a cobranza ni la reporte a las agencias de crédito. Si alguno de estos cargos es correcto, le pido el registro médico que lo respalda."))
        return formatLetter(c, subject: pick(es, "Re: Dispute of charges on my bill", "Asunto: Disputa de cargos en mi factura"), body: body)
    }

    public static func subject(kind: String, provider: String, lang: Lang) -> String {
        let prefix = kind == "itemized"
            ? pick(lang == .es, "Itemized bill request", "Solicitud de factura detallada")
            : pick(lang == .es, "Bill dispute", "Disputa de factura")
        return "\(prefix): \(provider)"
    }
}
