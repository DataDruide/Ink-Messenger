use chacha20poly1305::{
    aead::{Aead, KeyInit},
    ChaCha20Poly1305, Nonce,
};
use ed25519_dalek::SigningKey;
use hkdf::Hkdf;
use ml_kem::{
    kem::{Decapsulate, Encapsulate},
    Ciphertext, EncodedSizeUser, KemCore, MlKem1024,
};
use rand_core::{OsRng, RngCore};
use sha3::Sha3_256;
use thiserror::Error;
use x25519_dalek::{PublicKey as X25519Public, StaticSecret as X25519Secret};
use zeroize::{Zeroize, ZeroizeOnDrop, Zeroizing};

type EncapsKey1024 = <MlKem1024 as KemCore>::EncapsulationKey;
type DecapsKey1024 = <MlKem1024 as KemCore>::DecapsulationKey;
type Ct1024 = Ciphertext<MlKem1024>;

#[derive(Debug, Error)]
pub enum CryptoError {
    #[error("encryption failed")]
    EncryptFailed,
    #[error("decryption or authentication failed (fail-closed)")]
    DecryptFailed,
    #[error("key derivation failed")]
    KdfFailed,
    #[error("invalid input length")]
    InvalidInput,
}

#[derive(Clone, Zeroize, ZeroizeOnDrop)]
pub struct SessionKey(pub [u8; 32]);

pub struct HybridKeypair {
    pub x25519_secret: X25519Secret,
    pub x25519_public: X25519Public,
    pub pq_encaps_key: EncapsKey1024,
    pq_decaps_key: DecapsKey1024,
}

pub struct HybridPublicBundle {
    pub x25519_public: [u8; 32],
    pub pq_encaps_bytes: Vec<u8>,
}

pub struct HybridHandshakeMessage {
    pub x25519_ephemeral_public: [u8; 32],
    pub pq_ciphertext: Vec<u8>,
}

impl HybridKeypair {
    pub fn generate() -> Self {
        let x25519_secret = X25519Secret::random_from_rng(OsRng);
        let x25519_public = X25519Public::from(&x25519_secret);
        let (pq_decaps_key, pq_encaps_key) = MlKem1024::generate(&mut OsRng);

        Self {
            x25519_secret,
            x25519_public,
            pq_encaps_key,
            pq_decaps_key,
        }
    }

    pub fn public_bundle(&self) -> HybridPublicBundle {
        HybridPublicBundle {
            x25519_public: *self.x25519_public.as_bytes(),
            pq_encaps_bytes: self.pq_encaps_key.as_bytes().as_slice().to_vec(),
        }
    }

    pub fn encapsulate_to(
        peer: &HybridPublicBundle,
    ) -> Result<(HybridHandshakeMessage, SessionKey), CryptoError> {
        let eph_secret = X25519Secret::random_from_rng(OsRng);
        let eph_public = X25519Public::from(&eph_secret);
        let peer_x = X25519Public::from(peer.x25519_public);
        let x_shared_raw = eph_secret.diffie_hellman(&peer_x);
        if !x_shared_raw.was_contributory() {
            return Err(CryptoError::InvalidInput);
        }
        let x_shared = Zeroizing::new(*x_shared_raw.as_bytes());

        let ek_arr: &[u8; 1568] = peer
            .pq_encaps_bytes
            .as_slice()
            .try_into()
            .map_err(|_| CryptoError::InvalidInput)?;
        let pq_ek = EncapsKey1024::from_bytes(ek_arr.into());
        let (pq_ct, mut pq_ss) = pq_ek
            .encapsulate(&mut OsRng)
            .map_err(|_| CryptoError::KdfFailed)?;

        let mut pq_shared = Zeroizing::new([0u8; 32]);
        pq_shared.copy_from_slice(pq_ss.as_slice());
        pq_ss.as_mut_slice().zeroize();
        let session_key = derive_hybrid_session_key(&x_shared, &pq_shared)?;

        Ok((
            HybridHandshakeMessage {
                x25519_ephemeral_public: *eph_public.as_bytes(),
                pq_ciphertext: pq_ct.as_slice().to_vec(),
            },
            session_key,
        ))
    }

