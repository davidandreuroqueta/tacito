use tacito_engine::WindowSight;

const STARTS: [&str; 3] = ["meet -", "meet –", "meet |"];
const CONTAINS: [&str; 3] = ["google meet", "zoom meeting", "| microsoft teams"];

pub fn sight(titles: Option<Vec<String>>) -> WindowSight {
    match titles {
        None => WindowSight::Unknown,
        Some(titles) if titles.iter().any(|title| is_meeting(title)) => WindowSight::Meeting,
        Some(_) => WindowSight::Nothing,
    }
}

fn is_meeting(title: &str) -> bool {
    let title = title.to_lowercase();
    STARTS.iter().any(|start| title.starts_with(start)) || CONTAINS.iter().any(|part| title.contains(part))
}

#[cfg(test)]
mod tests {
    use super::sight;
    use tacito_engine::WindowSight;

    fn seen(title: &str) -> WindowSight {
        sight(Some(vec!["Mail".into(), title.into()]))
    }

    #[test]
    fn the_title_of_a_browser_meeting_is_recognised() {
        assert_eq!(seen("Meet - abc-defg-hij - Chrome"), WindowSight::Meeting);
        assert_eq!(seen("Weekly sync | Microsoft Teams - Edge"), WindowSight::Meeting);
        assert_eq!(seen("Zoom Meeting"), WindowSight::Meeting);
        assert_eq!(seen("How to meet people - Firefox"), WindowSight::Nothing);
        assert_eq!(sight(None), WindowSight::Unknown);
    }
}
