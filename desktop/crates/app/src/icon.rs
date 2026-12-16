use tacito_engine::Icon;

const RED: [u8; 3] = [0xFF, 0x3B, 0x30];
const BOX: f32 = 18.0;

pub struct Picture {
    pub side: usize,
    pub pixels: Vec<[u8; 4]>,
}

#[derive(Clone, Copy)]
enum Shape {
    Line { from: (f32, f32), to: (f32, f32), width: f32 },
    Disc { center: (f32, f32), radius: f32 },
    Ring { center: (f32, f32), radius: f32, width: f32 },
    Frame { center: (f32, f32), half: (f32, f32), radius: f32, width: f32 },
}

impl Shape {
    fn distance(self, x: f32, y: f32) -> f32 {
        match self {
            Shape::Line { from, to, width } => {
                let (dx, dy) = (to.0 - from.0, to.1 - from.1);
                let length = (dx * dx + dy * dy).max(f32::EPSILON);
                let along = (((x - from.0) * dx + (y - from.1) * dy) / length).clamp(0.0, 1.0);
                (x - from.0 - along * dx).hypot(y - from.1 - along * dy) - width / 2.0
            }
            Shape::Disc { center, radius } => (x - center.0).hypot(y - center.1) - radius,
            Shape::Ring { center, radius, width } => {
                ((x - center.0).hypot(y - center.1) - radius).abs() - width / 2.0
            }
            Shape::Frame { center, half, radius, width } => {
                let qx = (x - center.0).abs() - half.0 + radius;
                let qy = (y - center.1).abs() - half.1 + radius;
                let outside = qx.max(0.0).hypot(qy.max(0.0)) + qx.max(qy).min(0.0) - radius;
                outside.abs() - width / 2.0
            }
        }
    }
}

fn line(x: f32, top: f32, bottom: f32) -> Shape {
    Shape::Line { from: (x, top), to: (x, bottom), width: 1.6 }
}

fn shapes(icon: Icon) -> Vec<Shape> {
    let center = (9.0, 9.0);
    let ring = Shape::Ring { center, radius: 7.2, width: 1.5 };
    match icon {
        Icon::Idle => vec![
            Shape::Frame { center: (9.2, 7.8), half: (6.5, 4.9), radius: 3.9, width: 2.3 },
            Shape::Line { from: (4.6, 13.6), to: (3.9, 15.8), width: 2.3 },
            Shape::Line { from: (3.9, 15.8), to: (7.4, 13.4), width: 2.3 },
            line(6.9, 6.4, 9.2),
            line(9.2, 5.4, 10.2),
            line(11.5, 6.9, 8.8),
        ],
        Icon::Recording => vec![Shape::Disc { center, radius: 4.6 }, ring],
        Icon::Asking => vec![
            ring,
            Shape::Line { from: (6.9, 7.1), to: (7.7, 5.6), width: 1.5 },
            Shape::Line { from: (7.7, 5.6), to: (9.6, 5.2), width: 1.5 },
            Shape::Line { from: (9.6, 5.2), to: (11.0, 6.5), width: 1.5 },
            Shape::Line { from: (11.0, 6.5), to: (10.5, 8.0), width: 1.5 },
            Shape::Line { from: (10.5, 8.0), to: (9.0, 9.4), width: 1.5 },
            Shape::Line { from: (9.0, 9.4), to: (9.0, 10.2), width: 1.5 },
            Shape::Disc { center: (9.0, 12.6), radius: 1.0 },
        ],
        Icon::Busy => vec![
            line(2.4, 8.0, 10.0),
            line(5.0, 5.8, 12.2),
            line(7.6, 3.4, 14.6),
            line(10.2, 6.4, 11.6),
            line(12.8, 4.8, 13.2),
            line(15.4, 7.8, 10.2),
        ],
        Icon::Paused => vec![ring, line(7.2, 6.4, 11.6), line(10.8, 6.4, 11.6)],
    }
}

pub fn paint(icon: Icon, side: usize, light: bool) -> Picture {
    let shapes = shapes(icon);
    let scale = side as f32 / BOX;
    let [red, green, blue] = match (icon, light) {
        (Icon::Recording, _) => RED,
        (_, true) => [0xFF; 3],
        (_, false) => [0x1D, 0x1D, 0x22],
    };
    let pixels = (0..side * side).map(|index| {
        let (x, y) = ((index % side) as f32 + 0.5, (index / side) as f32 + 0.5);
        let nearest = shapes.iter().map(|shape| shape.distance(x / scale, y / scale) * scale);
        let coverage = (0.5 - nearest.fold(f32::MAX, f32::min)).clamp(0.0, 1.0);
        [red, green, blue, (coverage * 255.0).round() as u8]
    });
    Picture { side, pixels: pixels.collect() }
}

#[cfg(test)]
mod tests {
    use super::paint;
    use tacito_engine::Icon;

    const ICONS: [Icon; 5] = [Icon::Idle, Icon::Recording, Icon::Asking, Icon::Busy, Icon::Paused];

    #[test]
    fn every_state_has_its_own_picture_inside_the_box() {
        let drawn: Vec<Vec<[u8; 4]>> = ICONS.iter().map(|icon| paint(*icon, 44, true).pixels).collect();
        for (index, pixels) in drawn.iter().enumerate() {
            let covered = pixels.iter().filter(|pixel| pixel[3] > 128).count();
            assert!((150..1500).contains(&covered), "{:?} covers {covered} pixels", ICONS[index]);
            assert!([0, 43, 44 * 43, 44 * 44 - 1].iter().all(|corner| pixels[*corner][3] == 0));
            assert!(drawn[index + 1..].iter().all(|other| other != pixels));
        }
    }

    #[test]
    fn only_the_recording_is_red() {
        let solid = |icon, light| paint(icon, 22, light).pixels.into_iter().find(|pixel| pixel[3] == 255);
        assert_eq!(solid(Icon::Recording, true), Some([0xFF, 0x3B, 0x30, 0xFF]));
        assert_eq!(solid(Icon::Idle, true), Some([0xFF; 4]));
        assert_eq!(solid(Icon::Idle, false), Some([0x1D, 0x1D, 0x22, 0xFF]));
    }
}