    pub fn decapsulate_from(
        &self,
        msg: &HybridHandshakeMessage,
    ) -> Result<SessionKey, CryptoError> {
        let peer_eph_x = X25519Public::from(msg.x25519_ephemeral_public);
        let x_shared_raw = self.x25519_secret.diffie_hellman(&peer_eph_x);
        if !x_shared_raw.was_contributory() {
            return Err(CryptoError::InvalidInput);
        }
        let x_shared = Zeroizing::new(*x_shared_raw.as_bytes());

        let ct_arr: &[u8; 1568] = msg
            .pq_ciphertext
            .as_slice()
            .try_into()
            .map_err(|_| CryptoError::InvalidInput)?;
        let pq_ct = Ct1024::try_from(ct_arr.as_slice()).map_err(|_| CryptoError::InvalidInput)?;
        let mut pq_ss = self
            .pq_decaps_key
            .decapsulate(&pq_ct)
            .map_err(|_| CryptoError::KdfFailed)?;

        let mut pq_shared = Zeroizing::new([0u8; 32]);
        pq_shared.copy_from_slice(pq_ss.as_slice());
        pq_ss.as_mut_slice().zeroize();
        derive_hybrid_session_key(&x_shared, &pq_shared)
    }
}

fn derive_hybrid_session_key(
    x25519_secret: &[u8; 32],
    pq_secret: &[u8; 32],
) -> Result<SessionKey, CryptoError> {
    let mut ikm = Zeroizing::new(Vec::with_capacity(64));
    ikm.extend_from_slice(x25519_secret);
    ikm.extend_from_slice(pq_secret);

    let hk = Hkdf::<Sha3_256>::new(Some(b"shadowspeak-v0.1-hybrid-salt"), &ikm);

    let mut okm = Zeroizing::new([0u8; 32]);
    hk.expand(b"shadowspeak-v0.1-session-key", &mut *okm)
        .map_err(|_| CryptoError::KdfFailed)?;

    Ok(SessionKey(*okm))
}

pub fn derive_invite_bound_session_key(
    hybrid_key: &SessionKey,
    invite_secret: &[u8; 32],
    channel_id: &str,
    handshake_id: &[u8; 16],
) -> Result<SessionKey, CryptoError> {
    if channel_id.is_empty() || channel_id.len() > 256 {
        return Err(CryptoError::InvalidInput);
    }

    let mut ikm = Zeroizing::new([0u8; 64]);
    ikm[..32].copy_from_slice(&hybrid_key.0);
    ikm[32..].copy_from_slice(invite_secret);

    let hk = Hkdf::<Sha3_256>::new(Some(channel_id.as_bytes()), &ikm[..]);
    drop(ikm);

    const CONTEXT: &[u8] = b"shadowspeak-v0.1-invite-bound-session";
    let mut info = Zeroizing::new([0u8; CONTEXT.len() + 16]);
    info[..CONTEXT.len()].copy_from_slice(CONTEXT);
    info[CONTEXT.len()..].copy_from_slice(handshake_id);

    let mut okm = Zeroizing::new([0u8; 32]);
    hk.expand(&info[..], &mut *okm)
        .map_err(|_| CryptoError::KdfFailed)?;

    Ok(SessionKey(*okm))
}

pub fn rotate_key(current: &mut SessionKey) -> Result<(), CryptoError> {
    let hk = Hkdf::<Sha3_256>::new(Some(b"shadowspeak-v0.1-ratchet"), &current.0);
    let mut next = Zeroizing::new([0u8; 32]);
    hk.expand(b"next-chain-key", &mut *next)
        .map_err(|_| CryptoError::KdfFailed)?;
    current.0.zeroize();
    current.0 = *next;
    Ok(())
}

