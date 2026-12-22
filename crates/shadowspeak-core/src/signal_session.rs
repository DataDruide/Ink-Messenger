use base64::{engine::general_purpose::STANDARD, Engine};
use futures_executor::block_on;
use hkdf::Hkdf;
use libsignal_protocol::{
    initiate_session, kem, message_decrypt, message_encrypt, CiphertextMessage,
    CiphertextMessageType, DeviceId, GenericSignedPreKey, IdentityKey, IdentityKeyPair,
    IdentityKeyStore, InMemSignalProtocolStore, KeyPair, KyberPreKeyId, KyberPreKeyRecord,
    KyberPreKeyStore, PreKeyBundle, PreKeyId, PreKeyRecord, PreKeySignalMessage, PreKeyStore,
    ProtocolAddress, PublicKey, SignalMessage, SignedPreKeyId, SignedPreKeyRecord,
    SignedPreKeyStore, Timestamp,
};
use rand::{rngs::OsRng, Rng, TryRngCore as _};
use serde::{Deserialize, Serialize};
use sha3::Sha3_256;
use std::{ffi::CStr, os::raw::c_char, time::SystemTime};
use zeroize::{Zeroize, Zeroizing};

const MAX_SIGNAL_MESSAGE_BYTES: usize = 64 * 1024;
const MAX_SIGNAL_CIPHERTEXT_BYTES: usize = MAX_SIGNAL_MESSAGE_BYTES + 2048;
const SIGNAL_IDENTITY_BYTES: usize = 33;
const MAX_SIGNAL_BUNDLE_BYTES: usize = 16 * 1024;
const PREKEY_MESSAGE_TAG: u8 = 1;
const SIGNAL_MESSAGE_TAG: u8 = 2;

#[derive(Serialize, Deserialize)]
struct SignalBundle {
    registration_id: u32,
    device_id: u32,
    pre_key_id: u32,
    pre_key_public: String,
    signed_pre_key_id: u32,
    signed_pre_key_public: String,
    signed_pre_key_signature: String,
    kyber_pre_key_id: u32,
    kyber_pre_key_public: String,
    kyber_pre_key_signature: String,
    identity_key: String,
}

pub struct SignalEndpoint {
    store: InMemSignalProtocolStore,
    local_address: ProtocolAddress,
    remote_address: ProtocolAddress,
    pinned_peer_identity: Option<IdentityKey>,
}

