import AppKit
import LensCore

// Lens: app-aware popup. No arguments = the menu bar app.
//   Lens probe [--delay N] [--no-mouse] [--ocr] [--json]   what Lens sees in the app in front (uses the terminal's grants)
//   Lens items [--delay N]                                 the palette rows it would show there
//   Lens run ID [--entity VALUE] [--delay N] [--apply]     run one action there; --apply pastes a replace result back
//   Lens show                                              toggle the popup of the running app
//   Lens permissions                                       the running app asks for Accessibility / Screen Recording

let usage = """
Lens: app-aware popup (~/external/lens.toml). No arguments = the menu bar app.
  Lens probe [--delay N] [--no-mouse] [--ocr] [--json]
  Lens items [--delay N]
  Lens run ID [--entity VALUE] [--delay N] [--apply]
  Lens show
  Lens permissions                                       (the running app asks for what is missing)
"""

var args = Array(CommandLine.arguments.dropFirst())

@MainActor
func flag(_ name: String) -> Bool {
    guard let i = args.firstIndex(of: name) else { return false }
    args.remove(at: i)
    return true
}

@MainActor
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return v
}

@MainActor
func captureForCLI(ocr forceOCR: Bool, mouse: Bool) async -> AppContext {
    if let d = option("--delay").flatMap(Double.init) { try? await Task.sleep(for: .seconds(d)) }
    var ctx = ContextCapture.capture(mouse: mouse)
    if mouse { let p = ContextCapture.mousePoint(); ctx.notes.append("mouse at \(Int(p.x)),\(Int(p.y))") }
    if mouse && (forceOCR || (Config.load().ocr && ctx.entities.isEmpty)) {
        do {
            if let t = try await OCR.linesNear(ContextCapture.mousePoint()) {
                if forceOCR || !Entities.detect(t).isEmpty || ctx.underMouse == nil {
                    ctx.underMouse = t
                    ctx.underMouseSource = "ocr"
                }
            }
        } catch {
            ctx.notes.append("OCR: \(error)")
        }
        ctx.refreshEntities()
    }
    return ctx
}

func printJSON<T: Encodable>(_ v: T) {
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    if let d = try? enc.encode(v) { print(String(decoding: d, as: UTF8.self)) }
}

switch args.first {
case "probe":
    args.removeFirst()
    let json = flag("--json"), ocr = flag("--ocr"), noMouse = flag("--no-mouse")
    let ctx = await captureForCLI(ocr: ocr, mouse: !noMouse)
    if json { printJSON(ctx) } else {
        print(ctx.summary)
        print("  app       \(ctx.bundleID) pid \(ctx.pid)  ax=\(ctx.axTrusted) web=\(ctx.webAX ?? "-")")
        print("  window    \(ctx.windowTitle ?? "-")")
        print("  url       \(ctx.url ?? "-")")
        print("  focused   \(ctx.focusedRole ?? "-") editable=\(ctx.focusedEditable) chars=\(ctx.fieldLength.map(String.init) ?? "-")")
        print("  selection \(ctx.selection.map { AppContext.short($0.replacingOccurrences(of: "\n", with: "⏎"), 70) } ?? "-") (reliable=\(ctx.selectionReliable))")
        print("  mouse     [\(ctx.underMouseSource ?? "-")] \(ctx.underMouse.map { AppContext.short($0.replacingOccurrences(of: "\n", with: "⏎"), 70) } ?? "-")")
        print("  entities  \(ctx.entities.map { "\($0.kind.rawValue):\($0.value)" }.joined(separator: "  "))")
        for n in ctx.notes { print("  note      \(n)") }
    }
case "items":
    args.removeFirst()
    let ctx = await captureForCLI(ocr: false, mouse: true)
    print(ctx.summary)
    for item in ActionMatcher.items(Config.load().actions, for: ctx) {
        print("  \(String(format: "%2d", item.score))  \(item.action.id.padding(toLength: 22, withPad: " ", startingAt: 0)) \(item.title)")
    }
case "run":
    args.removeFirst()
    let apply = flag("--apply")
    let entity = option("--entity")
    guard let id = args.first else { print(usage); exit(2) }
    let config = Config.load()
    let ctx = await captureForCLI(ocr: false, mouse: true)
    let items = ActionMatcher.items(config.actions, for: ctx).filter { $0.action.id == id }
    guard let item = items.first(where: { entity == nil || $0.entity?.value == entity }) ?? items.first else {
        print("no action '\(id)' fits here: \(ctx.summary)")
        exit(1)
    }
    let out = await Executor.perform(item, ctx: ctx, config: config)
    switch out {
    case .done(let msg): print(msg ?? "done")
    case .failed(let msg): print(msg); exit(1)
    case .result(let text, let note, let replace, let selectAll):
        if !note.isEmpty { print("note: \(note)") }
        print(text)
        if replace && apply {
            NSRunningApplication(processIdentifier: ctx.pid)?.activate()
            try? await Task.sleep(for: .milliseconds(150))
            await TextIO.paste(text, selectAll: selectAll)
            print("(pasted back into \(ctx.appName))")
        }
    }
case "permissions":
    // the running app asks macOS, so the prompt and the Settings list show Lens itself (not the terminal)
    DistributedNotificationCenter.default().postNotificationName(LensApp.permissionsNotification, object: nil, userInfo: nil, deliverImmediately: true)
    print("Asked Lens: turn it on in the window that opens (once per Mac; kept across updates).")
case "show":
    DistributedNotificationCenter.default().postNotificationName(LensApp.showNotification, object: nil, userInfo: nil, deliverImmediately: true)
case "help", "-h", "--help":
    print(usage)
default:
    let app = NSApplication.shared
    let delegate = LensApp()
    app.delegate = delegate
    app.run()
}
