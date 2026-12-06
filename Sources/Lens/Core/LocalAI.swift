import Foundation
import FoundationModels
import LensCore

/// On-device Apple Foundation Models (`FoundationModels.framework`, macOS 26+) for fast (<1 s warm),
/// 100% offline plain-text spelling & grammar fixes — zero cloud calls, zero Markdown formatting changes.
/// Automatically falls back to `mdgen polish` when Apple Intelligence is unavailable or disabled.
@MainActor
enum LocalAI {
    enum Status: Sendable, Equatable {
        case available
        case disabledByConfig
        case unavailable(String)

        var isUsable: Bool { self == .available }

        var summary: String {
            switch self {
            case .available:
                return "available (on-device Apple Intelligence enabled)"
            case .disabledByConfig:
                return "disabled (apple_ai = false in settings.toml)"
            case .unavailable(let reason):
                return "unavailable (\(reason)) — falling back to mdgen polish"
            }
        }
    }

    private static let emailGrammarInstructions = """
    Fix spelling, grammar, punctuation, and broken light Markdown syntax ONLY.
    Light Markdown fixes allowed ONLY when the user already started writing Markdown:
    - Fix mismatched or broken inline code backticks (e.g. `cmd' or ``cmd` -> `cmd`).
    - Fix mismatched bold markers (e.g. **word* -> **word**) or malformed Markdown links (e.g. [text](url -> [text](url)).
    - Keep existing blockquotes (> ...), lists, links, and inline code intact.
    Never add new Markdown (no new headings, bold, lists, or code blocks) to plain text.
    Keep the exact wording, tone, length, and every line break unchanged.
    Output ONLY the corrected text, with no commentary.
    """

    private static let webexGrammarInstructions = """
    Fix spelling, grammar, punctuation, and broken light Markdown syntax ONLY.
    Fix mismatched inline code backticks (`cmd' -> `cmd`), broken bold (**word* -> **word**), or unclosed Markdown links ([text](url -> [text](url)).
    Keep existing Webex Markdown, wording, tone, length, and every line break unchanged.
    Never add new Markdown to plain text. Output ONLY the corrected text, with no commentary.
    """

    private static var lastPrewarm: Date?

    static func status(config: Config) -> Status {
        if ProcessInfo.processInfo.environment["LENS_DISABLE_APPLE_AI"] == "1" || !config.appleAI {
            return .disabledByConfig
        }
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case .unavailable(let reason):
            switch reason {
            case .appleIntelligenceNotEnabled:
                return .unavailable("Apple Intelligence is turned off in System Settings")
            case .deviceNotEligible:
                return .unavailable("Mac is not eligible for Apple Intelligence")
            case .modelNotReady:
                return .unavailable("on-device model is still downloading")
            @unknown default:
                return .unavailable("system model unavailable")
            }
        }
    }

    /// Prewarms the on-device session when a compose field is focused (at most once per 3 minutes) so the first fix is warm (~0.7 s).
    static func prewarmIfAvailable(config: Config) {
        guard status(config: config).isUsable else { return }
        if let last = lastPrewarm, Date().timeIntervalSince(last) < 180 { return }
        lastPrewarm = Date()
        let session = LanguageModelSession(instructions: emailGrammarInstructions)
        session.prewarm()
        Log.info("localai", "prewarmed on-device FoundationModels session")
    }

    /// Fixes spelling, grammar, and punctuation on-device using deterministic greedy decoding.
    /// Returns nil if unavailable, cancelled, or output fails sanity guards (caller falls back to `mdgen polish`).
    static func fixGrammar(_ text: String, webex: Bool, config: Config) async -> String? {
        guard status(config: config).isUsable else { return nil }
        let instructions = webex ? webexGrammarInstructions : emailGrammarInstructions
        let started = Date()
        let chunks = chunkText(text, maxChars: 2200)
        var outChunks: [String] = []
        let options = GenerationOptions(sampling: .greedy)
        for chunk in chunks {
            if Task.isCancelled { return nil }
            let session = LanguageModelSession(instructions: instructions)
            do {
                let response = try await session.respond(to: chunk, options: options)
                let cleaned = response.content.trimmingCharacters(in: CharacterSet.newlines)
                guard isSaneGrammarOutput(original: chunk, revised: cleaned, allowMarkdown: webex) else {
                    Log.error("localai", "output failed sanity guard (\(chunk.count) → \(cleaned.count) chars); falling back")
                    return nil
                }
                outChunks.append(cleaned)
            } catch {
                Log.error("localai", "on-device grammar failed: \(error.localizedDescription)")
                return nil
            }
        }
        let result = outChunks.joined(separator: "\n\n")
        let secs = String(format: "%.2f", Date().timeIntervalSince(started))
        Log.info("localai", "on-device grammar completed in \(secs)s (\(text.count) → \(result.count) chars, \(chunks.count) chunk(s))")
        return result
    }

    /// Splits long drafts on paragraph breaks so every chunk stays well within the on-device ~4k token window.
    private static func chunkText(_ text: String, maxChars: Int) -> [String] {
        guard text.count > maxChars else { return [text] }
        let paragraphs = text.components(separatedBy: "\n\n")
        var chunks: [String] = []
        var current = ""
        for p in paragraphs {
            if current.isEmpty {
                current = p
            } else if current.count + 2 + p.count <= maxChars {
                current += "\n\n" + p
            } else {
                chunks.append(current)
                current = p
            }
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }

    /// Rejects hallucinated chatter, empty outputs, or unwanted Markdown invented on purely plain text.
    private static func isSaneGrammarOutput(original: String, revised: String, allowMarkdown: Bool) -> Bool {
        guard !revised.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if original.count >= 20 {
            let ratio = Double(revised.count) / Double(original.count)
            if ratio < 0.6 || ratio > 1.4 { return false }
        }
        let hadMarkdownChars = original.contains { "`*#[>".contains($0) }
        if !allowMarkdown && !hadMarkdownChars && MarkdownDetect.isMarkdown(revised) {
            return false
        }
        return true
    }
}
