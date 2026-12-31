import Foundation

public enum BillParser {
    static let datePattern = #"^\d{1,2}[/-]\d{1,2}[/-]\d{2,4}$"#
    static let revPattern = #"^0\d{3}$"#
    static let cptPattern = #"^\d{4}[0-9FTUAM]$"#
    // Excludes D (ADA CDT dental codes) and unused letters I/N/O/W.
    static let hcpcsPattern = #"^[ABCEGHJKLMPQRSTUV]\d{4}$"#
    static let modifierPattern = #"^(?:[A-Z]{2}|[A-Z]\d|\d[A-Z]|2[2-7]|5[0-9]|6[2-6]|7[3-9]|80|81|82|90|91|99)$"#

    static func matches(_ s: String, _ pattern: String) -> Bool { s.range(of: pattern, options: .regularExpression) != nil }

    public static func parse(rows rawRows: [String]) -> ParsedBill {
        let rows = rawRows.map(normalize).filter { !$0.isEmpty }
        let lower = rows.joined(separator: "\n").lowercased()
        var header = readHeader(rows: rows, lower: lower)
        let isEOB = ["explanation of benefits", "this is not a bill", "esto no es una factura"].contains(where: lower.contains)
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
            if let item = isEOB ? eobLine(row: row, columns: columns, id: lines.count) : billLine(row: row, id: lines.count) {
                lines.append(item)
            } else if row.split(separator: " ").contains(where: { Money.parse(String($0)) != nil }) && !isNoise(lowerRow) {
                unread.append(row)
            }
        }