impl SignalEndpoint {
    fn new(identity_seed: &str) -> Result<(Self, Vec<u8>), String> {
        let identity_key_pair = signal_identity_key_pair(identity_seed)?;
        let mut rng = OsRng.unwrap_err();
        let registration_id = (rng.random::<u32>() % 0x3ffe) + 1;
        let mut store = InMemSignalProtocolStore::new(identity_key_pair, registration_id)
            .map_err(|error| error.to_string())?;

        let pre_key_id = PreKeyId::from(1u32);
        let signed_pre_key_id = SignedPreKeyId::from(1u32);
        let kyber_pre_key_id = KyberPreKeyId::from(1u32);
        let pre_key_pair = KeyPair::generate(&mut rng);
        let signed_pre_key_pair = KeyPair::generate(&mut rng);
        let kyber_pre_key_pair = kem::KeyPair::generate(kem::KeyType::Kyber1024, &mut rng);

        let signed_public = signed_pre_key_pair.public_key.serialize();
        let identity_signature = identity_key_pair
            .private_key()
            .calculate_signature(&signed_public, &mut rng)
            .map_err(|error| error.to_string())?;
        let kyber_public = kyber_pre_key_pair.public_key.serialize();
        let kyber_signature = identity_key_pair
            .private_key()
            .calculate_signature(&kyber_public, &mut rng)
            .map_err(|error| error.to_string())?;
        block_on(
            store
                .pre_key_store
                .save_pre_key(pre_key_id, &PreKeyRecord::new(pre_key_id, &pre_key_pair)),
        )
        .map_err(|error| error.to_string())?;
        block_on(store.signed_pre_key_store.save_signed_pre_key(
            signed_pre_key_id,
            &SignedPreKeyRecord::new(
                signed_pre_key_id,
                Timestamp::from_epoch_millis(0),
                &signed_pre_key_pair,
                &identity_signature,
            ),
        ))
        .map_err(|error| error.to_string())?;
        block_on(store.kyber_pre_key_store.save_kyber_pre_key(
            kyber_pre_key_id,
            &KyberPreKeyRecord::new(
                kyber_pre_key_id,
                Timestamp::from_epoch_millis(0),
                &kyber_pre_key_pair,
                &kyber_signature,
            ),
        ))
        .map_err(|error| error.to_string())?;

        let wire_bundle = SignalBundle {
            registration_id,
            device_id: 1,
            pre_key_id: 1,
            pre_key_public: encode_hex(&pre_key_pair.public_key.serialize()),
            signed_pre_key_id: 1,
            signed_pre_key_public: encode_hex(&signed_public),
            signed_pre_key_signature: encode_hex(&identity_signature),
            kyber_pre_key_id: 1,
            kyber_pre_key_public: encode_hex(&kyber_public),
            kyber_pre_key_signature: encode_hex(&kyber_signature),
            identity_key: encode_hex(&identity_key_pair.identity_key().serialize()),
        };
        let json = serde_json::to_vec(&wire_bundle).map_err(|error| error.to_string())?;

        Ok((
            Self {
                store,
                local_address: ProtocolAddress::new(
                    "shadowspeak-local".to_string(),
                    DeviceId::new(1).map_err(|error| error.to_string())?,
                ),
                remote_address: ProtocolAddress::new(
                    "shadowspeak-peer".to_string(),
                    DeviceId::new(1).map_err(|error| error.to_string())?,
                ),
                pinned_peer_identity: None,
            },
            json,
        ))
    }

    fn pin_peer_identity(&mut self, serialized_identity: &[u8]) -> Result<(), String> {
        let identity =
            IdentityKey::decode(serialized_identity).map_err(|error| error.to_string())?;
        if let Some(pinned) = self.pinned_peer_identity {
            if pinned != identity {
                return Err("Signal peer identity changed".into());
            }
        } else {
            block_on(
                self.store
                    .identity_store
                    .save_identity(&self.remote_address, &identity),
            )
            .map_err(|error| error.to_string())?;
            self.pinned_peer_identity = Some(identity);
        }
        Ok(())
    }

    fn initiate(
        &mut self,
        serialized_bundle: &[u8],
        expected_identity: &[u8],
    ) -> Result<(), String> {
        if serialized_bundle.len() > MAX_SIGNAL_BUNDLE_BYTES {
            return Err("Signal pre-key bundle exceeds size limit".into());
        }
        let decoded: SignalBundle =
            serde_json::from_slice(serialized_bundle).map_err(|error| error.to_string())?;
        let bundle = decoded.into_pre_key_bundle()?;
        let bundle_identity = bundle
            .identity_key()
            .map_err(|error| error.to_string())?
            .serialize();
        if bundle_identity.as_ref() != expected_identity {
            return Err("Signed invitation identity does not match Signal bundle".into());
        }
        self.pin_peer_identity(expected_identity)?;
        let mut rng = OsRng.unwrap_err();
        block_on(initiate_session(
            &self.remote_address,
            &self.local_address,
            &mut self.store.session_store,
            &mut self.store.identity_store,
            &bundle,
            SystemTime::now(),
            &mut rng,
        ))
        .map_err(|error| error.to_string())
    }

    fn encrypt(&mut self, plaintext: &[u8]) -> Result<Vec<u8>, String> {
        if plaintext.is_empty() || plaintext.len() > MAX_SIGNAL_MESSAGE_BYTES {
            return Err("Invalid Signal plaintext length".into());
        }
        let mut rng = OsRng.unwrap_err();
        let message = block_on(message_encrypt(
            plaintext,
            &self.remote_address,
            &self.local_address,
            &mut self.store.session_store,
            &mut self.store.identity_store,
            SystemTime::now(),
            &mut rng,
        ))
        .map_err(|error| error.to_string())?;
        let tag = match message.message_type() {
            CiphertextMessageType::PreKey => PREKEY_MESSAGE_TAG,
            CiphertextMessageType::Whisper => SIGNAL_MESSAGE_TAG,
            _ => return Err("Unsupported Signal ciphertext type".into()),
        };
        let serialized = message.serialize();
        let mut output = Vec::with_capacity(serialized.len() + 1);
        output.push(tag);
        output.extend_from_slice(serialized);
        Ok(output)
    }

