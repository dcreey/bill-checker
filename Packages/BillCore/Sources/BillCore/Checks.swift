import Foundation

/// Something on the bill worth a question. Never "an error": the app can't see the medical record, so every finding is
/// phrased as something to ask about, with the reason.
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
    public var title: String
    public var detail: String
    /// Money that may be wrong, when it can be counted (for the summary and the dispute letter).
    public var amountAtStake: Decimal?
}

extension Finding {
    /// The money in question across findings, counting each line once even if several findings point at it.
    public static func totalAtStake(_ findings: [Finding]) -> Decimal {
        var seenLines = Set<Int>()
        var total: Decimal = 0
        for f in findings.sorted(by: { $0.severity > $1.severity }) {
            guard let a = f.amountAtStake, a > 0 else { continue }
            if f.lineIDs.isEmpty || !f.lineIDs.allSatisfy(seenLines.contains) { total += a }
            seenLines.formUnion(f.lineIDs)
        }
        return total
    }
}

public struct CheckOptions: Sendable {
    public var lang: Lang = .en
    /// Total of the good-faith estimate, if the user got one (self-pay or uninsured).
    public var goodFaithEstimate: Decimal?
    public var selfPay = false
    public init(lang: Lang = .en, goodFaithEstimate: Decimal? = nil, selfPay: Bool = false) {
        self.lang = lang; self.goodFaithEstimate = goodFaithEstimate; self.selfPay = selfPay
    }
}

public enum BillChecks {

    /// Codes whose parts are often billed on top of the whole (a panel and its own tests). Starter list from public
    /// knowledge of lab panels and common edits; to be reviewed by a billing advocate (REPORT.md). CMS's NCCI edit
    /// files would be the full list, but they're only downloadable under the AMA's license (docs/code-licensing.md).
    static let bundles: [(whole: String, parts: Set<String>)] = [
        ("80053", ["80048", "82947", "82565", "84520", "82310", "84295", "84132", "82374", "82435", "84155", "82040", "84460", "84450", "82247", "84075"]), // CMP vs BMP and single tests
        ("80048", ["82947", "82565", "84520", "82310", "84295", "84132", "82374", "82435"]),          // BMP vs single tests
        ("80061", ["82465", "83718", "84478"]),                                                     // lipid panel vs its tests
        ("85025", ["85027", "85004", "85007", "85009", "85048", "85041", "85018", "85014"]),          // CBC with diff vs parts
        ("85027", ["85041", "85048", "85018", "85014"]),
        ("80076", ["82247", "82248", "84075", "84460", "84450", "82040", "84155"]),                  // liver panel
        ("93000", ["93005", "93010"]),                                                              // ECG with tracing and reading
        ("81001", ["81003", "81015"]),                                                              // urinalysis
        ("96360", ["96365"])
    ]
    static let edVisit: Set<String> = ["99281", "99282", "99283", "99284", "99285"]