/// Leitet einen Relay-Session-Schlüssel aus Join-Secret und Kanal-ID ab.
///
/// Dieser Pfad wird für die Relay-Frame-Verschlüsselung verwendet. Der
/// Join-Secret ist ein Bearer-Geheimnis mit hoher Entropie (nicht der PIN),
/// daher ist HKDF hier ausreichend.
pub fn derive_relay_session_key(
    join_secret: &str,
    channel_id: &str,
) -> Result<SessionKey, CryptoError> {
    let hk = Hkdf::<Sha3_256>::new(Some(channel_id.as_bytes()), join_secret.as_bytes());
    let mut okm = Zeroizing::new([0u8; 32]);
    hk.expand(b"shadowspeak-v0.1-relay-session", &mut *okm)
        .map_err(|_| CryptoError::KdfFailed)?;
    Ok(SessionKey(*okm))
}

/// Leitet einen Kontakt-Schlüssel aus PIN und Vault-Salt ab.
///
/// Im Gegensatz zum Relay-Pfad ist der PIN ein menschliches Geheimnis mit
/// geringer Entropie. Deshalb wird hier Argon2id mit projektweit gepinnten
/// Parametern verwendet (kdf.rs), nicht HKDF.
pub fn derive_contacts_session_key(
    pin: &str,
    vault_salt: &[u8; 16],
) -> Result<SessionKey, CryptoError> {
    let key = crate::kdf::derive_key(
        pin.as_bytes(),
        vault_salt,
        crate::kdf::DOMAIN_CONTACTS_KEY,
    );
    Ok(SessionKey(key))
}

/// Leitet einen eigenen Ed25519-Geräteschlüssel aus dem lokalen
/// 32-Byte-Identity-Seed ab.
///
/// Diese Ableitung ist absichtlich unabhängig von der bisherigen
/// Kontaktidentität, Signal-Identität und Relay-Session-Ableitung.
pub fn derive_device_signing_key(identity_seed: &[u8]) -> Result<SigningKey, CryptoError> {
    if identity_seed.len() != 32 {
        return Err(CryptoError::InvalidInput);
    }

    let hk = Hkdf::<Sha3_256>::new(Some(b"shadowspeak-device-signing-v1"), identity_seed);

    let mut secret = Zeroizing::new([0u8; 32]);

    hk.expand(b"ed25519-private-key-v1", &mut *secret)
        .map_err(|_| CryptoError::KdfFailed)?;

    Ok(SigningKey::from_bytes(&secret))
}

pub fn encrypt_aead(
    key: &SessionKey,
    aad: &[u8],
    plaintext: &[u8],
) -> Result<Vec<u8>, CryptoError> {
    let cipher =
        ChaCha20Poly1305::new_from_slice(&key.0).map_err(|_| CryptoError::EncryptFailed)?;
    let mut nonce_bytes = Zeroizing::new([0u8; 12]);
    OsRng.fill_bytes(&mut *nonce_bytes);
    let nonce = Nonce::from_slice(&nonce_bytes[..]);

    let ct = cipher
        .encrypt(
            nonce,
            chacha20poly1305::aead::Payload {
                msg: plaintext,
                aad,
            },
        )
        .map_err(|_| CryptoError::EncryptFailed)?;

    let mut out = Vec::with_capacity(12 + ct.len());
    out.extend_from_slice(&nonce_bytes[..]);
    out.extend_from_slice(&ct);
    Ok(out)
}

pub fn decrypt_aead(key: &SessionKey, aad: &[u8], wire: &[u8]) -> Result<Vec<u8>, CryptoError> {
    if wire.len() < 12 {
        return Err(CryptoError::InvalidInput);
    }
    let cipher =
        ChaCha20Poly1305::new_from_slice(&key.0).map_err(|_| CryptoError::DecryptFailed)?;
    let nonce = Nonce::from_slice(&wire[..12]);

    cipher
        .decrypt(
            nonce,
            chacha20poly1305::aead::Payload {
                msg: &wire[12..],
                aad,
            },
        )
        .map_err(|_| CryptoError::DecryptFailed)
}
