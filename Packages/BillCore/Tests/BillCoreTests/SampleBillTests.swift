import XCTest
@testable import BillCore

/// End to end on the synthetic sample bills in samples/ (made by tools/make_samples.swift): read the file on the device
/// (PDFKit or Vision), parse, check, compare with the bundled Medical Cost Map snapshot.
final class SampleBillTests: XCTestCase {
    static let samples = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("samples")

    func analyze(_ name: String, options: CheckOptions = CheckOptions()) async throws -> Analysis {
        let url = Self.samples.appendingPathComponent(name)
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path), "run tools/make_samples.swift first")
        let rows = try TextReader.rows(fileAt: url)
        if ProcessInfo.processInfo.environment["BILLCHECKER_DUMP"] == "1" { print("--- \(name)\n" + rows.joined(separator: "\n")) }
        return await BillAnalyzer.analyze(rows: rows, options: options, prices: try FixturePriceSource())
    }

    func assertERFindings(_ a: Analysis, file: StaticString = #filePath, line: UInt = #line) {
        let kinds = Set(a.findings.map(\.kind))
        XCTAssertEqual(a.bill.kind, .hospitalItemized, file: file, line: line)
        XCTAssertEqual(a.bill.lines.count, 13, a.bill.lines.map(\.raw).joined(separator: "\n"), file: file, line: line)
        XCTAssertEqual(a.hospital?.ccn, "390032", file: file, line: line)
        for k: Finding.Kind in [.duplicate, .unitMath, .possibleUnbundling, .aboveListPrice, .askWhatThisIs, .highestLevelVisit] {
            XCTAssertTrue(kinds.contains(k), "missing \(k): \(a.findings.map(\.title))", file: file, line: line)
        }
        XCTAssertFalse(kinds.contains(.totalMismatch), "total should match: \(a.bill.summary)", file: file, line: line)
        XCTAssertFalse(kinds.contains(.balanceMath), file: file, line: line)
        // Only the ER visit is above the hospital's published price.
        XCTAssertEqual(a.findings.filter { $0.kind == .aboveListPrice }.count, 1, file: file, line: line)
        XCTAssertEqual(a.bill.summary.balanceDue, Decimal(string: "1056.00"), file: file, line: line)
    }

    func testItemizedPDF() async throws { assertERFindings(try await analyze("er-itemized.pdf")) }
    func testItemizedScan() async throws { assertERFindings(try await analyze("er-itemized.png")) }
    func testItemizedPhoto() async throws { assertERFindings(try await analyze("er-itemized-photo.jpg")) }

    func testCleanClinicBill() async throws {
        for name in ["clinic-professional.pdf", "clinic-professional.png"] {
            let a = try await analyze(name)
            XCTAssertEqual(a.bill.kind, .professional, name)
            XCTAssertEqual(a.bill.lines.count, 5, name)
            XCTAssertFalse(a.findings.contains { $0.severity == .likelyProblem }, "\(name): \(a.findings.map(\.title))")
            XCTAssertNil(a.hospital, name)
            XCTAssertEqual(a.bill.summary.balanceDue, 40, name)
        }
    }

    func testEOB() async throws {
        for name in ["eob-out-of-network.pdf", "eob-out-of-network.png", "eob-out-of-network-photo.jpg"] {
            let a = try await analyze(name)
            XCTAssertEqual(a.bill.kind, .eob, name)
            XCTAssertEqual(a.bill.lines.count, 2, name)
            XCTAssertEqual(a.bill.lines.first?.eob?.youOwe, 962, name)
            let kinds = Set(a.findings.map(\.kind))
            XCTAssertTrue(kinds.contains(.surpriseBill), name)
            XCTAssertTrue(kinds.contains(.eobBalanceBilling), name)
        }
    }

    func testSummarySelfPay() async throws {
        let a = try await analyze("summary-selfpay.pdf", options: CheckOptions(goodFaithEstimate: 4000, selfPay: true))
        XCTAssertEqual(a.bill.kind, .summaryStatement)
        let kinds = Set(a.findings.map(\.kind))
        XCTAssertTrue(kinds.contains(.noCodes))
        XCTAssertTrue(kinds.contains(.balanceMath), "4,874.00 should be 4,774.00")
        XCTAssertTrue(kinds.contains(.gfeOver400))
        XCTAssertTrue(a.bill.header.mentionsSelfPay)
    }
}
