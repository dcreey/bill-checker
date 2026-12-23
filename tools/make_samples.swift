// Makes the synthetic sample bills in samples/: PDFs drawn with Core Graphics, PNG renders, and "phone photo" JPEGs
// (tilted, shaded, blurred, grainy). Every person, account and amount is made up. Each page says SAMPLE.
// Allegheny Valley Hospital is a real hospital, used so the price comparison has real published prices to compare
// against; the bill itself is fictional and marked as such on every page. The other providers and the insurer are invented.
//
// Usage: swift tools/make_samples.swift   (from the repo root; macOS only)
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
        let attr = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
        let line = CTLineCreateWithAttributedString(attr)
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        ctx.textPosition = CGPoint(x: right ? x - CGFloat(width) : x, y: H - yFromTop)
        CTLineDraw(line, ctx)
    }
    func rule(_ y: CGFloat, from x0: CGFloat = 36, to x1: CGFloat = W - 36, width: CGFloat = 0.6) {
        ctx.setStrokeColor(gray: 0.3, alpha: 1); ctx.setLineWidth(width)
        ctx.move(to: CGPoint(x: x0, y: H - y)); ctx.addLine(to: CGPoint(x: x1, y: H - y)); ctx.strokePath()
    }
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, fill: CGFloat = 0.93) {
        ctx.setFillColor(gray: fill, alpha: 1); ctx.fill(CGRect(x: x, y: H - y - h, width: w, height: h))
    }
    func watermark() {
        ctx.saveGState()
        ctx.translateBy(x: W / 2, y: H / 2); ctx.rotate(by: .pi / 5)
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 70, nil)
        let attr = NSAttributedString(string: "SAMPLE - NOT A REAL BILL", attributes: [.font: font, .foregroundColor: CGColor(red: 0.85, green: 0.2, blue: 0.2, alpha: 0.10)])
        let line = CTLineCreateWithAttributedString(attr)
        let w = CTLineGetTypographicBounds(line, nil, nil, nil)
        ctx.textPosition = CGPoint(x: -CGFloat(w) / 2, y: -20)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
        text("SYNTHETIC SAMPLE FOR TESTING - every name, account and amount is made up.", W / 2 - 170, H - 20, size: 7, color: CGColor(gray: 0.4, alpha: 1))
    }
}

func makePDF(_ name: String, draw: (Page) -> Void) -> URL {
    let url = out.appendingPathComponent("\(name).pdf")
    var box = CGRect(x: 0, y: 0, width: W, height: H)
    let ctx = CGContext(url as CFURL, mediaBox: &box, [kCGPDFContextCreator: "Bill Checker sample generator", kCGPDFContextTitle: "\(name) (synthetic sample)"] as CFDictionary)!
    ctx.beginPDFPage(nil)
    draw(Page(ctx: ctx))
    ctx.endPDFPage()
    ctx.closePDF()
    return url
}

func renderPNG(_ pdf: URL, _ name: String, scale: CGFloat = 2.5) -> CGImage {
    let doc = CGPDFDocument(pdf as CFURL)!
    let page = doc.page(at: 1)!
    let w = Int(W * scale), h = Int(H * scale)
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(.white); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.scaleBy(x: scale, y: scale); ctx.drawPDFPage(page)
    let img = ctx.makeImage()!
    write(img, out.appendingPathComponent("\(name).png"), type: .png)
    return img
}

enum Kind { case png, jpeg }
func write(_ img: CGImage, _ url: URL, type: Kind) {
    let rep = NSBitmapImageRep(cgImage: img)
    let data = type == .png ? rep.representation(using: .png, properties: [:])! : rep.representation(using: .jpeg, properties: [.compressionFactor: 0.72])!
    try! data.write(to: url)
}