    public static func run(_ bill: ParsedBill, options: CheckOptions = CheckOptions()) -> [Finding] {
        let lang = options.lang
        var out: [Finding] = []
        func add(_ kind: Finding.Kind, _ sev: Finding.Severity, _ lines: [Int], _ title: String, _ detail: String, _ stake: Decimal? = nil) {
            out.append(Finding(id: "\(kind.rawValue)-\(lines.map(String.init).joined(separator: ","))-\(out.count)", kind: kind, severity: sev,
                               lineIDs: lines, title: title, detail: detail, amountAtStake: stake))
        }
        let lines = bill.lines
        func label(_ l: LineItem) -> String {
            [l.date, l.code.map { $0.code + ($0.type == .cpt ? "" : "") }, l.description.isEmpty ? nil : l.description].compactMap { $0 }.joined(separator: " ")
        }

        if bill.kind != .eob {
            // 1. Same charge twice: same day, code (or revenue code and description), units and amount.
            var seen: [String: Int] = [:]
            for l in lines where l.amount > 0 {
                let what = l.code?.key ?? "\(l.revenueCode ?? "")|\(l.description.lowercased())"
                let key = "\(l.date ?? "")|\(what)|\(l.units)|\(l.amount)|\(l.modifiers.joined())"
                if let first = seen[key] {
                    add(.duplicate, .likelyProblem, [first, l.id], L10n.t(.dupTitle, lang), L10n.f(.dupDetail, lang, label(l), Money.format(l.amount)), l.amount)
                } else {
                    seen[key] = l.id
                }
            }
            // 2. Same code on the same day with different amounts or units.
            let byCodeDay = Dictionary(grouping: lines.filter { $0.code != nil && $0.amount > 0 }) { "\($0.date ?? "")|\($0.code!.key)" }
            for (_, group) in byCodeDay where group.count > 1 {
                let distinct = Set(group.map { "\($0.units)|\($0.amount)|\($0.modifiers.joined())" })
                if distinct.count > 1, let c = group.first?.code {
                    add(.sameCodeSameDay, .worthAsking, group.map(\.id), L10n.f(.sameDayTitle, lang, c.code), L10n.f(.sameDayDetail, lang, c.code, group.count))
                }
            }
            // 3. Units × unit price.
            for l in lines {
                guard let p = l.unitPrice else { continue }
                let expected = (p * Decimal(l.units)).cents
                let diff = expected - l.amount.cents
                if diff > 0.01 || diff < -0.01 {
                    add(.unitMath, .likelyProblem, [l.id], L10n.t(.unitMathTitle, lang),
                        L10n.f(.unitMathDetail, lang, label(l), formatUnits(l.units), Money.format(p), Money.format(expected), Money.format(l.amount)),
                        diff < 0 ? -diff : nil)
                }
            }
            // 4. Lines add up to the printed total.
            if let total = bill.summary.totalCharges, lines.count >= 2 {
                let sum = bill.sumOfLines.cents
                let diff = total.cents - sum
                if diff > 1 || diff < -1 {
                    add(.totalMismatch, .likelyProblem, [], L10n.t(.totalTitle, lang), L10n.f(.totalDetail, lang, Money.format(sum), Money.format(total)), diff > 0 ? diff : nil)
                }
            }
            // 5. Total minus payments and adjustments equals the balance.
            if let total = bill.summary.totalCharges, let balance = bill.summary.balanceDue,
               bill.summary.insurancePaid != nil || bill.summary.adjustments != nil || bill.summary.patientPaid != nil {
                let expected = (total - (bill.summary.insurancePaid ?? 0) - (bill.summary.adjustments ?? 0) - (bill.summary.patientPaid ?? 0)).cents
                let diff = balance.cents - expected
                if diff > 1 || diff < -1 {
                    add(.balanceMath, .likelyProblem, [], L10n.t(.balanceTitle, lang), L10n.f(.balanceDetail, lang, Money.format(total),
                        Money.format(bill.summary.insurancePaid ?? 0), Money.format(bill.summary.adjustments ?? 0), Money.format(bill.summary.patientPaid ?? 0),
                        Money.format(expected), Money.format(balance)), diff > 0 ? diff : nil)
                }
            }
            // 6. A panel billed together with tests it already includes.
            let byDay = Dictionary(grouping: lines.filter { $0.code != nil }) { $0.date ?? "" }
            for (_, dayLines) in byDay {
                let codes = Dictionary(grouping: dayLines) { $0.code!.code }
                for b in bundles {
                    guard let whole = codes[b.whole]?.first else { continue }
                    let parts = dayLines.filter { b.parts.contains($0.code!.code) }
                    if !parts.isEmpty {
                        add(.possibleUnbundling, .worthAsking, [whole.id] + parts.map(\.id), L10n.t(.unbundleTitle, lang),
                            L10n.f(.unbundleDetail, lang, b.whole, parts.map { $0.code!.code }.joined(separator: ", ")), parts.reduce(0) { $0 + $1.amount })
                    }
                }
                // Two emergency visit levels the same day.
                let ed = dayLines.filter { edVisit.contains($0.code!.code) && $0.amount > 0 }
                if ed.count > 1 && Set(ed.map { $0.code!.code }).count > 1 {
                    add(.possibleUnbundling, .worthAsking, ed.map(\.id), L10n.t(.twoEDTitle, lang), L10n.t(.twoEDDetail, lang))
                }
                // One blood draw is usually billed once a day.
                for l in dayLines where l.code?.code == "36415" && l.units > 1 {
                    add(.repeatedUnits, .info, [l.id], L10n.t(.drawsTitle, lang), L10n.f(.drawsDetail, lang, formatUnits(l.units)))
                }
            }
            // 7. Highest level of emergency visit: legitimate for serious cases, and the level advocates most often ask about.
            for l in lines where l.code?.code == "99285" {
                add(.highestLevelVisit, .info, [l.id], L10n.t(.level5Title, lang), L10n.t(.level5Detail, lang))
            }
            // 8. Lines that are vague, or usually not covered.
            for l in lines {
                let d = l.description.lowercased()
                if let rev = l.revenueCode.flatMap({ Int($0) }), (990...999).contains(rev) {
                    add(.convenienceItem, .info, [l.id], L10n.t(.convenienceTitle, lang), L10n.f(.convenienceDetail, lang, label(l)))
                } else if l.code == nil && ["misc", "miscellaneous", "supply", "supplies", "sundry", "other"].contains(where: { d.contains($0) }) && l.amount >= 25 {
                    add(.askWhatThisIs, .info, [l.id], L10n.t(.vagueTitle, lang), L10n.f(.vagueDetail, lang, label(l)))
                }
                if let c = l.code, c.type == .hcpcs, let t = Codebook.shared.explain(c).terminated, let date = l.date,
                   let svcYear = date.split(separator: "/").last.flatMap({ Int($0) }), let termYear = Int(t.prefix(4)) {
                    let fullYear = svcYear < 100 ? 2000 + svcYear : svcYear
                    if fullYear > termYear { add(.terminatedCode, .worthAsking, [l.id], L10n.f(.terminatedTitle, lang, c.code), L10n.f(.terminatedDetail, lang, c.code, String(t.prefix(4)))) }
                }
            }
            // 9. No codes at all: a summary bill. Ask for the itemized one first.
            if bill.kind == .summaryStatement {
                add(.noCodes, .worthAsking, [], L10n.t(.noCodesTitle, lang), L10n.t(.noCodesDetail, lang))
            }
            // 10. Good-faith estimate: $400 or more over it opens the federal dispute process (self-pay / uninsured).
            if let gfe = options.goodFaithEstimate, let total = bill.summary.totalCharges ?? (bill.lines.isEmpty ? nil : bill.sumOfLines), total - gfe >= 400 {
                add(.gfeOver400, .likelyProblem, [], L10n.t(.gfeTitle, lang), L10n.f(.gfeDetail, lang, Money.format(total), Money.format(gfe), Money.format(total - gfe)), total - gfe)
            }
        } else {
            // EOB: what you owe should be the allowed amount minus what the plan paid.
            for l in lines {
                guard let e = l.eob, let allowed = e.allowed, let paid = e.planPaid, let owe = e.youOwe else { continue }
                let share = allowed - paid + (e.notCovered ?? 0)
                let diff = owe.cents - share.cents
                if diff > 0.01 || diff < -0.01 {
                    // No amount here: the same gap is counted once, by the cost-sharing check below.
                    add(.eobMath, .worthAsking, [l.id], L10n.t(.eobMathTitle, lang), L10n.f(.eobMathDetail, lang, label(l), Money.format(allowed), Money.format(paid), Money.format(owe)))
                }
                let parts = (e.deductible ?? 0) + (e.copay ?? 0) + (e.coinsurance ?? 0) + (e.notCovered ?? 0)
                if e.deductible != nil || e.copay != nil || e.coinsurance != nil, owe.cents - parts.cents > 0.01 {
                    add(.eobBalanceBilling, .worthAsking, [l.id], L10n.t(.eobShareTitle, lang), L10n.f(.eobShareDetail, lang, label(l), Money.format(owe), Money.format(parts)), owe - parts)
                }
            }
        }
        // 11. Surprise bill: emergency care, or out-of-network.
        if bill.header.networkStatus == "out-of-network" {
            add(.surpriseBill, bill.header.isEmergency ? .likelyProblem : .worthAsking, [], L10n.t(.nsaTitle, lang),
                bill.header.isEmergency ? L10n.t(.nsaEmergencyDetail, lang) : L10n.t(.nsaDetail, lang))
        }
        return out.sorted { ($0.severity, -($0.lineIDs.first ?? 999)) > ($1.severity, -($1.lineIDs.first ?? 999)) }
    }

    /// When the user scans the bill and the insurer's EOB for the same care: the bill shouldn't ask for more than the EOB
    /// says the patient owes.
    public static func crossCheck(bill: ParsedBill, eob: ParsedBill, lang: Lang = .en) -> [Finding] {
        guard eob.kind == .eob, let balance = bill.summary.balanceDue else { return [] }
        let owe = eob.lines.compactMap { $0.eob?.youOwe }.reduce(0, +)
        guard owe > 0 || !eob.lines.isEmpty, balance.cents - owe.cents > 1 else { return [] }
        return [Finding(id: "billAboveEOB", kind: .billAboveEOB, severity: .likelyProblem, lineIDs: [], title: L10n.t(.billAboveEOBTitle, lang),
                        detail: L10n.f(.billAboveEOBDetail, lang, Money.format(balance), Money.format(owe)), amountAtStake: balance - owe)]
    }

    static func formatUnits(_ u: Double) -> String { u == u.rounded() ? String(Int(u)) : String(format: "%.2f", u) }
}
