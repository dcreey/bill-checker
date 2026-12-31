// Generates synthetic sample bills in samples/ (PDFs, PNGs, simulated phone photos). Usage: swift tools/make_samples.swift
import AppKit
import CoreGraphics
import CoreImage
import CoreText
import Foundation

let out = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("samples")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let W: CGFloat = 612, H: CGFloat = 792

struct Page {
    let ctx: CGContext
    func text(_ s: String, _ x: CGFloat, _ yFromTop: CGFloat, size: CGFloat = 9, bold: Bool = false, right: Bool = false, color: CGColor = .black) {
        let font = CTFontCreateWithName((bold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color]))
        ctx.textPosition = CGPoint(x: right ? x - CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) : x, y: H - yFromTop)
        CTLineDraw(line, ctx)
    }
    func rule(_ y: CGFloat, from x0: CGFloat = 36, to x1: CGFloat = W - 36, width: CGFloat = 0.6) {
        ctx.setStrokeColor(gray: 0.3, alpha: 1); ctx.setLineWidth(width)
        ctx.move(to: CGPoint(x: x0, y: H - y)); ctx.addLine(to: CGPoint(x: x1, y: H - y)); ctx.strokePath()
    }
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, fill: CGFloat = 0.93) {
        ctx.setFillColor(gray: fill, alpha: 1); ctx.fill(CGRect(x: x, y: H - y - h, width: w, height: h))
    }
    func billHeader(_ provider: String, _ addr1: String, _ addr2: String, _ docTitle: String, _ date: String, _ account: String) {
        text(provider, 36, 48, size: 15, bold: true); text(addr1, 36, 64); text(addr2, 36, 76)
        text(docTitle, W - 36, 48, size: 13, bold: true, right: true)
        text("Statement date: \(date)", W - 36, 64, right: true); text(account, W - 36, 76, right: true)
    }
    func summaryRows(_ items: [(CGFloat, String, String, CGFloat, Bool)], startY: CGFloat, ruleBeforeLast: CGFloat? = nil) {
        var y = startY
        for (i, (x, label, val, size, bold)) in items.enumerated() {
            if let rx = ruleBeforeLast, i == items.count - 1 { rule(y - 6, from: rx); y += 6 }
            text(label, x, y, size: size, bold: bold); text(val, W - 36, y, size: size, bold: bold, right: true); y += 16
        }
    }
    func watermark() {
        ctx.saveGState(); ctx.translateBy(x: W / 2, y: H / 2); ctx.rotate(by: .pi / 5)
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 70, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "SAMPLE - NOT A REAL BILL", attributes: [.font: font, .foregroundColor: CGColor(red: 0.85, green: 0.2, blue: 0.2, alpha: 0.10)]))
        ctx.textPosition = CGPoint(x: -CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) / 2, y: -20)
        CTLineDraw(line, ctx); ctx.restoreGState()
        text("SYNTHETIC SAMPLE FOR TESTING - every name, account and amount is made up.", W / 2 - 170, H - 20, size: 7, color: CGColor(gray: 0.4, alpha: 1))
    }
}

func makePDF(_ name: String, draw: (Page) -> Void) -> URL {
    let url = out.appendingPathComponent("\(name).pdf")
    var box = CGRect(x: 0, y: 0, width: W, height: H)
    let ctx = CGContext(url as CFURL, mediaBox: &box, [kCGPDFContextCreator: "Bill Checker sample generator", kCGPDFContextTitle: "\(name) (synthetic sample)"] as CFDictionary)!
    ctx.beginPDFPage(nil); draw(Page(ctx: ctx)); ctx.endPDFPage(); ctx.closePDF()
    return url
}

func write(_ img: CGImage, _ url: URL, png: Bool) {
    let rep = NSBitmapImageRep(cgImage: img)
    try! (png ? rep.representation(using: .png, properties: [:])! : rep.representation(using: .jpeg, properties: [.compressionFactor: 0.72])!).write(to: url)
}

