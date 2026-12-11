//! `lens-shot`: Lens's screenshot helper. Lens starts it (never launchd / `open`, so Lens's
//! Screen Recording grant applies) and talks to it on `$TMPDIR/lens-shot.sock`.
//!
//! Usage: `lens-shot [--config FILE]` (`FILE` holds `[screenshot]` / `[pane-shot]`, Bansho's format).

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let mut config: Option<String> = None;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--config" if i + 1 < args.len() => {
                config = Some(args[i + 1].clone());
                i += 1;
            }
            "--version" | "-V" => {
                println!("lens-shot {}", env!("CARGO_PKG_VERSION"));
                return;
            }
            "--help" | "-h" => {
                println!("usage: lens-shot [--config FILE] [--version]");
                return;
            }
            other => {
                eprintln!("lens-shot: unknown argument {other}\nusage: lens-shot [--config FILE]");
                std::process::exit(2);
            }
        }
        i += 1;
    }
    #[cfg(target_os = "macos")]
    ks_core::app::quick::main(config.as_deref());
    #[cfg(not(target_os = "macos"))]
    {
        let _ = config;
        eprintln!("lens-shot needs macOS");
        std::process::exit(1);
    }
}
