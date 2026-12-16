use std::fs;

const INTERFACE: &str = "../../ui/dist";

fn main() {
    fs::create_dir_all(INTERFACE).expect("the folder of the interface can be created");
    println!("cargo:rerun-if-changed={INTERFACE}");
    tauri_build::build();
}