func renderPNG(_ pdf: URL, _ name: String, scale: CGFloat = 2.5) -> CGImage {
    let page = CGPDFDocument(pdf as CFURL)!.page(at: 1)!, w = Int(W * scale), h = Int(H * scale)
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(.white); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h)); ctx.scaleBy(x: scale, y: scale); ctx.drawPDFPage(page)
    let img = ctx.makeImage()!
    write(img, out.appendingPathComponent("\(name).png"), png: true)
    return img
}

func photo(_ img: CGImage, _ name: String, angle: Double = 2.2) {
    var p = CIImage(cgImage: img)
    let ext = p.extent
    p = p.applyingFilter("CIPerspectiveTransform", parameters: [
        "inputTopLeft": CIVector(x: ext.width * 0.03, y: ext.height * 0.985), "inputTopRight": CIVector(x: ext.width * 0.965, y: ext.height * 0.99),
        "inputBottomLeft": CIVector(x: 0, y: 0), "inputBottomRight": CIVector(x: ext.width, y: ext.height * 0.005)
    ]).transformed(by: CGAffineTransform(rotationAngle: angle * .pi / 180)).applyingGaussianBlur(sigma: 1.1)
    .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0.97, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0.94, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: 0.86, w: 0)])
    let shade = CIFilter(name: "CIRadialGradient", parameters: ["inputCenter": CIVector(x: p.extent.midX * 0.6, y: p.extent.midY * 1.2), "inputRadius0": p.extent.width * 0.35,
                                                               "inputRadius1": p.extent.width, "inputColor0": CIColor(red: 1, green: 1, blue: 1),
                                                               "inputColor1": CIColor(red: 0.62, green: 0.62, blue: 0.62)])!.outputImage!.cropped(to: p.extent)
    p = p.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: shade])
    let noise = CIFilter(name: "CIRandomGenerator")!.outputImage!.cropped(to: p.extent)
        .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0.08, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0.08, y: 0, z: 0, w: 0),
                                                      "inputBVector": CIVector(x: 0.08, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                                                      "inputBiasVector": CIVector(x: -0.04, y: -0.04, z: -0.04, w: 0)])
    p = noise.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: p])
        .composited(over: CIImage(color: CIColor(red: 0.23, green: 0.2, blue: 0.17)).cropped(to: p.extent.insetBy(dx: -60, dy: -60)))
    write(CIContext().createCGImage(p, from: p.extent.integral)!, out.appendingPathComponent("\(name).jpg"), png: false)
}

// 1. Hospital itemized statement (UB-04 style), emergency visit with planted issues
let erRows: [(String, String, String, String, String, String, String)] = [
    ("03/14/26", "0450", "99285", "EMERGENCY DEPT VISIT LEVEL 5", "1", "4,250.00", "4,250.00"),
    ("03/14/26", "0300", "36415", "VENIPUNCTURE ROUTINE", "1", "74.00", "74.00"),
    ("03/14/26", "0300", "85025", "CBC WITH AUTO DIFF", "1", "43.50", "43.50"),
    ("03/14/26", "0300", "85025", "CBC WITH AUTO DIFF", "1", "43.50", "43.50"),
    ("03/14/26", "0301", "80053", "METABOLIC PANEL COMPREHENSIVE", "1", "59.00", "59.00"),
    ("03/14/26", "0301", "82947", "GLUCOSE BLOOD QUANT", "1", "22.00", "22.00"),
    ("03/14/26", "0350", "70450", "CT HEAD/BRAIN W/O CONTRAST", "1", "1,388.00", "1,388.00"),
    ("03/14/26", "0730", "93005", "ECG TRACING ONLY", "1", "214.00", "214.00"),
    ("03/14/26", "0260", "96374", "IV PUSH SINGLE/INITIAL DRUG", "1", "759.00", "759.00"),
    ("03/14/26", "0636", "J2405", "ONDANSETRON HCL INJ 1 MG", "4", "2.10", "8.40"),
    ("03/14/26", "0636", "J1100", "DEXAMETHASONE SOD PHOS 1 MG", "10", "6.12", "65.20"),
    ("03/14/26", "0258", "J7030", "NORMAL SALINE 1000 CC", "1", "1.53", "1.53"),
    ("03/14/26", "0270", "", "MISC MED/SURG SUPPLIES", "1", "145.00", "145.00")
]