    fn decrypt(&mut self, tagged_ciphertext: &[u8]) -> Result<(Vec<u8>, Vec<u8>), String> {
        if tagged_ciphertext.len() < 2 || tagged_ciphertext.len() > MAX_SIGNAL_CIPHERTEXT_BYTES {
            return Err("Invalid Signal ciphertext length".into());
        }
        let message = match tagged_ciphertext[0] {
            PREKEY_MESSAGE_TAG => {
                let pre_key = PreKeySignalMessage::try_from(&tagged_ciphertext[1..])
                    .map_err(|error| error.to_string())?;
                let identity = pre_key.identity_key().serialize();
                if self
                    .pinned_peer_identity
                    .is_some_and(|pinned| pinned.serialize().as_ref() != identity.as_ref())
                {
                    return Err("Incoming Signal identity does not match verified contact".into());
                }
                CiphertextMessage::PreKeySignalMessage(pre_key)
            }
            SIGNAL_MESSAGE_TAG => CiphertextMessage::SignalMessage(
                SignalMessage::try_from(&tagged_ciphertext[1..])
                    .map_err(|error| error.to_string())?,
            ),
            _ => return Err("Unknown Signal ciphertext type".into()),
        };
        let mut rng = OsRng.unwrap_err();
        let mut plaintext = Zeroizing::new(
            block_on(message_decrypt(
                &message,
                &self.remote_address,
                &self.local_address,
                &mut self.store.session_store,
                &mut self.store.identity_store,
                &mut self.store.pre_key_store,
                &self.store.signed_pre_key_store,
                &mut self.store.kyber_pre_key_store,
                &mut rng,
            ))
            .map_err(|error| error.to_string())?,
        );
        let peer_identity = block_on(self.store.identity_store.get_identity(&self.remote_address))
            .map_err(|error| error.to_string())?
            .ok_or_else(|| "Signal peer identity was not recorded".to_string())?
            .serialize()
            .into_vec();
        if self
            .pinned_peer_identity
            .is_some_and(|pinned| pinned.serialize().as_ref() != peer_identity.as_slice())
        {
            plaintext.zeroize();
            return Err("Signal peer identity does not match verified contact".into());
        }
        Ok((std::mem::take(&mut *plaintext), peer_identity))
    }
}

fn signal_identity_key_pair(identity_seed: &str) -> Result<IdentityKeyPair, String> {
    let seed = Zeroizing::new(
        STANDARD
            .decode(identity_seed)
            .map_err(|_| "Secure identity seed is not valid base64".to_string())?,
    );

    if seed.len() != 32 {
        return Err("Secure identity seed must be 32 bytes".into());
    }

    let mut private_bytes = Zeroizing::new([0u8; 32]);

    Hkdf::<Sha3_256>::new(Some(b"shadowspeak-libsignal-identity-v1"), &seed)
        .expand(b"curve25519-private-key", &mut *private_bytes)
        .map_err(|_| "Could not derive Signal identity key".to_string())?;

    let private_key = libsignal_protocol::PrivateKey::deserialize(&*private_bytes)
        .map_err(|error| error.to_string())?;

    IdentityKeyPair::try_from(private_key).map_err(|error| error.to_string())
}

