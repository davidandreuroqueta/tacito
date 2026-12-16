use crate::filming::Area;
use std::path::Path;
use std::process::{Command, Stdio};
use tacito_core::l10n::Phrase;
use tacito_core::phrase;
use tacito_core::platform::find_program;
use tacito_core::process::without_console;

pub const PINK: u32 = 0x00FF_2D55;
pub const THICKNESS: u32 = 2;
const SMALLEST: u32 = 4;

pub fn between(start: (i32, i32), end: (i32, i32)) -> Area {
    Area {
        x: start.0.min(end.0),
        y: start.1.min(end.1),
        width: start.0.abs_diff(end.0),
        height: start.1.abs_diff(end.1),
    }
}

pub fn chosen(area: Area) -> Option<Area> {
    (area.width >= SMALLEST && area.height >= SMALLEST).then_some(area)
}

pub fn borders(area: Area) -> [Area; 4] {
    let (thickness, inside) = (THICKNESS, area.height.max(1));
    let border = thickness as i32;
    let (right, bottom) = (area.x + area.width as i32, area.y + area.height as i32);
    let across = area.width + 2 * thickness;
    [
        Area { x: area.x - border, y: area.y - border, width: across, height: thickness },
        Area { x: area.x - border, y: bottom, width: across, height: thickness },
        Area { x: area.x - border, y: area.y, width: thickness, height: inside },
        Area { x: right, y: area.y, width: thickness, height: inside },
    ]
}

pub fn failed(reason: String) -> Phrase {
    phrase!("The desktop could not take the screenshot: %@", reason)
}

pub fn picture(home: &Path, input: &[String]) -> Result<Vec<u8>, Phrase> {
    let program = find_program("ffmpeg", home)
        .ok_or_else(|| phrase!("ffmpeg is missing: install it to record the screen"))?;
    let mut command = Command::new(program);
    command.args(["-hide_banner", "-loglevel", "error", "-draw_mouse", "0"]).args(input);
    command.args(["-frames:v", "1", "-c:v", "png", "-f", "image2pipe", "-"]).stdin(Stdio::null());
    without_console(&mut command);
    let output = command.output().map_err(|error| failed(error.to_string()))?;
    if output.stdout.is_empty() {
        return Err(failed(String::from_utf8_lossy(&output.stderr).trim().to_owned()));
    }
    Ok(output.stdout)
}

#[cfg(test)]
mod tests {
    use super::{between, borders, chosen, picture};
    use crate::filming::Area;
    use std::path::Path;

    #[test]
    fn a_region_can_be_dragged_in_any_direction() {
        let area = Area { x: 10, y: 20, width: 30, height: 5 };
        assert_eq!(between((10, 20), (40, 25)), area);
        assert_eq!(between((40, 25), (10, 20)), area);
        assert_eq!(chosen(area), Some(area));
        assert_eq!(chosen(between((0, 0), (200, 1))), None);
    }

    #[test]
    fn the_border_is_drawn_outside_the_region() {
        let area = Area { x: 10, y: 20, width: 30, height: 5 };
        let overlap = |side: &Area| {
            side.x < area.x + 30
                && side.x + side.width as i32 > area.x
                && side.y < area.y + 5
                && side.y + side.height as i32 > area.y
        };
        assert!(!borders(area).iter().any(overlap));
    }

    #[test]
    fn a_screenshot_that_fails_is_explained() {
        let failure = picture(Path::new("/nowhere"), &["-i".into(), "missing.png".into()]).unwrap_err();
        assert!(!failure.english.is_empty());
    }
}
