//! lens-shot's minimal main menu: an Edit menu so ⌘X / ⌘C / ⌘V / ⌘A / ⌘Z reach the editor's text
//! fields (the helper is an Accessory app with no menu bar of its own; Lens's menu is what shows).

#[cfg(target_os = "macos")]
pub fn install_main_menu(mtm: objc2::MainThreadMarker) {
    use objc2::sel;
    use objc2_foundation::ns_string;
    use objc2_app_kit::{NSApplication, NSMenu, NSMenuItem};
    let app = NSApplication::sharedApplication(mtm);
    let main_menu = NSMenu::new(mtm);
    // The first item is the application menu; it stays empty.
    let app_item = NSMenuItem::new(mtm);
    app_item.setSubmenu(Some(&NSMenu::new(mtm)));
    main_menu.addItem(&app_item);

    let edit_item = NSMenuItem::new(mtm);
    let edit_menu = NSMenu::new(mtm);
    edit_menu.setTitle(ns_string!("Edit"));
    let leaf = |title: &str, action: objc2::runtime::Sel, key: &str| {
        let item = unsafe {
            NSMenuItem::initWithTitle_action_keyEquivalent(
                mtm.alloc::<NSMenuItem>(),
                &objc2_foundation::NSString::from_str(title),
                Some(action),
                &objc2_foundation::NSString::from_str(key),
            )
        };
        edit_menu.addItem(&item);
    };
    leaf("Undo", sel!(undo:), "z");
    leaf("Redo", sel!(redo:), "Z");
    edit_menu.addItem(&NSMenuItem::separatorItem(mtm));
    leaf("Cut", sel!(cut:), "x");
    leaf("Copy", sel!(copy:), "c");
    leaf("Paste", sel!(paste:), "v");
    leaf("Select All", sel!(selectAll:), "a");
    edit_item.setSubmenu(Some(&edit_menu));
    main_menu.addItem(&edit_item);
    app.setMainMenu(Some(&main_menu));
}
