import Foundation

public struct Finding: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable, CaseIterable {
        case duplicate, sameCodeSameDay, unitMath, totalMismatch, balanceMath
        case possibleUnbundling, repeatedUnits, highestLevelVisit
        case aboveListPrice, aboveAreaPrices, cashPriceLower
        case noCodes, gfeOver400, surpriseBill, eobMath, eobBalanceBilling, billAboveEOB
        case askWhatThisIs, convenienceItem, terminatedCode
    }
    public enum Severity: Int, Comparable, Sendable {
        case info = 0, worthAsking = 1, likelyProblem = 2
        public static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
    }
    public var id: String
    public var kind: Kind
    public var severity: Severity
    public var lineIDs: [Int]
    public var title, detail: String
    public var amountAtStake: Decimal?
}

extension Finding {
    // Counts each line once even when multiple findings point at it.
    public static func totalAtStake(_ findings: [Finding]) -> Decimal {
        var seenLines = Set<Int>(), total: Decimal = 0
        for f in findings.sorted(by: { $0.severity > $1.severity }) {
            guard let a = f.amountAtStake, a > 0 else { continue }
            if f.lineIDs.isEmpty || !f.lineIDs.allSatisfy(seenLines.contains) { total += a }
            seenLines.formUnion(f.lineIDs)
        }
        return total
    }

    public static func sorted(_ findings: [Finding]) -> [Finding] {
        findings.sorted { $0.severity != $1.severity ? $0.severity > $1.severity : ($0.lineIDs.first ?? .max) < ($1.lineIDs.first ?? .max) }
    }
}

public struct CheckOptions: Sendable {
    public var lang: Lang = .en
    public var goodFaithEstimate: Decimal?
    public var selfPay = false
    public init(lang: Lang = .en, goodFaithEstimate: Decimal? = nil, selfPay: Bool = false) {
        self.lang = lang; self.goodFaithEstimate = goodFaithEstimate; self.selfPay = selfPay
    }
}

public enum BillChecks {
    // Starter panel list; full CMS NCCI files require an AMA license (docs/code-licensing.md).
    static let bundles: [(whole: String, parts: Set<String>)] = [
        ("80053", ["80048", "82947", "82565", "84520", "82310", "84295", "84132", "82374", "82435", "84155", "82040", "84460", "84450", "82247", "84075"]),
        ("80048", ["82947", "82565", "84520", "82310", "84295", "84132", "82374", "82435"]),
        ("80061", ["82465", "83718", "84478"]),
        ("85025", ["85027", "85004", "85007", "85009", "85048", "85041", "85018", "85014"]),
        ("85027", ["85041", "85048", "85018", "85014"]),
        ("80076", ["82247", "82248", "84075", "84460", "84450", "82040", "84155"]),
        ("93000", ["93005", "93010"]),
        ("81001", ["81003", "81015"]),
        ("96360", ["96365"])
    ]
    static let edVisit: Set<String> = ["99281", "99282", "99283", "99284", "99285"]

    typealias Emit = (Finding.Kind, Finding.Severity, [Int], String, String, Decimal?) -> Void

    static func lineLabel(_ l: LineItem) -> String {
        [l.date, l.code?.code, l.description.nonEmpty].compactMap { $0 }.joined(separator: " ")
    }

    public static func run(_ bill: ParsedBill, options: CheckOptions = CheckOptions()) -> [Finding] {
        let lang = options.lang
        var out: [Finding] = []
        let add: Emit = { kind, sev, lines, title, detail, stake in
            out.append(Finding(id: "\(kind.rawValue)-\(lines.map(String.init).joined(separator: ","))-\(out.count)", kind: kind, severity: sev,
                               lineIDs: lines, title: title, detail: detail, amountAtStake: stake))
        }
        if bill.kind != .eob { checkBill(bill, options: options, add: add) } else { checkEOB(bill.lines, lang: lang, add: add) }
        if bill.header.networkStatus == "out-of-network" {
            add(.surpriseBill, bill.header.isEmergency ? .likelyProblem : .worthAsking, [], L10n.t(.nsaTitle, lang),
                L10n.t(bill.header.isEmergency ? .nsaEmergencyDetail : .nsaDetail, lang), nil)
        }
        return Finding.sorted(out)
    }