/// A phone photo of the page: on a desk, a little tilted and in perspective, uneven light, soft focus, grain.
func photo(_ img: CGImage, _ name: String, angle: Double = 2.2) {
    let ci = CIContext()
    var p = CIImage(cgImage: img)
    let ext = p.extent
    // Perspective: top edge a bit narrower than the bottom (the phone was held at a slight angle).
    let persp = CIFilter(name: "CIPerspectiveTransform")!
    persp.setValue(p, forKey: kCIInputImageKey)
    persp.setValue(CIVector(x: ext.width * 0.03, y: ext.height * 0.985), forKey: "inputTopLeft")
    persp.setValue(CIVector(x: ext.width * 0.965, y: ext.height * 0.99), forKey: "inputTopRight")
    persp.setValue(CIVector(x: 0, y: 0), forKey: "inputBottomLeft")
    persp.setValue(CIVector(x: ext.width, y: ext.height * 0.005), forKey: "inputBottomRight")
    p = persp.outputImage!
    p = p.transformed(by: CGAffineTransform(rotationAngle: angle * .pi / 180))
    // Soft focus.
    p = p.applyingGaussianBlur(sigma: 1.1)
    // Warm paper tone and a shadow across one corner.
    p = p.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0.97, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0.94, z: 0, w: 0),
                                                       "inputBVector": CIVector(x: 0, y: 0, z: 0.86, w: 0)])
    let shade = CIFilter(name: "CIRadialGradient", parameters: ["inputCenter": CIVector(x: p.extent.midX * 0.6, y: p.extent.midY * 1.2), "inputRadius0": p.extent.width * 0.35,
                                                               "inputRadius1": p.extent.width * 1.0, "inputColor0": CIColor(red: 1, green: 1, blue: 1),
                                                               "inputColor1": CIColor(red: 0.62, green: 0.62, blue: 0.62)])!.outputImage!.cropped(to: p.extent)
    p = p.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: shade])
    // Grain.
    let noise = CIFilter(name: "CIRandomGenerator")!.outputImage!.cropped(to: p.extent)
        .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0.08, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0.08, y: 0, z: 0, w: 0),
                                                      "inputBVector": CIVector(x: 0.08, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                                                      "inputBiasVector": CIVector(x: -0.04, y: -0.04, z: -0.04, w: 0)])
    p = noise.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: p])
    // A dark desk behind the page.
    let desk = CIImage(color: CIColor(red: 0.23, green: 0.2, blue: 0.17)).cropped(to: p.extent.insetBy(dx: -60, dy: -60))
    p = p.composited(over: desk)
    let cg = ci.createCGImage(p, from: p.extent.integral)!
    write(cg, out.appendingPathComponent("\(name).jpg"), type: .jpeg)
}

// MARK: 1. Hospital itemized statement (UB-04 style lines), emergency visit, with planted problems

typealias Row = (date: String, rev: String, code: String, desc: String, qty: String, unit: String, total: String)
let erRows: [Row] = [
    ("03/14/26", "0450", "99285", "EMERGENCY DEPT VISIT LEVEL 5", "1", "4,250.00", "4,250.00"),   // above the hospital's published list price
    ("03/14/26", "0300", "36415", "VENIPUNCTURE ROUTINE", "1", "74.00", "74.00"),
    ("03/14/26", "0300", "85025", "CBC WITH AUTO DIFF", "1", "43.50", "43.50"),
    ("03/14/26", "0300", "85025", "CBC WITH AUTO DIFF", "1", "43.50", "43.50"),                    // duplicate
    ("03/14/26", "0301", "80053", "METABOLIC PANEL COMPREHENSIVE", "1", "59.00", "59.00"),
    ("03/14/26", "0301", "82947", "GLUCOSE BLOOD QUANT", "1", "22.00", "22.00"),                   // part of the panel above
    ("03/14/26", "0350", "70450", "CT HEAD/BRAIN W/O CONTRAST", "1", "1,388.00", "1,388.00"),
    ("03/14/26", "0730", "93005", "ECG TRACING ONLY", "1", "214.00", "214.00"),
    ("03/14/26", "0260", "96374", "IV PUSH SINGLE/INITIAL DRUG", "1", "759.00", "759.00"),
    ("03/14/26", "0636", "J2405", "ONDANSETRON HCL INJ 1 MG", "4", "2.10", "8.40"),
    ("03/14/26", "0636", "J1100", "DEXAMETHASONE SOD PHOS 1 MG", "10", "6.12", "65.20"),           // 10 x 6.12 = 61.20
    ("03/14/26", "0258", "J7030", "NORMAL SALINE 1000 CC", "1", "1.53", "1.53"),
    ("03/14/26", "0270", "", "MISC MED/SURG SUPPLIES", "1", "145.00", "145.00")                    // vague
]
let erTotal = "7,073.13", erIns = "2,912.40", erAdj = "3,104.73", erBal = "1,056.00"

