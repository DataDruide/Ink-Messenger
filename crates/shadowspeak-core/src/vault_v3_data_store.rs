use rand_core::{OsRng, RngCore};
use std::ffi::CString;
use std::fs::{File, OpenOptions};
use std::io::{Read, Write};
use std::os::fd::{AsRawFd, FromRawFd};
use std::path::Path;
use thiserror::Error;

const DATA_DIR: &str = "v3_data";
const CONTACTS_FILE: &str = "contacts.enc";
const GROUPS_FILE: &str = "groups.enc";
const PROFILE_FILE: &str = "profile.enc";
const MAX_ENCRYPTED_BYTES: usize = 16 * 1024 * 1024 + 28;
const TEMP_RANDOM_BYTES: usize = 16;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum V3DataDomain {
    Contacts,
    Groups,
    Profile,
}

impl V3DataDomain {
    fn filename(self) -> &'static str {
        match self {
            Self::Contacts => CONTACTS_FILE,
            Self::Groups => GROUPS_FILE,
            Self::Profile => PROFILE_FILE,
        }
    }

    fn temp_prefix(self) -> &'static str {
        match self {
            Self::Contacts => ".contacts.enc.",
            Self::Groups => ".groups.enc.",
            Self::Profile => ".profile.enc.",
        }
    }
}

#[derive(Debug, Error)]
pub enum V3DataStoreError {
    #[error("I/O operation failed")]
    Io(#[from] std::io::Error),

    #[error("V3 data is too large")]
    TooLarge,

    #[error("V3 data path is not a regular file or directory")]
    InvalidPath,

    #[error("V3 data file is invalid")]
    InvalidData,
}

fn c_name(name: &str) -> Result<CString, V3DataStoreError> {
    CString::new(name).map_err(|_| V3DataStoreError::InvalidPath)
}

fn open_directory(path: &Path) -> Result<File, V3DataStoreError> {
    let mut options = OpenOptions::new();
    options.read(true);

    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.custom_flags(libc::O_DIRECTORY | libc::O_NOFOLLOW | libc::O_CLOEXEC);
    }

    let file = options.open(path)?;
    if !file.metadata()?.is_dir() {
        return Err(V3DataStoreError::InvalidPath);
    }

    Ok(file)
}

fn open_data_directory(base_dir: &Path, create: bool) -> Result<Option<File>, V3DataStoreError> {
    let root = open_directory(base_dir)?;
    let name = c_name(DATA_DIR)?;

    let mut fd = unsafe {
        libc::openat(
            root.as_raw_fd(),
            name.as_ptr(),
            libc::O_RDONLY | libc::O_DIRECTORY | libc::O_NOFOLLOW | libc::O_CLOEXEC,
        )
    };

    if fd < 0 {
        let error = std::io::Error::last_os_error();

        if error.kind() != std::io::ErrorKind::NotFound || !create {
            if error.kind() == std::io::ErrorKind::NotFound && !create {
                return Ok(None);
            }
            return Err(error.into());
        }

        let mkdir_result = unsafe { libc::mkdirat(root.as_raw_fd(), name.as_ptr(), 0o700) };

        if mkdir_result != 0 {
            let mkdir_error = std::io::Error::last_os_error();

            // Ein paralleler Ersteller darf das Verzeichnis angelegt haben.
            if mkdir_error.kind() != std::io::ErrorKind::AlreadyExists {
                return Err(mkdir_error.into());
            }
        }

        fd = unsafe {
            libc::openat(
                root.as_raw_fd(),
                name.as_ptr(),
                libc::O_RDONLY | libc::O_DIRECTORY | libc::O_NOFOLLOW | libc::O_CLOEXEC,
            )
        };

        if fd < 0 {
            return Err(std::io::Error::last_os_error().into());
        }
    }

    Ok(Some(unsafe { File::from_raw_fd(fd) }))
}

