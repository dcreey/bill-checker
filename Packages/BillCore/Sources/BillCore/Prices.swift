import Foundation

// Medical Cost Map (https://medical-costs.usefulailab.org): prices hospitals must publish (45 CFR 180), cleaned up and
// packed per 3-digit ZIP prefix. Its format is described in ../healthcare-map/pipeline/pack.py; this file reads it the
// way the map's web/app.js does: manifest -> metadata bucket (FNV-1a of "CPT/99285" mod 256) -> one byte range.

public struct Hospital: Codable, Hashable, Sendable, Identifiable {
    public var ccn: String
    public var name: String
    public var address: String?
    public var city: String?
    public var state: String?
    public var zip: String?
    public var type: String?
    public var source_date: String?
    public var id: String { ccn }
    public var zip3: String? { zip.map { String($0.prefix(3)) } }
}

/// One hospital's published figures for one code in one setting (one entry of a Medical Cost Map slice).
public struct PriceRecord: Codable, Hashable, Sendable {
    public var ccn: String
    public var setting: String?
    /// The hospital's list price (chargemaster), the "gross charge".
    public var gross: Double?
    public var gross_lo: Double?
    public var gross_hi: Double?
    /// The discounted cash price for patients paying themselves.
    public var cash: Double?
    public var neg_min: Double?
    public var neg_p10: Double?
    public var neg_p25: Double?
    public var neg_median: Double?
    public var neg_p75: Double?
    public var neg_p90: Double?
    public var neg_max: Double?
    public var n_rates: Int?
    /// Median negotiated rate per product line (commercial, medicare_advantage, medicaid...).
    public var products: [String: Double]?
    /// Median negotiated rate per "Insurer|product".
    public var insurers: [String: Double]?
    public var source_date: String?

    /// The highest list price the hospital publishes for this code here. Some hospitals list several (gross_lo..gross_hi).
    public var listCeiling: Double? { gross_hi ?? gross }
}

public struct CodePrices: Codable, Sendable {
    public var code: BillingCode
    /// Medical Cost Map's own plain-language name, when it has written one (description_source "ours").
    public var description: String?
    public var records: [PriceRecord]
}

public protocol PriceSource: Sendable {
    func hospitals() async throws -> [Hospital]
    func prices(for code: BillingCode, zip3: String) async throws -> CodePrices?
    var buildLabel: String { get async }
}

public enum PriceError: Error, Equatable { case badResponse(String), noData }

/// FNV-1a 32-bit, as pipeline/pack.py and web/app.js compute it.
public func fnv1a(_ key: String) -> UInt32 {
    var h: UInt32 = 0x811C9DC5
    for b in key.utf8 { h = (h ^ UInt32(b)) &* 0x01000193 }
    return h
}

public func metaBucket(_ key: String) -> String { String(format: "%02x", fnv1a(key) % 256) }