    private static func checkBill(_ bill: ParsedBill, options: CheckOptions, add: Emit) {
        let lang = options.lang, lines = bill.lines
        let fmt: (Decimal) -> String = { Money.format($0) }
        var seen: [String: Int] = [:]
        for l in lines {
            if l.amount > 0 {
                let what = l.code?.key ?? "\(l.revenueCode ?? "")|\(l.description.lowercased())"
                let key = "\(l.date ?? "")|\(what)|\(l.units)|\(l.amount)|\(l.modifiers.joined())"
                if let first = seen[key] {
                    add(.duplicate, .likelyProblem, [first, l.id], L10n.t(.dupTitle, lang), L10n.f(.dupDetail, lang, lineLabel(l), fmt(l.amount)), l.amount)
                } else { seen[key] = l.id }
            }
            if let p = l.unitPrice {
                let expected = (p * Decimal(l.units)).cents, diff = expected - l.amount.cents
                if abs(diff) > 0.01 {
                    add(.unitMath, .likelyProblem, [l.id], L10n.t(.unitMathTitle, lang),
                        L10n.f(.unitMathDetail, lang, lineLabel(l), formatUnits(l.units), fmt(p), fmt(expected), fmt(l.amount)), diff < 0 ? -diff : nil)
                }
            }
            if l.code?.code == "36415" && l.units > 1 { add(.repeatedUnits, .info, [l.id], L10n.t(.drawsTitle, lang), L10n.f(.drawsDetail, lang, formatUnits(l.units)), nil) }
            if l.code?.code == "99285" { add(.highestLevelVisit, .info, [l.id], L10n.t(.level5Title, lang), L10n.t(.level5Detail, lang), nil) }
            if let rev = l.revenueCode.flatMap(Int.init), (990...999).contains(rev) {
                add(.convenienceItem, .info, [l.id], L10n.t(.convenienceTitle, lang), L10n.f(.convenienceDetail, lang, lineLabel(l)), nil)
            } else if l.code == nil && l.amount >= 25 && ["misc", "miscellaneous", "supply", "supplies", "sundry", "other"].contains(where: l.description.lowercased().contains) {
                add(.askWhatThisIs, .info, [l.id], L10n.t(.vagueTitle, lang), L10n.f(.vagueDetail, lang, lineLabel(l)), nil)
            }
            if let c = l.code, c.type == .hcpcs, let t = Codebook.shared.explain(c).terminated, let date = l.date,
               let svcYear = date.split(whereSeparator: { $0 == "/" || $0 == "-" }).last.flatMap({ Int($0) }), let termYear = Int(t.prefix(4)),
               (svcYear < 100 ? 2000 + svcYear : svcYear) > termYear {
                add(.terminatedCode, .worthAsking, [l.id], L10n.f(.terminatedTitle, lang, c.code), L10n.f(.terminatedDetail, lang, c.code, String(t.prefix(4))), nil)
            }
        }
        for (_, group) in Dictionary(grouping: lines.filter { $0.code != nil && $0.amount > 0 }, by: { "\($0.date ?? "")|\($0.code!.key)" }) where group.count > 1 {
            if Set(group.map { "\($0.units)|\($0.amount)|\($0.modifiers.joined())" }).count > 1, let c = group.first?.code {
                add(.sameCodeSameDay, .worthAsking, group.map(\.id), L10n.f(.sameDayTitle, lang, c.code), L10n.f(.sameDayDetail, lang, c.code, group.count), nil)
            }
        }
        if let total = bill.summary.totalCharges, lines.count >= 2 {
            let sum = bill.sumOfLines.cents, diff = total.cents - sum
            if abs(diff) > 1 {
                add(.totalMismatch, .likelyProblem, [], L10n.t(.totalTitle, lang), L10n.f(.totalDetail, lang, fmt(sum), fmt(total)), diff > 0 ? diff : nil)
            }
        }
        if let total = bill.summary.totalCharges, let balance = bill.summary.balanceDue,
           bill.summary.insurancePaid != nil || bill.summary.adjustments != nil || bill.summary.patientPaid != nil {
            let ins = bill.summary.insurancePaid ?? 0, adj = bill.summary.adjustments ?? 0, paid = bill.summary.patientPaid ?? 0
            let expected = (total - ins - adj - paid).cents, diff = balance.cents - expected
            if abs(diff) > 1 {
                add(.balanceMath, .likelyProblem, [], L10n.t(.balanceTitle, lang),
                    L10n.f(.balanceDetail, lang, fmt(total), fmt(ins), fmt(adj), fmt(paid), fmt(expected), fmt(balance)), diff > 0 ? diff : nil)
            }
        }
        for (_, dayLines) in Dictionary(grouping: lines.filter { $0.code != nil }, by: { $0.date ?? "" }) {
            let codes = Dictionary(grouping: dayLines) { $0.code!.code }
            for b in bundles {
                guard let whole = codes[b.whole]?.first else { continue }
                let parts = dayLines.filter { b.parts.contains($0.code!.code) }
                if !parts.isEmpty {
                    add(.possibleUnbundling, .worthAsking, [whole.id] + parts.map(\.id), L10n.t(.unbundleTitle, lang),
                        L10n.f(.unbundleDetail, lang, b.whole, parts.map { $0.code!.code }.joined(separator: ", ")), parts.reduce(0) { $0 + $1.amount })
                }
            }
            let ed = dayLines.filter { edVisit.contains($0.code!.code) && $0.amount > 0 }
            if ed.count > 1 && Set(ed.map { $0.code!.code }).count > 1 {
                add(.possibleUnbundling, .worthAsking, ed.map(\.id), L10n.t(.twoEDTitle, lang), L10n.t(.twoEDDetail, lang), nil)
            }
        }
        if bill.kind == .summaryStatement { add(.noCodes, .worthAsking, [], L10n.t(.noCodesTitle, lang), L10n.t(.noCodesDetail, lang), nil) }
        if let gfe = options.goodFaithEstimate, let total = bill.summary.totalCharges ?? (bill.lines.isEmpty ? nil : bill.sumOfLines), total - gfe >= 400 {
            add(.gfeOver400, .likelyProblem, [], L10n.t(.gfeTitle, lang), L10n.f(.gfeDetail, lang, fmt(total), fmt(gfe), fmt(total - gfe)), total - gfe)
        }
    }