impl SignalBundle {
    fn into_pre_key_bundle(self) -> Result<PreKeyBundle, String> {
        let pre_key_public = decode_hex(&self.pre_key_public)?;
        let signed_pre_key_public = decode_hex(&self.signed_pre_key_public)?;
        let signed_pre_key_signature = decode_hex(&self.signed_pre_key_signature)?;
        let kyber_pre_key_public = decode_hex(&self.kyber_pre_key_public)?;
        let kyber_pre_key_signature = decode_hex(&self.kyber_pre_key_signature)?;
        let identity_key = decode_hex(&self.identity_key)?;

        PreKeyBundle::new(
            self.registration_id,
            DeviceId::new(
                u8::try_from(self.device_id)
                    .map_err(|_| "Signal device ID exceeds valid range".to_string())?,
            )
            .map_err(|error| error.to_string())?,
            Some((
                PreKeyId::from(self.pre_key_id),
                PublicKey::deserialize(&pre_key_public).map_err(|error| error.to_string())?,
            )),
            SignedPreKeyId::from(self.signed_pre_key_id),
            PublicKey::deserialize(&signed_pre_key_public).map_err(|error| error.to_string())?,
            signed_pre_key_signature,
            KyberPreKeyId::from(self.kyber_pre_key_id),
            kem::PublicKey::deserialize(&kyber_pre_key_public)
                .map_err(|error| error.to_string())?,
            kyber_pre_key_signature,
            IdentityKey::decode(&identity_key).map_err(|error| error.to_string())?,
        )
        .map_err(|error| error.to_string())
    }
}

fn encode_hex(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut result = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        result.push(HEX[(byte >> 4) as usize] as char);
        result.push(HEX[(byte & 0x0f) as usize] as char);
    }
    result
}

fn decode_hex(value: &str) -> Result<Vec<u8>, String> {
    if !value.len().is_multiple_of(2) || value.len() > MAX_SIGNAL_BUNDLE_BYTES * 2 {
        return Err("Invalid hex field in Signal bundle".into());
    }
    (0..value.len())
        .step_by(2)
        .map(|index| {
            u8::from_str_radix(&value[index..index + 2], 16).map_err(|error| error.to_string())
        })
        .collect()
}

unsafe fn copy_output(bytes: &[u8], output: *mut u8, capacity: u32, length: *mut u32) -> bool {
    if !length.is_null() {
        unsafe {
            *length = 0;
        }
    }

    if output.is_null() || length.is_null() || bytes.len() > capacity as usize {
        return false;
    }

    unsafe {
        std::ptr::copy_nonoverlapping(bytes.as_ptr(), output, bytes.len());
        *length = bytes.len() as u32;
    }
    true
}

/// Leitet den öffentlichen Signal-Identitätsschlüssel ab.
///
/// # Safety
/// `identity_seed` muss auf einen gültigen, nullterminierten C-String zeigen.
/// `output` muss für mindestens `output_capacity` Bytes beschreibbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_signal_identity_public(
    identity_seed: *const c_char,
    output: *mut u8,
    output_capacity: u32,
) -> i32 {
    if identity_seed.is_null() || output.is_null() || output_capacity < 33 {
        return 0;
    }
    let Ok(identity_seed) = unsafe { CStr::from_ptr(identity_seed) }.to_str() else {
        return 0;
    };
    let Ok(identity_key_pair) = signal_identity_key_pair(identity_seed) else {
        return 0;
    };
    let serialized = identity_key_pair.identity_key().serialize();
    unsafe {
        std::ptr::copy_nonoverlapping(serialized.as_ref().as_ptr(), output, 33);
    }
    1
}

/// Erstellt einen Signal-Endpunkt und gibt dessen Bundle sowie Handle zurück.
///
/// # Safety
/// `identity_seed` muss auf einen gültigen, nullterminierten C-String zeigen.
/// `bundle_output` muss für `bundle_capacity` Bytes und
/// `bundle_len_output` für einen `u32` beschreibbar sein.
/// Ein erfolgreich zurückgegebenes Handle muss genau einmal freigegeben werden.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_signal_endpoint_create(
    identity_seed: *const c_char,
    bundle_output: *mut u8,
    bundle_capacity: u32,
    bundle_len_output: *mut u32,
) -> usize {
    if !bundle_len_output.is_null() {
        unsafe {
            *bundle_len_output = 0;
        }
    }

    if identity_seed.is_null() || bundle_output.is_null() || bundle_len_output.is_null() {
        return 0;
    }
    let Ok(identity_seed) = unsafe { CStr::from_ptr(identity_seed) }.to_str() else {
        return 0;
    };
    let Ok((endpoint, bundle)) = SignalEndpoint::new(identity_seed) else {
        return 0;
    };
    if !unsafe { copy_output(&bundle, bundle_output, bundle_capacity, bundle_len_output) } {
        return 0;
    }
    Box::into_raw(Box::new(endpoint)) as usize
}