/// Reads the live site. Opt-in in the app: like any web request the server sees the phone's IP address, and the files and
/// byte ranges requested reveal the exact code and the hospital's 3-digit ZIP prefix (never the bill or the amounts).
/// Responses are cached on the device.
public actor MedicalCostMapClient: PriceSource {
    public let base: URL
    let session: URLSession
    let cacheDir: URL?
    var manifest: Manifest?
    var metaCache: [String: [String: Meta]] = [:]
    var hospitalList: [Hospital]?

    struct Manifest: Decodable { let build: String; let packs: [String: [String: AnyHashes]] }
    /// packs.cpt["150"] = ["hash"]; packs.meta["0a"] = "hash". Decoded loosely.
    enum AnyHashes: Decodable {
        case list([String]), one(String)
        init(from d: Decoder) throws {
            let c = try d.singleValueContainer()
            if let l = try? c.decode([String].self) { self = .list(l) } else { self = .one(try c.decode(String.self)) }
        }
    }
    struct Meta: Decodable { let type: String?; let code: String?; let description: String?; let description_source: String?; let z: [String: [Int]]? }
    struct Slice: Decodable { let hospitals: [PriceRecord] }

    public init(base: URL = URL(string: "https://medical-costs.usefulailab.org/")!, session: URLSession = .shared, cacheDir: URL? = nil) {
        self.base = base; self.session = session; self.cacheDir = cacheDir
    }

    public var buildLabel: String { manifest?.build ?? "" }

    func fetch(_ path: String, range: ClosedRange<Int>? = nil, noCache: Bool = false, cacheKey: String? = nil) async throws -> Data {
        let name = cacheKey ?? path.replacingOccurrences(of: "/", with: "_") + (range.map { "_\($0.lowerBound)-\($0.upperBound)" } ?? "")
        let cacheFile = cacheDir.map { $0.appendingPathComponent(name) }
        if !noCache, let f = cacheFile, let d = try? Data(contentsOf: f) { return d }
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.setValue("BillChecker (open source; usefulailab.org)", forHTTPHeaderField: "User-Agent")
        if noCache { req.cachePolicy = .reloadIgnoringLocalCacheData }
        if let r = range { req.setValue("bytes=\(r.lowerBound)-\(r.upperBound)", forHTTPHeaderField: "Range") }
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else { throw PriceError.badResponse(path) }
        var body = data
        if let r = range, http.statusCode == 200, data.count > r.upperBound { body = data.subdata(in: r.lowerBound..<(r.upperBound + 1)) }  // server ignored Range
        if let f = cacheFile {
            try? FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? body.write(to: f)
        }
        return body
    }

    func loadManifest() async throws -> Manifest {
        if let m = manifest { return m }
        let m = try JSONDecoder().decode(Manifest.self, from: try await fetch("manifest/packs.json", noCache: true))
        manifest = m
        return m
    }

    public func hospitals() async throws -> [Hospital] {
        if let h = hospitalList { return h }
        let m = try await loadManifest()
        // The cache file name carries the build, so a new build's list is fetched once and an old one never sticks.
        let data = try await fetch("data/hospitals.json", noCache: false, cacheKey: "hospitals-\(m.build).json")
        let list = try JSONDecoder().decode([Hospital].self, from: data)
        hospitalList = list
        return list
    }

    public func prices(for code: BillingCode, zip3: String) async throws -> CodePrices? {
        let m = try await loadManifest()
        let bucket = metaBucket(code.key)
        guard case .one(let hash)? = m.packs["meta"]?[bucket] else { throw PriceError.noData }
        if metaCache[bucket] == nil {
            metaCache[bucket] = try JSONDecoder().decode([String: Meta].self, from: try await fetch("pack/meta/\(bucket)-\(hash).json"))
        }
        guard let meta = metaCache[bucket]?[code.key] else { return nil }
        let desc = (meta.description_source == "ours" || code.type == .hcpcs) ? meta.description : nil
        guard let loc = meta.z?[zip3], loc.count == 3 else { return CodePrices(code: code, description: desc, records: []) }
        let kind = code.type == .cpt ? "cpt" : "hcpcs"
        guard case .list(let parts)? = m.packs[kind]?[zip3], loc[0] < parts.count else { return CodePrices(code: code, description: desc, records: []) }
        let data = try await fetch("pack/\(kind)/\(zip3)-\(loc[0])-\(parts[loc[0]]).bin", range: loc[1]...(loc[1] + loc[2] - 1))
        guard data.count == loc[2] else { throw PriceError.badResponse("short slice") }
        return CodePrices(code: code, description: desc, records: try JSONDecoder().decode(Slice.self, from: data).hospitals)
    }
}

/// The bundled snapshot (Resources/mcm-fixture.json, made by tools/fetch_price_fixture.py): a few hospitals near
/// Pittsburgh and the codes on the sample bills. Used by the tests and the demo; works with no network.
public struct FixturePriceSource: PriceSource {
    struct File: Decodable {
        struct Code: Decodable { let type: String; let code: String; let description: String?; let slices: [S] }
        struct S: Decodable { let zip3: String; let hospitals: [PriceRecord] }
        let build: String
        let hospitals: [Hospital]
        let codes: [String: Code]
    }
    let file: File