fn open_regular_file(directory: &File, name: &str) -> Result<File, V3DataStoreError> {
    let name = c_name(name)?;

    let fd = unsafe {
        libc::openat(
            directory.as_raw_fd(),
            name.as_ptr(),
            libc::O_RDONLY | libc::O_NOFOLLOW | libc::O_CLOEXEC,
        )
    };

    if fd < 0 {
        return Err(std::io::Error::last_os_error().into());
    }

    let file = unsafe { File::from_raw_fd(fd) };

    if !file.metadata()?.is_file() {
        return Err(V3DataStoreError::InvalidPath);
    }

    Ok(file)
}

fn check_target(directory: &File, filename: &str) -> Result<(), V3DataStoreError> {
    let name = c_name(filename)?;
    let mut stat = std::mem::MaybeUninit::<libc::stat>::uninit();

    let result = unsafe {
        libc::fstatat(
            directory.as_raw_fd(),
            name.as_ptr(),
            stat.as_mut_ptr(),
            libc::AT_SYMLINK_NOFOLLOW,
        )
    };

    if result != 0 {
        let error = std::io::Error::last_os_error();
        if error.kind() == std::io::ErrorKind::NotFound {
            return Ok(());
        }
        return Err(error.into());
    }

    let stat = unsafe { stat.assume_init() };

    if (stat.st_mode & libc::S_IFMT) != libc::S_IFREG {
        return Err(V3DataStoreError::InvalidPath);
    }

    Ok(())
}

fn unlink_data_entry(directory: &File, filename: &str) -> Result<(), V3DataStoreError> {
    let name = c_name(filename)?;
    let mut stat = std::mem::MaybeUninit::<libc::stat>::uninit();

    let result = unsafe {
        libc::fstatat(
            directory.as_raw_fd(),
            name.as_ptr(),
            stat.as_mut_ptr(),
            libc::AT_SYMLINK_NOFOLLOW,
        )
    };

    if result != 0 {
        let error = std::io::Error::last_os_error();
        if error.kind() == std::io::ErrorKind::NotFound {
            return Ok(());
        }
        return Err(error.into());
    }

    let stat = unsafe { stat.assume_init() };
    let kind = stat.st_mode & libc::S_IFMT;

    if kind != libc::S_IFREG && kind != libc::S_IFLNK {
        return Err(V3DataStoreError::InvalidPath);
    }

    // unlinkat entfernt den Verzeichniseintrag selbst. Ein Symlink-Ziel
    // wird dabei nicht geöffnet und nicht verändert.
    let result = unsafe { libc::unlinkat(directory.as_raw_fd(), name.as_ptr(), 0) };

    if result != 0 {
        let error = std::io::Error::last_os_error();
        if error.kind() != std::io::ErrorKind::NotFound {
            return Err(error.into());
        }
    }

    Ok(())
}

fn make_temp_name(domain: V3DataDomain) -> String {
    let mut random = [0u8; TEMP_RANDOM_BYTES];
    OsRng.fill_bytes(&mut random);

    let suffix: String = random.iter().map(|byte| format!("{byte:02x}")).collect();

    format!("{}{suffix}.tmp", domain.temp_prefix())
}

fn is_matching_temp_name(domain: V3DataDomain, name: &str) -> bool {
    let Some(suffix) = name
        .strip_prefix(domain.temp_prefix())
        .and_then(|value| value.strip_suffix(".tmp"))
    else {
        return false;
    };

    suffix.len() == TEMP_RANDOM_BYTES * 2 && suffix.bytes().all(|byte| byte.is_ascii_hexdigit())
}

