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

public struct TextFragment: Sendable, Hashable {
    public var text: String
    public var x, y, width, height, slope: Double
    public init(text: String, x: Double, y: Double, width: Double, height: Double, slope: Double = 0) {
        self.text = text; self.x = x; self.y = y; self.width = width; self.height = height; self.slope = slope
    }
    var midY: Double { y + height / 2 }
    var midX: Double { x + width / 2 }
}

public enum TextReader {
    public enum ReadError: Error { case unreadable, empty }

    public static func rows(from fragments: [TextFragment]) -> [String] {
        let kept = fragments.filter { $0.text.nonEmpty != nil }
        guard !kept.isEmpty else { return [] }
        // Straighten tilted photos using the median slope of wider text fragments.
        let slopes = kept.filter { $0.width > 0.08 }.map(\.slope).sorted()
        let skew = slopes.isEmpty ? 0 : slopes[slopes.count / 2]
        func level(_ f: TextFragment) -> Double { f.midY - skew * (f.midX - 0.5) }
        let sorted = kept.sorted { level($0) < level($1) }
        let heights = sorted.map(\.height).sorted(), typical = heights[heights.count / 2]
        var rows: [[TextFragment]] = []
        for f in sorted {
            if var last = rows.last, abs(level(f) - last.map(level).reduce(0, +) / Double(last.count)) < typical * 0.55 {
                last.append(f); rows[rows.count - 1] = last
            } else {
                rows.append([f])
            }
        }
        return rows.map { $0.sorted { $0.x < $1.x }.map { $0.text.trimmingCharacters(in: .whitespaces) }.joined(separator: "  ") }
    }

    #if canImport(Vision)
    public static func recognize(cgImage: CGImage, orientation: CGImagePropertyOrientation = .up, languages: [String] = ["en-US", "es-US"]) throws -> [TextFragment] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false // codes and amounts aren't words; correction mangles them
        request.recognitionLanguages = languages
        request.minimumTextHeight = 0.008
        try VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:]).perform([request])
        return (request.results ?? []).compactMap { obs in
            guard let top = obs.topCandidates(1).first else { return nil }
            let b = obs.boundingBox, dx = obs.bottomRight.x - obs.bottomLeft.x
            let slope = dx > 0.001 ? -(obs.bottomRight.y - obs.bottomLeft.y) / dx : 0
            // Tilted bounding boxes are taller than the text; use the quad edge height instead.
            let h = hypot(obs.topLeft.x - obs.bottomLeft.x, obs.topLeft.y - obs.bottomLeft.y)
            return TextFragment(text: top.string, x: b.minX, y: 1 - b.midY - h / 2, width: b.width, height: h, slope: slope)
        }
    }

    static func rows(fromImageSource src: CGImageSource) throws -> [String] {
        guard let img = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldAllowFloat: false] as CFDictionary) else { throw ReadError.unreadable }
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        let orientation = (props?[kCGImagePropertyOrientation] as? UInt32).flatMap(CGImagePropertyOrientation.init(rawValue:)) ?? .up
        return rows(from: try recognize(cgImage: img, orientation: orientation))
    }

    public static func rows(imageAt url: URL) throws -> [String] {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw ReadError.unreadable }
        return try rows(fromImageSource: src)
    }

    public static func rows(imageData data: Data) throws -> [String] {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { throw ReadError.unreadable }
        return try rows(fromImageSource: src)
    }
    #endif

    #if canImport(PDFKit)
    public static func rows(pdfAt url: URL) throws -> [String] {
        guard let doc = PDFDocument(url: url) else { throw ReadError.unreadable }
        var out: [String] = []
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            let box = page.bounds(for: .mediaBox)
            guard box.width > 0, box.height > 0 else { continue }
            let frags = (page.selection(for: box)?.selectionsByLine() ?? []).compactMap { line -> TextFragment? in
                guard let s = line.string, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                let b = line.bounds(for: page)
                return TextFragment(text: s, x: (b.minX - box.minX) / box.width, y: 1 - (b.maxY - box.minY) / box.height, width: b.width / box.width, height: b.height / box.height)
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
        let box = page.bounds(for: .mediaBox), w = Int(box.width * scale), h = Int(box.height * scale)
        guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: scale, y: scale)
        page.draw(with: .mediaBox, to: ctx)
        return ctx.makeImage()
    }
    #endif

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
