use std::env;

const ICON: &str = "../window/icons/icon.ico";

fn main() {
    println!("cargo:rerun-if-changed={ICON}");
    if env::var_os("CARGO_CFG_WINDOWS").is_some() {
        let mut resource = tauri_winres::WindowsResource::new();
        resource.set_icon(ICON);
        resource.set("ProductName", "T\u{e1}cito").set("FileDescription", "T\u{e1}cito");
        resource.compile().expect("the resources of the program are compiled");
    }
}
