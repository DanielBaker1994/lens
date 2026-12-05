import CoreGraphics
import Foundation
import ScreenCaptureKit
import Vision

/// Text near the mouse from the pixels, for apps whose Accessibility hides it (WebEx, Citrix, canvases).
/// Captures a 1200×120 pt strip around the point (kept on its display) and returns up to 3 recognised lines,
/// nearest first; lines cut by the strip edge are dropped (a clipped path is a wrong path).
/// Usage: `let text = try await OCR.linesNear(ContextCapture.mousePoint())`
enum OCR {
    static let size = CGSize(width: 1200, height: 120)

    static func linesNear(_ point: CGPoint) async throws -> String? {
        guard CGPreflightScreenCaptureAccess() else { throw OCRError.noPermission }
        var rect = CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height)
        var display: CGDirectDisplayID = 0
        var count: UInt32 = 0
        if CGGetDisplaysWithPoint(point, 1, &display, &count) == .success, count > 0 {
            let b = CGDisplayBounds(display)
            rect.origin.x = max(b.minX, min(rect.minX, b.maxX - rect.width))
            rect.origin.y = max(b.minY, min(rect.minY, b.maxY - rect.height))
            rect = rect.intersection(b)
        }
        // completion-handler form: some apps (Webex) block capture and macOS hands back no image and no error,
        // which the async form turns into a crash
        let captured: CGImage? = await withCheckedContinuation { cont in
            SCScreenshotManager.captureImage(in: rect) { img, _ in cont.resume(returning: img) }
        }
        guard let image = captured else { throw OCRError.blocked }
        var request = RecognizeTextRequest()
        request.recognitionLanguages = [Locale.Language(identifier: "en-US")]
        request.usesLanguageCorrection = false   // paths and ticket keys are not words
        let observations = try await request.perform(on: image)
        // point in Vision's normalised space (origin bottom-left)
        let px = (point.x - rect.minX) / rect.width
        let py = 1 - (point.y - rect.minY) / rect.height
        Log.info("ocr", "\(observations.count) lines in \(Int(rect.width))x\(Int(rect.height)) at \(Int(rect.minX)),\(Int(rect.minY))")
        let ranked = observations.compactMap { obs -> (CGFloat, String)? in
            guard let text = obs.topCandidates(1).first?.string, !text.isEmpty else { return nil }
            let b = obs.boundingBox.cgRect
            let contains = b.insetBy(dx: -0.002, dy: -0.01).contains(CGPoint(x: px, y: py))
            if !contains && (b.minX < 0.005 || b.maxX > 0.995 || b.minY < 0.02 || b.maxY > 0.98) { return nil }   // clipped by the strip edge
            let dx = px < b.minX ? b.minX - px : (px > b.maxX ? px - b.maxX : 0)
            let dy = py < b.minY ? b.minY - py : (py > b.maxY ? py - b.maxY : 0)
            // rows matter more than columns: weight vertical distance by the strip's aspect ratio
            return (dx + dy * (rect.height / rect.width) * 4, text)
        }.sorted { $0.0 < $1.0 }
        let lines = ranked.prefix(3).map(\.1)
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    enum OCRError: Error, CustomStringConvertible {
        case noPermission, blocked
        var description: String {
            switch self {
            case .noPermission: "Screen Recording not granted"
            case .blocked: "the app under the mouse blocks screen capture"
            }
        }
    }
}
