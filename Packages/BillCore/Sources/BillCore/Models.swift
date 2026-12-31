import Foundation

public enum DocumentKind: String, Codable, Sendable, CaseIterable {
    case hospitalItemized, professional, summaryStatement, eob
}

public enum CodeType: String, Codable, Sendable { case cpt = "CPT", hcpcs = "HCPCS" }

public struct BillingCode: Hashable, Codable, Sendable {
    public var type: CodeType
    public var code: String
    public init(_ type: CodeType, _ code: String) { self.type = type; self.code = code }
    public var key: String { "\(type.rawValue)/\(code)" }
}

public struct LineItem: Identifiable, Hashable, Codable, Sendable {
    public var id: Int
    public var raw: String
    public var date, revenueCode: String?
    public var code: BillingCode?
    public var modifiers: [String] = []
    public var description: String
    public var units: Double = 1
    public var unitPrice: Decimal?
    public var amount: Decimal
    public var eob: EOBAmounts?

    public init(id: Int, raw: String, date: String? = nil, revenueCode: String? = nil, code: BillingCode? = nil, modifiers: [String] = [],
                description: String, units: Double = 1, unitPrice: Decimal? = nil, amount: Decimal, eob: EOBAmounts? = nil) {
        self.id = id; self.raw = raw; self.date = date; self.revenueCode = revenueCode; self.code = code; self.modifiers = modifiers
        self.description = description; self.units = units; self.unitPrice = unitPrice; self.amount = amount; self.eob = eob
    }

    public var perUnit: Decimal { unitPrice ?? (units > 0 ? amount / Decimal(units) : amount) }
}

public struct EOBAmounts: Hashable, Codable, Sendable {
    public var billed, allowed, planPaid, deductible, copay, coinsurance, notCovered, youOwe: Decimal?
    public init(billed: Decimal? = nil, allowed: Decimal? = nil, planPaid: Decimal? = nil, deductible: Decimal? = nil, copay: Decimal? = nil,
                coinsurance: Decimal? = nil, notCovered: Decimal? = nil, youOwe: Decimal? = nil) {
        self.billed = billed; self.allowed = allowed; self.planPaid = planPaid; self.deductible = deductible; self.copay = copay
        self.coinsurance = coinsurance; self.notCovered = notCovered; self.youOwe = youOwe
    }
}

public struct BillSummary: Hashable, Codable, Sendable {
    public var totalCharges, insurancePaid, adjustments, patientPaid, balanceDue: Decimal?
    public init(totalCharges: Decimal? = nil, insurancePaid: Decimal? = nil, adjustments: Decimal? = nil, patientPaid: Decimal? = nil, balanceDue: Decimal? = nil) {
        self.totalCharges = totalCharges; self.insurancePaid = insurancePaid; self.adjustments = adjustments; self.patientPaid = patientPaid; self.balanceDue = balanceDue
    }
}

public enum CareSetting: String, Codable, Sendable { case inpatient, outpatient, unknown }

public struct BillHeader: Hashable, Codable, Sendable {
    public var providerLines: [String] = []
    public var providerZIP, accountNumber, statementDate, serviceDates, typeOfBill, insurer, networkStatus, patientName, billingProvider: String?
    public var setting: CareSetting = .unknown
    public var isEmergency = false
    public var mentionsSelfPay = false
    public init() {}
}

public struct ParsedBill: Codable, Sendable {
    public var kind: DocumentKind
    public var header: BillHeader
    public var lines: [LineItem]
    public var summary: BillSummary
    public var unreadRows: [String]
    public init(kind: DocumentKind, header: BillHeader, lines: [LineItem], summary: BillSummary, unreadRows: [String]) {
        self.kind = kind; self.header = header; self.lines = lines; self.summary = summary; self.unreadRows = unreadRows
    }
    public var sumOfLines: Decimal { lines.reduce(0) { $0 + $1.amount } }
}

extension Decimal {
    // Plain rounding (bills don't use bankers' rounding).
    public var cents: Decimal { var x = self, r = Decimal(); NSDecimalRound(&r, &x, 2, .plain); return r }
    public var double: Double { NSDecimalNumber(decimal: self).doubleValue }
}

extension String {
    public var nonEmpty: String? { trimmingCharacters(in: .whitespaces).isEmpty ? nil : self }
}

public enum Money {
    // Requires two decimals so quantities ("2") and codes ("99285") are never read as money.
    public static func parse(_ token: String) -> Decimal? {
        var s = token.trimmingCharacters(in: .whitespaces)
        var negative = false
        if s.hasPrefix("(") && s.hasSuffix(")") { negative = true; s = String(s.dropFirst().dropLast()) }
        if s.uppercased().hasSuffix("CR") { negative = true; s = String(s.dropLast(2)).trimmingCharacters(in: .whitespaces) }
        if s.hasSuffix("-") { negative = true; s = String(s.dropLast()) }
        if s.hasPrefix("-") { negative = true; s = String(s.dropFirst()) }
        if s.hasPrefix("$") { s = String(s.dropFirst()) }
        if s.hasPrefix("-") { negative = true; s = String(s.dropFirst()) }
        // OCR sometimes reads the thousands comma as a period: "1.234.50".
        guard s.range(of: #"^\d{1,3}([,.]?\d{3})*\.\d{2}$"#, options: .regularExpression) != nil else { return nil }
        let parts = s.split(separator: ".")
        let whole = parts.dropLast().joined().replacingOccurrences(of: ",", with: "")
        guard let d = Decimal(string: whole + "." + parts.last!, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return negative ? -d : d
    }

    public static func format(_ d: Decimal, locale: Locale = Locale(identifier: "en_US")) -> String {
        let f = NumberFormatter(); f.numberStyle = .currency; f.currencyCode = "USD"; f.locale = locale
        return f.string(from: NSDecimalNumber(decimal: d)) ?? "$\(d)"
    }

    public static func parseUserInput(_ input: String) -> Decimal? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if s.hasPrefix("$") { s = String(s.dropFirst()).trimmingCharacters(in: .whitespaces) }
        if let dot = s.firstIndex(of: ".") {
            let frac = s[s.index(after: dot)...].count
            if frac < 2 { s += String(repeating: "0", count: 2 - frac) }
        } else { s += ".00" }
        return parse(s).flatMap { $0 >= 0 ? $0 : nil }
    }
}

public func formatUnits(_ u: Double) -> String { u == u.rounded() ? String(Int(u)) : String(format: "%.2f", u) }
