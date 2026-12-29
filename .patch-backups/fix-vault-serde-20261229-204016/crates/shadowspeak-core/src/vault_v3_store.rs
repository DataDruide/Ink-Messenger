use crate::vault::VaultError;
use rand_core::{OsRng, RngCore};
use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use thiserror::Error;

const VAULT_FILE: &str = "shadow_vault.v3";
const MAGIC: &[u8; 8] = b"SHDWV003";
const MAX_PAYLOAD_BYTES: usize = 16 * 1024 * 1024;
const MIN_BLOB_BYTES: usize = 204;
const MAX_BLOB_BYTES: usize = MIN_BLOB_BYTES + MAX_PAYLOAD_BYTES;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum VaultV3StoreStatus {
    None,
    Present,
    Corrupt,
}

#[derive(Debug, Error)]
pub enum VaultV3StoreError {
    #[error("I/O operation failed")]
    Io(#[from] std::io::Error),

    #[error("invalid or unsupported V3 envelope")]
    InvalidEnvelope,
}

pub struct VaultV3Store {
    base_dir: PathBuf,

    /// Höchste bereits installierte Update-Version (Anti-Rollback).
    #[serde(default)]
    pub max_installed_version: u64,
}

fn directory_entry_names(directory: &File) -> std::io::Result<Vec<String>> {
    use std::os::fd::AsRawFd;
    directory_entry_names_from_fd(directory.as_raw_fd())
}

fn directory_entry_names_from_fd(directory_fd: std::os::fd::RawFd) -> std::io::Result<Vec<String>> {
    use std::io;

    let duplicated = unsafe { libc::dup(directory_fd) };
    if duplicated < 0 {
        return Err(io::Error::last_os_error());
    }

    let stream = unsafe { libc::fdopendir(duplicated) };
    if stream.is_null() {
        let error = io::Error::last_os_error();
        unsafe { libc::close(duplicated) };
        return Err(error);
    }

    let result = (|| {
        let mut names = Vec::new();

        loop {
            set_errno(0);
            let entry = unsafe { libc::readdir(stream) };

            if entry.is_null() {
                let error_code = get_errno();
                if error_code != 0 {
                    return Err(io::Error::from_raw_os_error(error_code));
                }
                break;
            }

            let bytes = unsafe { std::ffi::CStr::from_ptr((*entry).d_name.as_ptr()).to_bytes() };

            if bytes != b"." && bytes != b".." {
                names.push(String::from_utf8_lossy(bytes).into_owned());
            }
        }

        Ok(names)
    })();

    let close_result = unsafe { libc::closedir(stream) };

    match (result, close_result) {
        (Err(error), _) => Err(error),
        (Ok(_), -1) => Err(io::Error::last_os_error()),
        (Ok(names), _) => Ok(names),
    }
}

#[cfg(any(target_os = "macos", target_os = "ios"))]
fn set_errno(value: i32) {
    unsafe { *libc::__error() = value };
}

#[cfg(any(target_os = "macos", target_os = "ios"))]
fn get_errno() -> i32 {
    unsafe { *libc::__error() }
}

#[cfg(target_os = "linux")]
fn set_errno(value: i32) {
    unsafe { *libc::__errno_location() = value };
}

#[cfg(target_os = "linux")]
fn get_errno() -> i32 {
    unsafe { *libc::__errno_location() }
}

#[cfg(target_os = "android")]
fn set_errno(value: i32) {
    unsafe { *libc::__errno() = value };
}

#[cfg(target_os = "android")]
fn get_errno() -> i32 {
    unsafe { *libc::__errno() }
}

impl VaultV3Store {
    pub fn new(base_dir: impl AsRef<Path>) -> Self {
        Self {
            base_dir: base_dir.as_ref().to_path_buf(),
            max_installed_version: 0,
        }
    }

    fn vault_path(&self) -> PathBuf {
        self.base_dir.join(VAULT_FILE)
    }