pub fn read(
    base_dir: impl AsRef<Path>,
    domain: V3DataDomain,
) -> Result<Option<Vec<u8>>, V3DataStoreError> {
    let Some(directory) = open_data_directory(base_dir.as_ref(), false)? else {
        return Ok(None);
    };

    let file = match open_regular_file(&directory, domain.filename()) {
        Ok(file) => file,
        Err(V3DataStoreError::Io(error)) if error.kind() == std::io::ErrorKind::NotFound => {
            return Ok(None);
        }
        Err(error) => return Err(error),
    };

    let metadata = file.metadata()?;

    if metadata.len() < 28 {
        return Err(V3DataStoreError::InvalidData);
    }

    if metadata.len() > MAX_ENCRYPTED_BYTES as u64 {
        return Err(V3DataStoreError::TooLarge);
    }

    let mut data = Vec::with_capacity(metadata.len() as usize);
    file.take((MAX_ENCRYPTED_BYTES + 1) as u64)
        .read_to_end(&mut data)?;

    if data.len() < 28 {
        data.fill(0);
        return Err(V3DataStoreError::InvalidData);
    }

    if data.len() > MAX_ENCRYPTED_BYTES {
        data.fill(0);
        return Err(V3DataStoreError::TooLarge);
    }

    Ok(Some(data))
}

pub fn write(
    base_dir: impl AsRef<Path>,
    domain: V3DataDomain,
    encrypted_data: &[u8],
) -> Result<(), V3DataStoreError> {
    if encrypted_data.len() < 28 {
        return Err(V3DataStoreError::InvalidData);
    }

    if encrypted_data.len() > MAX_ENCRYPTED_BYTES {
        return Err(V3DataStoreError::TooLarge);
    }

    let directory =
        open_data_directory(base_dir.as_ref(), true)?.ok_or(V3DataStoreError::InvalidPath)?;

    let filename = domain.filename();
    check_target(&directory, filename)?;

    let temp_name = make_temp_name(domain);
    let temp_c = c_name(&temp_name)?;
    let target_c = c_name(filename)?;

    let fd = unsafe {
        libc::openat(
            directory.as_raw_fd(),
            temp_c.as_ptr(),
            libc::O_WRONLY | libc::O_CREAT | libc::O_EXCL | libc::O_NOFOLLOW | libc::O_CLOEXEC,
            0o600,
        )
    };

    if fd < 0 {
        return Err(std::io::Error::last_os_error().into());
    }

    let mut file = unsafe { File::from_raw_fd(fd) };

    let write_result = (|| -> Result<(), V3DataStoreError> {
        file.write_all(encrypted_data)?;
        file.sync_all()?;
        drop(file);

        // renameat ersetzt den Zielnamen atomar. Ein zwischenzeitlich
        // eingesetzter Symlink wird dabei selbst ersetzt, niemals verfolgt.
        let rename_result = unsafe {
            libc::renameat(
                directory.as_raw_fd(),
                temp_c.as_ptr(),
                directory.as_raw_fd(),
                target_c.as_ptr(),
            )
        };

        if rename_result != 0 {
            return Err(std::io::Error::last_os_error().into());
        }

        directory.sync_all()?;
        Ok(())
    })();

    if write_result.is_err() {
        unsafe {
            libc::unlinkat(directory.as_raw_fd(), temp_c.as_ptr(), 0);
        }
    }

    write_result
}

pub fn delete(base_dir: impl AsRef<Path>, domain: V3DataDomain) -> Result<(), V3DataStoreError> {
    let Some(directory) = open_data_directory(base_dir.as_ref(), false)? else {
        return Ok(());
    };

    unlink_data_entry(&directory, domain.filename())?;
    directory.sync_all()?;
    Ok(())
}