let erPDF = makePDF("er-itemized") { p in
    p.text("ALLEGHENY VALLEY HOSPITAL", 36, 48, size: 15, bold: true)
    p.text("1301 Carlisle St", 36, 64)
    p.text("Natrona Heights, PA 15065", 36, 76)
    p.text("ITEMIZED STATEMENT", W - 36, 48, size: 13, bold: true, right: true)
    p.text("Statement date: 04/02/2026", W - 36, 64, right: true)
    p.text("Account number: 88812345", W - 36, 76, right: true)
    p.box(36, 92, W - 72, 52)
    p.text("Patient: Jane Q. Sample", 44, 106)
    p.text("Dates of service: 03/14/2026 - 03/14/2026", 44, 120)
    p.text("Type of bill: 0131", 44, 134)
    p.text("Insurance: Keystone Mutual Health Plan", 320, 106)
    p.text("Guarantor: Jane Q. Sample", 320, 120)
    let cols: [CGFloat] = [36, 88, 124, 168, 420, 490, W - 36]
    p.text("Date", cols[0], 166, bold: true); p.text("Rev", cols[1], 166, bold: true); p.text("Code", cols[2], 166, bold: true)
    p.text("Description", cols[3], 166, bold: true); p.text("Qty", cols[4] + 14, 166, bold: true, right: true)
    p.text("Unit price", cols[5] + 20, 166, bold: true, right: true); p.text("Amount", cols[6], 166, bold: true, right: true)
    p.rule(172)
    var y: CGFloat = 188
    for r in erRows {
        p.text(r.date, cols[0], y); p.text(r.rev, cols[1], y); p.text(r.code, cols[2], y); p.text(r.desc, cols[3], y)
        p.text(r.qty, cols[4] + 14, y, right: true); p.text(r.unit, cols[5] + 20, y, right: true); p.text(r.total, cols[6], y, right: true)
        y += 17
    }
    p.rule(y - 6)
    y += 8
    p.text("Total charges", 360, y, bold: true); p.text(erTotal, W - 36, y, bold: true, right: true); y += 16
    p.text("Insurance payment 04/01/26", 360, y); p.text("(\(erIns))", W - 36, y, right: true); y += 16
    p.text("Contractual adjustment", 360, y); p.text("(\(erAdj))", W - 36, y, right: true); y += 16
    p.rule(y - 6, from: 360)
    y += 6
    p.text("Balance due", 360, y, size: 11, bold: true); p.text(erBal, W - 36, y, size: 11, bold: true, right: true)
    p.text("Questions about this bill? Call 412-555-0100 (fictional sample number).", 36, H - 60, size: 8)
    p.watermark()
}
let erImg = renderPNG(erPDF, "er-itemized")
photo(erImg, "er-itemized-photo")

// MARK: 2. Clinic bill (professional, CMS-1500 style): clean, no planted problems

let clinicPDF = makePDF("clinic-professional") { p in
    p.text("Riverbend Family Medicine", 36, 48, size: 15, bold: true)
    p.text("220 Orchard Lane, Suite 4", 36, 64)
    p.text("Millbrook, OH 44999", 36, 76)
    p.text("PATIENT STATEMENT", W - 36, 48, size: 13, bold: true, right: true)
    p.text("Statement date: 05/10/2026", W - 36, 64, right: true)
    p.text("Account #: RF-20417", W - 36, 76, right: true)
    p.text("Patient: Sam R. Example", 36, 104)
    p.text("Provider: Dana Placeholder, MD", 36, 118)
    let x: [CGFloat] = [36, 96, 150, 440, 500, W - 36]
    p.text("Date", x[0], 146, bold: true); p.text("CPT/HCPCS", x[1], 146, bold: true); p.text("Description", x[2], 146, bold: true)
    p.text("Units", x[3] + 20, 146, bold: true, right: true); p.text("Charge", x[4] + 30, 146, bold: true, right: true); p.text("Total", x[5], 146, bold: true, right: true)
    p.rule(152)
    let rows: [(String, String, String, String, String, String)] = [
        ("04/28/26", "99214", "Office visit, established patient", "1", "245.00", "245.00"),
        ("04/28/26", "85025", "Blood count with differential", "1", "38.00", "38.00"),
        ("04/28/26", "36415", "Blood draw", "1", "18.00", "18.00"),
        ("04/28/26", "90686", "Flu vaccine", "1", "42.00", "42.00"),
        ("04/28/26", "90471", "Vaccine administration", "1", "29.00", "29.00")
    ]
    var y: CGFloat = 168
    for r in rows {
        p.text(r.0, x[0], y); p.text(r.1, x[1], y); p.text(r.2, x[2], y); p.text(r.3, x[3] + 20, y, right: true)
        p.text(r.4, x[4] + 30, y, right: true); p.text(r.5, x[5], y, right: true); y += 17
    }
    p.rule(y - 6); y += 8
    p.text("Total charges", 380, y, bold: true); p.text("372.00", W - 36, y, bold: true, right: true); y += 16
    p.text("Insurance paid", 380, y); p.text("(201.60)", W - 36, y, right: true); y += 16
    p.text("Adjustments", 380, y); p.text("(130.40)", W - 36, y, right: true); y += 16
    p.text("Amount you owe", 380, y, size: 11, bold: true); p.text("40.00", W - 36, y, size: 11, bold: true, right: true)
    p.watermark()
}
_ = renderPNG(clinicPDF, "clinic-professional")

