import XCTest
@testable import BillCore

final class MoneyTests: XCTestCase {
    func testParsesCommonFormats() {
        XCTAssertEqual(Money.parse("$1,234.50"), Decimal(string: "1234.50"))
        XCTAssertEqual(Money.parse("1234.50"), Decimal(string: "1234.50"))
        XCTAssertEqual(Money.parse("(45.00)"), Decimal(string: "-45.00"))
        XCTAssertEqual(Money.parse("45.00-"), Decimal(string: "-45.00"))
        XCTAssertEqual(Money.parse("45.00CR"), Decimal(string: "-45.00"))
        XCTAssertEqual(Money.parse("-$45.00"), Decimal(string: "-45.00"))
        XCTAssertEqual(Money.parse("1.234.50"), Decimal(string: "1234.50"), "OCR reads the thousands comma as a period")
    }
    func testRejectsCodesAndQuantities() {
        XCTAssertNil(Money.parse("99285"))
        XCTAssertNil(Money.parse("2"))
        XCTAssertNil(Money.parse("0450"))
        XCTAssertNil(Money.parse("03/14/26"))
        XCTAssertNil(Money.parse("1.5"))
    }
}

final class ParserTests: XCTestCase {
    let itemized = [
        "ALLEGHENY VALLEY HOSPITAL  ITEMIZED STATEMENT",
        "1301 Carlisle St  Statement date: 04/02/2026",
        "Natrona Heights, PA 15065  Account number: 88812345",
        "Patient: Jane Q. Sample  Insurance: Keystone Mutual",
        "Dates of service: 03/14/2026 - 03/14/2026  Guarantor: Jane Q. Sample",
        "Type of bill: 0131",
        "Date  Rev  Code  Description  Qty  Unit price  Amount",
        "03/14/26  0450  99285  EMERGENCY DEPT VISIT LEVEL 5  1  4,250.00  4,250.00",
        "03/14/26  0300  85025  CBC WITH AUTO DIFF  1  43.50  43.50",
        "03/14/26  0300  85025  CBC WITH AUTO DIFF  1  43.50  43.50",
        "03/14/26  0636  J1100  DEXAMETHASONE SOD PHOS 1 MG  10  6.12  65.20",
        "03/14/26  0270  MISC MED/SURG SUPPLIES  1  145.00  145.00",
        "Total charges  4,547.20",
        "Insurance payment 04/01/26  (2,000.00)",
        "Contractual adjustment  (1,500.00)",
        "Balance due  1,047.20"
    ]

    func testItemizedLines() {
        let bill = BillParser.parse(rows: itemized)
        XCTAssertEqual(bill.kind, .hospitalItemized)
        XCTAssertEqual(bill.lines.count, 5)
        let er = bill.lines[0]
        XCTAssertEqual(er.date, "03/14/26")
        XCTAssertEqual(er.revenueCode, "0450")
        XCTAssertEqual(er.code, BillingCode(.cpt, "99285"))
        XCTAssertEqual(er.description, "EMERGENCY DEPT VISIT LEVEL 5")
        XCTAssertEqual(er.amount, Decimal(string: "4250.00"))
        let dex = bill.lines[3]
        XCTAssertEqual(dex.code, BillingCode(.hcpcs, "J1100"))
        XCTAssertEqual(dex.units, 10)
        XCTAssertEqual(dex.unitPrice, Decimal(string: "6.12"))
        XCTAssertEqual(dex.description, "DEXAMETHASONE SOD PHOS 1 MG")
        XCTAssertNil(bill.lines[4].code)
        XCTAssertEqual(bill.lines[4].revenueCode, "0270")
    }

    func testItemizedSummaryAndHeader() {
        let bill = BillParser.parse(rows: itemized)
        XCTAssertEqual(bill.summary.totalCharges, Decimal(string: "4547.20"))
        XCTAssertEqual(bill.summary.insurancePaid, Decimal(string: "2000.00"))
        XCTAssertEqual(bill.summary.adjustments, Decimal(string: "1500.00"))
        XCTAssertEqual(bill.summary.balanceDue, Decimal(string: "1047.20"))
        XCTAssertEqual(bill.header.providerZIP, "15065")
        XCTAssertEqual(bill.header.accountNumber, "88812345")
        XCTAssertEqual(bill.header.typeOfBill, "0131")
        XCTAssertEqual(bill.header.setting, .outpatient)
        XCTAssertTrue(bill.header.isEmergency)
        XCTAssertEqual(bill.header.serviceDates, "03/14/2026 - 03/14/2026")
        XCTAssertEqual(bill.header.patientName, "Jane Q. Sample")
    }

