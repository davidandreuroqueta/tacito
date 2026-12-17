use rrule::Tz;
use std::collections::BTreeMap;
use std::sync::LazyLock;

static WINDOWS: LazyLock<BTreeMap<&'static str, &'static str>> = LazyLock::new(|| {
    include_str!("windows_zones.txt").lines().filter_map(|line| line.split_once('=')).collect()
});

pub fn named(name: &str) -> Tz {
    let name = name.trim().trim_matches('"');
    let known = |name: &str| name.parse().ok().map(Tz::Tz);
    let tail = || {
        let parts: Vec<&str> = name.rsplitn(3, '/').take(2).collect();
        parts.iter().rev().copied().collect::<Vec<_>>().join("/")
    };
    known(name)
        .or_else(|| WINDOWS.get(name).and_then(|name| known(name)))
        .or_else(|| known(&tail()))
        .unwrap_or(Tz::LOCAL)
}

#[cfg(test)]
mod tests {
    use super::named;
    use rrule::Tz;

    #[test]
    fn zones_are_found_by_their_usual_names() {
        assert_eq!(named("Europe/Madrid"), Tz::Europe__Madrid);
        assert_eq!(named("Romance Standard Time"), Tz::Europe__Paris);
        assert_eq!(named("/citadel.org/20210210_1/Europe/London"), Tz::Europe__London);
        assert!(named("Customized Time Zone").is_local());
    }
}
