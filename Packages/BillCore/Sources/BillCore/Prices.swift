import Foundation

public struct Hospital: Codable, Hashable, Sendable, Identifiable {
    public var ccn, name: String
    public var address, city, state, zip, type, source_date: String?
    public var id: String { ccn }
    public var zip3: String? { zip.map { String($0.prefix(3)) } }
}

public struct PriceRecord: Codable, Hashable, Sendable {
    public var ccn: String
    public var setting: String?
    public var gross, gross_lo, gross_hi, cash, neg_min, neg_p10, neg_p25, neg_median, neg_p75, neg_p90, neg_max: Double?
    public var n_rates: Int?
    public var products, insurers: [String: Double]?
    public var source_date: String?

    public var listCeiling: Double? { gross_hi ?? gross }
}

public struct CodePrices: Codable, Sendable {
    public var code: BillingCode
    public var description: String?
    public var records: [PriceRecord]
}

public protocol PriceSource: Sendable {
    func hospitals() async throws -> [Hospital]
    func prices(for code: BillingCode, zip3: String) async throws -> CodePrices?
    var buildLabel: String { get async }
}

public enum PriceError: Error, Equatable { case badResponse(String), noData }

// FNV-1a 32-bit matching healthcare-map/pipeline/pack.py.
public func fnv1a(_ key: String) -> UInt32 {
    key.utf8.reduce(0x811C9DC5) { ($0 ^ UInt32($1)) &* 0x01000193 }
}

public func metaBucket(_ key: String) -> String { String(format: "%02x", fnv1a(key) % 256) }

// Opt-in live Medical Cost Map client; requests reveal code + zip3 (never bill data) and are cached locally.
public actor MedicalCostMapClient: PriceSource {
    public let base: URL
    let session: URLSession
    let cacheDir: URL?
    var manifest: Manifest?
    var metaCache: [String: [String: Meta]] = [:]
    var hospitalList: [Hospital]?

    struct Manifest: Decodable { let build: String; let packs: [String: [String: AnyHashes]] }
    enum AnyHashes: Decodable {
        case list([String]), one(String)
        init(from d: Decoder) throws {
            let c = try d.singleValueContainer()
            self = try (try? c.decode([String].self)).map(Self.list) ?? .one(c.decode(String.self))
        }
    }
    struct Meta: Decodable { let type, code, description, description_source: String?; let z: [String: [Int]]? }
    struct Slice: Decodable { let hospitals: [PriceRecord] }

    public init(base: URL = URL(string: "https://medical-costs.usefulailab.org/")!, session: URLSession = .shared, cacheDir: URL? = nil) {
        self.base = base; self.session = session; self.cacheDir = cacheDir
    }

    public var buildLabel: String { manifest?.build ?? "" }

    func fetch(_ path: String, range: ClosedRange<Int>? = nil, noCache: Bool = false, cacheKey: String? = nil) async throws -> Data {
        let name = cacheKey ?? path.replacingOccurrences(of: "/", with: "_") + (range.map { "_\($0.lowerBound)-\($0.upperBound)" } ?? "")
        let cacheFile = cacheDir?.appendingPathComponent(name)
        if !noCache, let f = cacheFile, let d = try? Data(contentsOf: f) { return d }
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.setValue("BillChecker (open source; usefulailab.org)", forHTTPHeaderField: "User-Agent")
        if noCache { req.cachePolicy = .reloadIgnoringLocalCacheData }
        if let r = range { req.setValue("bytes=\(r.lowerBound)-\(r.upperBound)", forHTTPHeaderField: "Range") }
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else { throw PriceError.badResponse(path) }
        let body = (range != nil && http.statusCode == 200 && data.count > range!.upperBound)
            ? data.subdata(in: range!.lowerBound..<(range!.upperBound + 1)) : data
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
        // Key cache by build so updated builds invalidate stale lists automatically.
        let list = try JSONDecoder().decode([Hospital].self, from: try await fetch("data/hospitals.json", cacheKey: "hospitals-\(m.build).json"))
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
        let kind = code.type == .cpt ? "cpt" : "hcpcs"
        guard let loc = meta.z?[zip3], loc.count == 3, loc[0] >= 0, loc[1] >= 0, loc[2] > 0,
              case .list(let parts)? = m.packs[kind]?[zip3], loc[0] < parts.count else {
            return CodePrices(code: code, description: desc, records: [])
        }
        let data = try await fetch("pack/\(kind)/\(zip3)-\(loc[0])-\(parts[loc[0]]).bin", range: loc[1]...(loc[1] + loc[2] - 1))
        guard data.count == loc[2] else { throw PriceError.badResponse("short slice") }
        return CodePrices(code: code, description: desc, records: try JSONDecoder().decode(Slice.self, from: data).hospitals)
    }
}

