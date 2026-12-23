import XCTest
@testable import BillCore

final class ChecksTests: XCTestCase {
    func kinds(_ rows: [String], _ options: CheckOptions = CheckOptions()) -> [Finding.Kind] {
        BillChecks.run(BillParser.parse(rows: rows), options: options).map(\.kind)
    }

    func testDuplicate() {
        let k = kinds(["03/14/26 0300 85025 CBC 1 43.50 43.50", "03/14/26 0300 85025 CBC 1 43.50 43.50"])
        XCTAssertEqual(k.filter { $0 == .duplicate }.count, 1)
    }

    func testSameCodeDifferentDaysIsNotDuplicate() {
        let k = kinds(["03/14/26 0300 85025 CBC 1 43.50 43.50", "03/15/26 0300 85025 CBC 1 43.50 43.50"])
        XCTAssertFalse(k.contains(.duplicate))
        XCTAssertFalse(k.contains(.sameCodeSameDay))
    }

    func testSameCodeSameDayDifferentAmount() {
        let k = kinds(["03/14/26 0636 J1100 DEX 4 6.12 24.48", "03/14/26 0636 J1100 DEX 10 6.12 61.20"])
        XCTAssertTrue(k.contains(.sameCodeSameDay))
        XCTAssertFalse(k.contains(.duplicate))
    }

    func testUnitMath() {
        let f = BillChecks.run(BillParser.parse(rows: ["03/14/26 0636 J1100 DEX 10 6.12 65.20"]))
        let m = try! XCTUnwrap(f.first { $0.kind == .unitMath })
        XCTAssertEqual(m.severity, .likelyProblem)
        XCTAssertEqual(m.amountAtStake, Decimal(string: "4.00"))
        XCTAssertTrue(m.detail.contains("$61.20"), m.detail)
    }

    func testTotalAndBalance() {
        let rows = ["03/14/26 0300 85025 CBC 1 43.50 43.50", "03/14/26 0301 80053 CMP 1 59.00 59.00",
                    "Total charges 112.50", "Insurance paid (50.00)", "Adjustments (10.00)", "Balance due 60.00"]
        let k = kinds(rows)
        XCTAssertTrue(k.contains(.totalMismatch))   // 102.50 vs 112.50
        XCTAssertTrue(k.contains(.balanceMath))     // 112.50-50-10 = 52.50, not 60.00
    }

    func testCleanBillHasNoProblems() {
        let rows = ["04/28/26 99214 Office visit 1 245.00 245.00", "04/28/26 85025 Blood count 1 38.00 38.00",
                    "Total charges 283.00", "Insurance paid (200.00)", "Adjustments (43.00)", "Amount you owe 40.00"]
        let f = BillChecks.run(BillParser.parse(rows: rows))
        XCTAssertFalse(f.contains { $0.severity == .likelyProblem }, f.map(\.title).joined(separator: "; "))
    }

    func testUnbundledPanel() {
        let f = BillChecks.run(BillParser.parse(rows: ["03/14/26 0301 80053 CMP 1 59.00 59.00", "03/14/26 0301 82947 GLUCOSE 1 22.00 22.00"]))
        let u = try! XCTUnwrap(f.first { $0.kind == .possibleUnbundling })
        XCTAssertEqual(u.amountAtStake, Decimal(22))
        XCTAssertEqual(u.lineIDs.count, 2)
    }

    func testVagueSupplyAndConvenience() {
        let k = kinds(["03/14/26 0270 MISC SUPPLIES 1 145.00 145.00", "03/14/26 0990 TV RENTAL 1 25.00 25.00"])
        XCTAssertTrue(k.contains(.askWhatThisIs))
        XCTAssertTrue(k.contains(.convenienceItem))
    }

    func testGoodFaithEstimate() {
        let rows = ["05/02/26 Emergency room services 3,940.00", "Total charges 3,940.00"]
        XCTAssertTrue(kinds(rows, CheckOptions(goodFaithEstimate: 3000, selfPay: true)).contains(.gfeOver400))
        XCTAssertFalse(kinds(rows, CheckOptions(goodFaithEstimate: 3600, selfPay: true)).contains(.gfeOver400))
    }

    func testEOBBalanceBillingAndSurprise() {
        let rows = ["EXPLANATION OF BENEFITS", "Provider: X (Out-of-network)", "Place of service: Emergency room",
                    "Date Service Billed Allowed Plan paid Deductible Copay Coinsurance You owe",
                    "03/14/26 99285 1,450.00 610.00 488.00 0.00 0.00 122.00 962.00"]
        let f = BillChecks.run(BillParser.parse(rows: rows))
        XCTAssertTrue(f.contains { $0.kind == .eobMath })
        XCTAssertEqual(f.first { $0.kind == .eobBalanceBilling }?.amountAtStake, Decimal(840))
        XCTAssertEqual(f.first { $0.kind == .surpriseBill }?.severity, .likelyProblem)
    }

    func testCrossCheckBillAgainstEOB() {
        let bill = BillParser.parse(rows: ["03/14/26 99285 ER visit 1 1,450.00 1,450.00", "Total charges 1,450.00", "Insurance paid (488.00)", "Balance due 962.00"])
        let eob = BillParser.parse(rows: ["EXPLANATION OF BENEFITS", "Date Service Billed Allowed Plan paid You owe", "03/14/26 99285 1,450.00 610.00 488.00 122.00"])
        let f = BillChecks.crossCheck(bill: bill, eob: eob)
        XCTAssertEqual(f.first?.kind, .billAboveEOB)
        XCTAssertEqual(f.first?.amountAtStake, Decimal(840))
    }

    func testSpanishFindings() {
        let f = BillChecks.run(BillParser.parse(rows: ["03/14/26 0300 85025 CBC 1 43.50 43.50", "03/14/26 0300 85025 CBC 1 43.50 43.50"]), options: CheckOptions(lang: .es))
        XCTAssertEqual(f.first { $0.kind == .duplicate }?.title, "Posible cargo duplicado")
    }

    func testEveryStringHasBothLanguagesAndMatchingPlaceholders() {
        for key in L10n.Key.allCases {
            let en = L10n.t(key, .en), es = L10n.t(key, .es)
            XCTAssertNotEqual(en, key.rawValue, "missing \(key)")
            func placeholders(_ s: String) -> [String] {
                let r = try! NSRegularExpression(pattern: "%(\\d\\$)?[@d]")
                return r.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { String(s[Range($0.range, in: s)!]) }.sorted()
            }
            XCTAssertEqual(placeholders(en), placeholders(es), "placeholders differ in \(key)")
        }
    }
}