    fn validate_blob(blob: &[u8]) -> Result<(), VaultV3StoreError> {
        if blob.len() < MIN_BLOB_BYTES || blob.len() > MAX_BLOB_BYTES || !blob.starts_with(MAGIC) {
            return Err(VaultV3StoreError::InvalidEnvelope);
        }

        Ok(())
    }

    pub fn save(&self, blob: &[u8]) -> Result<(), VaultV3StoreError> {
        Self::validate_blob(blob)?;

        fs::create_dir_all(&self.base_dir)?;

        let mut random = [0u8; 16];
        OsRng.fill_bytes(&mut random);

        let suffix: String = random.iter().map(|byte| format!("{byte:02x}")).collect();

        let temp_path = self.base_dir.join(format!(".{VAULT_FILE}.{suffix}.tmp"));

        let write_result = (|| {
            let mut options = OpenOptions::new();
            options.write(true).create_new(true);

            #[cfg(unix)]
            {
                use std::os::unix::fs::OpenOptionsExt;
                options.mode(0o600);
            }

            let mut file = options.open(&temp_path)?;
            file.write_all(blob)?;
            file.sync_all()?;
            drop(file);

            fs::rename(&temp_path, self.vault_path())?;

            File::open(&self.base_dir)?.sync_all()?;

            Ok::<(), std::io::Error>(())
        })();

        if write_result.is_err() {
            let _ = fs::remove_file(&temp_path);
        }

        write_result?;
        Ok(())
    }

    /// Legt einen neuen Vault an, ohne einen vorhandenen Vault zu ersetzen.
    /// Die Veröffentlichung des endgültigen Dateinamens erfolgt atomar.
    pub fn save_new(&self, blob: &[u8]) -> Result<(), VaultV3StoreError> {
        Self::validate_blob(blob)?;
        fs::create_dir_all(&self.base_dir)?;

        let mut random = [0u8; 16];
        OsRng.fill_bytes(&mut random);
        let suffix: String = random.iter().map(|byte| format!("{byte:02x}")).collect();
        let temp_path = self.base_dir.join(format!(".{VAULT_FILE}.{suffix}.tmp"));

        let result = (|| {
            let mut options = OpenOptions::new();
            options.write(true).create_new(true);

            #[cfg(unix)]
            {
                use std::os::unix::fs::OpenOptionsExt;
                options.mode(0o600);
            }

            let mut file = options.open(&temp_path)?;
            file.write_all(blob)?;
            file.sync_all()?;
            drop(file);

            // Anders als rename überschreibt hard_link kein vorhandenes Ziel.
            fs::hard_link(&temp_path, self.vault_path())?;
            fs::remove_file(&temp_path)?;
            File::open(&self.base_dir)?.sync_all()?;

            Ok::<(), std::io::Error>(())
        })();

        if result.is_err() {
            let _ = fs::remove_file(&temp_path);
        }

        result?;
        Ok(())
    }

    pub fn load(&self) -> Result<Vec<u8>, VaultV3StoreError> {
        let path = self.vault_path();

        // Die Datei wird direkt ohne Folgen eines Symlinks geöffnet.
        // Die Prüfung der Metadaten erfolgt anschließend am geöffneten Handle,
        // nicht erneut über den möglicherweise ausgetauschten Pfad.
        let mut options = OpenOptions::new();
        options.read(true);

        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            options.custom_flags(libc::O_NOFOLLOW);
        }

        let file = options.open(&path)?;
        let metadata = file.metadata()?;

        if !metadata.is_file()
            || metadata.len() < MIN_BLOB_BYTES as u64
            || metadata.len() > MAX_BLOB_BYTES as u64
        {
            return Err(VaultV3StoreError::InvalidEnvelope);
        }

        let mut limited = file.take((MAX_BLOB_BYTES + 1) as u64);
        let mut blob = Vec::with_capacity(metadata.len() as usize);
        limited.read_to_end(&mut blob)?;

        Self::validate_blob(&blob)?;
        Ok(blob)
    }

