import Foundation

/// Turns the rows of text read from a bill (one string per printed row, left to right) into line items, totals and header facts.
/// Pure: no Vision, no files. Everything here is tested on plain strings.
public enum BillParser {

    // MARK: Token patterns

    static let datePattern = #"^\d{1,2}[/-]\d{1,2}[/-]\d{2,4}$"#
    static let revPattern = #"^0\d{3}$"#
    /// CPT: 5 digits, or 4 digits + F/T/U/A/M (category II/III, PLA, vaccine admin, MAAA).
    static let cptPattern = #"^\d{4}[0-9FTUAM]$"#
    /// HCPCS Level II: a letter (not D, the dental CDT codes, and not I/N/O/W which aren't used) + 4 digits.
    static let hcpcsPattern = #"^[ABCEGHJKLMPQRSTUV]\d{4}$"#
    static let modifierPattern = #"^(?:[A-Z]{2}|[A-Z]\d|\d[A-Z]|2[2-7]|5[0-9]|6[2-6]|7[3-9]|80|81|82|90|91|99)$"#

    static func matches(_ s: String, _ pattern: String) -> Bool { s.range(of: pattern, options: .regularExpression) != nil }

    // MARK: Entry point

    public static func parse(rows rawRows: [String]) -> ParsedBill {
        let rows = rawRows.map { normalize($0) }.filter { !$0.isEmpty }
        let all = rows.joined(separator: "\n")
        let lower = all.lowercased()
        var header = readHeader(rows: rows, lower: lower)
        let isEOB = lower.contains("explanation of benefits") || lower.contains("this is not a bill") || lower.contains("esto no es una factura")
        let columns = isEOB ? eobColumns(rows: rows) : []

        var lines: [LineItem] = []
        var summary = BillSummary()
        var unread: [String] = []
        for row in rows {
            let lowerRow = row.lowercased()
            if let (field, value) = summaryField(row: row, lower: lowerRow, isEOB: isEOB) {
                switch field {
                case .total: summary.totalCharges = summary.totalCharges ?? value
                case .insurance: summary.insurancePaid = (summary.insurancePaid ?? 0) + value
                case .adjustment: summary.adjustments = (summary.adjustments ?? 0) + value
                case .patientPaid: summary.patientPaid = (summary.patientPaid ?? 0) + value
                case .balance: summary.balanceDue = value
                }
                continue
            }
            if var item = isEOB ? eobLine(row: row, columns: columns, id: lines.count) : billLine(row: row, id: lines.count) {
                item.id = lines.count
                lines.append(item)
            } else if row.split(separator: " ").contains(where: { Money.parse(String($0)) != nil }) && !isNoise(lowerRow) {
                unread.append(row)
            }
        }

        let kind: DocumentKind
        if isEOB { kind = .eob } else if lines.contains(where: { $0.revenueCode != nil }) { kind = .hospitalItemized } else if lines.contains(where: { $0.code != nil }) { kind = .professional } else { kind = .summaryStatement }
        if header.setting == .unknown {
            // Room and board (revenue codes 010x-021x) means an inpatient stay.
            if lines.contains(where: { ($0.revenueCode.flatMap { Int($0) } ?? 999) < 220 }) { header.setting = .inpatient } else if kind == .hospitalItemized { header.setting = .outpatient }
        }
        if !header.isEmergency {
            header.isEmergency = lines.contains { ($0.revenueCode?.hasPrefix("045") ?? false) || ["99281", "99282", "99283", "99284", "99285"].contains($0.code?.code ?? "") }
        }
        return ParsedBill(kind: kind, header: header, lines: lines, summary: summary, unreadRows: unread)
    }

    /// OCR quirks: fancy dashes, "$ 45.00", "S45.00" (an S for the $), stray pipes from table rules.
    /// Cyrillic and Greek letters OCR sometimes returns for look-alike Latin ones ("Сoрау" for "Copay").
    static let lookalikes: [Character: Character] = ["А": "A", "В": "B", "С": "C", "Е": "E", "Н": "H", "К": "K", "М": "M", "О": "O", "Р": "P", "Т": "T", "Х": "X",
                                                      "а": "a", "с": "c", "е": "e", "о": "o", "р": "p", "у": "y", "х": "x", "к": "k", "Ο": "O", "ο": "o"]

