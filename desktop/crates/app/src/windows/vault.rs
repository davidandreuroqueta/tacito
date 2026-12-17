use super::Links;
use super::shapes::wide;
use std::slice;
use tacito_core::l10n::Phrase;
use tacito_core::phrase;
use tacito_engine::Secrets;
use windows::Win32::Foundation::ERROR_NOT_FOUND;
use windows::Win32::Security::Credentials::{
    CRED_PERSIST_ENTERPRISE, CRED_TYPE_GENERIC, CREDENTIALW, CredDeleteW, CredFree, CredReadW, CredWriteW,
};
use windows::core::{PCWSTR, PWSTR, Result};

const SERVICE: &str = "tacito";

struct Stored {
    account: String,
    secret: String,
}

pub struct Vault(&'static str);

fn own_target(service: &str, account: &str) -> String {
    format!("{account}@{service}")
}

fn decoded(bytes: &[u8]) -> String {
    let units: Vec<u16> = bytes.as_chunks::<2>().0.iter().map(|pair| u16::from_le_bytes(*pair)).collect();
    String::from_utf16_lossy(&units)
}

fn stored(target: &str) -> Result<Option<Stored>> {
    let target = wide(target);
    let mut found = std::ptr::null_mut();
    let read = unsafe { CredReadW(PCWSTR(target.as_ptr()), CRED_TYPE_GENERIC, None, &mut found) };
    if let Err(error) = read {
        return if error.code() == ERROR_NOT_FOUND.to_hresult() { Ok(None) } else { Err(error) };
    }
    unsafe {
        let credential = &*found;
        let bytes = if credential.CredentialBlob.is_null() {
            &[]
        } else {
            slice::from_raw_parts(credential.CredentialBlob, credential.CredentialBlobSize as usize)
        };
        let account =
            if credential.UserName.is_null() { String::new() } else { credential.UserName.to_string()? };
        let stored = Stored { account, secret: decoded(bytes) };
        CredFree(found.cast());
        Ok(Some(stored))
    }
}

fn store(target: &str, account: &str, secret: &str) -> Result<()> {
    let (mut target, mut account) = (wide(target), wide(account));
    let mut bytes: Vec<u8> = secret.encode_utf16().flat_map(u16::to_le_bytes).collect();
    let credential = CREDENTIALW {
        Type: CRED_TYPE_GENERIC,
        TargetName: PWSTR(target.as_mut_ptr()),
        UserName: PWSTR(account.as_mut_ptr()),
        CredentialBlob: bytes.as_mut_ptr(),
        CredentialBlobSize: u32::try_from(bytes.len()).unwrap_or(u32::MAX),
        Persist: CRED_PERSIST_ENTERPRISE,
        ..CREDENTIALW::default()
    };
    unsafe { CredWriteW(&credential, 0) }
}

fn forget(target: &str) -> Result<()> {
    let target = wide(target);
    match unsafe { CredDeleteW(PCWSTR(target.as_ptr()), CRED_TYPE_GENERIC, None) } {
        Err(error) if error.code() == ERROR_NOT_FOUND.to_hresult() => Ok(()),
        outcome => outcome,
    }
}

fn explained<T>(outcome: Result<T>) -> std::result::Result<T, Phrase> {
    outcome.map_err(|error| phrase!("The password store of the system does not answer: %@", error.message()))
}

impl Vault {
    pub fn new(_links: &Links) -> Vault {
        Vault(SERVICE)
    }

    fn shared(&self, account: &str) -> Result<Option<Stored>> {
        Ok(stored(self.0)?.filter(|stored| stored.account == account))
    }

    fn find(&self, account: &str) -> Result<Option<String>> {
        let found = match self.shared(account)? {
            Some(found) => Some(found),
            None => stored(&own_target(self.0, account))?,
        };
        Ok(found.map(|found| found.secret))
    }

    fn change(&self, account: &str, secret: Option<&str>) -> Result<()> {
        let (shared, own) = (self.shared(account)?.is_some(), own_target(self.0, account));
        match secret {
            Some(secret) if shared => store(self.0, account, secret),
            Some(secret) => store(&own, account, secret),
            None => {
                if shared {
                    forget(self.0)?;
                }
                forget(&own)
            }
        }
    }
}

impl Secrets for Vault {
    fn read(&self, account: &str) -> std::result::Result<Option<String>, Phrase> {
        explained(self.find(account))
    }

    fn write(&self, account: &str, secret: Option<&str>) -> std::result::Result<(), Phrase> {
        explained(self.change(account, secret))
    }
}

#[cfg(test)]
mod tests {
    use super::{decoded, own_target};

    #[test]
    fn the_names_and_the_text_are_those_of_the_keyring_package() {
        assert_eq!(own_target("tacito", "elevenlabs"), "elevenlabs@tacito");
        let bytes: Vec<u8> = "clave ñ".encode_utf16().flat_map(u16::to_le_bytes).collect();
        assert_eq!(decoded(&bytes), "clave ñ");
    }
}