fn directory_entry_names(directory: &File) -> Result<Vec<String>, V3DataStoreError> {
    // fdopendir übernimmt den duplizierten FD. Das ursprüngliche
    // Verzeichnis-Handle bleibt für unlinkat und fsync geöffnet.
    let duplicated = unsafe { libc::dup(directory.as_raw_fd()) };
    if duplicated < 0 {
        return Err(std::io::Error::last_os_error().into());
    }

    let stream = unsafe { libc::fdopendir(duplicated) };
    if stream.is_null() {
        let error = std::io::Error::last_os_error();
        unsafe { libc::close(duplicated) };
        return Err(error.into());
    }

    let mut names = Vec::new();

    loop {
        let entry = unsafe { libc::readdir(stream) };
        if entry.is_null() {
            break;
        }

        let name_bytes = unsafe { std::ffi::CStr::from_ptr((*entry).d_name.as_ptr()).to_bytes() };

        if name_bytes == b"." || name_bytes == b".." {
            continue;
        }

        names.push(String::from_utf8_lossy(name_bytes).into_owned());
    }

    unsafe { libc::closedir(stream) };
    Ok(names)
}

pub fn wipe(base_dir: impl AsRef<Path>) -> Result<(), V3DataStoreError> {
    let Some(directory) = open_data_directory(base_dir.as_ref(), false)? else {
        return Ok(());
    };

    let mut first_error = None;

    for domain in [
        V3DataDomain::Contacts,
        V3DataDomain::Groups,
        V3DataDomain::Profile,
    ] {
        if let Err(error) = delete_from_open_directory(&directory, domain) {
            first_error.get_or_insert(error);
        }
    }

    // Namen werden aus dem bereits geöffneten Verzeichnis-Handle gelesen.
    // Entfernt wird ebenfalls relativ zu genau diesem Handle.
    match directory_entry_names(&directory) {
        Ok(names) => {
            for name in names {
                let matches_temp = is_matching_temp_name(V3DataDomain::Contacts, &name)
                    || is_matching_temp_name(V3DataDomain::Groups, &name)
                    || is_matching_temp_name(V3DataDomain::Profile, &name);

                if !matches_temp {
                    continue;
                }

                if let Err(error) = unlink_data_entry(&directory, &name) {
                    first_error.get_or_insert(error);
                }
            }
        }
        Err(error) => {
            first_error.get_or_insert(error);
        }
    }

    if let Some(error) = first_error {
        return Err(error);
    }

    directory.sync_all()?;
    Ok(())
}