let erPDF = makePDF("er-itemized") { p in
    p.billHeader("ALLEGHENY VALLEY HOSPITAL", "1301 Carlisle St", "Natrona Heights, PA 15065", "ITEMIZED STATEMENT", "04/02/2026", "Account number: 88812345")
    p.box(36, 92, W - 72, 52)
    p.text("Patient: Jane Q. Sample", 44, 106); p.text("Dates of service: 03/14/2026 - 03/14/2026", 44, 120); p.text("Type of bill: 0131", 44, 134)
    p.text("Insurance: Keystone Mutual Health Plan", 320, 106); p.text("Guarantor: Jane Q. Sample", 320, 120)
    let cols: [CGFloat] = [36, 88, 124, 168, 420, 490, W - 36]
    p.text("Date", cols[0], 166, bold: true); p.text("Rev", cols[1], 166, bold: true); p.text("Code", cols[2], 166, bold: true)
    p.text("Description", cols[3], 166, bold: true); p.text("Qty", cols[4] + 14, 166, bold: true, right: true)
    p.text("Unit price", cols[5] + 20, 166, bold: true, right: true); p.text("Amount", cols[6], 166, bold: true, right: true)
    p.rule(172)
    var y: CGFloat = 188
    for r in erRows {
        p.text(r.0, cols[0], y); p.text(r.1, cols[1], y); p.text(r.2, cols[2], y); p.text(r.3, cols[3], y)
        p.text(r.4, cols[4] + 14, y, right: true); p.text(r.5, cols[5] + 20, y, right: true); p.text(r.6, cols[6], y, right: true); y += 17
    }
    p.rule(y - 6)
    p.summaryRows([(360, "Total charges", "7,073.13", 9, true), (360, "Insurance payment 04/01/26", "(2,912.40)", 9, false),
                   (360, "Contractual adjustment", "(3,104.73)", 9, false), (360, "Balance due", "1,056.00", 11, true)], startY: y + 8, ruleBeforeLast: 360)
    p.text("Questions about this bill? Call 412-555-0100 (fictional sample number).", 36, H - 60, size: 8)
    p.watermark()
}
photo(renderPNG(erPDF, "er-itemized"), "er-itemized-photo")

// 2. Clean clinic bill (professional, CMS-1500 style)
let clinicPDF = makePDF("clinic-professional") { p in
    p.billHeader("Riverbend Family Medicine", "220 Orchard Lane, Suite 4", "Millbrook, OH 44999", "PATIENT STATEMENT", "05/10/2026", "Account #: RF-20417")
    p.text("Patient: Sam R. Example", 36, 104); p.text("Provider: Dana Placeholder, MD", 36, 118)
    let x: [CGFloat] = [36, 96, 150, 440, 500, W - 36]
    p.text("Date", x[0], 146, bold: true); p.text("CPT/HCPCS", x[1], 146, bold: true); p.text("Description", x[2], 146, bold: true)
    p.text("Units", x[3] + 20, 146, bold: true, right: true); p.text("Charge", x[4] + 30, 146, bold: true, right: true); p.text("Total", x[5], 146, bold: true, right: true)
    p.rule(152)
    let rows = [("04/28/26", "99214", "Office visit, established patient", "1", "245.00", "245.00"),
                ("04/28/26", "85025", "Blood count with differential", "1", "38.00", "38.00"),
                ("04/28/26", "36415", "Blood draw", "1", "18.00", "18.00"),
                ("04/28/26", "90686", "Flu vaccine", "1", "42.00", "42.00"),
                ("04/28/26", "90471", "Vaccine administration", "1", "29.00", "29.00")]
    var y: CGFloat = 168
    for r in rows {
        p.text(r.0, x[0], y); p.text(r.1, x[1], y); p.text(r.2, x[2], y); p.text(r.3, x[3] + 20, y, right: true)
        p.text(r.4, x[4] + 30, y, right: true); p.text(r.5, x[5], y, right: true); y += 17
    }
    p.rule(y - 6)
    p.summaryRows([(380, "Total charges", "372.00", 9, true), (380, "Insurance paid", "(201.60)", 9, false),
                   (380, "Adjustments", "(130.40)", 9, false), (380, "Amount you owe", "40.00", 11, true)], startY: y + 8)
    p.watermark()
}
_ = renderPNG(clinicPDF, "clinic-professional")

