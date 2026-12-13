//! The lens-shot agent: a small resident process Lens starts and supervises. It owns the screenshot
//! overlay / editor / OCR / recording / pin / merge / pane-shot code and nothing else: no hotkeys,
//! no palette, no tools (Lens keeps those and sends one line on the socket).
//!
//! Socket `$TMPDIR/lens-shot.sock` (lock beside it). Verbs: `ping`, `state`, `quit`,
//! `screenshot[\tWORDS]` (`--recents`, `--region WxH+X+Y`, `--copy`, …), `pane-shot[\tWORDS]`,
//! `edit\tPATH`, `merge\tPATH\tPATH…`, `copy-text\tPATH…`, `preview\tPATH` (the floating picture popup; the reply
//! `closed` comes when it closes, so the caller can hold the connection), `screenshot-permission`.
//! Every request is one main-queue dispatch; there is no timer.
//!
//! The pure half (verbs, the socket handler) is platform independent and unit tested; the AppKit
//! half is `appkit`.

use std::sync::{Arc, Mutex};

use serde_json::{json, Value};

use crate::app::socket::{CommandHandler, Reply};

/// The words of a `screenshot\tWORDS` request and whether the caller wants the controller's reply
/// bytes (`--raw`, `--print-geometry`, …).
pub fn screenshot_words(rest: &str) -> (Vec<String>, bool) {
    let words: Vec<String> = rest.split('\t').filter(|w| !w.is_empty()).map(str::to_string).collect();
    let wants = crate::engines::screenshot_annotations::ShotArgs::parse(&words)
        .map(|a| a.wants_reply())
        .unwrap_or(false);
    (words, wants)
}

/// The tab separated paths of an `edit` / `merge` / `copy-text` request (empty entries dropped).
pub fn path_words(rest: &str) -> Vec<String> {
    rest.split('\t').map(str::trim).filter(|w| !w.is_empty()).map(str::to_string).collect()
}

/// A command for the agent's main thread.
pub enum QuickCmd {
    Quit,
    Screenshot { words: Vec<String>, reply: Option<Reply> },
    /// `pane-shot[\tWORDS]`: a terminal pane as a picture.
    PaneShot { words: Vec<String>, reply: Option<Reply> },
    /// `edit\tPATH`: open a picture in the editor.
    Edit { paths: Vec<String> },
    /// `merge\tPATH\tPATH…`: stack pictures in the editor.
    Merge { paths: Vec<String> },
    /// `copy-text\tPATH…`: Copy Text from Picture on files.
    CopyText { paths: Vec<String> },
    /// `preview\tPATH`: the floating popup of one picture; `reply` is sent when it closes.
    Preview { path: String, reply: Reply },
}

/// What the socket thread shares with the main thread.
pub struct QuickShared {
    /// Mirror of the UI state.
    pub state: Mutex<Value>,
}

impl QuickShared {
    pub fn new() -> Arc<QuickShared> {
        Arc::new(QuickShared { state: Mutex::new(json!({})) })
    }
}

pub struct QuickHandler {
    pub sink: Box<dyn Fn(QuickCmd) + Send + Sync>,
    pub shared: Arc<QuickShared>,
    /// Whether a capture session is up (read from the socket thread).
    pub screenshot_busy: Box<dyn Fn() -> bool + Send + Sync>,
}

impl CommandHandler for QuickHandler {
    fn state_json(&self) -> Value {
        let mut v = self.shared.state.lock().map(|g| g.clone()).unwrap_or_else(|_| json!({}));
        if let Some(o) = v.as_object_mut() {
            o.insert("agent".into(), json!("lens-shot"));
            o.insert("version".into(), json!(env!("CARGO_PKG_VERSION")));
            o.insert("pid".into(), json!(std::process::id()));
            o.insert("ppid".into(), json!(unsafe { libc::getppid() }));
            // The Lens that started us (`Lens doctor` compares it with its own version).
            o.insert("lensVersion".into(), json!(std::env::var("LENS_VERSION").unwrap_or_default()));
            o.insert("screenshotBusy".into(), json!((self.screenshot_busy)()));
        }
        v
    }

    fn do_action(&self, action: &str) -> Option<Value> {
        Some(json!({ "error": format!("unknown action {action}") }))
    }

    fn raw_request(&self, verb: &str, _rest: &str) -> Option<String> {
        Some(format!("error: {verb} is not served by lens-shot"))
    }

