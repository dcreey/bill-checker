import Foundation

/// Everything the app shows for one scanned document.
public struct Analysis: Sendable {
    public var bill: ParsedBill
    public var findings: [Finding]
    public var comparisons: [Int: PriceComparison]
    public var hospital: Hospital?
    public var hospitalCandidates: [Hospital]
    public var priceBuild: String?
    public var priceError: String?

    public var amountAtStake: Decimal {
        // Count each line once even if several findings point at it.
        var seenLines = Set<Int>()
        var total: Decimal = 0
        for f in findings where f.severity == .likelyProblem {
            guard let a = f.amountAtStake else { continue }
            if f.lineIDs.isEmpty || !f.lineIDs.allSatisfy(seenLines.contains) { total += a }
            seenLines.formUnion(f.lineIDs)
        }
        return total
    }
    public func findings(forLine id: Int) -> [Finding] { findings.filter { $0.lineIDs.contains(id) } }
}

public enum BillAnalyzer {
    /// Parse, check, and (when a price source is given) compare each coded line with Medical Cost Map.
    /// `hospitalCCN` overrides the automatic match (the user picked a hospital).
    public static func analyze(rows: [String], options: CheckOptions = CheckOptions(), prices: PriceSource? = nil, hospitalCCN: String? = nil) async -> Analysis {
        let bill = BillParser.parse(rows: rows)
        var findings = BillChecks.run(bill, options: options)
        var analysis = Analysis(bill: bill, findings: findings, comparisons: [:], hospital: nil, hospitalCandidates: [], priceBuild: nil, priceError: nil)
        guard let prices, bill.kind != .eob || bill.lines.contains(where: { $0.code != nil }) else { return analysis }
        do {
            let hospitals = try await prices.hospitals()
            let ranked = HospitalMatcher.rank(header: bill.header, in: hospitals)
            analysis.hospitalCandidates = ranked.map(\.0)
            let hospital = hospitalCCN.flatMap { ccn in hospitals.first { $0.ccn == ccn } } ?? (ranked.first.flatMap { $0.1 >= 0.5 ? $0.0 : nil })
            analysis.hospital = hospital
            let zip3 = hospital?.zip3 ?? bill.header.providerZIP.map { String($0.prefix(3)) }
            analysis.priceBuild = await prices.buildLabel
            if let zip3, bill.kind != .eob {
                var cache: [BillingCode: CodePrices?] = [:]
                for line in bill.lines {
                    guard let code = line.code else { continue }
                    if cache[code] == nil { cache[code] = try await prices.prices(for: code, zip3: zip3) }
                    if let c = PriceComparer.compare(line: line, prices: cache[code] ?? nil, hospitalCCN: hospital?.ccn, setting: bill.header.setting) {
                        analysis.comparisons[line.id] = c
                    }
                }
                findings += PriceComparer.findings(Array(analysis.comparisons.values).sorted { $0.lineID < $1.lineID }, lines: bill.lines,
                                                   selfPay: options.selfPay || bill.header.mentionsSelfPay, hospitalName: hospital.map { titleCase($0.name) }, lang: options.lang)
                analysis.findings = findings.sorted { $0.severity > $1.severity }
            }
        } catch {
            analysis.priceError = String(describing: error)
        }
        return analysis
    }
}

/// "ALLEGHENY VALLEY HOSPITAL" → "Allegheny Valley Hospital"; names already in mixed case are kept.
public func titleCase(_ s: String) -> String { s == s.uppercased() ? s.capitalized : s }
