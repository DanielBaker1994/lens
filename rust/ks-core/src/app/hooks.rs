//! Seams between the shared code and whichever process hosts it.
//!
//! lens-shot's one host seam: "reveal in Files" goes to Finder, and the helpers the screenshot
//! views share (copy files to the pasteboard).

use std::sync::OnceLock;

type RevealFn = Box<dyn Fn(&[String]) + Send + Sync>;
static REVEAL_HOOK: OnceLock<RevealFn> = OnceLock::new();

/// Where "reveal in Files" goes (default: Finder). Set once at startup; the first installer wins.
pub fn set_reveal_hook(f: impl Fn(&[String]) + Send + Sync + 'static) {
    let _ = REVEAL_HOOK.set(Box::new(f));
}

/// Show `paths` in Finder (selected), unless a hook took them.
pub fn reveal_in_files(paths: &[String]) {
    if let Some(hook) = REVEAL_HOOK.get() {
        hook(paths);
        return;
    }
    #[cfg(target_os = "macos")]
    {
        use objc2_foundation::{NSArray, NSString, NSURL};
        let urls: Vec<_> = paths.iter().map(|p| NSURL::fileURLWithPath(&NSString::from_str(p))).collect();
        objc2_app_kit::NSWorkspace::sharedWorkspace().activateFileViewerSelectingURLs(&NSArray::from_retained_slice(&urls));
    }
}

/// Screenshots are no longer announced to a path shelf (Lens's Recent pill scans the folder).
pub fn screenshot_saved_to_path_shelf(_path: &str) {}

/// "Open Text to Table" from a Copy Text card: Lens owns that tool; nothing to open here.
pub fn open_text_table() {}

/// Swift `copyFiles`: one pasteboard item per path carrying both a
/// `public.file-url` (Finder pastes the file) and a plain string (text
/// fields / terminals paste the path). Returns whether anything was written.
#[cfg(target_os = "macos")]
pub fn copy_files_to_pasteboard(paths: &[String]) -> bool {
    use objc2::rc::Retained;
    use objc2::runtime::ProtocolObject;
    use objc2_app_kit::{
        NSPasteboard, NSPasteboardItem, NSPasteboardTypeFileURL, NSPasteboardTypeString,
        NSPasteboardWriting,
    };
    use objc2_foundation::{NSString, NSURL};
    if paths.is_empty() {
        return false;
    }
    let pb = NSPasteboard::generalPasteboard();
    pb.clearContents();
    let objects: Vec<Retained<ProtocolObject<dyn NSPasteboardWriting>>> = paths
        .iter()
        .map(|p| {
            let item = NSPasteboardItem::new();
            let url = NSURL::fileURLWithPath(&NSString::from_str(p));
            if let Some(abs) = url.absoluteString() {
                let _ = item.setString_forType(&abs, unsafe { NSPasteboardTypeFileURL });
            }
            let _ = item.setString_forType(&NSString::from_str(p), unsafe { NSPasteboardTypeString });
            ProtocolObject::from_retained(item)
        })
        .collect();
    let array = objc2_foundation::NSArray::from_retained_slice(&objects);
    pb.writeObjects(&array)
}

/// Copy files and toast Swift's wording; only toasts when something landed.
/// The quick agent's paths shelf uses it too.
#[cfg(target_os = "macos")]
pub fn copy_files_toast(paths: &[String]) -> bool {
    let ok = copy_files_to_pasteboard(paths);
    if ok {
        crate::ui::toast::show(&format!("Copied {}", copied_what(paths)), "doc.on.doc");
    }
    ok
}

/// Swift `items(n, leaf)`: “name” for one path, "N items" otherwise.
#[cfg(target_os = "macos")]
pub fn copied_what(paths: &[String]) -> String {
    match paths {
        [one] => format!(
            "“{}”",
            std::path::Path::new(one)
                .file_name()
                .map(|f| f.to_string_lossy().into_owned())
                .unwrap_or_default()
        ),
        _ => format!("{} items", paths.len()),
    }
}
