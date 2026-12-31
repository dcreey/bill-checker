import Foundation

public struct Analysis: Sendable {
    public var bill: ParsedBill
    public var findings: [Finding]
    public var comparisons: [Int: PriceComparison] = [:]
    public var hospital: Hospital?
    public var hospitalCandidates: [Hospital] = []
    public var priceBuild, priceError: String?

    public var amountAtStake: Decimal { Finding.totalAtStake(findings.filter { $0.severity == .likelyProblem }) }
    public func findings(forLine id: Int) -> [Finding] { findings.filter { $0.lineIDs.contains(id) } }
}

public enum BillAnalyzer {
    public static func analyze(rows: [String], options: CheckOptions = CheckOptions(), prices: PriceSource? = nil, hospitalCCN: String? = nil) async -> Analysis {
        let bill = BillParser.parse(rows: rows)
        var findings = BillChecks.run(bill, options: options)
        var analysis = Analysis(bill: bill, findings: findings)
        guard let prices, bill.kind != .eob || bill.lines.contains(where: { $0.code != nil }) else { return analysis }
        do {
            let hospitals = try await prices.hospitals()
            let ranked = HospitalMatcher.rank(header: bill.header, in: hospitals)
            analysis.hospitalCandidates = ranked.map(\.0)
            let hospital = hospitalCCN.flatMap { ccn in hospitals.first { $0.ccn == ccn } } ?? ranked.first.flatMap { $0.1 >= 0.5 ? $0.0 : nil }
            analysis.hospital = hospital
            analysis.priceBuild = await prices.buildLabel
            if let zip3 = hospital?.zip3 ?? bill.header.providerZIP.map({ String($0.prefix(3)) }), bill.kind != .eob {
                var cache: [BillingCode: CodePrices?] = [:]
                for line in bill.lines {
                    guard let code = line.code else { continue }
                    if cache[code] == nil { cache[code] = try await prices.prices(for: code, zip3: zip3) }
                    if let c = PriceComparer.compare(line: line, prices: cache[code] ?? nil, hospitalCCN: hospital?.ccn, setting: bill.header.setting) {
                        analysis.comparisons[line.id] = c
                    }
                }
                findings += PriceComparer.findings(analysis.comparisons.values.sorted { $0.lineID < $1.lineID }, lines: bill.lines,
                                                   selfPay: options.selfPay || bill.header.mentionsSelfPay, hospitalName: hospital.map { titleCase($0.name) }, lang: options.lang)
                analysis.findings = Finding.sorted(findings)
            }
        } catch {
            analysis.priceError = String(describing: error)
        }
        return analysis
    }
}

public func titleCase(_ s: String) -> String { s == s.uppercased() ? s.capitalized : s }
