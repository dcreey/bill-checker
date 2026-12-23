import XCTest
@testable import BillCore

final class PricesTests: XCTestCase {
    func testFNVMatchesThePipeline() {
        // Values from healthcare-map/pipeline/pack.py's bucket_of() (Python), checked when this test was written.
        XCTAssertEqual(fnv1a(""), 0x811C9DC5)
        XCTAssertEqual(fnv1a("a"), 0xE40C292C)
        XCTAssertEqual(metaBucket("APR-DRG/302"), "00")  // the first entry of local bucket 00
    }

    func testFixtureLoads() async throws {
        let src = try FixturePriceSource()
        let hospitals = try await src.hospitals()
        XCTAssertTrue(hospitals.contains { $0.ccn == "390032" })
        let er = try await src.prices(for: BillingCode(.cpt, "99285"), zip3: "150")
        XCTAssertGreaterThan(er?.records.count ?? 0, 3)
        let none = try await src.prices(for: BillingCode(.cpt, "99285"), zip3: "999")
        XCTAssertNil(none?.records.first)
    }

    func testHospitalMatch() async throws {
        let src = try FixturePriceSource()
        var h = BillHeader()
        h.providerLines = ["ALLEGHENY VALLEY HOSPITAL  ITEMIZED STATEMENT", "1301 Carlisle St", "Natrona Heights, PA 15065"]
        h.providerZIP = "15065"
        let list = try await src.hospitals()
        let ranked = HospitalMatcher.rank(header: h, in: list)
        XCTAssertEqual(ranked.first?.0.ccn, "390032")
        XCTAssertGreaterThan(ranked.first?.1 ?? 0, 0.5)
        var other = BillHeader()
        other.providerLines = ["Riverbend Family Medicine", "220 Orchard Lane", "Millbrook, OH 44999"]
        let all = try await src.hospitals()
        XCTAssertTrue(HospitalMatcher.rank(header: other, in: all).filter { $0.1 >= 0.5 }.isEmpty)
    }

    func testPickRecordBySetting() {
        let recs = [PriceRecord(ccn: "1", setting: "inpatient", gross: 3311), PriceRecord(ccn: "1", setting: "outpatient", gross: 1902, gross_hi: 3311)]
        XCTAssertEqual(PriceComparer.pickRecord(recs, ccn: "1", setting: .inpatient)?.setting, "inpatient")
        XCTAssertEqual(PriceComparer.pickRecord(recs, ccn: "1", setting: .outpatient)?.setting, "outpatient")
        XCTAssertEqual(PriceComparer.pickRecord(recs, ccn: "1", setting: .outpatient)?.listCeiling, 3311)
    }

    func testAboveListPriceUsesCeilingAndUnits() async throws {
        let src = try FixturePriceSource()
        let prices = try await src.prices(for: BillingCode(.cpt, "99285"), zip3: "150")
        let line = LineItem(id: 0, raw: "", code: BillingCode(.cpt, "99285"), description: "ER", amount: 4250)
        let c = try XCTUnwrap(PriceComparer.compare(line: line, prices: prices, hospitalCCN: "390032", setting: .outpatient))
        XCTAssertEqual(c.verdict, .aboveListPrice)
        // At the published ceiling: not flagged.
        let atCeiling = LineItem(id: 1, raw: "", code: BillingCode(.cpt, "99285"), description: "ER", amount: 3311)
        XCTAssertEqual(PriceComparer.compare(line: atCeiling, prices: prices, hospitalCCN: "390032", setting: .outpatient)?.verdict, .withinListPrice)
        // A drug priced per unit: 10 units at the list price is fine.
        let dex = try await src.prices(for: BillingCode(.hcpcs, "J1100"), zip3: "150")
        let tenUnits = LineItem(id: 2, raw: "", code: BillingCode(.hcpcs, "J1100"), description: "DEX", units: 10, unitPrice: Decimal(string: "6.12"), amount: Decimal(string: "61.20")!)
        XCTAssertEqual(PriceComparer.compare(line: tenUnits, prices: dex, hospitalCCN: "390032", setting: .outpatient)?.verdict, .withinListPrice)
    }

    func testUnknownHospitalComparesWithArea() async throws {
        let src = try FixturePriceSource()
        let prices = try await src.prices(for: BillingCode(.cpt, "85025"), zip3: "150")
        let line = LineItem(id: 0, raw: "", code: BillingCode(.cpt, "85025"), description: "CBC", amount: 900)
        let c = try XCTUnwrap(PriceComparer.compare(line: line, prices: prices, hospitalCCN: nil, setting: .outpatient))
        XCTAssertEqual(c.verdict, .aboveAreaPrices)
        XCTAssertGreaterThanOrEqual(c.areaCount, 3)
    }

    func testCashPriceFindingForSelfPay() async throws {
        let src = try FixturePriceSource()
        let prices = try await src.prices(for: BillingCode(.cpt, "70450"), zip3: "150")
        let line = LineItem(id: 0, raw: "", code: BillingCode(.cpt, "70450"), description: "CT", amount: 1388)
        let c = try XCTUnwrap(PriceComparer.compare(line: line, prices: prices, hospitalCCN: "390032", setting: .outpatient))
        let f = PriceComparer.findings([c], lines: [line], selfPay: true, hospitalName: "Allegheny Valley Hospital", lang: .en)
        XCTAssertTrue(f.contains { $0.kind == .cashPriceLower })
        XCTAssertFalse(f.contains { $0.kind == .aboveListPrice })
    }
}

/// Reads the live Medical Cost Map site. Skipped unless BILLCHECKER_LIVE=1 (tests must pass offline).
final class LivePricesTests: XCTestCase {
    func testLiveLookup() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BILLCHECKER_LIVE"] == "1", "set BILLCHECKER_LIVE=1 to read the live site")
        let client = MedicalCostMapClient()
        let p = try await client.prices(for: BillingCode(.cpt, "85025"), zip3: "150")
        XCTAssertTrue(p?.records.contains { $0.ccn == "390032" } ?? false)
        let hospitals = try await client.hospitals()
        XCTAssertGreaterThan(hospitals.count, 100)
    }
}