public struct FixturePriceSource: PriceSource {
    struct File: Decodable {
        struct Code: Decodable { let type, code: String; let description: String?; let slices: [S] }
        struct S: Decodable { let zip3: String; let hospitals: [PriceRecord] }
        let build: String
        let hospitals: [Hospital]
        let codes: [String: Code]
    }
    let file: File

    public init(bundle: Bundle? = nil) throws {
        guard let url = (bundle ?? .module).url(forResource: "mcm-fixture", withExtension: "json") else { throw PriceError.noData }
        file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
    }
    public var buildLabel: String { get async { file.build } }
    public func hospitals() async throws -> [Hospital] { file.hospitals }
    public func prices(for code: BillingCode, zip3: String) async throws -> CodePrices? {
        file.codes[code.key].map { CodePrices(code: code, description: $0.description, records: $0.slices.filter { $0.zip3 == zip3 }.flatMap(\.hospitals)) }
    }
}

public enum HospitalMatcher {
    static let stop: Set<String> = ["hospital", "medical", "center", "centre", "health", "the", "of", "and", "inc", "llc", "system", "healthcare", "regional", "memorial", "saint", "st", "general", "community", "campus"]

    static func tokens(_ s: String) -> Set<String> {
        Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 1 })
    }

    public static func rank(header: BillHeader, in hospitals: [Hospital], limit: Int = 5) -> [(Hospital, Double)] {
        let top = tokens(header.providerLines.joined(separator: " "))
        return hospitals.map { h -> (Hospital, Double) in
            let name = tokens(h.name), distinctive = name.subtracting(stop)
            var score = name.isEmpty ? 0 : Double(name.intersection(top).count) / Double(name.count)
            if !distinctive.isEmpty && distinctive.isSubset(of: top) { score += 0.3 }
            if let z = header.providerZIP, let hz = h.zip { score += z == hz ? 0.4 : z.prefix(3) == hz.prefix(3) ? 0.1 : 0 }
            if let city = h.city?.lowercased(), top.contains(city) { score += 0.1 }
            return (h, min(score / 1.8, 1))
        }
        .filter { $0.1 > 0.25 }.sorted { $0.1 > $1.1 }.prefix(limit).map { $0 }
    }
}

public struct PriceComparison: Hashable, Sendable {
    public enum Verdict: String, Sendable { case aboveListPrice, aboveAreaPrices, withinListPrice, noHospitalPrice, noData }
    public var lineID: Int
    public var code: BillingCode
    public var verdict: Verdict = .noData
    public var billedPerUnit: Decimal
    public var units: Double
    public var hospital: PriceRecord?
    public var areaCount = 0, areaListCount = 0, areaNegotiatedCount = 0
    public var areaMedianList, areaMaxList, areaMedianNegotiated: Double?
    public var mcmDescription: String?
}

public enum PriceComparer {
    // 5% (+$0.50) ceiling buffer avoids false positives from rounding or mid-year updates.
    static let tolerance = 1.05

