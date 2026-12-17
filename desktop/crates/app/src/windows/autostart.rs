use std::env;
use tacito_core::l10n::Phrase;
use windows::Win32::Foundation::ERROR_FILE_NOT_FOUND;
use windows::core::Result;
use windows_registry::CURRENT_USER;

const RUN: &str = r"Software\Microsoft\Windows\CurrentVersion\Run";
const APPROVED: &str = r"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run";
const NAME: &str = "Tacito";

pub fn login_item() -> Option<bool> {
    let registered = CURRENT_USER.open(RUN).and_then(|key| key.get_string(NAME)).is_ok();
    let answer = CURRENT_USER.open(APPROVED).and_then(|key| key.get_value(NAME)).ok();
    Some(registered && !answer.is_some_and(|answer| is_turned_off(&answer)))
}

fn is_turned_off(answer: &[u8]) -> bool {
    answer.first().is_some_and(|state| state % 2 == 1)
}

pub fn set_login_item(enabled: bool) -> std::result::Result<(), Phrase> {
    change(enabled).map_err(|error| Phrase::verbatim(error.message()))
}

fn change(enabled: bool) -> Result<()> {
    forget(APPROVED)?;
    if !enabled {
        return forget(RUN);
    }
    let program = env::current_exe().map(|program| program.display().to_string()).unwrap_or_default();
    CURRENT_USER.create(RUN)?.set_string(NAME, format!("\"{program}\" --background"))
}

fn forget(place: &str) -> Result<()> {
    let removed = CURRENT_USER.options().read().write().open(place).and_then(|key| key.remove_value(NAME));
    match removed {
        Err(error) if error.code() == ERROR_FILE_NOT_FOUND.to_hresult() => Ok(()),
        outcome => outcome,
    }
}

#[cfg(test)]
mod tests {
    use super::is_turned_off;

    #[test]
    fn the_choice_made_in_the_task_manager_is_respected() {
        assert!(is_turned_off(&[3, 0, 0, 0]));
        assert!(!is_turned_off(&[2, 0, 0, 0]) && !is_turned_off(&[]));
    }
}
