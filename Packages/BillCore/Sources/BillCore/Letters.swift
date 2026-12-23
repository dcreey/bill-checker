import Foundation

/// Letters the user sends themselves. The app fills in what it read; bracketed parts are for the user to complete.
/// Templates need review by a billing advocate (and a lawyer for the state notes) before release: REPORT.md.
public struct LetterContext: Sendable {
    public var lang: Lang
    public var providerName: String
    public var accountNumber: String?
    public var serviceDates: String?
    public var statementDate: String?
    public var balance: Decimal?
    /// Two-letter state of the provider, for the state-law sentence.
    public var state: String?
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

    /// State laws on itemized bills that we've checked against the statute text (SOURCES.md). Others: none claimed.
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

    static func date(_ d: Date, _ lang: Lang) -> String {
        let f = DateFormatter()
        f.locale = lang.locale
        f.dateStyle = .long
        f.timeStyle = .none
        return f.string(from: d)
    }

    static func header(_ c: LetterContext) -> String {
        let es = c.lang == .es
        var s = es ? "[Su nombre]\n[Su dirección]\n[Su teléfono o correo electrónico]\n\n" : "[Your name]\n[Your address]\n[Your phone or email]\n\n"
        s += date(c.today, c.lang) + "\n\n"
        s += es ? "Departamento de facturación\n\(c.providerName)\n[Dirección de facturación que aparece en la factura]\n\n" : "Billing Department\n\(c.providerName)\n[Billing address from the bill]\n\n"
        s += es ? "Paciente: [Nombre del paciente]   Fecha de nacimiento: [fecha]\n" : "Patient: [Patient name]   Date of birth: [date]\n"
        s += (es ? "Número de cuenta: " : "Account number: ") + (c.accountNumber ?? (es ? "[número de cuenta]" : "[account number]")) + "\n"
        if let d = c.serviceDates, !d.isEmpty { s += (es ? "Fechas de servicio: " : "Dates of service: ") + d + "\n" }
        return s + "\n"
    }

    public static func itemizedBillRequest(_ c: LetterContext) -> String {
        let es = c.lang == .es
        var s = header(c)
        s += es ? "Asunto: Solicitud de factura detallada y registros de facturación\n\n" : "Re: Request for an itemized bill and billing records\n\n"
        s += es ? "A quien corresponda:\n\n" : "To whom it may concern:\n\n"
        s += es
            ? "Solicito una factura completamente detallada de la cuenta indicada arriba. Por favor incluya, para cada cargo: la fecha de servicio, el código de ingresos, el código CPT o HCPCS y sus modificadores, una descripción en lenguaje sencillo, el número de unidades, el precio por unidad y el total. Incluya también todos los pagos, ajustes y descuentos aplicados, y el código de facturación que se envió a mi seguro.\n\n"
            : "I am requesting a fully itemized bill for the account above. For every charge, please include the date of service, revenue code, CPT or HCPCS code and modifiers, a plain-language description, the number of units, the price per unit and the total. Please also include every payment, adjustment and discount applied, and the claim as submitted to my insurer.\n\n"
        s += es
            ? "Según la Regla de Privacidad de HIPAA (45 CFR 164.524), tengo derecho a acceder a mis registros de facturación, que forman parte de mi conjunto designado de registros. Esa regla generalmente exige una respuesta dentro de 30 días.\n\n"
            : "Under the HIPAA Privacy Rule (45 CFR 164.524), I have a right to access my billing records, which are part of my designated record set. The rule generally requires a response within 30 days.\n\n"
        if let st = c.state?.uppercased(), let note = stateNotes[st] { s += (es ? note.es : note.en) + "\n\n" }
        s += es
            ? "Mientras reviso la factura, le pido que no envíe esta cuenta a una agencia de cobranza ni la reporte a las agencias de crédito. Por favor envíe la factura detallada a la dirección indicada arriba.\n\n"
            : "While I review the bill, please do not send this account to a collection agency or report it to the credit bureaus. Please send the itemized bill to the address above.\n\n"
        s += es ? "Atentamente,\n\n[Su nombre]\n" : "Sincerely,\n\n[Your name]\n"
        return s
    }