// 3. Out-of-network EOB (balance billed)
let eobPDF = makePDF("eob-out-of-network") { p in
    p.text("Keystone Mutual Health Plan", 36, 48, size: 15, bold: true)
    p.text("EXPLANATION OF BENEFITS", W - 36, 48, size: 13, bold: true, right: true)
    p.text("THIS IS NOT A BILL", W - 36, 64, bold: true, right: true)
    p.text("Member: Jane Q. Sample    Member ID: KMH000111222", 36, 92)
    p.text("Claim number: 26-0314-77810    Processed: 04/20/2026", 36, 106)
    p.text("Provider: Three Rivers Emergency Physicians (Out-of-network)", 36, 120)
    p.text("Place of service: Emergency room - hospital", 36, 134)
    let x: [CGFloat] = [36, 92, 190, 250, 310, 370, 430, 490, W - 36]
    let heads = ["Date", "Service", "Billed", "Allowed", "Plan paid", "Deductible", "Copay", "Coinsurance", "You owe"]
    p.box(36, 150, W - 72, 18)
    for (i, h) in heads.enumerated() { p.text(h, i < 2 ? x[i] : min(x[i] + 40, W - 36), 162, size: 8, bold: true, right: i >= 2) }
    var y: CGFloat = 186
    for r in [["03/14/26", "99285", "1,450.00", "610.00", "488.00", "0.00", "0.00", "122.00", "962.00"],
              ["03/14/26", "93010", "95.00", "22.40", "17.92", "0.00", "0.00", "4.48", "77.08"]] {
        for (i, v) in r.enumerated() { p.text(v, i < 2 ? x[i] : min(x[i] + 40, W - 36), y, right: i >= 2) }
        y += 17
    }
    p.rule(y - 6)
    p.text("Notes: The provider is not in your network. You may be billed the difference between the billed and allowed amounts.", 36, y + 10, size: 8)
    p.watermark()
}
photo(renderPNG(eobPDF, "eob-out-of-network"), "eob-out-of-network-photo", angle: -1.6)

// 4. Summary statement, self-pay (no codes, bad balance math)
let summaryPDF = makePDF("summary-selfpay") { p in
    p.billHeader("Lakeside Regional Medical Center", "900 Harbor Road", "Port Fiction, MI 49999", "STATEMENT", "06/01/2026", "Account number: LRM-552901")
    p.text("Patient: Alex P. Testcase    Financial class: Self-pay", 36, 104); p.text("Dates of service: 05/02/2026", 36, 118)
    p.text("Date", 36, 146, bold: true); p.text("Description", 110, 146, bold: true); p.text("Amount", W - 36, 146, bold: true, right: true)
    p.rule(152)
    var y: CGFloat = 168
    for r in [("05/02/26", "Emergency room services", "3,940.00"), ("05/02/26", "Laboratory", "1,210.00"), ("05/02/26", "Radiology", "1,180.00"),
              ("05/02/26", "Pharmacy", "310.00"), ("05/02/26", "Medical supplies", "180.00")] {
        p.text(r.0, 36, y); p.text(r.1, 110, y); p.text(r.2, W - 36, y, right: true); y += 17
    }
    p.rule(y - 6)
    p.summaryRows([(380, "Total charges", "6,820.00", 9, true), (330, "Uninsured discount adjustment", "(2,046.00)", 9, false),
                   (380, "Balance due", "4,874.00", 11, true)], startY: y + 8)
    p.watermark()
}
_ = renderPNG(summaryPDF, "summary-selfpay")
print("wrote samples to \(out.path)")
