use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct Place {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
    #[serde(default)]
    pub maximized: bool,
}

#[derive(Clone, Copy, Debug)]
pub enum Anchor {
    Center,
    TopRight { right: f64, top: f64 },
}

#[derive(Clone, Copy, Debug)]
pub struct Look {
    pub size: (f64, f64),
    pub smallest: (f64, f64),
    pub anchor: Anchor,
    pub remembered: bool,
    pub floating: bool,
    pub resizable: bool,
}

const VISIBLE: f64 = 80.0;

impl Look {
    pub fn of(window: &str) -> Option<Look> {
        let floating = Look {
            size: (400.0, 600.0),
            smallest: (300.0, 260.0),
            anchor: Anchor::TopRight { right: 12.0, top: 140.0 },
            remembered: true,
            floating: true,
            resizable: true,
        };
        let uninvited = |top: f64| Look {
            size: (360.0, 150.0),
            smallest: (360.0, 60.0),
            anchor: Anchor::TopRight { right: 12.0, top },
            remembered: false,
            resizable: false,
            ..floating
        };
        let framed = Look {
            size: (1280.0, 820.0),
            smallest: (980.0, 620.0),
            anchor: Anchor::Center,
            floating: false,
            ..floating
        };
        match window {
            "main" => Some(framed),
            "notes" => Some(floating),
            "prompt" => Some(uninvited(10.0)),
            "notice" => Some(uninvited(196.0)),
            "voices" => Some(Look {
                size: (480.0, 360.0),
                smallest: (480.0, 260.0),
                remembered: false,
                resizable: false,
                ..framed
            }),
            _ => None,
        }
    }

    pub fn place(&self, last: Option<Place>, screens: &[Place]) -> Option<Place> {
        let remembered =
            last.filter(|place| self.remembered && screens.iter().any(|screen| reaches(*place, *screen)));
        if let Some(place) = remembered {
            let (width, height) = (place.width.max(self.smallest.0), place.height.max(self.smallest.1));
            return Some(Place { width, height, ..place });
        }
        let screen = screens.first()?;
        let (width, height) = (self.size.0.min(screen.width), self.size.1.min(screen.height));
        let (x, y) = match self.anchor {
            Anchor::Center => {
                (screen.x + (screen.width - width) / 2.0, screen.y + (screen.height - height) / 2.0)
            }
            Anchor::TopRight { right, top } => {
                let lowest = screen.y + screen.height - height;
                (screen.x + screen.width - width - right, (screen.y + top).min(lowest))
            }
        };
        Some(Place { x, y, width, height, maximized: false })
    }
}

fn reaches(place: Place, screen: Place) -> bool {
    let across = (place.x + place.width).min(screen.x + screen.width) - place.x.max(screen.x);
    across >= VISIBLE && place.y >= screen.y - 1.0 && place.y <= screen.y + screen.height - VISIBLE
}

#[cfg(test)]
mod tests {
    use super::{Look, Place};

    const SCREEN: Place = Place { x: 0.0, y: 30.0, width: 1920.0, height: 1050.0, maximized: false };

    fn at(x: f64, y: f64, width: f64, height: f64) -> Place {
        Place { x, y, width, height, maximized: false }
    }

    fn look(window: &str) -> Look {
        Look::of(window).expect("the window exists")
    }

    #[test]
    fn each_window_opens_where_the_mac_opens_it() {
        assert_eq!(look("notes").place(None, &[SCREEN]), Some(at(1508.0, 170.0, 400.0, 600.0)));
        assert_eq!(look("prompt").place(None, &[SCREEN]), Some(at(1548.0, 40.0, 360.0, 150.0)));
        assert_eq!(look("notice").place(None, &[SCREEN]), Some(at(1548.0, 226.0, 360.0, 150.0)));
        assert_eq!(look("main").place(None, &[SCREEN]), Some(at(320.0, 145.0, 1280.0, 820.0)));
        assert!(Look::of("other").is_none());
    }

    #[test]
    fn a_window_returns_to_its_last_place_while_it_can_be_seen() {
        let last = at(100.0, 200.0, 500.0, 100.0);
        assert_eq!(look("notes").place(Some(last), &[SCREEN]), Some(at(100.0, 200.0, 500.0, 260.0)));
        let gone = at(2500.0, 200.0, 500.0, 700.0);
        assert_eq!(look("notes").place(Some(gone), &[SCREEN]), look("notes").place(None, &[SCREEN]));
        let second = at(1920.0, 0.0, 1920.0, 1080.0);
        assert_eq!(look("notes").place(Some(gone), &[SCREEN, second]), Some(gone));
    }

    #[test]
    fn the_notices_forget_where_they_were() {
        let moved = at(5.0, 100.0, 360.0, 150.0);
        for name in ["prompt", "notice"] {
            assert_eq!(look(name).place(Some(moved), &[SCREEN]), look(name).place(None, &[SCREEN]));
        }
    }

    #[test]
    fn a_window_never_outgrows_a_small_screen() {
        let small = at(0.0, 0.0, 1024.0, 600.0);
        assert_eq!(look("main").place(None, &[small]), Some(at(0.0, 0.0, 1024.0, 600.0)));
        assert_eq!(look("notes").place(None, &[small]), Some(at(612.0, 0.0, 400.0, 600.0)));
        assert_eq!(look("notes").place(None, &[]), None);
    }
}