    public static func disputeLetter(_ c: LetterContext) -> String {
        let es = c.lang == .es
        var s = header(c)
        s += es ? "Asunto: Disputa de cargos en mi factura\n\n" : "Re: Dispute of charges on my bill\n\n"
        s += es ? "A quien corresponda:\n\n" : "To whom it may concern:\n\n"
        let bal = c.balance.map { Money.format($0, locale: c.lang.locale) }
        s += es
            ? "Revisé la factura" + (c.statementDate.map { " con fecha \($0)" } ?? "") + (bal.map { " por un saldo de \($0)" } ?? "") + " y encontré los siguientes cargos que le pido revisar y corregir:\n\n"
            : "I reviewed the bill" + (c.statementDate.map { " dated \($0)" } ?? "") + (bal.map { " with a balance of \($0)" } ?? "") + " and found the following charges, which I ask you to review and correct:\n\n"
        let relevant = c.findings.filter { $0.severity >= .worthAsking }
        for (i, f) in relevant.enumerated() {
            s += "\(i + 1). \(f.title)\n"
            for id in f.lineIDs { if let l = c.lines.first(where: { $0.id == id }) { s += "   - \(l.raw)\n" } }
            s += "   \(f.detail)\n\n"
        }
        if relevant.isEmpty { s += es ? "1. [Describa el cargo que disputa y por qué]\n\n" : "1. [Describe the charge you're disputing and why]\n\n" }
        let stake = relevant.compactMap(\.amountAtStake).reduce(0, +)
        if stake > 0 {
            s += es ? "En total, estos puntos suman hasta \(Money.format(stake, locale: c.lang.locale)).\n\n" : "Together these items come to as much as \(Money.format(stake, locale: c.lang.locale)).\n\n"
        }
        if c.findings.contains(where: { $0.kind == .surpriseBill }) {
            s += es
                ? "Además, creo que esta factura puede estar protegida por la Ley Sin Sorpresas (No Surprises Act). Le pido confirmar si la atención fue de emergencia o en un centro dentro de la red y, de ser así, limitar el cobro a mi parte de costo compartido dentro de la red.\n\n"
                : "I also believe this bill may be protected by the No Surprises Act. Please confirm whether this was emergency care or care at an in-network facility and, if so, limit what you bill me to my in-network cost sharing.\n\n"
        }
        if c.findings.contains(where: { $0.kind == .gfeOver400 }) {
            s += es
                ? "La factura supera en $400 o más el estimado de buena fe que recibí. Tengo la intención de iniciar el proceso federal de resolución de disputas entre paciente y proveedor si no se corrige.\n\n"
                : "The bill is $400 or more above the good-faith estimate I received. I intend to start the federal patient-provider dispute resolution process if it isn't corrected.\n\n"
        }
        s += es
            ? "Por favor envíeme una factura corregida y una explicación por escrito. Mientras esta disputa esté abierta, le pido que suspenda la cuenta y no la envíe a cobranza ni la reporte a las agencias de crédito. Si alguno de estos cargos es correcto, le pido el registro médico que lo respalda.\n\n"
            : "Please send me a corrected bill and a written explanation. While this dispute is open, please put the account on hold and do not send it to collections or report it to the credit bureaus. If any of these charges is correct, please send the medical record that supports it.\n\n"
        s += es ? "Atentamente,\n\n[Su nombre]\n" : "Sincerely,\n\n[Your name]\n"
        return s
    }

    /// One line per check, for the list of things the user is about to raise. Used in the share sheet's subject.
    public static func subject(kind: String, provider: String, lang: Lang) -> String {
        switch (kind, lang) {
        case ("itemized", .en): return "Itemized bill request: \(provider)"
        case ("itemized", .es): return "Solicitud de factura detallada: \(provider)"
        case (_, .es): return "Disputa de factura: \(provider)"
        default: return "Bill dispute: \(provider)"
        }
    }
}