/// Gibt einen zuvor erstellten Signal-Endpunkt frei.
///
/// # Safety
/// `handle` muss 0 oder ein gültiges, noch nicht freigegebenes Handle aus
/// `shadowspeak_signal_endpoint_create` sein. Es darf währenddessen kein
/// anderer Zugriff auf denselben Endpunkt stattfinden.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_signal_endpoint_free(handle: usize) {
    if handle != 0 {
        unsafe {
            drop(Box::from_raw(handle as *mut SignalEndpoint));
        }
    }
}

/// Initialisiert einen Signal-Endpunkt anhand des Peer-Bundles.
///
/// # Safety
/// `handle` muss ein gültiger, exklusiv verwendeter Signal-Endpunkt sein.
/// `bundle` muss für `bundle_len` Bytes und `expected_identity` für
/// `expected_identity_len` Bytes lesbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_signal_endpoint_initiate(
    handle: usize,
    bundle: *const u8,
    bundle_len: u32,
    expected_identity: *const u8,
    expected_identity_len: u32,
) -> i32 {
    if handle == 0
        || bundle.is_null()
        || expected_identity.is_null()
        || bundle_len == 0
        || bundle_len as usize > MAX_SIGNAL_BUNDLE_BYTES
        || expected_identity_len != 33
    {
        return 0;
    }
    let endpoint = unsafe { &mut *(handle as *mut SignalEndpoint) };
    let bundle = unsafe { std::slice::from_raw_parts(bundle, bundle_len as usize) };
    let expected_identity =
        unsafe { std::slice::from_raw_parts(expected_identity, expected_identity_len as usize) };
    if endpoint.initiate(bundle, expected_identity).is_ok() {
        1
    } else {
        0
    }
}

/// Fixiert den öffentlichen Identitätsschlüssel des Peers.
///
/// # Safety
/// `handle` muss ein gültiger, exklusiv verwendeter Signal-Endpunkt sein.
/// `identity` muss für `identity_len` Bytes lesbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_signal_endpoint_pin_peer(
    handle: usize,
    identity: *const u8,
    identity_len: u32,
) -> i32 {
    if handle == 0 || identity.is_null() || identity_len != 33 {
        return 0;
    }
    let endpoint = unsafe { &mut *(handle as *mut SignalEndpoint) };
    let identity = unsafe { std::slice::from_raw_parts(identity, identity_len as usize) };
    if endpoint.pin_peer_identity(identity).is_ok() {
        1
    } else {
        0
    }
}

/// Verschlüsselt eine Nachricht mit dem Signal-Endpunkt.
///
/// # Safety
/// `handle` muss ein gültiger, exklusiv verwendeter Signal-Endpunkt sein.
/// `plaintext` muss für `plaintext_len` Bytes lesbar sein, `output` für
/// `output_capacity` Bytes und `output_len` für einen `u32` beschreibbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_signal_endpoint_encrypt(
    handle: usize,
    plaintext: *const u8,
    plaintext_len: u32,
    output: *mut u8,
    output_capacity: u32,
    output_len: *mut u32,
) -> i32 {
    if !output_len.is_null() {
        unsafe {
            *output_len = 0;
        }
    }

    if handle == 0
        || plaintext.is_null()
        || output.is_null()
        || output_len.is_null()
        || plaintext_len == 0
        || plaintext_len as usize > MAX_SIGNAL_MESSAGE_BYTES
        || (output_capacity as usize) < MAX_SIGNAL_CIPHERTEXT_BYTES
    {
        return 0;
    }

    let endpoint = unsafe { &mut *(handle as *mut SignalEndpoint) };
    let plaintext = unsafe { std::slice::from_raw_parts(plaintext, plaintext_len as usize) };
    match endpoint.encrypt(plaintext) {
        Ok(ciphertext)
            if unsafe { copy_output(&ciphertext, output, output_capacity, output_len) } =>
        {
            1
        }
        _ => 0,
    }
}

