import Foundation

/// What kind of paper the user scanned. Decides which checks apply and which letters make sense.
public enum DocumentKind: String, Codable, Sendable, CaseIterable {
    /// A hospital's itemized statement: revenue codes, CPT/HCPCS codes, units, charges (the UB-04's lines, printed for the patient).
    case hospitalItemized
    /// A doctor's or clinic's bill (the professional claim, CMS-1500 style): CPT/HCPCS codes with charges, usually no revenue codes.
    case professional
    /// A summary statement: a few lines like "Emergency services $4,250", no codes. The first thing to do is ask for the itemized bill.
    case summaryStatement
    /// An insurer's explanation of benefits: billed, allowed, plan paid, what you owe. Not a bill.
    case eob
}

public enum CodeType: String, Codable, Sendable {
    case cpt = "CPT"
    case hcpcs = "HCPCS"
}

/// One billing code on a line: the number and its type. CPT numbers are shown; the AMA's descriptions never are.
public struct BillingCode: Hashable, Codable, Sendable {
    public var type: CodeType
    public var code: String
    public init(_ type: CodeType, _ code: String) { self.type = type; self.code = code }
    /// Medical Cost Map's metadata key: "CPT/99285".
    public var key: String { "\(type.rawValue)/\(code)" }
}

/// One line of a bill or EOB, as read from the page.
public struct LineItem: Identifiable, Hashable, Codable, Sendable {
    public var id: Int
    /// The line's text as read (the user's own document, shown back to them).
    public var raw: String
    public var date: String?
    /// UB-04 revenue code (4 digits, starts with 0), e.g. 0450.
    public var revenueCode: String?
    public var code: BillingCode?
    public var modifiers: [String] = []
    /// Description printed on the bill (the provider's wording).
    public var description: String
    public var units: Double = 1
    public var unitPrice: Decimal?
    /// The line's charge (bills) or billed amount (EOBs).
    public var amount: Decimal
    /// EOB columns, when the line came from an explanation of benefits.
    public var eob: EOBAmounts?

    public init(id: Int, raw: String, date: String? = nil, revenueCode: String? = nil, code: BillingCode? = nil, modifiers: [String] = [],
                description: String, units: Double = 1, unitPrice: Decimal? = nil, amount: Decimal, eob: EOBAmounts? = nil) {
        self.id = id; self.raw = raw; self.date = date; self.revenueCode = revenueCode; self.code = code; self.modifiers = modifiers
        self.description = description; self.units = units; self.unitPrice = unitPrice; self.amount = amount; self.eob = eob
    }

    /// The charge for one unit: the printed unit price, or the amount divided by the units.
    public var perUnit: Decimal {
        if let unitPrice { return unitPrice }
        return units > 0 ? amount / Decimal(units) : amount
    }
}

/// The money columns of one EOB line. Any can be missing when the EOB doesn't print it.
public struct EOBAmounts: Hashable, Codable, Sendable {
    public var billed: Decimal?
    public var allowed: Decimal?
    public var planPaid: Decimal?
    public var deductible: Decimal?
    public var copay: Decimal?
    public var coinsurance: Decimal?
    public var notCovered: Decimal?
    public var youOwe: Decimal?
    public init(billed: Decimal? = nil, allowed: Decimal? = nil, planPaid: Decimal? = nil, deductible: Decimal? = nil, copay: Decimal? = nil,
                coinsurance: Decimal? = nil, notCovered: Decimal? = nil, youOwe: Decimal? = nil) {
        self.billed = billed; self.allowed = allowed; self.planPaid = planPaid; self.deductible = deductible; self.copay = copay
        self.coinsurance = coinsurance; self.notCovered = notCovered; self.youOwe = youOwe
    }
}