    static func normalize(_ row: String) -> String {
        let folded = String(row.map { lookalikes[$0] ?? $0 }).replacingOccurrences(of: "•", with: " ")
        var s = folded.replacingOccurrences(of: "\u{2013}", with: "-").replacingOccurrences(of: "\u{2014}", with: "-")
            .replacingOccurrences(of: "|", with: " ").replacingOccurrences(of: "\t", with: " ")
        s = s.replacingOccurrences(of: #"\$\s+(\d)"#, with: "\\$$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?<=\s|^)S(\d{1,3}(,\d{3})*\.\d{2})(?=\s|$)"#, with: "\\$$1", options: .regularExpression)
        // "1,234 .50" / "45. 00" split by OCR
        s = s.replacingOccurrences(of: #"(\d)\s?\.\s(\d{2})(?=\s|$)"#, with: "$1.$2", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespaces)
    }

    static func isNoise(_ lower: String) -> Bool {
        ["page ", "phone", "call ", "www.", "http", "visit ", "pay online", "due date", "date due"].contains { lower.contains($0) }
    }

    // MARK: Header

    static func readHeader(rows: [String], lower: String) -> BillHeader {
        var h = BillHeader()
        h.providerLines = Array(rows.prefix(4))
        // ZIP in the provider's address: the first "ST 12345" in the first rows.
        for row in rows.prefix(8) {
            if let r = row.range(of: #"\b[A-Z]{2},?\s+(\d{5})(-\d{4})?\b"#, options: .regularExpression) {
                let m = String(row[r])
                h.providerZIP = String(m.split(separator: " ").last!.prefix(5))
                break
            }
        }
        func value(after labels: [String]) -> String? {
            for row in rows {
                let l = row.lowercased()
                for label in labels {
                    if let r = l.range(of: label) {
                        let rest = row[r.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " :#.")).split(separator: " ").first.map(String.init)
                        if let rest, !rest.isEmpty { return rest }
                    }
                }
            }
            return nil
        }
        h.accountNumber = value(after: ["account number", "account no", "acct #", "account #", "patient account", "claim number", "claim #", "número de cuenta"])
        h.statementDate = value(after: ["statement date", "date of statement", "processed", "fecha del estado"])
        h.typeOfBill = value(after: ["type of bill", "bill type", "tob"]).flatMap { matches($0, #"^0?\d{3}$"#) ? $0 : nil }
        if let tob = h.typeOfBill {
            let t = tob.count == 4 ? String(tob.dropFirst()) : tob
            if t.hasPrefix("11") || t.hasPrefix("12") || t.hasPrefix("21") { h.setting = .inpatient } else if t.hasPrefix("13") || t.hasPrefix("14") || t.hasPrefix("85") { h.setting = .outpatient }
        }
        if lower.contains("admit date") || lower.contains("admission date") || lower.contains("discharge date") { h.setting = .inpatient }
        if lower.contains("out-of-network") || lower.contains("out of network") || lower.contains("non-participating") || lower.contains("fuera de la red") {
            h.networkStatus = "out-of-network"
        } else if lower.contains("in-network") || lower.contains("in network") || lower.contains("participating provider") {
            h.networkStatus = "in-network"
        }
        h.isEmergency = lower.contains("emergency")
        h.mentionsSelfPay = lower.contains("self-pay") || lower.contains("self pay") || lower.contains("uninsured") || lower.contains("no insurance")
        h.insurer = value(after: ["insurance:", "insurer:", "plan:", "health plan:", "primary insurance"])
        if let r = rows.first(where: { $0.lowercased().contains("patient:") || $0.lowercased().contains("patient name") }) {
            let after = untilNextLabel(r.components(separatedBy: ":").dropFirst().joined(separator: ":"))
            if !after.isEmpty { h.patientName = String(after.prefix(60)) }
        }
        if let r = rows.first(where: { $0.lowercased().hasPrefix("provider:") || $0.lowercased().hasPrefix("provider name:") || $0.lowercased().hasPrefix("proveedor:") }) {
            var v = untilNextLabel(r.components(separatedBy: ":").dropFirst().joined(separator: ":"))
            if let paren = v.range(of: " (") { v = String(v[..<paren.lowerBound]) }
            if !v.isEmpty { h.billingProvider = v }
        }
        if let r = rows.first(where: { $0.lowercased().contains("dates of service") || $0.lowercased().contains("service dates") }) {
            h.serviceDates = untilNextLabel(r.components(separatedBy: ":").dropFirst().joined(separator: ":"))
        }
        return h
    }

    /// A header value ends where the next column's label starts: "03/14/2026 - 03/14/2026 Guarantor: Jane" → the dates.
    static func untilNextLabel(_ s: String) -> String {
        var v = s
        if let r = v.range(of: #"\s+[A-Z][a-z]+(\s[a-z]+){0,2}( #| ID)?:.*$"#, options: .regularExpression) { v = String(v[..<r.lowerBound]) }
        return v.trimmingCharacters(in: .whitespaces)
    }

    // MARK: Totals

    enum SummaryField { case total, insurance, adjustment, patientPaid, balance }

    static func summaryField(row: String, lower: String, isEOB: Bool) -> (SummaryField, Decimal)? {
        let tokens = row.split(separator: " ").map(String.init)
        guard let last = tokens.last, let value = Money.parse(last) else { return nil }
        // A row with a code or a revenue code on it is a line, even if its description says "total".
        if tokens.contains(where: { matches($0, cptPattern) || matches($0, hcpcsPattern) || matches($0, revPattern) }) { return nil }
        let rules: [(SummaryField, [String])] = [
            (.balance, ["balance due", "amount due", "please pay", "amount you owe", "you owe", "patient balance", "patient responsibility", "your responsibility", "total due", "saldo", "usted debe", "new balance"]),
            (.insurance, ["insurance payment", "insurance paid", "paid by insurance", "plan paid", "insurance pmt", "payment from", "pago del seguro"]),
            (.adjustment, ["adjustment", "contractual", "discount", "write-off", "write off", "ajuste", "descuento"]),
            (.patientPaid, ["patient payment", "your payment", "payments received", "payment received", "thank you for your payment", "pago del paciente"]),
            (.total, ["total charges", "total billed", "statement total", "total of charges", "charges total", "total cargos", "total de cargos", "subtotal", "total"])
        ]
        for (field, words) in rules where words.contains(where: { lower.contains($0) }) {
            // EOB "Totals" rows hold several columns; the claim totals are checked line by line instead.
            if isEOB && field == .total { return nil }
            if isEOB && field == .balance && tokens.filter({ Money.parse($0) != nil }).count > 1 { return nil }
            let magnitude = value < 0 ? -value : value
            switch field {
            case .insurance, .adjustment, .patientPaid: return (field, magnitude)
            default: return (field, value)
            }
        }
        return nil
    }

    // MARK: Bill lines

    static func billLine(row: String, id: Int) -> LineItem? {
        var tokens = row.split(separator: " ").map(String.init)
        // Money at the end of the row: the line total, and before it maybe the unit price.
        var money: [Decimal] = []
        while let last = tokens.last, let m = Money.parse(last) { money.insert(m, at: 0); tokens.removeLast() }
        guard !money.isEmpty, !tokens.isEmpty else { return nil }

        var date: String?
        if let first = tokens.first, matches(first, datePattern) { date = first; tokens.removeFirst() }
        // Some bills print a "to" date too: "03/14/26 03/14/26 ..."
        if let first = tokens.first, matches(first, datePattern) { tokens.removeFirst() }
        var rev: String?
        var code: BillingCode?
        var modifiers: [String] = []
        // Revenue code and CPT/HCPCS are near the front, in either order; look at the first few tokens.
        var i = 0
        while i < min(tokens.count, 4) {
            let t = tokens[i]
            let parts = t.split(separator: "-").map(String.init)  // "99285-25"
            if rev == nil, matches(t, revPattern) { rev = t; tokens.remove(at: i); continue }
            if code == nil, let base = parts.first, matches(base, cptPattern) || matches(base, hcpcsPattern) {
                code = BillingCode(matches(base, hcpcsPattern) ? .hcpcs : .cpt, base)
                modifiers = parts.dropFirst().filter { matches($0, modifierPattern) }
                tokens.remove(at: i)
                // Letter modifiers right after the code: "71046 26", "73630 RT"
                while i < tokens.count, matches(tokens[i], #"^[A-Z]{2}$|^[A-Z]\d$|^\d[A-Z]$"#), tokens.count - i > 1 { modifiers.append(tokens.remove(at: i)) }
                continue
            }
            i += 1
        }
        guard date != nil || rev != nil || code != nil else { return nil }

        var units: Double = 1
        var unitPrice: Decimal?
        let amount = money.last!
        if money.count >= 2 {
            unitPrice = money[money.count - 2]
            if let q = tokens.last, let n = Double(q), q.range(of: #"^\d{1,4}(\.\d{1,3})?$"#, options: .regularExpression) != nil,
               // Take the number as the quantity only if the math agrees, or nothing better explains the total. Otherwise
               // it's part of the description ("LEVEL 5") and the real quantity column wasn't read.
               (Decimal(n) * unitPrice!).cents == amount.cents || !wholeMultiple(amount, of: unitPrice!) {
                units = n; tokens.removeLast()
            } else if let p = unitPrice, wholeMultiple(amount, of: p), p > 0 {
                units = (amount / p).double
            } else if money.count >= 3, money[money.count - 3] > 0, money[money.count - 3] < 1000,
                      (money[money.count - 3] * money[money.count - 2]).cents == amount.cents {
                units = money[money.count - 3].double   // "2.00 37.50 75.00": quantity printed with decimals
            } else if let p = unitPrice, p > 0, amount != p {
                // No quantity printed: infer it when the total is a whole multiple of the unit price.
                let q = (amount / p).double
                if q == q.rounded(), q >= 1, q < 10_000 { units = q }
            }
        } else if let q = tokens.last, let n = Int(q), q.count <= 3, n > 0, tokens.count > 1 {
            units = Double(n); tokens.removeLast()
        }
        let description = tokens.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard !description.isEmpty || code != nil else { return nil }
        return LineItem(id: id, raw: row, date: date, revenueCode: rev, code: code, modifiers: modifiers, description: description,
                        units: units, unitPrice: unitPrice, amount: amount)
    }

    /// True when `amount` is a whole number (1...9999) of `price`s.
    static func wholeMultiple(_ amount: Decimal, of price: Decimal) -> Bool {
        guard price > 0 else { return false }
        let q = (amount / price).double
        return q >= 1 && q < 10_000 && abs(q - q.rounded()) < 0.0001
    }

    // MARK: EOB lines

    enum EOBColumn: Equatable { case billed, allowed, planPaid, deductible, copay, coinsurance, notCovered, youOwe, other }

    /// The money columns of the EOB's table, left to right, read from its header row.
    static func eobColumns(rows: [String]) -> [EOBColumn] {
        let names: [(EOBColumn, [String])] = [
            (.billed, ["amount billed", "billed", "charges", "provider charged", "facturado"]),
            (.allowed, ["allowed", "plan discount allowed", "permitido"]),
            (.planPaid, ["plan paid", "paid by plan", "we paid", "insurance paid", "plan pays", "pagado por el plan"]),
            (.deductible, ["deductible", "deducible"]),
            (.copay, ["copay", "co-pay", "copago"]),
            (.coinsurance, ["coinsurance", "co-insurance", "coseguro"]),
            (.notCovered, ["not covered", "no cubierto"]),
            (.youOwe, ["you owe", "your responsibility", "patient responsibility", "what you owe", "member responsibility", "usted debe"])
        ]
        guard let headerRow = rows.first(where: { r in let l = r.lowercased(); return l.contains("allowed") || l.contains("permitido") }) else { return [] }
        let l = headerRow.lowercased()
        var found: [(String.Index, EOBColumn)] = []
        var taken: [Range<String.Index>] = []
        for (col, words) in names {
            for w in words {
                if let r = l.range(of: w), !taken.contains(where: { $0.overlaps(r) }) {
                    found.append((r.lowerBound, col)); taken.append(r); break
                }
            }
        }
        return found.sorted { $0.0 < $1.0 }.map { $0.1 }
    }

    static func eobLine(row: String, columns: [EOBColumn], id: Int) -> LineItem? {
        var tokens = row.split(separator: " ").map(String.init)
        guard let firstDate = tokens.firstIndex(where: { matches($0, datePattern) }) else { return nil }
        let date = tokens[firstDate]
        let moneyTokens = tokens.enumerated().filter { Money.parse($0.element) != nil }
        guard moneyTokens.count >= 2 else { return nil }
        let values = moneyTokens.map { Money.parse($0.element)! }
        tokens = tokens.enumerated().filter { idx, t in idx != firstDate && Money.parse(t) == nil && !matches(t, datePattern) }.map { $0.element }
        var code: BillingCode?
        if let c = tokens.firstIndex(where: { matches($0.split(separator: "-").first.map(String.init) ?? $0, cptPattern) || matches($0, hcpcsPattern) }) {
            let base = String(tokens[c].split(separator: "-").first!)
            code = BillingCode(matches(base, hcpcsPattern) ? .hcpcs : .cpt, base)
            tokens.remove(at: c)
        }
        var amounts = EOBAmounts()
        let cols = columns.isEmpty ? [.billed, .allowed, .planPaid, .youOwe] : columns
        // Columns map to money values left to right. "You owe" is the rightmost column, so it takes the row's last value
        // whatever the count: OCR can drop a cell from the row or a word from the header (iOS 27's Vision does both on the
        // photo EOB sample), and then left-to-right alone would put another column's value under "you owe".
        for (i, v) in values.enumerated() {
            let col: EOBColumn = i < cols.count ? cols[i] : .other
            switch col {
            case .billed: amounts.billed = v
            case .allowed: amounts.allowed = v
            case .planPaid: amounts.planPaid = v
            case .deductible: amounts.deductible = v
            case .copay: amounts.copay = v
            case .coinsurance: amounts.coinsurance = v
            case .notCovered: amounts.notCovered = v
            case .youOwe: amounts.youOwe = v
            case .other: break
            }
        }
        if cols.last == .youOwe { amounts.youOwe = values.last }
        let desc = tokens.joined(separator: " ")
        return LineItem(id: id, raw: row, date: date, code: code, description: desc, amount: amounts.billed ?? values[0], eob: amounts)
    }
}