    public init(bundle: Bundle? = nil) throws {
        let bundle = bundle ?? Bundle.module
        guard let url = bundle.url(forResource: "mcm-fixture", withExtension: "json") else { throw PriceError.noData }
        file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
    }
    public var buildLabel: String { get async { file.build } }
    public func hospitals() async throws -> [Hospital] { file.hospitals }
    public func prices(for code: BillingCode, zip3: String) async throws -> CodePrices? {
        guard let c = file.codes[code.key] else { return nil }
        return CodePrices(code: code, description: c.description, records: c.slices.filter { $0.zip3 == zip3 }.flatMap(\.hospitals))
    }
}

// MARK: Matching the bill to a hospital

public enum HospitalMatcher {
    static let stop: Set<String> = ["hospital", "medical", "center", "centre", "health", "the", "of", "and", "inc", "llc", "system", "healthcare", "regional", "memorial", "saint", "st", "general", "community", "campus"]

    static func tokens(_ s: String) -> Set<String> {
        Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 1 })
    }

    /// Hospitals ranked by how well their name (and ZIP) match the top of the bill. Score 0...1.
    public static func rank(header: BillHeader, in hospitals: [Hospital], limit: Int = 5) -> [(Hospital, Double)] {
        let top = tokens(header.providerLines.joined(separator: " "))
        let scored: [(Hospital, Double)] = hospitals.map { h in
            let name = tokens(h.name)
            let distinctive = name.subtracting(stop)
            let common = name.intersection(top)
            var score = name.isEmpty ? 0 : Double(common.count) / Double(name.count)
            if !distinctive.isEmpty && distinctive.isSubset(of: top) { score += 0.3 }
            if let z = header.providerZIP, z == h.zip { score += 0.4 } else if let z = header.providerZIP, z.prefix(3) == (h.zip ?? "").prefix(3) { score += 0.1 }
            if let city = h.city?.lowercased(), top.contains(city) { score += 0.1 }
            return (h, min(score / 1.8, 1))
        }
        return scored.filter { $0.1 > 0.25 }.sorted { $0.1 > $1.1 }.prefix(limit).map { $0 }
    }
}

// MARK: Comparing a line with the prices

public struct PriceComparison: Hashable, Sendable {
    public enum Verdict: String, Sendable { case aboveListPrice, aboveAreaPrices, withinListPrice, noHospitalPrice, noData }
    public var lineID: Int
    public var code: BillingCode
    public var verdict: Verdict
    public var billedPerUnit: Decimal
    public var units: Double
    /// This hospital's record used, in the setting that matches the bill.
    public var hospital: PriceRecord?
    /// Other hospitals in the same 3-digit ZIP area, same setting.
    public var areaCount: Int
    public var areaMedianList: Double?
    public var areaMaxList: Double?
    public var areaMedianNegotiated: Double?
    public var mcmDescription: String?
}

public enum PriceComparer {
    /// A billed unit price counts as above the published list price only when it's more than 5% (and 50 cents) over the
    /// highest list price the hospital publishes for the code: rounding and mid-year price changes are not mistakes.
    static let tolerance = 1.05

    public static func pickRecord(_ records: [PriceRecord], ccn: String, setting: CareSetting) -> PriceRecord? {
        let mine = records.filter { $0.ccn == ccn }
        let want = setting == .inpatient ? "inpatient" : setting == .outpatient ? "outpatient" : nil
        if let want, let r = mine.first(where: { $0.setting == want }) { return r }
        if let r = mine.first(where: { $0.setting == "both" }) { return r }
        // Unknown setting: the record with the higher ceiling, so a flag is never caused by picking the cheaper one.
        return mine.max { ($0.listCeiling ?? 0) < ($1.listCeiling ?? 0) }
    }