    fn raw_deferred(&self, verb: &str, rest: &str, reply: Reply) -> Option<Reply> {
        let paths_cmd = |make: fn(Vec<String>) -> QuickCmd, reply: Reply| {
            let paths = path_words(rest);
            if paths.is_empty() {
                reply.send("error: no path");
            } else {
                (self.sink)(make(paths));
                reply.send("ok");
            }
        };
        match verb {
            "screenshot" => {
                let (words, wants) = screenshot_words(rest);
                let reply = if wants { Some(reply) } else { None };
                (self.sink)(QuickCmd::Screenshot { words, reply });
                None
            }
            "screenshot-permission" => {
                #[cfg(target_os = "macos")]
                let ok = crate::views::screenshot::screen_capture_permitted();
                #[cfg(not(target_os = "macos"))]
                let ok = false;
                reply.send(if ok { "granted" } else { "denied" });
                None
            }
            "pane-shot" => {
                let words = rest.split('\t').filter(|w| !w.is_empty()).map(str::to_string).collect();
                (self.sink)(QuickCmd::PaneShot { words, reply: Some(reply) });
                None
            }
            "edit" => {
                let mut paths = path_words(rest);
                paths.truncate(1);
                if paths.is_empty() {
                    reply.send("error: no path");
                } else {
                    (self.sink)(QuickCmd::Edit { paths });
                    reply.send("ok");
                }
                None
            }
            "merge" => {
                paths_cmd(|paths| QuickCmd::Merge { paths }, reply);
                None
            }
            "copy-text" => {
                paths_cmd(|paths| QuickCmd::CopyText { paths }, reply);
                None
            }
            "preview" => {
                match path_words(rest).into_iter().next() {
                    Some(path) => (self.sink)(QuickCmd::Preview { path, reply }),
                    None => reply.send("error: no path"),
                }
                None
            }
            _ => Some(reply),
        }
    }

    fn launch(&self, message: &str) {
        if message.trim() == "quit" {
            (self.sink)(QuickCmd::Quit);
        }
    }
}

#[cfg(target_os = "macos")]
pub use appkit::main;

#[cfg(target_os = "macos")]
mod appkit {
    use super::*;
    use crate::app::paths::Paths;
    use crate::app::socket::{CommandServer, DaemonLock};
    use crate::views::screenshot::ScreenshotController;
    use objc2::MainThreadMarker;
    use objc2_app_kit::{NSApplication, NSApplicationActivationPolicy};
    use std::cell::RefCell;
    use std::rc::Rc;
    use std::time::Duration;

    fn log(msg: &str) {
        crate::app::logging::ws_log(msg);
    }

    thread_local! {
        static QUICK: RefCell<Option<Rc<QuickUi>>> = const { RefCell::new(None) };
    }

    fn with_ui(f: impl FnOnce(&Rc<QuickUi>)) {
        let ui = QUICK.with(|q| q.borrow().clone());
        if let Some(ui) = ui {
            f(&ui);
        }
    }

    struct QuickUi {
        paths: Paths,
        shared: Arc<QuickShared>,
        server: RefCell<Option<CommandServer>>,
        shot: Arc<Mutex<ScreenshotController>>,
    }

    impl QuickUi {
        /// Re-read the config file (pure scan, no helper) and re-install the theme, so edits
        /// apply on the next press without a restart.
        fn refresh_config(&self) -> String {
            let text = crate::app::config::read_config_text_pure().unwrap_or_default();
            let sections = crate::app::sections::parse_sections(&text);
            crate::ui::theme::install_theme(&sections.get("theme").cloned().unwrap_or_default(), sections.clone());
            text
        }

        fn shot_config(text: &str) -> crate::views::screenshot::ScreenshotConfig {
            let sections = crate::app::sections::parse_sections(text);
            crate::views::screenshot::ScreenshotConfig::from_entries(&sections.get("screenshot").cloned().unwrap_or_default())
        }

        fn publish_state(&self) {
            if let Ok(mut s) = self.shared.state.lock() {
                *s = json!({ "socket": self.paths.quick_socket_path() });
            }
        }

