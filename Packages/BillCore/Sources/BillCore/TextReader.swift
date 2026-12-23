import Foundation
import CoreGraphics
#if canImport(Vision)
import Vision
#endif
#if canImport(PDFKit)
import PDFKit
#endif
#if canImport(ImageIO)
import ImageIO
#endif

/// A piece of text and where it sits on the page, in normalized coordinates (0...1, origin top-left).
public struct TextFragment: Sendable, Hashable {
    public var text: String
    public var x: Double, y: Double, width: Double, height: Double
    /// How much the text's baseline drops per unit of width (top-left coordinates): a tilted photo has a nonzero slope.
    public var slope: Double
    public init(text: String, x: Double, y: Double, width: Double, height: Double, slope: Double = 0) {
        self.text = text; self.x = x; self.y = y; self.width = width; self.height = height; self.slope = slope
    }
    var midY: Double { y + height / 2 }
    var midX: Double { x + width / 2 }
}

/// Reads text from a photo or a PDF on the device. Nothing is uploaded: Vision runs on the phone, PDFKit reads the file.
public enum TextReader {

    /// Groups fragments into printed rows (by vertical position), each row's fragments left to right.
    public static func rows(from fragments: [TextFragment]) -> [String] {
        let kept = fragments.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !kept.isEmpty else { return [] }
        // A tilted photo: straighten the rows using the median slope of the wider pieces of text.
        let slopes = kept.filter { $0.width > 0.08 }.map(\.slope).sorted()
        let skew = slopes.isEmpty ? 0 : slopes[slopes.count / 2]
        func level(_ f: TextFragment) -> Double { f.midY - skew * (f.midX - 0.5) }
        let sorted = kept.sorted { level($0) < level($1) }
        let heights = sorted.map(\.height).sorted()
        let typical = heights[heights.count / 2]
        var rows: [[TextFragment]] = []
        for f in sorted {
            // Same row when the (straightened) vertical centers are within half a line of the row's average.
            if var last = rows.last {
                let center = last.map(level).reduce(0, +) / Double(last.count)
                if abs(level(f) - center) < typical * 0.55 {
                    last.append(f); rows[rows.count - 1] = last; continue
                }
            }
            rows.append([f])
        }
        return rows.map { row in row.sorted { $0.x < $1.x }.map { $0.text.trimmingCharacters(in: .whitespaces) }.joined(separator: "  ") }
    }

    #if canImport(Vision)
    /// Vision's accurate text recognition on one image. Runs on the device.
    public static func recognize(cgImage: CGImage, languages: [String] = ["en-US", "es-US"]) throws -> [TextFragment] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false   // codes and amounts aren't words; correction "fixes" them
        request.recognitionLanguages = languages
        request.minimumTextHeight = 0.008
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])
        return (request.results ?? []).compactMap { obs in
            guard let top = obs.topCandidates(1).first else { return nil }
            let b = obs.boundingBox  // origin bottom-left
            let dx = obs.bottomRight.x - obs.bottomLeft.x
            let slope = dx > 0.001 ? -(obs.bottomRight.y - obs.bottomLeft.y) / dx : 0
            // For tilted text the axis-aligned box is taller than the text; use the side of the quadrilateral.
            let h = hypot(obs.topLeft.x - obs.bottomLeft.x, obs.topLeft.y - obs.bottomLeft.y)
            return TextFragment(text: top.string, x: b.minX, y: 1 - b.midY - h / 2, width: b.width, height: h, slope: slope)
        }
    }

    public static func rows(imageAt url: URL) throws -> [String] {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw ReadError.unreadable
        }
        return rows(from: try recognize(cgImage: img))
    }
    #endif

    public enum ReadError: Error { case unreadable, empty }

    #if canImport(PDFKit)
    /// A PDF: its own text when it has some (exact, with positions); otherwise each page is rendered and read with Vision.
    public static func rows(pdfAt url: URL) throws -> [String] {
        guard let doc = PDFDocument(url: url) else { throw ReadError.unreadable }
        var out: [String] = []
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            let box = page.bounds(for: .mediaBox)
            var frags: [TextFragment] = []
            if let sel = page.selection(for: box) {
                for line in sel.selectionsByLine() {
                    guard let s = line.string, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                    let b = line.bounds(for: page)
                    frags.append(TextFragment(text: s, x: (b.minX - box.minX) / box.width, y: 1 - (b.maxY - box.minY) / box.height,
                                              width: b.width / box.width, height: b.height / box.height))
                }
            }
            if frags.count >= 3 {
                out += rows(from: frags)
            } else {
                #if canImport(Vision)
                if let img = render(page: page, scale: 3) { out += rows(from: try recognize(cgImage: img)) }
                #endif
            }
        }
        if out.isEmpty { throw ReadError.empty }
        return out
    }

    static func render(page: PDFPage, scale: CGFloat) -> CGImage? {
        let box = page.bounds(for: .mediaBox)
        let w = Int(box.width * scale), h = Int(box.height * scale)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: scale, y: scale)
        page.draw(with: .mediaBox, to: ctx)
        return ctx.makeImage()
    }
    #endif

    /// Photo or PDF, by extension.
    public static func rows(fileAt url: URL) throws -> [String] {
        #if canImport(PDFKit)
        if url.pathExtension.lowercased() == "pdf" { return try rows(pdfAt: url) }
        #endif
        #if canImport(Vision)
        return try rows(imageAt: url)
        #else
        throw ReadError.unreadable
        #endif
    }
}