    public static func compare(line: LineItem, prices: CodePrices?, hospitalCCN: String?, setting: CareSetting) -> PriceComparison? {
        guard let code = line.code, line.amount > 0 else { return nil }
        let perUnit = line.perUnit
        var c = PriceComparison(lineID: line.id, code: code, verdict: .noData, billedPerUnit: perUnit, units: line.units, hospital: nil, areaCount: 0,
                                areaMedianList: nil, areaMaxList: nil, areaMedianNegotiated: nil, mcmDescription: prices?.description)
        guard let prices, !prices.records.isEmpty else { return c }
        // One record per other hospital, same setting rule.
        let byHospital = Dictionary(grouping: prices.records, by: \.ccn).compactMap { ccn, recs in pickRecord(recs, ccn: ccn, setting: setting) }
        let others = byHospital.filter { $0.ccn != hospitalCCN }
        let lists = others.compactMap(\.gross).sorted()
        let negs = byHospital.compactMap(\.neg_median).sorted()
        c.areaCount = others.count
        c.areaMedianList = median(lists)
        c.areaMaxList = others.compactMap(\.listCeiling).max()
        c.areaMedianNegotiated = median(negs)
        let billed = perUnit.double
        if let ccn = hospitalCCN, let rec = pickRecord(prices.records, ccn: ccn, setting: setting) {
            c.hospital = rec
            if let ceiling = rec.listCeiling, ceiling > 0 {
                c.verdict = billed > ceiling * tolerance && billed - ceiling > 0.5 ? .aboveListPrice : .withinListPrice
            } else {
                c.verdict = .noHospitalPrice
            }
        } else {
            c.verdict = .noHospitalPrice
            if let maxList = c.areaMaxList, others.count >= 3, billed > maxList * tolerance { c.verdict = .aboveAreaPrices }
        }
        return c
    }

    static func median(_ xs: [Double]) -> Double? {
        guard !xs.isEmpty else { return nil }
        let s = xs.sorted(), n = s.count
        return n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2
    }

    /// Findings for the comparisons that matter. Context (what insurers pay) is shown on each line, not as a finding:
    /// list prices are always far above it, and flagging every line would teach people to ignore the flags.
    public static func findings(_ comps: [PriceComparison], lines: [LineItem], selfPay: Bool, hospitalName: String?, lang: Lang) -> [Finding] {
        var out: [Finding] = []
        for c in comps {
            guard let line = lines.first(where: { $0.id == c.lineID }) else { continue }
            switch c.verdict {
            case .aboveListPrice:
                guard let ceiling = c.hospital?.listCeiling else { continue }
                let over = (c.billedPerUnit - Decimal(ceiling)) * Decimal(line.units)
                out.append(Finding(id: "above-\(c.lineID)", kind: .aboveListPrice, severity: .likelyProblem, lineIDs: [c.lineID],
                                   title: L10n.t(.aboveListTitle, lang),
                                   detail: L10n.f(.aboveListDetail, lang, c.code.code, Money.format(c.billedPerUnit), hospitalName ?? "—", Money.format(Decimal(ceiling)), c.hospital?.source_date ?? ""),
                                   amountAtStake: over.cents))
            case .aboveAreaPrices:
                guard let maxList = c.areaMaxList else { continue }
                out.append(Finding(id: "area-\(c.lineID)", kind: .aboveAreaPrices, severity: .worthAsking, lineIDs: [c.lineID],
                                   title: L10n.t(.aboveAreaTitle, lang),
                                   detail: L10n.f(.aboveAreaDetail, lang, c.code.code, Money.format(c.billedPerUnit), c.areaCount, Money.format(Decimal(maxList)))))
            default: break
            }
            if selfPay, let cash = c.hospital?.cash, cash > 0, c.billedPerUnit.double > cash * tolerance {
                out.append(Finding(id: "cash-\(c.lineID)", kind: .cashPriceLower, severity: .worthAsking, lineIDs: [c.lineID],
                                   title: L10n.t(.cashTitle, lang),
                                   detail: L10n.f(.cashDetail, lang, c.code.code, Money.format(Decimal(cash)), Money.format(c.billedPerUnit)),
                                   amountAtStake: ((c.billedPerUnit - Decimal(cash)) * Decimal(line.units)).cents))
            }
        }
        return out
    }
}