        fn run(&self, cmd: QuickCmd) {
            match cmd {
                QuickCmd::Quit => self.quit(),
                QuickCmd::Screenshot { words, reply } => self.screenshot(words, reply),
                QuickCmd::PaneShot { words, reply } => self.pane_shot(words, reply),
                QuickCmd::Edit { paths } | QuickCmd::Merge { paths } => {
                    self.refresh_config();
                    log(&format!("edit/merge {} picture(s)", paths.len()));
                    if let Ok(mut c) = self.shot.lock() {
                        c.set_config(Self::shot_config(&crate::app::config::read_config_text_pure().unwrap_or_default()));
                        c.open_images_in_editor(&paths);
                    }
                }
                QuickCmd::Preview { path, reply } => {
                    log(&format!("preview {path}"));
                    if crate::views::file_popup::show_picture(&path) {
                        // answered when the popup closes (Esc, a click elsewhere): Lens holds the connection until then
                        crate::views::file_popup::set_on_close(Box::new(move || reply.send("closed")));
                    } else {
                        reply.send("error: not a picture Lens can show");
                    }
                }
                QuickCmd::CopyText { paths } => {
                    self.refresh_config();
                    log(&format!("copy-text {} picture(s)", paths.len()));
                    if let Ok(mut c) = self.shot.lock() {
                        c.copy_text_from_files(&paths);
                    }
                }
            }
        }

        fn quit(&self) {
            log("quit requested");
            if let Some(mut s) = self.server.borrow_mut().take() {
                s.stop();
            }
            std::process::exit(0);
        }

        fn screenshot(&self, words: Vec<String>, reply: Option<Reply>) {
            let text = self.refresh_config();
            let cfg = Self::shot_config(&text);
            if !cfg.enabled {
                log("screenshot: [screenshot] is not enabled");
                if let Some(r) = reply {
                    r.send_bytes(b"");
                }
                return;
            }
            // Never swap the config under a live capture session.
            if let Ok(mut c) = self.shot.try_lock() {
                if c.is_idle() {
                    c.set_config(cfg);
                }
            }
            crate::views::screenshot::run_screenshot_message(self.shot.clone(), words, reply);
            self.publish_state();
        }

        fn pane_shot(&self, words: Vec<String>, reply: Option<Reply>) {
            let text = self.refresh_config();
            let cfg = crate::views::screenshot::pane_shot_config(&text);
            crate::views::screenshot::run_pane_shot_message(
                self.shot.clone(),
                words,
                cfg,
                reply,
                Box::new(crate::views::screenshot::gcd_main),
            );
        }
    }

    /// Run the agent: bind the socket, build the UI, run the main loop. `config` is the
    /// `--config FILE` (`[screenshot]`, `[pane-shot]`, optional `[theme]`); it replaces Bansho's
    /// commands.toml and override entirely.
    pub fn main(config: Option<&str>) {
        if let Some(c) = config {
            std::env::set_var("WS_COMMANDS_CONF", c);
        }
        std::env::set_var("WS_COMMANDS_OVERRIDE", "");
        crate::app::logging::install_panic_hook();
        let paths = Paths::from_env();
        let sock = paths.quick_socket_path();
        let Some(lock) = DaemonLock::try_acquire(paths.quick_lock_path()) else {
            eprintln!("lens-shot: already running ({sock})");
            std::process::exit(3);
        };
        let _lock = lock; // held for the whole process
        let mtm = MainThreadMarker::new().expect("main thread");
        let app = NSApplication::sharedApplication(mtm);
        // No Dock icon, no menu-bar presence; a minimal main menu so the Edit shortcuts work.
        app.setActivationPolicy(NSApplicationActivationPolicy::Accessory);
        crate::app::menu::install_main_menu(mtm);

        let text = crate::app::config::read_config_text_pure().unwrap_or_default();
        let sections = crate::app::sections::parse_sections(&text);
        crate::ui::theme::install_theme(&sections.get("theme").cloned().unwrap_or_default(), sections.clone());
        // `shared` wires the weak self-ref the overlay's key monitor and mouse callbacks need.
        let shot = ScreenshotController::shared(QuickUi::shot_config(&text));

        let shared = QuickShared::new();
        let ui = Rc::new(QuickUi {
            paths: paths.clone(),
            shared: shared.clone(),
            server: RefCell::new(None),
            shot: shot.clone(),
        });
        ui.publish_state();
        QUICK.with(|q| *q.borrow_mut() = Some(ui.clone()));

        let busy_shot = shot.clone();
        let handler = Arc::new(QuickHandler {
            sink: Box::new(|cmd| {
                // One main-queue block per request: wake-on-enqueue, no timer.
                crate::platform::run_on_main(move || with_ui(|ui| ui.run(cmd)));
            }),
            shared: shared.clone(),
            screenshot_busy: Box::new(move || busy_shot.try_lock().map(|c| !c.is_idle()).unwrap_or(true)),
        });
        match CommandServer::start(&sock, handler) {
            Ok(s) => *ui.server.borrow_mut() = Some(s),
            Err(e) => {
                log(&format!("cannot bind {sock}: {e}"));
                std::process::exit(1);
            }
        }

        // Lens started us (it sets LENS_VERSION): when Lens goes away without telling us (kill, crash) so do we.
        if std::env::var("LENS_VERSION").is_ok_and(|v| !v.is_empty()) {
            let parent = unsafe { libc::getppid() };
            std::thread::spawn(move || loop {
                std::thread::sleep(Duration::from_secs(1));
                if unsafe { libc::getppid() } != parent {
                    log(&format!("parent {parent} is gone: exiting"));
                    std::process::exit(0);
                }
            });
        }

        // SCK + OCR warm-up off the critical path.
        crate::views::screenshot::prewarm_capture();
        let _ = dispatch2::DispatchQueue::main().after(dispatch2::DispatchTime::NOW.time(1_500_000_000), move || {
            let plan = shot.lock().unwrap().prewarm_plan();
            if let Some(cfg) = plan {
                crate::engines::screenshot_text::ShotOCR::warm_up_in_background(cfg, true);
            }
        });
        log(&format!("lens-shot {}: pid {} socket {sock}", env!("CARGO_PKG_VERSION"), std::process::id()));
        app.run();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicUsize, Ordering};

