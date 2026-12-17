use serde_json::{Map, Value, json};
use std::path::{Path, PathBuf};
use std::{env, fs};

const CATALOG: &str = "../../../Sources/TacitoCore/Resources/Localizable.xcstrings";
const DESKTOP: &str = "../../locales/desktop.json";

fn read(path: &Path) -> Value {
    println!("cargo:rerun-if-changed={}", path.display());
    let text = fs::read_to_string(path).expect("the catalog is readable");
    serde_json::from_str(&text).expect("the catalog is valid JSON")
}

fn forms(localization: &Value) -> Option<Value> {
    if let Some(text) = localization.pointer("/stringUnit/value") {
        return Some(text.clone());
    }
    let plural = localization.pointer("/variations/plural")?.as_object()?;
    let entries = plural
        .iter()
        .filter_map(|(form, unit)| Some((form.clone(), unit.pointer("/stringUnit/value")?.clone())))
        .collect();
    Some(Value::Object(entries))
}

fn table(catalog: &Value, desktop: &Value, language: &str) -> Value {
    let mut table = Map::new();
    let strings = catalog["strings"].as_object().expect("the catalog has strings");
    for (key, entry) in strings {
        if let Some(text) = forms(&entry["localizations"][language]) {
            table.insert(key.clone(), text);
        }
    }
    let own = desktop.as_object().expect("the desktop catalog is an object");
    for (key, entry) in own {
        if let Some(text) = entry.get(language) {
            table.insert(key.clone(), text.clone());
        }
    }
    Value::Object(table)
}

fn main() {
    let root = PathBuf::from(env::var("CARGO_MANIFEST_DIR").expect("cargo sets the manifest folder"));
    let catalog = read(&root.join(CATALOG));
    let desktop = read(&root.join(DESKTOP));
    let tables = json!({
        "en": table(&catalog, &desktop, "en"),
        "es": table(&catalog, &desktop, "es"),
    });
    let output = PathBuf::from(env::var("OUT_DIR").expect("cargo sets the output folder"));
    fs::write(output.join("strings.json"), tables.to_string()).expect("the strings can be written");
}