fn delete_from_open_directory(
    directory: &File,
    domain: V3DataDomain,
) -> Result<(), V3DataStoreError> {
    unlink_data_entry(directory, domain.filename())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::path::PathBuf;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn test_dir() -> PathBuf {
        let suffix = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();

        std::env::temp_dir().join(format!("epoka-v3-data-{suffix}"))
    }

    fn sample() -> Vec<u8> {
        b"encrypted-record-test-ciphertext-placeholder".to_vec()
    }

    #[test]
    fn reads_and_writes_each_domain_independently() {
        let dir = test_dir();
        fs::create_dir_all(&dir).unwrap();

        write(&dir, V3DataDomain::Contacts, &sample()).unwrap();
        write(
            &dir,
            V3DataDomain::Groups,
            b"group-ciphertext-placeholder-data",
        )
        .unwrap();

        assert_eq!(read(&dir, V3DataDomain::Contacts).unwrap(), Some(sample()));
        assert_eq!(
            read(&dir, V3DataDomain::Groups).unwrap(),
            Some(b"group-ciphertext-placeholder-data".to_vec())
        );

        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn missing_data_returns_none() {
        let dir = test_dir();
        fs::create_dir_all(&dir).unwrap();

        assert_eq!(read(&dir, V3DataDomain::Contacts).unwrap(), None);

        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn replacement_publishes_complete_new_record() {
        let dir = test_dir();
        fs::create_dir_all(&dir).unwrap();

        write(
            &dir,
            V3DataDomain::Contacts,
            b"old-record-ciphertext-placeholder",
        )
        .unwrap();
        write(
            &dir,
            V3DataDomain::Contacts,
            b"new-complete-record-ciphertext-placeholder",
        )
        .unwrap();

        assert_eq!(
            read(&dir, V3DataDomain::Contacts).unwrap(),
            Some(b"new-complete-record-ciphertext-placeholder".to_vec())
        );

        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn rejects_oversized_write() {
        let dir = test_dir();
        fs::create_dir_all(&dir).unwrap();

        let oversized = vec![0xA5; MAX_ENCRYPTED_BYTES + 1];

        assert!(matches!(
            write(&dir, V3DataDomain::Contacts, &oversized),
            Err(V3DataStoreError::TooLarge)
        ));

        assert!(!dir.join(DATA_DIR).exists());

        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn rejects_oversized_existing_file() {
        let dir = test_dir();
        fs::create_dir_all(dir.join(DATA_DIR)).unwrap();

        let path = dir.join(DATA_DIR).join(CONTACTS_FILE);
        let file = File::create(&path).unwrap();
        file.set_len((MAX_ENCRYPTED_BYTES + 1) as u64).unwrap();

        assert!(matches!(
            read(&dir, V3DataDomain::Contacts),
            Err(V3DataStoreError::TooLarge)
        ));

        fs::remove_dir_all(dir).unwrap();
    }

    #[cfg(unix)]
    #[test]
    fn rejects_symlink_data_directory() {
        use std::os::unix::fs::symlink;

        let dir = test_dir();
        let outside = test_dir();
        fs::create_dir_all(&dir).unwrap();
        fs::create_dir_all(&outside).unwrap();

        symlink(&outside, dir.join(DATA_DIR)).unwrap();

        assert!(write(&dir, V3DataDomain::Contacts, b"ciphertext").is_err());
        assert!(!outside.join(CONTACTS_FILE).exists());

        fs::remove_dir_all(dir).unwrap();
        fs::remove_dir_all(outside).unwrap();
    }

    #[cfg(unix)]
    #[test]
    fn rejects_symlink_record_on_read_and_delete() {
        use std::os::unix::fs::symlink;

        let dir = test_dir();
        let outside = test_dir();
        fs::create_dir_all(dir.join(DATA_DIR)).unwrap();
        fs::create_dir_all(&outside).unwrap();

        let target = outside.join("outside.enc");
        fs::write(&target, b"outside-data").unwrap();

        symlink(&target, dir.join(DATA_DIR).join(CONTACTS_FILE)).unwrap();

        assert!(read(&dir, V3DataDomain::Contacts).is_err());
        delete(&dir, V3DataDomain::Contacts).unwrap();
        assert!(fs::symlink_metadata(dir.join(DATA_DIR).join(CONTACTS_FILE)).is_err());
        assert_eq!(fs::read(target).unwrap(), b"outside-data");

        fs::remove_dir_all(dir).unwrap();
        fs::remove_dir_all(outside).unwrap();
    }

    #[test]
    fn failed_write_does_not_replace_non_regular_target() {
        let dir = test_dir();
        fs::create_dir_all(dir.join(DATA_DIR)).unwrap();

        let target = dir.join(DATA_DIR).join(CONTACTS_FILE);
        fs::create_dir(&target).unwrap();

        assert!(write(&dir, V3DataDomain::Contacts, b"new-data").is_err());
        assert!(target.is_dir());

        let names: Vec<_> = fs::read_dir(dir.join(DATA_DIR))
            .unwrap()
            .map(|entry| entry.unwrap().file_name())
            .collect();

        assert_eq!(names.len(), 1);

        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn delete_only_removes_selected_domain() {
        let dir = test_dir();
        fs::create_dir_all(&dir).unwrap();

        write(
            &dir,
            V3DataDomain::Contacts,
            b"contacts-ciphertext-placeholder",
        )
        .unwrap();
        write(&dir, V3DataDomain::Groups, b"groups-ciphertext-placeholder").unwrap();

        delete(&dir, V3DataDomain::Contacts).unwrap();

        assert_eq!(read(&dir, V3DataDomain::Contacts).unwrap(), None);
        assert_eq!(
            read(&dir, V3DataDomain::Groups).unwrap(),
            Some(b"groups-ciphertext-placeholder".to_vec())
        );

        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn wipe_removes_only_known_records_and_matching_temp_files() {
        let dir = test_dir();
        let data_dir = dir.join(DATA_DIR);
        fs::create_dir_all(&data_dir).unwrap();

        write(
            &dir,
            V3DataDomain::Contacts,
            b"contacts-ciphertext-placeholder",
        )
        .unwrap();
        write(&dir, V3DataDomain::Groups, b"groups-ciphertext-placeholder").unwrap();

        let matching = data_dir.join(".contacts.enc.0123456789abcdef0123456789abcdef.tmp");
        let unrelated = data_dir.join(".unrelated.tmp");

        fs::write(&matching, b"partial").unwrap();
        fs::write(&unrelated, b"keep").unwrap();

        wipe(&dir).unwrap();

        assert!(!data_dir.join(CONTACTS_FILE).exists());
        assert!(!data_dir.join(GROUPS_FILE).exists());
        assert!(!matching.exists());
        assert!(unrelated.exists());

        fs::remove_dir_all(dir).unwrap();
    }

    #[cfg(unix)]
    #[test]
    fn wipe_removes_matching_symlink_without_following_target() {
        use std::os::unix::fs::symlink;

        let dir = test_dir();
        let outside = test_dir();
        let data_dir = dir.join(DATA_DIR);

        fs::create_dir_all(&data_dir).unwrap();
        fs::create_dir_all(&outside).unwrap();

        let target = outside.join("keep.enc");
        fs::write(&target, b"must-survive").unwrap();

        let link = data_dir.join(".groups.enc.0123456789abcdef0123456789abcdef.tmp");
        symlink(&target, &link).unwrap();

        wipe(&dir).unwrap();

        assert!(!link.exists());
        assert_eq!(fs::read(target).unwrap(), b"must-survive");

        fs::remove_dir_all(dir).unwrap();
        fs::remove_dir_all(outside).unwrap();
    }

    #[test]
    fn rejects_truncated_encrypted_record() {
        let dir = test_dir();
        fs::create_dir_all(dir.join(DATA_DIR)).unwrap();

        fs::write(dir.join(DATA_DIR).join(CONTACTS_FILE), [0xA5; 27]).unwrap();

        assert!(matches!(
            read(&dir, V3DataDomain::Contacts),
            Err(V3DataStoreError::InvalidData)
        ));

        fs::remove_dir_all(dir).unwrap();
    }

    #[cfg(unix)]
    #[test]
    fn delete_removes_symlink_without_following_target() {
        use std::os::unix::fs::symlink;

        let dir = test_dir();
        let data_dir = dir.join(DATA_DIR);
        fs::create_dir_all(&data_dir).unwrap();

        let outside = dir.join("outside-secret");
        fs::write(&outside, b"must-remain").unwrap();

        symlink(&outside, data_dir.join(CONTACTS_FILE)).unwrap();

        delete(&dir, V3DataDomain::Contacts).unwrap();

        assert!(!fs::symlink_metadata(data_dir.join(CONTACTS_FILE)).is_ok());
        assert_eq!(fs::read(&outside).unwrap(), b"must-remain");

        fs::remove_dir_all(dir).unwrap();
    }

    #[cfg(unix)]
    #[test]
    fn wipe_removes_data_symlinks_without_following_targets() {
        use std::os::unix::fs::symlink;

        let dir = test_dir();
        let data_dir = dir.join(DATA_DIR);
        fs::create_dir_all(&data_dir).unwrap();

        let outside = dir.join("outside-groups");
        fs::write(&outside, b"outside-data").unwrap();

        symlink(&outside, data_dir.join(GROUPS_FILE)).unwrap();

        wipe(&dir).unwrap();

        assert!(!fs::symlink_metadata(data_dir.join(GROUPS_FILE)).is_ok());
        assert_eq!(fs::read(&outside).unwrap(), b"outside-data");

        fs::remove_dir_all(dir).unwrap();
    }
}