/// Entschlüsselt eine Signal-Nachricht und gibt die Peer-Identität zurück.
///
/// # Safety
/// `handle` muss ein gültiger, exklusiv verwendeter Signal-Endpunkt sein.
/// `ciphertext` muss für `ciphertext_len` Bytes lesbar sein. Die beiden
/// Ausgabepuffer müssen für ihre angegebenen Kapazitäten und beide
/// Längenpointer jeweils für einen `u32` beschreibbar sein.
#[no_mangle]
pub unsafe extern "C" fn shadowspeak_signal_endpoint_decrypt(
    handle: usize,
    ciphertext: *const u8,
    ciphertext_len: u32,
    plaintext_output: *mut u8,
    plaintext_capacity: u32,
    plaintext_len_output: *mut u32,
    identity_output: *mut u8,
    identity_capacity: u32,
    identity_len_output: *mut u32,
) -> i32 {
    if !plaintext_len_output.is_null() {
        unsafe {
            *plaintext_len_output = 0;
        }
    }
    if !identity_len_output.is_null() {
        unsafe {
            *identity_len_output = 0;
        }
    }

    if handle == 0
        || ciphertext.is_null()
        || plaintext_output.is_null()
        || plaintext_len_output.is_null()
        || identity_output.is_null()
        || identity_len_output.is_null()
        || ciphertext_len < 2
        || ciphertext_len as usize > MAX_SIGNAL_CIPHERTEXT_BYTES
        || (plaintext_capacity as usize) < MAX_SIGNAL_MESSAGE_BYTES
        || (identity_capacity as usize) < SIGNAL_IDENTITY_BYTES
    {
        return 0;
    }

    let endpoint = unsafe { &mut *(handle as *mut SignalEndpoint) };
    let ciphertext = unsafe { std::slice::from_raw_parts(ciphertext, ciphertext_len as usize) };
    match endpoint.decrypt(ciphertext) {
        Ok((mut plaintext, identity)) => {
            let copied = unsafe {
                copy_output(
                    &plaintext,
                    plaintext_output,
                    plaintext_capacity,
                    plaintext_len_output,
                ) && copy_output(
                    &identity,
                    identity_output,
                    identity_capacity,
                    identity_len_output,
                )
            };
            plaintext.zeroize();
            i32::from(copied)
        }
        Err(_) => 0,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn identity_seed(byte: u8) -> String {
        STANDARD.encode([byte; 32])
    }

    fn identity(bundle: &[u8]) -> Vec<u8> {
        let bundle: SignalBundle = serde_json::from_slice(bundle).unwrap();
        decode_hex(&bundle.identity_key).unwrap()
    }

    #[test]
    fn pqxdh_ratchet_round_trip_and_identity_pin() {
        let (mut alice, alice_bundle) = SignalEndpoint::new(&identity_seed(1)).unwrap();
        let (mut bob, bob_bundle) = SignalEndpoint::new(&identity_seed(2)).unwrap();
        let (_, mallory_bundle) = SignalEndpoint::new(&identity_seed(3)).unwrap();
        let alice_identity = identity(&alice_bundle);
        let bob_identity = identity(&bob_bundle);
        let mallory_identity = identity(&mallory_bundle);

        assert!(alice.pin_peer_identity(&bob_identity).is_ok());
        assert!(bob.pin_peer_identity(&alice_identity).is_ok());
        assert!(alice.initiate(&bob_bundle, &mallory_identity).is_err());
        alice.initiate(&bob_bundle, &bob_identity).unwrap();

        let first = alice.encrypt(b"hello from Alice").unwrap();
        let (plaintext, peer_identity) = bob.decrypt(&first).unwrap();
        assert_eq!(plaintext, b"hello from Alice");
        assert_eq!(peer_identity, alice_identity);
        assert!(bob.decrypt(&first).is_err());

        let reply = bob.encrypt(b"hello from Bob").unwrap();
        let (plaintext, peer_identity) = alice.decrypt(&reply).unwrap();
        assert_eq!(plaintext, b"hello from Bob");
        assert_eq!(peer_identity, bob_identity);
    }

    #[test]
    fn ffi_rejects_small_output_buffers_without_advancing_ratchets() {
        let (mut alice, alice_bundle) = SignalEndpoint::new(&identity_seed(11)).unwrap();
        let (mut bob, bob_bundle) = SignalEndpoint::new(&identity_seed(22)).unwrap();

        let alice_identity = identity(&alice_bundle);
        let bob_identity = identity(&bob_bundle);

        alice.pin_peer_identity(&bob_identity).unwrap();
        bob.pin_peer_identity(&alice_identity).unwrap();
        alice.initiate(&bob_bundle, &bob_identity).unwrap();

        let alice_handle = Box::into_raw(Box::new(alice)) as usize;
        let bob_handle = Box::into_raw(Box::new(bob)) as usize;

        let plaintext = b"FFI ratchet buffer regression";
        let mut ciphertext = vec![0u8; MAX_SIGNAL_CIPHERTEXT_BYTES];
        let mut ciphertext_len = 123u32;

        let failed_encrypt = unsafe {
            shadowspeak_signal_endpoint_encrypt(
                alice_handle,
                plaintext.as_ptr(),
                plaintext.len() as u32,
                ciphertext.as_mut_ptr(),
                (MAX_SIGNAL_CIPHERTEXT_BYTES - 1) as u32,
                &mut ciphertext_len,
            )
        };

        assert_eq!(failed_encrypt, 0);
        assert_eq!(ciphertext_len, 0);

        let successful_encrypt = unsafe {
            shadowspeak_signal_endpoint_encrypt(
                alice_handle,
                plaintext.as_ptr(),
                plaintext.len() as u32,
                ciphertext.as_mut_ptr(),
                MAX_SIGNAL_CIPHERTEXT_BYTES as u32,
                &mut ciphertext_len,
            )
        };

        assert_eq!(successful_encrypt, 1);
        assert!(ciphertext_len >= 2);
        assert!(ciphertext_len as usize <= MAX_SIGNAL_CIPHERTEXT_BYTES);

        let mut decrypted = vec![0u8; MAX_SIGNAL_MESSAGE_BYTES];
        let mut decrypted_len = 123u32;
        let mut peer_identity = vec![0u8; SIGNAL_IDENTITY_BYTES];
        let mut peer_identity_len = 123u32;

        let failed_decrypt = unsafe {
            shadowspeak_signal_endpoint_decrypt(
                bob_handle,
                ciphertext.as_ptr(),
                ciphertext_len,
                decrypted.as_mut_ptr(),
                MAX_SIGNAL_MESSAGE_BYTES as u32,
                &mut decrypted_len,
                peer_identity.as_mut_ptr(),
                (SIGNAL_IDENTITY_BYTES - 1) as u32,
                &mut peer_identity_len,
            )
        };

        assert_eq!(failed_decrypt, 0);
        assert_eq!(decrypted_len, 0);
        assert_eq!(peer_identity_len, 0);

        let successful_decrypt = unsafe {
            shadowspeak_signal_endpoint_decrypt(
                bob_handle,
                ciphertext.as_ptr(),
                ciphertext_len,
                decrypted.as_mut_ptr(),
                MAX_SIGNAL_MESSAGE_BYTES as u32,
                &mut decrypted_len,
                peer_identity.as_mut_ptr(),
                SIGNAL_IDENTITY_BYTES as u32,
                &mut peer_identity_len,
            )
        };

        assert_eq!(successful_decrypt, 1);
        assert_eq!(&decrypted[..decrypted_len as usize], plaintext);
        assert_eq!(peer_identity_len as usize, SIGNAL_IDENTITY_BYTES);
        assert_eq!(&peer_identity, &alice_identity);

        unsafe { shadowspeak_signal_endpoint_free(alice_handle) };
        unsafe { shadowspeak_signal_endpoint_free(bob_handle) };
    }
}