    fn handler(seen: Arc<Mutex<Vec<String>>>) -> QuickHandler {
        QuickHandler {
            sink: Box::new(move |c| {
                let s = match c {
                    QuickCmd::Quit => "quit".to_string(),
                    QuickCmd::Screenshot { words, .. } => format!("screenshot {words:?}"),
                    QuickCmd::PaneShot { words, .. } => format!("pane-shot {words:?}"),
                    QuickCmd::Edit { paths } => format!("edit {paths:?}"),
                    QuickCmd::Merge { paths } => format!("merge {paths:?}"),
                    QuickCmd::CopyText { paths } => format!("copy-text {paths:?}"),
                    QuickCmd::Preview { path, reply } => {
                        reply.send("closed");
                        format!("preview {path}")
                    }
                };
                seen.lock().unwrap().push(s);
            }),
            shared: QuickShared::new(),
            screenshot_busy: Box::new(|| false),
        }
    }

    #[test]
    fn words_and_paths_split_on_tabs() {
        let (w, wants) = screenshot_words("--region\t100x50+3+4\t--copy");
        assert_eq!(w, vec!["--region", "100x50+3+4", "--copy"]);
        assert!(!wants);
        assert_eq!(screenshot_words("").0, Vec::<String>::new());
        assert_eq!(path_words("/a b.png\t\t/c.png\t"), vec!["/a b.png", "/c.png"]);
        assert!(path_words("").is_empty());
    }

    #[test]
    fn state_names_the_agent() {
        let h = handler(Arc::new(Mutex::new(Vec::new())));
        let v = h.state_json();
        assert_eq!(v["agent"], "lens-shot");
        assert_eq!(v["pid"], std::process::id());
        assert_eq!(v["screenshotBusy"], false);
        assert_eq!(v["version"], env!("CARGO_PKG_VERSION"));
    }

    #[test]
    fn quit_is_a_launch_message_and_other_words_are_ignored() {
        let seen = Arc::new(Mutex::new(Vec::new()));
        let h = handler(seen.clone());
        h.launch("toggle");
        h.launch("show");
        h.launch("quit");
        assert_eq!(*seen.lock().unwrap(), vec!["quit"]);
    }

    #[test]
    fn unknown_verbs_and_actions_are_refused() {
        let h = handler(Arc::new(Mutex::new(Vec::new())));
        assert!(h.do_action("x").unwrap()["error"].as_str().unwrap().contains("unknown action"));
        assert!(h.raw_request("reload", "").unwrap().starts_with("error:"));
        let n = AtomicUsize::new(0);
        n.fetch_add(1, Ordering::SeqCst);
    }
}