    private static func checkEOB(_ lines: [LineItem], lang: Lang, add: Emit) {
        let fmt: (Decimal) -> String = { Money.format($0) }
        for l in lines {
            guard let e = l.eob, let allowed = e.allowed, let paid = e.planPaid, let owe = e.youOwe else { continue }
            if abs(owe.cents - (allowed - paid + (e.notCovered ?? 0)).cents) > 0.01 {
                // No amountAtStake here so the same gap is counted once by eobBalanceBilling below.
                add(.eobMath, .worthAsking, [l.id], L10n.t(.eobMathTitle, lang), L10n.f(.eobMathDetail, lang, lineLabel(l), fmt(allowed), fmt(paid), fmt(owe)), nil)
            }
            let parts = (e.deductible ?? 0) + (e.copay ?? 0) + (e.coinsurance ?? 0) + (e.notCovered ?? 0)
            if e.deductible != nil || e.copay != nil || e.coinsurance != nil, owe.cents - parts.cents > 0.01 {
                add(.eobBalanceBilling, .worthAsking, [l.id], L10n.t(.eobShareTitle, lang), L10n.f(.eobShareDetail, lang, lineLabel(l), fmt(owe), fmt(parts)), owe - parts)
            }
        }
    }

    public static func crossCheck(bill: ParsedBill, eob: ParsedBill, lang: Lang = .en) -> [Finding] {
        guard eob.kind == .eob, !eob.lines.isEmpty, let balance = bill.summary.balanceDue else { return [] }
        let owed = eob.lines.compactMap { $0.eob?.youOwe }
        // Require every EOB line to have a readable "you owe" so missed OCR cells are never treated as $0.
        guard owed.count == eob.lines.count else { return [] }
        let owe = owed.reduce(0, +)
        guard balance.cents - owe.cents > 1 else { return [] }
        return [Finding(id: "billAboveEOB", kind: .billAboveEOB, severity: .likelyProblem, lineIDs: [], title: L10n.t(.billAboveEOBTitle, lang),
                        detail: L10n.f(.billAboveEOBDetail, lang, Money.format(balance), Money.format(owe)), amountAtStake: balance - owe)]
    }
}
