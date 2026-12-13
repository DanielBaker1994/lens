import Foundation
import FoundationModels
import LensCore

/// On-device Apple Foundation Models (`FoundationModels.framework`, macOS 26+) for fast,
/// 100% offline spelling & grammar fixes with optional light broken-Markdown cleanup.
/// Retains a prewarmed `LanguageModelSession` in memory so the first call avoids cold KV-cache prefill.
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
                return "unavailable (\(reason))"
            }
        }
    }

    // Compact, direct instructions keep prompt tokens small for faster on-device prefill & decode.
    /// Apple FM's prompt for email / chat text; Grammar fast… shows it under ⌘P when the engine is Apple FM.
    static let emailGrammarInstructions = """
    Fix spelling, grammar, and punctuation only. \
    Never change names, @mentions, email addresses, links, file paths, code, Markdown, or technical names \
    (camelCase, PascalCase, snake_case, kebab-case, service or class names). \
    If the input already has broken Markdown (`code', **bold*, [text](url), fix the broken syntax; never add new Markdown to plain text. \
    Keep wording, tone, and every line break unchanged. Output ONLY the corrected text.
    """

    private static let webexGrammarInstructions = """
    Fix spelling, grammar, punctuation, and broken Webex Markdown (`code', **bold*, [text](url) only. \
    Never change names, @mentions, email addresses, links, file paths, code, or technical names \
    (camelCase, PascalCase, snake_case, kebab-case, service or class names). \
    Keep existing Markdown, wording, tone, and every line break unchanged. Output ONLY the corrected text.
    """

    private static var warmEmailSession: LanguageModelSession?
    private static var warmWebexSession: LanguageModelSession?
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

    /// Retains and prewarms an on-device session when a compose field is focused so the first fix runs warm.
    static func prewarmIfAvailable(config: Config, webex: Bool = false) {
        guard status(config: config).isUsable else { return }
        if webex {
            if warmWebexSession != nil, let last = lastPrewarm, Date().timeIntervalSince(last) < 180 { return }
            let s = LanguageModelSession(instructions: webexGrammarInstructions)
            s.prewarm()
            warmWebexSession = s
        } else {
            if warmEmailSession != nil, let last = lastPrewarm, Date().timeIntervalSince(last) < 180 { return }
            let s = LanguageModelSession(instructions: emailGrammarInstructions)
            s.prewarm()
            warmEmailSession = s
        }
        lastPrewarm = Date()
        Log.info("localai", "prewarmed & retained on-device FoundationModels session (\(webex ? "webex" : "email"))")
    }

    private static func takeSession(webex: Bool) -> LanguageModelSession {
        if webex, let warm = warmWebexSession {
            warmWebexSession = nil
            return warm
        }
        if !webex, let warm = warmEmailSession {
            warmEmailSession = nil
            return warm
        }
        return LanguageModelSession(instructions: webex ? webexGrammarInstructions : emailGrammarInstructions)
    }

    private static func replenishWarmSession(webex: Bool, config: Config) {
        guard status(config: config).isUsable else { return }
        let s = LanguageModelSession(instructions: webex ? webexGrammarInstructions : emailGrammarInstructions)
        s.prewarm()
        if webex { warmWebexSession = s } else { warmEmailSession = s }
        lastPrewarm = Date()
    }

    /// Fixes spelling, grammar, and punctuation on-device using deterministic greedy decoding.
    /// Returns the revised text or a human-readable failure reason.
    static func fixGrammar(_ text: String, webex: Bool, config: Config) async -> Result<String, LocalAIError> {
        let st = status(config: config)
        guard st.isUsable else { return .failure(.unavailable(st.summary)) }
        let started = Date()
        let chunks = chunkText(text, maxChars: 2200)
        var outChunks: [String] = []
        let options = GenerationOptions(sampling: .greedy)
        for chunk in chunks {
            if Task.isCancelled { return .failure(.cancelled) }
            let session = takeSession(webex: webex)
            do {
                let response = try await session.respond(to: chunk, options: options)
                let cleaned = response.content.trimmingCharacters(in: CharacterSet.newlines)
                guard isSaneGrammarOutput(original: chunk, revised: cleaned, allowMarkdown: webex) else {
                    Log.error("localai", "output failed sanity guard (\(chunk.count) → \(cleaned.count) chars)")
                    replenishWarmSession(webex: webex, config: config)
                    return .failure(.invalidOutput)
                }
                outChunks.append(cleaned)
            } catch {
                Log.error("localai", "on-device grammar failed: \(error.localizedDescription)")
                replenishWarmSession(webex: webex, config: config)
                return .failure(.runtime(error.localizedDescription))
            }
        }
        replenishWarmSession(webex: webex, config: config)
        let result = outChunks.joined(separator: "\n\n")
        let secs = String(format: "%.2f", Date().timeIntervalSince(started))
        Log.info("localai", "on-device grammar completed in \(secs)s (\(text.count) → \(result.count) chars, \(chunks.count) chunk(s))")
        return .success(result)
    }

    enum LocalAIError: Error, Sendable {
        case unavailable(String)
        case cancelled
        case invalidOutput
        case runtime(String)

        var message: String {
            switch self {
            case .unavailable(let s): return "Apple Foundation Models \(s)."
            case .cancelled: return ""
            case .invalidOutput: return "Apple Foundation Models returned unexpected output; try Haiku instead."
            case .runtime(let s): return "Apple Foundation Models failed: \(s)"
            }
        }
    }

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
