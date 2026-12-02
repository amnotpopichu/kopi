//! Fetches a newer kopi installer from kopi's own releases and checks it against the fingerprint
//! GitHub publishes for it. The caller names only a version: the addresses are fixed here.

use sha2::{Digest, Sha256};
use std::io::Read;
use std::path::{Path, PathBuf};
use std::time::Duration;

const RELEASE: &str = "https://api.github.com/repos/amnotpopichu/kopi/releases/tags/windows-v";
const DOWNLOAD: &str = "https://github.com/amnotpopichu/kopi/releases/download/windows-v";
/// Many times the installer's size. More than this is not kopi.
const LARGEST: u64 = 100 * 1024 * 1024;

/// A version written as three numbers, such as 1.2.3.
pub fn numbers(version: &str) -> Option<[u32; 3]> {
    let mut parts = version.split('.');
    let mut found = [0; 3];
    for slot in &mut found {
        let part = parts.next()?;
        if part.is_empty() || !part.bytes().all(|byte| byte.is_ascii_digit()) {
            return None;
        }
        *slot = part.parse().ok()?;
    }
    parts.next().is_none().then_some(found)
}

/// A downloaded installer and the fingerprint it was checked against.
pub struct Installer {
    path: PathBuf,
    sha256: String,
}

impl Installer {
    pub fn path(&self) -> &Path {
        &self.path
    }

    /// Reads the file again, just before it is run, and fails if it no longer has the fingerprint.
    /// The folder is user-writable, so this narrows the window in which the file could be replaced.
    pub fn check(&self) -> Result<(), String> {
        let bytes = std::fs::read(&self.path).map_err(|error| error.to_string())?;
        if hex(&Sha256::digest(&bytes)) == self.sha256 {
            Ok(())
        } else {
            Err("The installer changed after it was downloaded, so it was not run.".into())
        }
    }
}

/// The installer for `version`, saved in `folder`. Fails unless its fingerprint matches.
pub fn fetch(version: &str, folder: &Path) -> Result<Installer, String> {
    numbers(version).ok_or("That is not a version number.")?;
    let name = format!("kopi_{version}_x64-setup.exe");
    let release = crate::web::text(ureq::get(&format!("{RELEASE}{version}")))?;
    let wanted = fingerprint(&release, &name).ok_or("GitHub publishes no fingerprint for that installer.")?;

    let mut bytes = Vec::new();
    ureq::get(&format!("{DOWNLOAD}{version}/{name}"))
        .set("User-Agent", "lyrics-overlay/0.1")
        .timeout(Duration::from_secs(180))
        .call()
        .map_err(|error| error.to_string())?
        .into_reader()
        .take(LARGEST)
        .read_to_end(&mut bytes)
        .map_err(|error| error.to_string())?;
    if hex(&Sha256::digest(&bytes)) != wanted {
        return Err("The download does not match GitHub's fingerprint, so it was not run.".into());
    }
    // Installers from earlier updates are not kept.
    let _ = std::fs::remove_dir_all(folder);
    std::fs::create_dir_all(folder).map_err(|error| error.to_string())?;
    let file = folder.join(name);
    std::fs::write(&file, bytes).map_err(|error| error.to_string())?;
    Ok(Installer { path: file, sha256: wanted })
}

/// The SHA-256 GitHub gives for the named file in a release, in small letters.
fn fingerprint(release: &str, name: &str) -> Option<String> {
    let release: serde_json::Value = serde_json::from_str(release).ok()?;
    let asset = release.get("assets")?.as_array()?.iter().find(|asset| asset["name"] == name)?;
    let digest = asset.get("digest")?.as_str()?.strip_prefix("sha256:")?;
    (digest.len() == 64 && digest.bytes().all(|byte| byte.is_ascii_hexdigit())).then(|| digest.to_ascii_lowercase())
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|byte| format!("{byte:02x}")).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_plain_versions_and_full_fingerprints_are_taken() {
        assert_eq!(numbers("1.10.2"), Some([1, 10, 2]));
        for bad in ["1.2", "1.2.3.4", "1.2.x", "../1.2.3", "1.2.3 ", "+1.2.3"] {
            assert_eq!(numbers(bad), None, "{bad}");
        }
        assert!(numbers("1.10.0") > numbers("1.9.9"));
        let long = "a".repeat(64);
        let release = format!(r#"{{"assets":[{{"name":"kopi.exe","digest":"sha256:{long}"}}]}}"#);
        assert_eq!(fingerprint(&release, "kopi.exe"), Some(long));
        assert_eq!(fingerprint(&release, "other.exe"), None);
        assert_eq!(fingerprint(r#"{"assets":[{"name":"kopi.exe","digest":null}]}"#, "kopi.exe"), None);
    }

    /// An installer changed after its download is refused, and an untouched one still passes.
    #[test]
    fn an_installer_changed_after_download_is_not_run() {
        let folder = std::env::temp_dir().join(format!("kopi-check-test-{}", std::process::id()));
        std::fs::create_dir_all(&folder).expect("a test folder");
        let file = folder.join("setup.exe");
        std::fs::write(&file, b"installer bytes").expect("a test file");
        let installer = Installer { path: file.clone(), sha256: hex(&Sha256::digest(b"installer bytes")) };
        assert!(installer.check().is_ok());
        std::fs::write(&file, b"replaced bytes").expect("the file is replaced");
        assert!(installer.check().is_err());
        std::fs::remove_dir_all(folder).expect("tidied");
    }

    /// Downloads a published installer, so it only runs when asked for.
    #[test]
    #[ignore]
    fn a_published_installer_passes() {
        let folder = std::env::temp_dir().join("kopi-update-test");
        let installer = fetch("1.0.1", &folder).expect("the 1.0.1 installer");
        assert!(installer.path().metadata().expect("a file").len() > 1_000_000);
        installer.check().expect("unchanged after download");
        std::fs::remove_dir_all(folder).expect("tidied");
    }
}