    pub fn status(&self) -> VaultV3StoreStatus {
        match self.load() {
            Ok(_) => VaultV3StoreStatus::Present,
            Err(VaultV3StoreError::Io(error)) if error.kind() == std::io::ErrorKind::NotFound => {
                VaultV3StoreStatus::None
            }
            Err(_) => VaultV3StoreStatus::Corrupt,
        }
    }

    pub fn remove(&self) -> Result<(), VaultV3StoreError> {
        use std::ffi::CString;
        use std::io;
        use std::os::fd::AsRawFd;
        use std::os::unix::fs::OpenOptionsExt;

        // Das Verzeichnis selbst wird ohne Folgen eines abschließenden
        // Symlinks geöffnet. Alle Löschungen erfolgen relativ zu diesem FD.
        let mut options = OpenOptions::new();
        options
            .read(true)
            .custom_flags(libc::O_DIRECTORY | libc::O_NOFOLLOW | libc::O_CLOEXEC);

        let directory = match options.open(&self.base_dir) {
            Ok(directory) => directory,
            Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(()),
            Err(error) => return Err(VaultV3StoreError::Io(error)),
        };

        if !directory
            .metadata()
            .map_err(VaultV3StoreError::Io)?
            .is_dir()
        {
            return Err(VaultV3StoreError::Io(io::Error::new(
                io::ErrorKind::InvalidInput,
                "V3-Vault-Basis ist kein Verzeichnis",
            )));
        }

        let dir_fd = directory.as_raw_fd();
        let mut first_error: Option<io::Error> = None;
        let mut changed = false;

        let unlink_name = |name: &str| -> io::Result<bool> {
            let c_name = CString::new(name)
                .map_err(|_| io::Error::new(io::ErrorKind::InvalidInput, "Ungültiger Dateiname"))?;

            let result = unsafe { libc::unlinkat(dir_fd, c_name.as_ptr(), 0) };

            if result == 0 {
                Ok(true)
            } else {
                let error = io::Error::last_os_error();
                if error.kind() == io::ErrorKind::NotFound {
                    Ok(false)
                } else {
                    Err(error)
                }
            }
        };

        match unlink_name(VAULT_FILE) {
            Ok(removed) => changed |= removed,
            Err(error) => first_error = Some(error),
        }

        let prefix = format!(".{VAULT_FILE}.");

        match directory_entry_names(&directory) {
            Ok(names) => {
                for name in names {
                    let Some(suffix) = name
                        .strip_prefix(&prefix)
                        .and_then(|value| value.strip_suffix(".tmp"))
                    else {
                        continue;
                    };

                    // Exakt 16 Zufallsbytes als 32 Hex-Zeichen.
                    if suffix.len() != 32 || !suffix.bytes().all(|byte| byte.is_ascii_hexdigit()) {
                        continue;
                    }

                    // unlinkat entfernt bei Symlinks nur den Link.
                    // Verzeichnisse werden nicht rekursiv entfernt.
                    match unlink_name(&name) {
                        Ok(removed) => changed |= removed,
                        Err(error) => {
                            if first_error.is_none() {
                                first_error = Some(error);
                            }
                        }
                    }
                }
            }
            Err(error) => {
                if first_error.is_none() {
                    first_error = Some(error);
                }
            }
        }

        if changed {
            if let Err(error) = directory.sync_all() {
                if first_error.is_none() {
                    first_error = Some(error);
                }
            }
        }

        match first_error {
            Some(error) => Err(VaultV3StoreError::Io(error)),
            None => Ok(()),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn test_dir() -> PathBuf {
        let mut random = [0u8; 8];
        OsRng.fill_bytes(&mut random);

        let suffix: String = random.iter().map(|byte| format!("{byte:02x}")).collect();

        std::env::temp_dir().join(format!(
            "shadowspeak-v3-store-{}-{suffix}",
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ))
    }

    fn valid_test_blob() -> Vec<u8> {
        let mut blob = vec![0u8; MIN_BLOB_BYTES];
        blob[..MAGIC.len()].copy_from_slice(MAGIC);
        blob
    }

    #[test]
    fn directory_enumeration_propagates_readdir_error() {
        use std::os::fd::AsRawFd;

        let path = test_dir();
        fs::create_dir_all(&path).unwrap();

        let regular_file = path.join("not-a-directory");
        File::create(&regular_file).unwrap();
        let file = File::open(&regular_file).unwrap();

        let result = directory_entry_names_from_fd(file.as_raw_fd());
        assert!(result.is_err());

        drop(file);
        fs::remove_dir_all(path).unwrap();
    }

    #[test]
    fn saves_and_loads_blob_atomically() {
        let dir = test_dir();
        let store = VaultV3Store::new(&dir);
        let blob = valid_test_blob();

        store.save(&blob).unwrap();

        assert_eq!(store.load().unwrap(), blob);
        assert_eq!(store.status(), VaultV3StoreStatus::Present);

        store.remove().unwrap();
        assert_eq!(store.status(), VaultV3StoreStatus::None);

        let _ = fs::remove_dir_all(dir);
    }

    #[test]
    fn missing_file_has_none_status() {
        let dir = test_dir();
        let store = VaultV3Store::new(&dir);

        assert_eq!(store.status(), VaultV3StoreStatus::None);

        let _ = fs::remove_dir_all(dir);
    }

    #[test]
    fn rejects_invalid_blob_before_writing() {
        let dir = test_dir();
        let store = VaultV3Store::new(&dir);

        assert!(matches!(
            store.save(b"not a vault"),
            Err(VaultV3StoreError::InvalidEnvelope)
        ));

        assert_eq!(store.status(), VaultV3StoreStatus::None);

        let _ = fs::remove_dir_all(dir);
    }

    #[test]
    fn detects_corrupt_file() {
        let dir = test_dir();
        fs::create_dir_all(&dir).unwrap();

        fs::write(dir.join(VAULT_FILE), b"corrupt").unwrap();

        let store = VaultV3Store::new(&dir);
        assert_eq!(store.status(), VaultV3StoreStatus::Corrupt);

        let _ = fs::remove_dir_all(dir);
    }

    #[test]
    fn rejects_oversized_file() {
        let dir = test_dir();
        fs::create_dir_all(&dir).unwrap();

        let path = dir.join(VAULT_FILE);
        let file = File::create(&path).unwrap();
        file.set_len((MAX_BLOB_BYTES + 1) as u64).unwrap();

        let store = VaultV3Store::new(&dir);
        assert_eq!(store.status(), VaultV3StoreStatus::Corrupt);

        let _ = fs::remove_dir_all(dir);
    }

    #[test]
    fn remove_cleans_vault_and_only_matching_temp_files() {
        let dir = test_dir();
        fs::create_dir_all(&dir).unwrap();

        let store = VaultV3Store::new(&dir);
        fs::write(dir.join(VAULT_FILE), valid_test_blob()).unwrap();

        let temp_name = format!(".{VAULT_FILE}.0123456789abcdef0123456789abcdef.tmp");
        let temp_path = dir.join(temp_name);
        fs::write(&temp_path, b"interrupted encrypted write").unwrap();

        let unrelated = dir.join(".shadow_vault.v3.not-a-valid-suffix.tmp");
        fs::write(&unrelated, b"keep").unwrap();

        let other_file = dir.join("contacts.enc");
        fs::write(&other_file, b"keep").unwrap();

        store.remove().unwrap();

        assert!(!dir.join(VAULT_FILE).exists());
        assert!(!temp_path.exists());
        assert!(unrelated.exists());
        assert!(other_file.exists());

        let _ = fs::remove_dir_all(dir);
    }

    #[cfg(unix)]
    #[test]
    fn remove_deletes_matching_symlink_without_following_target() {
        use std::os::unix::fs::symlink;

        let dir = test_dir();
        fs::create_dir_all(&dir).unwrap();

        let outside_target = dir.with_extension("outside-target");
        fs::write(&outside_target, b"must survive").unwrap();

        let link_name = format!(".{VAULT_FILE}.0123456789abcdef0123456789abcdef.tmp");
        let link_path = dir.join(link_name);
        symlink(&outside_target, &link_path).unwrap();

        let store = VaultV3Store::new(&dir);
        store.remove().unwrap();

        assert!(!link_path.exists());
        assert_eq!(fs::read(&outside_target).unwrap(), b"must survive");

        let _ = fs::remove_dir_all(dir);
        let _ = fs::remove_file(outside_target);
    }

    #[test]
    fn remove_does_not_recursively_delete_temp_named_directory() {
        let dir = test_dir();
        fs::create_dir_all(&dir).unwrap();

        let temp_directory = dir.join(format!(
            ".{VAULT_FILE}.0123456789abcdef0123456789abcdef.tmp"
        ));
        fs::create_dir(&temp_directory).unwrap();
        let child = temp_directory.join("keep.txt");
        fs::write(&child, b"keep").unwrap();

        let store = VaultV3Store::new(&dir);
        assert!(store.remove().is_err());
        assert!(temp_directory.is_dir());
        assert!(child.is_file());

        let _ = fs::remove_dir_all(dir);
    }

    #[test]
    fn stored_vault_unlocks_real_and_decoy_without_deleting_file() {
        use crate::vault_v3::{build_v3_blob, unlock_v3_material, VaultV3SessionUnlock};

        let dir = test_dir();
        let store = VaultV3Store::new(&dir);
        let payload = b"V3 persistent integration payload";

        let blob = build_v3_blob("real-1234", "decoy-9876", payload).unwrap();
        store.save(&blob).unwrap();

        let stored_before = store.load().unwrap();

        match unlock_v3_material(&stored_before, "real-1234").unwrap() {
            VaultV3SessionUnlock::Real(material) => {
                assert_eq!(&material.payload[..], payload);
            }
            VaultV3SessionUnlock::DecoyTriggered => {
                panic!("Real-PIN wurde als Decoy erkannt");
            }
        }

        match unlock_v3_material(&stored_before, "decoy-9876").unwrap() {
            VaultV3SessionUnlock::DecoyTriggered => {}
            VaultV3SessionUnlock::Real(_) => {
                panic!("Decoy-PIN hat echte Nutzdaten freigegeben");
            }
        }

        assert_eq!(store.status(), VaultV3StoreStatus::Present);
        assert_eq!(store.load().unwrap(), stored_before);

        match unlock_v3_material(&store.load().unwrap(), "real-1234").unwrap() {
            VaultV3SessionUnlock::Real(material) => {
                assert_eq!(&material.payload[..], payload);
            }
            VaultV3SessionUnlock::DecoyTriggered => {
                panic!("Vault wurde nach Decoy-Treffer verändert");
            }
        }

        store.remove().unwrap();
        let _ = fs::remove_dir_all(dir);
    }

    #[cfg(unix)]
    #[test]
    fn load_rejects_symlink_vault_file() {
        use std::os::unix::fs::symlink;

        let dir = test_dir();
        fs::create_dir_all(&dir).unwrap();

        let target = dir.join("vault-target");
        fs::write(&target, b"not a vault").unwrap();

        symlink(&target, dir.join(VAULT_FILE)).unwrap();

        let store = VaultV3Store::new(&dir);

        assert!(store.load().is_err());
        assert_eq!(store.status(), VaultV3StoreStatus::Corrupt);

        fs::remove_dir_all(dir).unwrap();
    }
}

// ------------------------------------------------------------
// Update-Version (Anti-Rollback) – Schritt 1
// ------------------------------------------------------------

impl VaultV3Store {
    pub fn get_max_installed_version(&self) -> u64 {
        self.max_installed_version
    }

    pub fn set_max_installed_version(&mut self, version: u64) -> Result<(), VaultError> {
        if version <= self.max_installed_version {
            return Err(VaultError::VersionNotHigher);
        }
        self.max_installed_version = version;
        Ok(())
    }
}