/// Totals printed on the bill, used for the math checks.
public struct BillSummary: Hashable, Codable, Sendable {
    public var totalCharges: Decimal?
    public var insurancePaid: Decimal?
    public var adjustments: Decimal?
    public var patientPaid: Decimal?
    public var balanceDue: Decimal?
    public init(totalCharges: Decimal? = nil, insurancePaid: Decimal? = nil, adjustments: Decimal? = nil, patientPaid: Decimal? = nil, balanceDue: Decimal? = nil) {
        self.totalCharges = totalCharges; self.insurancePaid = insurancePaid; self.adjustments = adjustments; self.patientPaid = patientPaid; self.balanceDue = balanceDue
    }
}

/// Where care happened, which picks the hospital's inpatient or outpatient price.
public enum CareSetting: String, Codable, Sendable { case inpatient, outpatient, unknown }

/// Facts read from the top of the page.
public struct BillHeader: Hashable, Codable, Sendable {
    /// The first lines of the page: usually the provider's name and address.
    public var providerLines: [String] = []
    public var providerZIP: String?
    public var accountNumber: String?
    public var statementDate: String?
    public var serviceDates: String?
    /// UB-04 type of bill, e.g. 0131 (hospital outpatient).
    public var typeOfBill: String?
    public var setting: CareSetting = .unknown
    public var insurer: String?
    /// "out-of-network" / "in-network" when the page says so (EOBs usually do).
    public var networkStatus: String?
    public var isEmergency = false
    public var mentionsSelfPay = false
    public var patientName: String?
    /// The provider named on an EOB ("Provider: Three Rivers Emergency Physicians"): who the letter goes to.
    public var billingProvider: String?
    public init() {}
}

/// A whole scanned document, after parsing.
public struct ParsedBill: Codable, Sendable {
    public var kind: DocumentKind
    public var header: BillHeader
    public var lines: [LineItem]
    public var summary: BillSummary
    /// Rows that had money on them but weren't understood: shown so the user can see what was skipped.
    public var unreadRows: [String]
    public init(kind: DocumentKind, header: BillHeader, lines: [LineItem], summary: BillSummary, unreadRows: [String]) {
        self.kind = kind; self.header = header; self.lines = lines; self.summary = summary; self.unreadRows = unreadRows
    }
    public var sumOfLines: Decimal { lines.reduce(0) { $0 + $1.amount } }
}

extension Decimal {
    /// Rounded to cents (bankers' rounding is not what bills use: plain).
    public var cents: Decimal {
        var x = self, r = Decimal()
        NSDecimalRound(&r, &x, 2, .plain)
        return r
    }
    public var double: Double { NSDecimalNumber(decimal: self).doubleValue }
}

public enum Money {
    /// "$1,234.50", "1234.50", "(45.00)", "45.00-", "45.00 CR", "-$45.00" → Decimal. Requires two decimal places, so a
    /// quantity ("2") or a code ("99285") is never read as money.
    public static func parse(_ token: String) -> Decimal? {
        var s = token.trimmingCharacters(in: .whitespaces)
        var negative = false
        if s.hasPrefix("(") && s.hasSuffix(")") { negative = true; s = String(s.dropFirst().dropLast()) }
        if s.uppercased().hasSuffix("CR") { negative = true; s = String(s.dropLast(2)).trimmingCharacters(in: .whitespaces) }
        if s.hasSuffix("-") { negative = true; s = String(s.dropLast()) }
        if s.hasPrefix("-") { negative = true; s = String(s.dropFirst()) }
        if s.hasPrefix("$") { s = String(s.dropFirst()) }
        if s.hasPrefix("-") { negative = true; s = String(s.dropFirst()) }
        // OCR sometimes reads the comma as a period or a space: "1.234.50" / "1 234.50".
        guard s.range(of: #"^\d{1,3}([,.]?\d{3})*\.\d{2}$"#, options: .regularExpression) != nil else { return nil }
        let parts = s.split(separator: ".")
        let whole = parts.dropLast().joined().replacingOccurrences(of: ",", with: "")
        guard let d = Decimal(string: whole + "." + parts.last!, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return negative ? -d : d
    }

    public static func format(_ d: Decimal, locale: Locale = Locale(identifier: "en_US")) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        f.locale = locale
        return f.string(from: NSDecimalNumber(decimal: d)) ?? "$\(d)"
    }
}
