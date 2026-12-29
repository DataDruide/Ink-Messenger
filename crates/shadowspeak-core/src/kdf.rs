//! Projektspezifische Argon2id-Parameter und Domain-separierte Schlüsselableitung.
//!
//! Alle KDF-Aufrufe im Projekt verwenden diese Konstanten. Die Parameter
//! orientieren sich an den OWASP-Mindestwerten (19 MiB, t=2, p=1) und wurden
//! für Desktop-/Mobile-Hardware auf 64 MiB, t=3, p=1 erhöht.
//!
//! Wichtig: Die Parameter sind bewusst gepinnt. Eine Änderung der Konstanten
//! macht bestehende Vaults und Kontaktdateien unlesbar, sofern keine
//! Migrationslogik existiert.

use argon2::{Algorithm, Argon2, Params, Version};
use zeroize::Zeroizing;

/// Argon2id Memory-Kosten in KiB (64 MiB).
pub const KDF_MEMORY_KIB: u32 = 65_536;
/// Argon2id Iterationen (time cost).
pub const KDF_ITERATIONS: u32 = 3;
/// Argon2id Parallelität (lanes).
pub const KDF_PARALLELISM: u32 = 1;
/// Länge des abgeleiteten Schlüssels in Bytes.
pub const KDF_OUTPUT_LEN: usize = 32;
/// Länge des Salts in Bytes.
pub const KDF_SALT_LEN: usize = 16;

/// Domain-Separation für die verschiedenen KDF-Zwecke.
pub const DOMAIN_VAULT_META_KEY: &[u8] = b"shadowspeak-vault-meta-key-v1";
pub const DOMAIN_VAULT_PIN_HASH: &[u8] = b"shadowspeak-vault-pin-hash-v1";
pub const DOMAIN_CONTACTS_KEY: &[u8] = b"shadowspeak-contacts-key-v1";

/// Erzeugt einen Argon2id-Parametersatz mit den projektweiten Konstanten.
pub fn kdf_params() -> Params {
    Params::new(
        KDF_MEMORY_KIB,
        KDF_ITERATIONS,
        KDF_PARALLELISM,
        Some(KDF_OUTPUT_LEN),
    )
    .expect("projektweite Argon2id-Parameter müssen gültig sein")
}

/// Leitet einen 32-Byte-Schlüssel aus PIN, Salt und Domain ab.
///
/// Die Domain wird als zusätzlicher Kontext in den Salt gemischt, damit
/// derselbe PIN mit demselben Salt für verschiedene Zwecke unterschiedliche
/// Schlüssel erzeugt.
pub fn derive_key(
    pin: &[u8],
    salt: &[u8; KDF_SALT_LEN],
    domain: &[u8],
) -> Zeroizing<[u8; KDF_OUTPUT_LEN]> {
    let mut context = Zeroizing::new(Vec::with_capacity(salt.len() + domain.len()));
    context.extend_from_slice(salt);
    context.extend_from_slice(domain);

    let argon2 = Argon2::new(Algorithm::Argon2id, Version::V0x13, kdf_params());
    let mut out = Zeroizing::new([0u8; KDF_OUTPUT_LEN]);

    argon2
        .hash_password_into(pin, &context[..], &mut out[..])
        .expect("Argon2id-Ableitung mit gültigen Parametern darf nicht fehlschlagen");

    out
}

/// Erzeugt einen zufälligen 16-Byte-Salt.
pub fn generate_salt() -> [u8; KDF_SALT_LEN] {
    use rand::RngCore;
    let mut salt = [0u8; KDF_SALT_LEN];
    rand::rng().fill_bytes(&mut salt);
    salt
}