    public static func pickRecord(_ records: [PriceRecord], ccn: String, setting: CareSetting) -> PriceRecord? {
        let mine = records.filter { $0.ccn == ccn }
        if setting != .unknown, let r = mine.first(where: { $0.setting == setting.rawValue }) { return r }
        // Unknown setting prefers the higher ceiling so setting ambiguity never causes a false flag.
        return mine.first(where: { $0.setting == "both" }) ?? mine.max { ($0.listCeiling ?? 0) < ($1.listCeiling ?? 0) }
    }

    public static func compare(line: LineItem, prices: CodePrices?, hospitalCCN: String?, setting: CareSetting) -> PriceComparison? {
        guard let code = line.code, line.amount > 0 else { return nil }
        var c = PriceComparison(lineID: line.id, code: code, billedPerUnit: line.perUnit, units: line.units, mcmDescription: prices?.description)
        guard let prices, !prices.records.isEmpty else { return c }
        let byHospital = Dictionary(grouping: prices.records, by: \.ccn).compactMap { pickRecord($0.value, ccn: $0.key, setting: setting) }
        let others = byHospital.filter { $0.ccn != hospitalCCN }
        let ceilings = others.compactMap(\.listCeiling).filter { $0 > 0 }
        let negs = byHospital.compactMap(\.neg_median).filter { $0 > 0 }
        c.areaCount = others.count
        c.areaListCount = ceilings.count
        c.areaNegotiatedCount = negs.count
        c.areaMedianList = median(others.compactMap(\.gross).filter { $0 > 0 })
        c.areaMaxList = ceilings.max()
        c.areaMedianNegotiated = median(negs)
        let billed = line.perUnit.double
        if let ccn = hospitalCCN, let rec = pickRecord(prices.records, ccn: ccn, setting: setting) {
            c.hospital = rec
            if let ceiling = rec.listCeiling, ceiling > 0 {
                c.verdict = billed > ceiling * tolerance && billed - ceiling > 0.5 ? .aboveListPrice : .withinListPrice
            } else { c.verdict = .noHospitalPrice }
        } else {
            c.verdict = (c.areaMaxList.map { ceilings.count >= 3 && billed > $0 * tolerance } == true) ? .aboveAreaPrices : .noHospitalPrice
        }
        return c
    }

    static func median(_ xs: [Double]) -> Double? {
        guard !xs.isEmpty else { return nil }
        let s = xs.sorted(), n = s.count
        return n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2
    }

    public static func findings(_ comps: [PriceComparison], lines: [LineItem], selfPay: Bool, hospitalName: String?, lang: Lang) -> [Finding] {
        var out: [Finding] = []
        for c in comps {
            guard let line = lines.first(where: { $0.id == c.lineID }) else { continue }
            switch c.verdict {
            case .aboveListPrice:
                guard let ceiling = c.hospital?.listCeiling else { continue }
                let name = hospitalName?.nonEmpty ?? (lang == .es ? "Este hospital" : "This hospital")
                let dated = c.hospital?.source_date?.nonEmpty ?? (lang == .es ? "desconocida" : "unknown")
                out.append(Finding(id: "above-\(c.lineID)", kind: .aboveListPrice, severity: .likelyProblem, lineIDs: [c.lineID],
                                   title: L10n.t(.aboveListTitle, lang),
                                   detail: L10n.f(.aboveListDetail, lang, c.code.code, Money.format(c.billedPerUnit), name, Money.format(Decimal(ceiling)), dated),
                                   amountAtStake: ((c.billedPerUnit - Decimal(ceiling)) * Decimal(line.units)).cents))
            case .aboveAreaPrices:
                guard let maxList = c.areaMaxList else { continue }
                out.append(Finding(id: "area-\(c.lineID)", kind: .aboveAreaPrices, severity: .worthAsking, lineIDs: [c.lineID],
                                   title: L10n.t(.aboveAreaTitle, lang),
                                   detail: L10n.f(.aboveAreaDetail, lang, c.code.code, Money.format(c.billedPerUnit), c.areaListCount, Money.format(Decimal(maxList)))))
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
