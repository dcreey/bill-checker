import XCTest
@testable import BillCore

final class LettersTests: XCTestCase {
    let rows = ["03/14/26 0300 85025 CBC 1 43.50 43.50", "03/14/26 0300 85025 CBC 1 43.50 43.50", "Total charges 87.00", "Balance due 87.00"]

    func context(_ lang: Lang, state: String? = nil) -> LetterContext {
        let bill = BillParser.parse(rows: rows)
        return LetterContext(lang: lang, providerName: "Allegheny Valley Hospital", accountNumber: "88812345", serviceDates: "03/14/2026",
                             statementDate: "04/02/2026", balance: bill.summary.balanceDue, state: state,
                             findings: BillChecks.run(bill, options: CheckOptions(lang: lang)), lines: bill.lines,
                             today: Date(timeIntervalSince1970: 1_798_000_000))
    }

    func testItemizedRequest() {
        let l = Letters.itemizedBillRequest(context(.en, state: "TX"))
        XCTAssertTrue(l.contains("88812345"))
        XCTAssertTrue(l.contains("45 CFR 164.524"))
        XCTAssertTrue(l.contains("Texas"))
        XCTAssertTrue(l.contains("[Your name]"), "personal details are left for the user")
        XCTAssertFalse(Letters.itemizedBillRequest(context(.en, state: "PA")).contains("Texas"))
    }

    func testDisputeListsFindingsAndLines() {
        let l = Letters.disputeLetter(context(.en))
        XCTAssertTrue(l.contains("Possible duplicate charge"))
        XCTAssertTrue(l.contains("03/14/26 0300 85025 CBC 1 43.50 43.50"))
        XCTAssertTrue(l.contains("$43.50"))
        XCTAssertTrue(l.contains("collections"))
    }

    func testEOBLetterCountsEachGapOnceAndGoesToTheProvider() {
        let rows = ["Keystone Mutual Health Plan EXPLANATION OF BENEFITS", "THIS IS NOT A BILL",
                    "Provider: Three Rivers Emergency Physicians (Out-of-network)", "Place of service: Emergency room - hospital",
                    "Date Service Billed Allowed Plan paid Deductible Copay Coinsurance You owe",
                    "03/14/26 99285 1,450.00 610.00 488.00 0.00 0.00 122.00 962.00",
                    "03/14/26 93010 95.00 22.40 17.92 0.00 0.00 4.48 77.08"]
        let bill = BillParser.parse(rows: rows)
        XCTAssertEqual(bill.header.billingProvider, "Three Rivers Emergency Physicians")
        let f = BillChecks.run(bill)
        XCTAssertEqual(Finding.totalAtStake(f), Decimal(string: "912.60"))   // 840.00 + 72.60
        let l = Letters.disputeLetter(LetterContext(providerName: bill.header.billingProvider!, findings: f, lines: bill.lines))
        XCTAssertTrue(l.contains("$912.60"), l)
        XCTAssertTrue(l.contains("Three Rivers Emergency Physicians"))
    }

    func testSpanish() {
        let l = Letters.disputeLetter(context(.es))
        XCTAssertTrue(l.contains("Posible cargo duplicado"))
        XCTAssertTrue(l.contains("Atentamente"))
        XCTAssertTrue(Letters.itemizedBillRequest(context(.es, state: "FL")).contains("Florida"))
    }
}

final class CodebookTests: XCTestCase {
    func testHCPCSFromCMS() {
        let e = Codebook.shared.explain(BillingCode(.hcpcs, "J1100"))
        XCTAssertEqual(e.source, .cmsHCPCS)
        XCTAssertTrue(e.text.lowercased().contains("dexamethasone"))
        XCTAssertEqual(Codebook.shared.hcpcsUnit("J1100"), "1 mg")
    }

    func testCPTNeverShowsAMAText() {
        // Our own label where the lab wrote one...
        XCTAssertEqual(Codebook.shared.explain(BillingCode(.cpt, "99285")).source, .labLabel)
        // ...else CMS's type-of-service classification or the code-set section, both not AMA text.
        let ct = Codebook.shared.explain(BillingCode(.cpt, "70450"))
        XCTAssertTrue([.labLabel, .cmsRBCS].contains(ct.source))
        XCTAssertEqual(Codebook.shared.explain(BillingCode(.cpt, "99999")).source, .section)
    }

    func testRevenueCodes() {
        XCTAssertEqual(RevenueCodes.describe("0450"), "Emergency room")
        XCTAssertEqual(RevenueCodes.describe("0636", lang: .es), "Medicamentos (extensión de farmacia)")
        XCTAssertNil(RevenueCodes.describe("abc"))
    }

    func testDentalCodesNotExplained() {
        XCTAssertEqual(Codebook.shared.explain(BillingCode(.hcpcs, "D0120")).source, .dental)
    }
}