// MARK: 3. Insurer's explanation of benefits: out-of-network emergency doctor, balance billed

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
    for (i, h) in heads.enumerated() { if i < 2 { p.text(h, x[i], 162, size: 8, bold: true) } else { p.text(h, x[i] + 40 > W - 36 ? W - 36 : x[i] + 40, 162, size: 8, bold: true, right: true) } }
    let rows = [["03/14/26", "99285", "1,450.00", "610.00", "488.00", "0.00", "0.00", "122.00", "962.00"],
                ["03/14/26", "93010", "95.00", "22.40", "17.92", "0.00", "0.00", "4.48", "77.08"]]
    var y: CGFloat = 186
    for r in rows {
        for (i, v) in r.enumerated() { if i < 2 { p.text(v, x[i], y) } else { p.text(v, x[i] + 40 > W - 36 ? W - 36 : x[i] + 40, y, right: true) } }
        y += 17
    }
    p.rule(y - 6)
    y += 10
    p.text("Notes: The provider is not in your network. You may be billed the difference between the billed and allowed amounts.", 36, y, size: 8)
    p.watermark()
}
let eobImg = renderPNG(eobPDF, "eob-out-of-network")
photo(eobImg, "eob-out-of-network-photo", angle: -1.6)

// MARK: 4. Summary statement, self-pay: no codes, and a balance that doesn't add up

let summaryPDF = makePDF("summary-selfpay") { p in
    p.text("Lakeside Regional Medical Center", 36, 48, size: 15, bold: true)
    p.text("900 Harbor Road", 36, 64)
    p.text("Port Fiction, MI 49999", 36, 76)
    p.text("STATEMENT", W - 36, 48, size: 13, bold: true, right: true)
    p.text("Statement date: 06/01/2026", W - 36, 64, right: true)
    p.text("Account number: LRM-552901", W - 36, 76, right: true)
    p.text("Patient: Alex P. Testcase    Financial class: Self-pay", 36, 104)
    p.text("Dates of service: 05/02/2026", 36, 118)
    p.text("Date", 36, 146, bold: true); p.text("Description", 110, 146, bold: true); p.text("Amount", W - 36, 146, bold: true, right: true)
    p.rule(152)
    let rows = [("05/02/26", "Emergency room services", "3,940.00"), ("05/02/26", "Laboratory", "1,210.00"), ("05/02/26", "Radiology", "1,180.00"),
                ("05/02/26", "Pharmacy", "310.00"), ("05/02/26", "Medical supplies", "180.00")]
    var y: CGFloat = 168
    for r in rows { p.text(r.0, 36, y); p.text(r.1, 110, y); p.text(r.2, W - 36, y, right: true); y += 17 }
    p.rule(y - 6); y += 8
    p.text("Total charges", 380, y, bold: true); p.text("6,820.00", W - 36, y, bold: true, right: true); y += 16
    p.text("Uninsured discount adjustment", 330, y); p.text("(2,046.00)", W - 36, y, right: true); y += 16
    p.text("Balance due", 380, y, size: 11, bold: true); p.text("4,874.00", W - 36, y, size: 11, bold: true, right: true)  // should be 4,774.00
    p.watermark()
}
_ = renderPNG(summaryPDF, "summary-selfpay")
print("wrote samples to \(out.path)")