    func testModifiersAndHyphenatedCodes() {
        let bill = BillParser.parse(rows: ["04/01/26 99213-25 Office visit 1 150.00 150.00", "04/01/26 73630 RT X-ray foot 1 90.00 90.00"])
        XCTAssertEqual(bill.lines.count, 2)
        XCTAssertEqual(bill.lines[0].modifiers, ["25"])
        XCTAssertEqual(bill.lines[1].modifiers, ["RT"])
        XCTAssertEqual(bill.lines[1].description, "X-ray foot")
        XCTAssertEqual(bill.kind, .professional)
    }

    func testQuantityInferredWithoutColumn() {
        let bill = BillParser.parse(rows: ["03/14/26 J2405 ONDANSETRON 2.10 8.40"])
        XCTAssertEqual(bill.lines.first?.units, 4)
    }

    func testNumberInDescriptionIsNotTheQuantity() {
        // OCR dropped the quantity column: "LEVEL 5" must not become 5 units.
        let l = BillParser.parse(rows: ["03/14/26 0450 99285 EMERGENCY DEPT VISIT LEVEL 5 4,250.00 4,250.00"]).lines.first
        XCTAssertEqual(l?.units, 1)
        XCTAssertEqual(l?.description, "EMERGENCY DEPT VISIT LEVEL 5")
        // A real quantity whose math is off is still a quantity (the unit-math check flags it).
        let dex = BillParser.parse(rows: ["03/14/26 0636 J1100 DEX 1 MG 10 6.12 65.20"]).lines.first
        XCTAssertEqual(dex?.units, 10)
    }

    func testDentalCodesAreNotReadAsHCPCS() {
        let bill = BillParser.parse(rows: ["04/01/26 D0120 Periodic exam 1 60.00 60.00"])
        XCTAssertNil(bill.lines.first?.code)
    }

    func testSummaryStatementHasNoCodes() {
        let bill = BillParser.parse(rows: ["Lakeside Regional", "05/02/26 Emergency room services 3,940.00", "05/02/26 Laboratory 1,210.00", "Total charges 5,150.00", "Balance due 5,150.00"])
        XCTAssertEqual(bill.kind, .summaryStatement)
        XCTAssertEqual(bill.lines.count, 2)
        XCTAssertEqual(bill.summary.totalCharges, Decimal(string: "5150.00"))
    }

    func testOCRNoise() {
        // "S" read for "$", a space after the dollar sign, a pipe from a table rule.
        let bill = BillParser.parse(rows: ["03/14/26 | 0300 | 85025 | CBC | 1 | S43.50 | $ 43.50"])
        XCTAssertEqual(bill.lines.first?.amount, Decimal(string: "43.50"))
        XCTAssertEqual(bill.lines.first?.unitPrice, Decimal(string: "43.50"))
    }

    func testEOBColumns() {
        let rows = [
            "Keystone Mutual Health Plan  EXPLANATION OF BENEFITS",
            "THIS IS NOT A BILL",
            "Provider: Three Rivers Emergency Physicians (Out-of-network)",
            "Place of service: Emergency room - hospital",
            "Date  Service  Billed  Allowed  Plan paid  Deductible  Copay  Coinsurance  You owe",
            "03/14/26  99285  1,450.00  610.00  488.00  0.00  0.00  122.00  962.00"
        ]
        let bill = BillParser.parse(rows: rows)
        XCTAssertEqual(bill.kind, .eob)
        XCTAssertEqual(bill.header.networkStatus, "out-of-network")
        XCTAssertTrue(bill.header.isEmergency)
        let e = try! XCTUnwrap(bill.lines.first?.eob)
        XCTAssertEqual(e.billed, Decimal(string: "1450.00"))
        XCTAssertEqual(e.allowed, Decimal(string: "610.00"))
        XCTAssertEqual(e.planPaid, Decimal(string: "488.00"))
        XCTAssertEqual(e.coinsurance, Decimal(string: "122.00"))
        XCTAssertEqual(e.youOwe, Decimal(string: "962.00"))
        XCTAssertEqual(bill.lines.first?.code, BillingCode(.cpt, "99285"))
    }

    func testInpatientFromRoomAndBoard() {
        let bill = BillParser.parse(rows: ["03/01/26 0120 ROOM SEMI-PRIVATE 3 2,100.00 6,300.00", "03/01/26 0250 PHARMACY 1 80.00 80.00"])
        XCTAssertEqual(bill.header.setting, .inpatient)
        XCTAssertEqual(bill.lines.first?.units, 3)
    }
}
