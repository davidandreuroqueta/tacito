#[cfg(target_os = "linux")]
mod system {
    use gtk::gio::{BusType, Cancellable, DBusCallFlags, bus_get_sync};
    use gtk::glib::{Variant, VariantTy};
    use gtk::prelude::*;
    use tauri::{LogicalPosition, WebviewWindow};

    const PORTAL_LIMIT_MS: i32 = 500;
    const PREFERS_DARK: u32 = 1;

    pub fn follow_settings() {
        let Some(settings) = gtk::Settings::default() else { return };
        settings.set_gtk_xft_hinting(0);
        settings.set_gtk_xft_hintstyle(Some("hintnone"));
        if color_scheme() == Some(PREFERS_DARK) {
            settings.set_gtk_application_prefer_dark_theme(true);
        }
    }

    fn color_scheme() -> Option<u32> {
        let nothing = None::<&Cancellable>;
        let answer = bus_get_sync(BusType::Session, nothing)
            .ok()?
            .call_sync(
                Some("org.freedesktop.portal.Desktop"),
                "/org/freedesktop/portal/desktop",
                "org.freedesktop.portal.Settings",
                "Read",
                Some(&("org.freedesktop.appearance", "color-scheme").to_variant()),
                VariantTy::new("(v)").ok(),
                DBusCallFlags::NONE,
                PORTAL_LIMIT_MS,
                nothing,
            )
            .ok()?;
        innermost(answer.child_value(0)).get()
    }

    fn innermost(value: Variant) -> Variant {
        if value.is_type(VariantTy::VARIANT) { innermost(value.child_value(0)) } else { value }
    }

    pub fn corner(window: &WebviewWindow) -> tauri::Result<LogicalPosition<f64>> {
        let (x, y) = window.gtk_window()?.position();
        Ok(LogicalPosition::new(x.into(), y.into()))
    }

    pub fn draws_transparency() -> bool {
        gtk::gdk::Screen::default().is_none_or(|screen| screen.is_composited())
    }

    #[cfg(test)]
    mod tests {
        use super::innermost;
        use gtk::prelude::ToVariant;

        #[test]
        fn the_portal_wraps_its_answer_in_boxes() {
            let wrapped = 1u32.to_variant().to_variant().to_variant();
            assert_eq!(innermost(wrapped).get::<u32>(), Some(1));
        }
    }
}

#[cfg(not(target_os = "linux"))]
mod system {
    use tauri::{LogicalPosition, WebviewWindow};

    pub fn follow_settings() {}

    pub fn corner(window: &WebviewWindow) -> tauri::Result<LogicalPosition<f64>> {
        Ok(window.outer_position()?.to_logical(window.scale_factor()?))
    }

    pub fn draws_transparency() -> bool {
        true
    }
}

pub use system::{corner, draws_transparency, follow_settings};
