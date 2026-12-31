import XCTest
@testable import BillCore

final class EdgeCaseTests: XCTestCase {
    func testParseUserInput() {
        XCTAssertEqual(Money.parseUserInput("3000"), Decimal(string: "3000.00"))
        XCTAssertEqual(Money.parseUserInput(" $3,000.5 "), Decimal(string: "3000.50"))
        XCTAssertEqual(Money.parseUserInput("3000."), Decimal(string: "3000.00"))
        XCTAssertEqual(Money.parseUserInput("45.25"), Decimal(string: "45.25"))
        XCTAssertNil(Money.parseUserInput(""))
        XCTAssertNil(Money.parseUserInput("   "))
        XCTAssertNil(Money.parseUserInput("-100"))
        XCTAssertNil(Money.parseUserInput("abc"))
    }

    func testHeaderExtractsValuesAfterEarlierColonAndOmitsEmpty() {
        let rows = [
            "Account number: 12345  Patient: Jane Q. Sample  Insurance: Acme",
            "Statement date: 04/02/2026  Dates of service: 03/14/2026 - 03/15/2026  Guarantor: John",
            "03/14/26 99213 Visit 1 100.00 100.00"
        ]
        let bill = BillParser.parse(rows: rows)
        XCTAssertEqual(bill.header.patientName, "Jane Q. Sample")
        XCTAssertEqual(bill.header.serviceDates, "03/14/2026 - 03/15/2026")

        let emptyDates = BillParser.parse(rows: ["Dates of service:", "03/14/26 99213 Visit 1 100.00 100.00"])
        XCTAssertNil(emptyDates.header.serviceDates)
    }

    func testEOBParsesHyphenatedHCPCSAndModifiers() {
        let rows = [
            "EXPLANATION OF BENEFITS",
            "Date Service Billed Allowed Plan paid You owe",
            "03/14/26 J1100-JW 50.00 20.00 16.00 4.00"
        ]
        let bill = BillParser.parse(rows: rows)
        XCTAssertEqual(bill.lines.first?.code, BillingCode(.hcpcs, "J1100"))
        XCTAssertEqual(bill.lines.first?.modifiers, ["JW"])
    }

    func testCrossCheckIgnoresMissingYouOweButFlagsExplicitZero() {
        let bill = BillParser.parse(rows: ["03/14/26 99285 ER 1 500.00 500.00", "Balance due 500.00"])
        let missingYouOwe = ParsedBill(
            kind: .eob, header: BillHeader(),
            lines: [LineItem(id: 0, raw: "03/14/26 99285 500.00", description: "ER", amount: 500, eob: EOBAmounts(billed: 500, allowed: 300, planPaid: 300, youOwe: nil))],
            summary: BillSummary(), unreadRows: []
        )
        XCTAssertTrue(BillChecks.crossCheck(bill: bill, eob: missingYouOwe).isEmpty)

        let explicitZero = ParsedBill(
            kind: .eob, header: BillHeader(),
            lines: [LineItem(id: 0, raw: "03/14/26 99285 500.00 0.00", description: "ER", amount: 500, eob: EOBAmounts(billed: 500, allowed: 300, planPaid: 300, youOwe: 0))],
            summary: BillSummary(), unreadRows: []
        )
        let findings = BillChecks.crossCheck(bill: bill, eob: explicitZero)
        XCTAssertEqual(findings.first?.kind, .billAboveEOB)
        XCTAssertEqual(findings.first?.amountAtStake, Decimal(500))
    }

    func testTerminatedHCPCSWithHyphenatedDate() {
        let f = BillChecks.run(BillParser.parse(rows: ["03-14-26 A4466 GARMENT 1 50.00 50.00"]))
        XCTAssertTrue(f.contains { $0.kind == .terminatedCode })
    }

    func testAreaComparisonRequiresThreeHospitalsWithListPrices() {
        let code = BillingCode(.cpt, "85025")
        let prices = CodePrices(code: code, description: nil, records: [
            PriceRecord(ccn: "1", setting: "outpatient", gross: 50, neg_median: 10),
            PriceRecord(ccn: "2", setting: "outpatient", gross: 60, neg_median: 12),
            PriceRecord(ccn: "3", setting: "outpatient", gross: nil, neg_median: 15),
            PriceRecord(ccn: "4", setting: "outpatient", gross: nil, neg_median: 18)
        ])
        let line = LineItem(id: 0, raw: "", code: code, description: "CBC", amount: 900)
        let c = try! XCTUnwrap(PriceComparer.compare(line: line, prices: prices, hospitalCCN: nil, setting: .outpatient))
        XCTAssertEqual(c.areaCount, 4)
        XCTAssertEqual(c.areaListCount, 2)
        XCTAssertEqual(c.areaNegotiatedCount, 4)
        XCTAssertEqual(c.verdict, .noHospitalPrice)
    }

    func testAboveListPriceMissingDateAndNameFallback() {
        let code = BillingCode(.cpt, "99285")
        let prices = CodePrices(code: code, description: nil, records: [
            PriceRecord(ccn: "1", setting: "outpatient", gross: 1000, source_date: nil)
        ])
        let line = LineItem(id: 0, raw: "", code: code, description: "ER", amount: 2000)
        let c = try! XCTUnwrap(PriceComparer.compare(line: line, prices: prices, hospitalCCN: "1", setting: .outpatient))
        let en = PriceComparer.findings([c], lines: [line], selfPay: false, hospitalName: nil, lang: .en).first
        XCTAssertTrue(en?.detail.contains("This hospital") == true, en?.detail ?? "")
        XCTAssertTrue(en?.detail.contains("dated unknown") == true, en?.detail ?? "")
        let es = PriceComparer.findings([c], lines: [line], selfPay: false, hospitalName: "", lang: .es).first
        XCTAssertTrue(es?.detail.contains("Este hospital") == true, es?.detail ?? "")
        XCTAssertTrue(es?.detail.contains("fecha desconocida") == true, es?.detail ?? "")
    }

    func testLettersTreatEmptyStringsAsMissing() {
        let ctx = LetterContext(lang: .en, providerName: "   ", accountNumber: "", statementDate: "")
        let l = Letters.disputeLetter(ctx)
        XCTAssertTrue(l.contains("[Provider name]"))
        XCTAssertTrue(l.contains("[account number]"))
        XCTAssertFalse(l.contains("dated  "))
    }
}