        let kind: DocumentKind = isEOB ? .eob
            : lines.contains(where: { $0.revenueCode != nil }) ? .hospitalItemized
            : lines.contains(where: { $0.code != nil }) ? .professional : .summaryStatement
        if header.setting == .unknown {
            // Revenue codes 010x-021x (room and board) indicate inpatient care.
            if lines.contains(where: { ($0.revenueCode.flatMap(Int.init) ?? 999) < 220 }) { header.setting = .inpatient } else if kind == .hospitalItemized { header.setting = .outpatient }
        }
        if !header.isEmergency {
            header.isEmergency = lines.contains { ($0.revenueCode?.hasPrefix("045") ?? false) || BillChecks.edVisit.contains($0.code?.code ?? "") }
        }
        return ParsedBill(kind: kind, header: header, lines: lines, summary: summary, unreadRows: unread)
    }

    // Cyrillic/Greek lookalikes OCR occasionally substitutes for Latin characters.
    static let lookalikes: [Character: Character] = ["А": "A", "В": "B", "С": "C", "Е": "E", "Н": "H", "К": "K", "М": "M", "О": "O", "Р": "P", "Т": "T", "Х": "X",
                                                      "а": "a", "с": "c", "е": "e", "о": "o", "р": "p", "у": "y", "х": "x", "к": "k", "Ο": "O", "ο": "o"]

    static func normalize(_ row: String) -> String {
        var s = String(row.map { lookalikes[$0] ?? $0 })
            .replacingOccurrences(of: "\u{2013}", with: "-").replacingOccurrences(of: "\u{2014}", with: "-")
            .replacingOccurrences(of: "•", with: " ").replacingOccurrences(of: "|", with: " ").replacingOccurrences(of: "\t", with: " ")
        for (pat, rep) in [(#"\$\s+(\d)"#, "\\$$1"), (#"(?<=\s|^)S(\d{1,3}(,\d{3})*\.\d{2})(?=\s|$)"#, "\\$$1"),
                           (#"(\d)\s?\.\s(\d{2})(?=\s|$)"#, "$1.$2"), (#"\s+"#, " ")] {
            s = s.replacingOccurrences(of: pat, with: rep, options: .regularExpression)
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    static func isNoise(_ lower: String) -> Bool {
        ["page ", "phone", "call ", "www.", "http", "visit ", "pay online", "due date", "date due"].contains(where: lower.contains)
    }

    static func readHeader(rows: [String], lower: String) -> BillHeader {
        var h = BillHeader()
        h.providerLines = Array(rows.prefix(4))
        for row in rows.prefix(8) {
            if let r = row.range(of: #"\b[A-Z]{2},?\s+(\d{5})(-\d{4})?\b"#, options: .regularExpression) {
                h.providerZIP = String(row[r].split(separator: " ").last!.prefix(5)); break
            }
        }
        func after(_ labels: [String], prefixOnly: Bool = false) -> String? {
            let opts: String.CompareOptions = prefixOnly ? [.caseInsensitive, .anchored] : .caseInsensitive
            for row in rows {
                for label in labels {
                    if let r = row.range(of: label, options: opts) {
                        let tail = row[r.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " :#."))
                        if !tail.isEmpty { return tail }
                    }
                }
            }
            return nil
        }
        func value(after labels: [String]) -> String? { after(labels)?.split(separator: " ").first.map(String.init) }
        func phrase(after labels: [String], prefixOnly: Bool = false) -> String? {
            guard var v = after(labels, prefixOnly: prefixOnly) else { return nil }
            if let r = v.range(of: #"\s+[A-Z][a-z]+(\s[a-z]+){0,2}( #| ID)?:.*$"#, options: .regularExpression) { v = String(v[..<r.lowerBound]) }
            return v.trimmingCharacters(in: .whitespaces).nonEmpty
        }
        h.accountNumber = value(after: ["account number", "account no", "acct #", "account #", "patient account", "claim number", "claim #", "número de cuenta"])
        h.statementDate = value(after: ["statement date", "date of statement", "processed", "fecha del estado"])
        h.typeOfBill = value(after: ["type of bill", "bill type", "tob"]).flatMap { matches($0, #"^0?\d{3}$"#) ? $0 : nil }
        if let tob = h.typeOfBill {
            let t = tob.count == 4 ? String(tob.dropFirst()) : tob
            if ["11", "12", "21"].contains(where: t.hasPrefix) { h.setting = .inpatient } else if ["13", "14", "85"].contains(where: t.hasPrefix) { h.setting = .outpatient }
        }
        if ["admit date", "admission date", "discharge date"].contains(where: lower.contains) { h.setting = .inpatient }
        if ["out-of-network", "out of network", "non-participating", "fuera de la red"].contains(where: lower.contains) { h.networkStatus = "out-of-network" }
        else if ["in-network", "in network", "participating provider"].contains(where: lower.contains) { h.networkStatus = "in-network" }
        h.isEmergency = lower.contains("emergency")
        h.mentionsSelfPay = ["self-pay", "self pay", "uninsured", "no insurance"].contains(where: lower.contains)
        h.insurer = value(after: ["insurance:", "insurer:", "plan:", "health plan:", "primary insurance"])
        h.patientName = phrase(after: ["patient:", "patient name"]).map { String($0.prefix(60)) }
        if var v = phrase(after: ["provider:", "provider name:", "proveedor:"], prefixOnly: true) {
            if let paren = v.range(of: " (") { v = String(v[..<paren.lowerBound]).trimmingCharacters(in: .whitespaces) }
            h.billingProvider = v.nonEmpty
        }
        h.serviceDates = phrase(after: ["dates of service", "service dates"])
        return h
    }

    enum SummaryField { case total, insurance, adjustment, patientPaid, balance }

    static func summaryField(row: String, lower: String, isEOB: Bool) -> (SummaryField, Decimal)? {
        let tokens = row.split(separator: " ").map(String.init)
        guard let last = tokens.last, let value = Money.parse(last),
              !tokens.contains(where: { matches($0, cptPattern) || matches($0, hcpcsPattern) || matches($0, revPattern) }) else { return nil }
        let rules: [(SummaryField, [String])] = [
            (.balance, ["balance due", "amount due", "please pay", "amount you owe", "you owe", "patient balance", "patient responsibility", "your responsibility", "total due", "saldo", "usted debe", "new balance"]),
            (.insurance, ["insurance payment", "insurance paid", "paid by insurance", "plan paid", "insurance pmt", "payment from", "pago del seguro"]),
            (.adjustment, ["adjustment", "contractual", "discount", "write-off", "write off", "ajuste", "descuento"]),
            (.patientPaid, ["patient payment", "your payment", "payments received", "payment received", "thank you for your payment", "pago del paciente"]),
            (.total, ["total charges", "total billed", "statement total", "total of charges", "charges total", "total cargos", "total de cargos", "subtotal", "total"])
        ]
        for (field, words) in rules where words.contains(where: lower.contains) {
            if isEOB && (field == .total || (field == .balance && tokens.filter { Money.parse($0) != nil }.count > 1)) { return nil }
            return (field, field == .total || field == .balance ? value : abs(value))
        }
        return nil
    }

    static func parseCode(_ token: String) -> (BillingCode, [String])? {
        let parts = token.split(separator: "-").map(String.init)
        guard let base = parts.first, matches(base, cptPattern) || matches(base, hcpcsPattern) else { return nil }
        return (BillingCode(matches(base, hcpcsPattern) ? .hcpcs : .cpt, base), parts.dropFirst().filter { matches($0, modifierPattern) })
    }

    static func billLine(row: String, id: Int) -> LineItem? {
        var tokens = row.split(separator: " ").map(String.init)
        var money: [Decimal] = []
        while let last = tokens.last, let m = Money.parse(last) { money.insert(m, at: 0); tokens.removeLast() }
        guard !money.isEmpty, !tokens.isEmpty else { return nil }

        var date: String?
        if let first = tokens.first, matches(first, datePattern) { date = first; tokens.removeFirst() }
        if let first = tokens.first, matches(first, datePattern) { tokens.removeFirst() }
        var rev: String?, code: BillingCode?, modifiers: [String] = [], i = 0
        while i < min(tokens.count, 4) {
            let t = tokens[i]
            if rev == nil, matches(t, revPattern) { rev = t; tokens.remove(at: i); continue }
            if code == nil, let (parsed, mods) = parseCode(t) {
                code = parsed; modifiers = mods; tokens.remove(at: i)
                while i < tokens.count, matches(tokens[i], #"^[A-Z]{2}$|^[A-Z]\d$|^\d[A-Z]$"#), tokens.count - i > 1 { modifiers.append(tokens.remove(at: i)) }
                continue
            }
            i += 1
        }
        guard date != nil || rev != nil || code != nil else { return nil }

        var units: Double = 1, unitPrice: Decimal?
        let amount = money.last!
        if money.count >= 2 {
            let p = money[money.count - 2]
            unitPrice = p
            if let q = tokens.last, let n = Double(q), matches(q, #"^\d{1,4}(\.\d{1,3})?$"#),
               // Accept trailing number as quantity only if math agrees or nothing better explains total (avoids "LEVEL 5").
               (Decimal(n) * p).cents == amount.cents || !wholeMultiple(amount, of: p) {
                units = n; tokens.removeLast()
            } else if wholeMultiple(amount, of: p) {
                units = (amount / p).double
            } else if money.count >= 3, money[money.count - 3] > 0, money[money.count - 3] < 1000, (money[money.count - 3] * p).cents == amount.cents {
                units = money[money.count - 3].double
            }
        } else if let q = tokens.last, let n = Int(q), q.count <= 3, n > 0, tokens.count > 1 {
            units = Double(n); tokens.removeLast()
        }
        let description = tokens.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard !description.isEmpty || code != nil else { return nil }
        return LineItem(id: id, raw: row, date: date, revenueCode: rev, code: code, modifiers: modifiers, description: description, units: units, unitPrice: unitPrice, amount: amount)
    }

    static func wholeMultiple(_ amount: Decimal, of price: Decimal) -> Bool {
        guard price > 0 else { return false }
        let q = (amount / price).double
        return q >= 1 && q < 10_000 && abs(q - q.rounded()) < 0.0001
    }

    typealias EOBKeyPath = WritableKeyPath<EOBAmounts, Decimal?>

    static func eobColumns(rows: [String]) -> [EOBKeyPath] {
        let names: [(EOBKeyPath, [String])] = [
            (\.billed, ["amount billed", "billed", "charges", "provider charged", "facturado"]),
            (\.allowed, ["allowed", "plan discount allowed", "permitido"]),
            (\.planPaid, ["plan paid", "paid by plan", "we paid", "insurance paid", "plan pays", "pagado por el plan"]),
            (\.deductible, ["deductible", "deducible"]),
            (\.copay, ["copay", "co-pay", "copago"]),
            (\.coinsurance, ["coinsurance", "co-insurance", "coseguro"]),
            (\.notCovered, ["not covered", "no cubierto"]),
            (\.youOwe, ["you owe", "your responsibility", "patient responsibility", "what you owe", "member responsibility", "usted debe"])
        ]
        guard let l = rows.first(where: { let s = $0.lowercased(); return s.contains("allowed") || s.contains("permitido") })?.lowercased() else { return [] }
        var found: [(String.Index, EOBKeyPath)] = [], taken: [Range<String.Index>] = []
        for (col, words) in names {
            for w in words {
                if let r = l.range(of: w), !taken.contains(where: { $0.overlaps(r) }) { found.append((r.lowerBound, col)); taken.append(r); break }
            }
        }
        return found.sorted { $0.0 < $1.0 }.map(\.1)
    }

    static func eobLine(row: String, columns: [EOBKeyPath], id: Int) -> LineItem? {
        var tokens = row.split(separator: " ").map(String.init)
        guard let date = tokens.first(where: { matches($0, datePattern) }) else { return nil }
        let values = tokens.compactMap(Money.parse)
        guard values.count >= 2 else { return nil }
        tokens.removeAll { Money.parse($0) != nil || matches($0, datePattern) }
        var code: BillingCode?, modifiers: [String] = []
        if let c = tokens.firstIndex(where: { parseCode($0) != nil }), let (parsed, mods) = parseCode(tokens[c]) {
            code = parsed; modifiers = mods; tokens.remove(at: c)
        }
        var amounts = EOBAmounts()
        let cols: [EOBKeyPath] = columns.isEmpty ? [\.billed, \.allowed, \.planPaid, \.youOwe] : columns
        for (kp, v) in zip(cols, values) { amounts[keyPath: kp] = v }
        // Rightmost "you owe" takes the row's last value so dropped OCR cells don't shift another column into it.
        if cols.last == \.youOwe { amounts.youOwe = values.last }
        return LineItem(id: id, raw: row, date: date, code: code, modifiers: modifiers, description: tokens.joined(separator: " "), amount: amounts.billed ?? values[0], eob: amounts)
    }
}
