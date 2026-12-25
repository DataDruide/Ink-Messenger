#[cfg(test)]
mod proto_tests {
    use openmls::prelude::tls_codec::Deserialize;
    use openmls::prelude::tls_codec::Serialize;
    use openmls::prelude::*;
    use openmls_basic_credential::SignatureKeyPair;
    use openmls_rust_crypto::OpenMlsRustCrypto;
    use openmls_traits::OpenMlsProvider;

    fn credential(
        provider: &OpenMlsRustCrypto,
        identity: &[u8],
        suite: Ciphersuite,
    ) -> (CredentialWithKey, SignatureKeyPair) {
        let basic = BasicCredential::new(identity.to_vec());

        let keys = SignatureKeyPair::new(suite.signature_algorithm())
            .expect("signature key generation failed");

        keys.store(provider.storage())
            .expect("signature key storage failed");

        let credential = CredentialWithKey {
            credential: basic.into(),
            signature_key: keys.to_public_vec().into(),
        };

        (credential, keys)
    }

    #[test]
    fn two_members_can_create_join_and_exchange_encrypted_messages() {
        let alice_provider = OpenMlsRustCrypto::default();
        let bob_provider = OpenMlsRustCrypto::default();

        let suite = Ciphersuite::MLS_128_DHKEMX25519_AES128GCM_SHA256_Ed25519;

        let (alice_credential, alice_keys) = credential(&alice_provider, b"Alice", suite);

        let (bob_credential, bob_keys) = credential(&bob_provider, b"Bob", suite);

        let bob_key_package = KeyPackage::builder()
            .build(suite, &bob_provider, &bob_keys, bob_credential)
            .expect("Bob key package creation failed");

        let create_config = MlsGroupCreateConfig::builder()
            .ciphersuite(suite)
            .use_ratchet_tree_extension(true)
            .build();

        let mut alice_group = MlsGroup::new(
            &alice_provider,
            &alice_keys,
            &create_config,
            alice_credential,
        )
        .expect("Alice group creation failed");

        let (_, welcome, _) = alice_group
            .add_members(
                &alice_provider,
                &alice_keys,
                &[bob_key_package.key_package().clone()],
            )
            .expect("Adding Bob failed");

        alice_group
            .merge_pending_commit(&alice_provider)
            .expect("Alice commit failed");

        assert_eq!(alice_group.members().count(), 2);

        let join_config = MlsGroupJoinConfig::builder()
            .use_ratchet_tree_extension(true)
            .build();

        let welcome = match MlsMessageIn::from(welcome).extract() {
            MlsMessageBodyIn::Welcome(welcome) => welcome,
            _ => panic!("Expected Welcome message"),
        };

        let staged = StagedWelcome::new_from_welcome(&bob_provider, &join_config, welcome, None)
            .expect("Bob could not process Welcome");

        let mut bob_group = staged
            .into_group(&bob_provider)
            .expect("Bob could not join group");

        assert_eq!(alice_group.members().count(), 2);
        assert_eq!(
            alice_group.epoch_authenticator().as_slice(),
            bob_group.epoch_authenticator().as_slice()
        );

        let plaintext = b"ShadowSpeak MLS prototype message";

        let outgoing = alice_group
            .create_message(&alice_provider, &alice_keys, plaintext)
            .expect("Message encryption failed");

        let bytes = outgoing.to_bytes().expect("Message serialization failed");

        let incoming =
            MlsMessageIn::tls_deserialize_exact(bytes).expect("Message deserialization failed");

        let protocol_message = incoming
            .try_into_protocol_message()
            .expect("Invalid MLS protocol message");

        let processed = bob_group
            .process_message(&bob_provider, protocol_message)
            .expect("Bob could not decrypt message");

        match processed.into_content() {
            ProcessedMessageContent::ApplicationMessage(message) => {
                assert_eq!(message.into_bytes(), plaintext);
            }
            _ => panic!("Expected an application message"),
        }

        assert_eq!(
            alice_group.epoch_authenticator().as_slice(),
            bob_group.epoch_authenticator().as_slice()
        );
    }

    #[test]
    fn three_members_can_join_and_share_group_state() {
        let alice_provider = OpenMlsRustCrypto::default();
        let bob_provider = OpenMlsRustCrypto::default();
        let charlie_provider = OpenMlsRustCrypto::default();

        let suite = Ciphersuite::MLS_128_DHKEMX25519_AES128GCM_SHA256_Ed25519;

        let (alice_credential, alice_keys) = credential(&alice_provider, b"Alice", suite);
        let (bob_credential, bob_keys) = credential(&bob_provider, b"Bob", suite);
        let (charlie_credential, charlie_keys) = credential(&charlie_provider, b"Charlie", suite);

        let bob_key_package = KeyPackage::builder()
            .build(suite, &bob_provider, &bob_keys, bob_credential)
            .expect("Bob key package creation failed");

        let charlie_key_package = KeyPackage::builder()
            .build(suite, &charlie_provider, &charlie_keys, charlie_credential)
            .expect("Charlie key package creation failed");

        let create_config = MlsGroupCreateConfig::builder()
            .ciphersuite(suite)
            .use_ratchet_tree_extension(true)
            .build();

        let mut alice_group = MlsGroup::new(
            &alice_provider,
            &alice_keys,
            &create_config,
            alice_credential,
        )
        .expect("Alice group creation failed");

        // Bob tritt der Gruppe bei.
        let (_, bob_welcome, _) = alice_group
            .add_members(
                &alice_provider,
                &alice_keys,
                &[bob_key_package.key_package().clone()],
            )
            .expect("Adding Bob failed");

        alice_group
            .merge_pending_commit(&alice_provider)
            .expect("Alice could not merge Bob commit");

        let bob_welcome = match MlsMessageIn::from(bob_welcome).extract() {
            MlsMessageBodyIn::Welcome(welcome) => welcome,
            _ => panic!("Expected Bob Welcome"),
        };

        let bob_staged = StagedWelcome::new_from_welcome(
            &bob_provider,
            &create_config.join_config(),
            bob_welcome,
            None,
        )
        .expect("Bob could not process Welcome");

        let mut bob_group = bob_staged
            .into_group(&bob_provider)
            .expect("Bob could not join group");

        // Alice fügt Charlie hinzu.
        let (commit, charlie_welcome, _) = alice_group
            .add_members(
                &alice_provider,
                &alice_keys,
                &[charlie_key_package.key_package().clone()],
            )
            .expect("Adding Charlie failed");

        // Bob verarbeitet den Commit und aktualisiert seine Gruppe.
        let bob_processed = bob_group
            .process_message(
                &bob_provider,
                MlsMessageIn::tls_deserialize_exact(
                    commit.to_bytes().expect("Commit serialization failed"),
                )
                .expect("Commit deserialization failed")
                .try_into_protocol_message()
                .expect("Invalid group commit"),
            )
            .expect("Bob could not process Charlie commit");

        alice_group
            .merge_pending_commit(&alice_provider)
            .expect("Alice could not merge Charlie commit");

        match bob_processed.into_content() {
            ProcessedMessageContent::StagedCommitMessage(staged) => {
                bob_group
                    .merge_staged_commit(&bob_provider, *staged)
                    .expect("Bob could not merge staged commit");
            }
            _ => panic!("Expected staged commit for Bob"),
        }

        // Charlie verarbeitet seine Welcome-Nachricht.
        let charlie_welcome = match MlsMessageIn::from(charlie_welcome).extract() {
            MlsMessageBodyIn::Welcome(welcome) => welcome,
            _ => panic!("Expected Charlie Welcome"),
        };

        let charlie_staged = StagedWelcome::new_from_welcome(
            &charlie_provider,
            &create_config.join_config(),
            charlie_welcome,
            None,
        )
        .expect("Charlie could not process Welcome");

        let mut charlie_group = charlie_staged
            .into_group(&charlie_provider)
            .expect("Charlie could not join group");

        // Alle drei müssen denselben Gruppenstand besitzen.
        assert_eq!(alice_group.members().count(), 3);
        assert_eq!(bob_group.members().count(), 3);
        assert_eq!(charlie_group.members().count(), 3);

        assert_eq!(
            alice_group.epoch_authenticator().as_slice(),
            bob_group.epoch_authenticator().as_slice()
        );

        assert_eq!(
            alice_group.epoch_authenticator().as_slice(),
            charlie_group.epoch_authenticator().as_slice()
        );

        // Charlie sendet eine verschlüsselte Gruppennachricht.
        let plaintext = b"Hello ShadowSpeak group!";

        let message = charlie_group
            .create_message(&charlie_provider, &charlie_keys, plaintext)
            .expect("Charlie message encryption failed");

        let alice_received = alice_group
            .process_message(
                &alice_provider,
                MlsMessageIn::tls_deserialize_exact(
                    message.to_bytes().expect("Message serialization failed"),
                )
                .expect("Message deserialization failed")
                .try_into_protocol_message()
                .expect("Invalid application message"),
            )
            .expect("Alice could not process Charlie message");

        let bob_received = bob_group
            .process_message(
                &bob_provider,
                MlsMessageIn::tls_deserialize_exact(
                    message.to_bytes().expect("Message serialization failed"),
                )
                .expect("Message deserialization failed")
                .try_into_protocol_message()
                .expect("Invalid application message"),
            )
            .expect("Bob could not process Charlie message");

        for received in [alice_received, bob_received] {
            match received.into_content() {
                ProcessedMessageContent::ApplicationMessage(message) => {
                    assert_eq!(message.into_bytes(), plaintext);
                }
                _ => panic!("Expected an application message"),
            }
        }

        // Alice entfernt Charlie aus der Gruppe.
        let charlie_index = charlie_group.own_leaf_index();

        let (remove_commit, _, _) = alice_group
            .remove_members(&alice_provider, &alice_keys, &[charlie_index])
            .expect("Alice could not remove Charlie");

        alice_group
            .merge_pending_commit(&alice_provider)
            .expect("Alice could not merge removal commit");

        let remove_bytes = remove_commit
            .to_bytes()
            .expect("Removal commit serialization failed");

        // Bob verarbeitet und übernimmt den Ausschluss-Commit.
        let bob_remove = MlsMessageIn::tls_deserialize_exact(remove_bytes.clone())
            .expect("Bob could not deserialize removal commit")
            .try_into_protocol_message()
            .expect("Invalid removal commit for Bob");

        let bob_processed = bob_group
            .process_message(&bob_provider, bob_remove)
            .expect("Bob could not process removal commit");

        match bob_processed.into_content() {
            ProcessedMessageContent::StagedCommitMessage(staged) => {
                bob_group
                    .merge_staged_commit(&bob_provider, *staged)
                    .expect("Bob could not merge removal commit");
            }
            _ => panic!("Expected staged removal commit for Bob"),
        }

        assert_eq!(alice_group.members().count(), 2);
        assert_eq!(bob_group.members().count(), 2);

        // Charlie kann den Ausschluss-Commit nicht entschlüsseln.
        let charlie_remove = MlsMessageIn::tls_deserialize_exact(remove_bytes)
            .expect("Charlie could not deserialize removal commit")
            .try_into_protocol_message()
            .expect("Invalid removal commit for Charlie");

        // Charlie verarbeitet den Ausschluss-Commit.
        let charlie_processed = charlie_group
            .process_message(&charlie_provider, charlie_remove)
            .expect("Charlie could not process removal commit");

        match charlie_processed.into_content() {
            ProcessedMessageContent::StagedCommitMessage(staged) => {
                charlie_group
                    .merge_staged_commit(&charlie_provider, *staged)
                    .expect("Charlie could not merge removal commit");
            }
            _ => panic!("Expected staged removal commit for Charlie"),
        }

        assert!(
            !charlie_group.is_active(),
            "Charlie must be inactive after removal commit"
        );

        // Alice sendet eine Nachricht in der neuen Gruppenepoche.
        let new_plaintext = b"Only Alice and Bob remain";

        let new_message = alice_group
            .create_message(&alice_provider, &alice_keys, new_plaintext)
            .expect("Alice could not create post-removal message");

        let new_bytes = new_message
            .to_bytes()
            .expect("New message serialization failed");

        // Bob kann die Nachricht lesen.
        let bob_message = MlsMessageIn::tls_deserialize_exact(new_bytes.clone())
            .expect("Bob could not deserialize new message")
            .try_into_protocol_message()
            .expect("Invalid new message for Bob");

        let bob_result = bob_group
            .process_message(&bob_provider, bob_message)
            .expect("Bob could not decrypt new message");

        match bob_result.into_content() {
            ProcessedMessageContent::ApplicationMessage(message) => {
                assert_eq!(message.into_bytes(), new_plaintext);
            }
            _ => panic!("Expected application message for Bob"),
        }

        // Charlie besitzt nur noch seinen alten Gruppenstand.
        let charlie_message = MlsMessageIn::tls_deserialize_exact(new_bytes)
            .expect("Charlie could not deserialize new message")
            .try_into_protocol_message()
            .expect("Invalid new message for Charlie");

        assert!(
            charlie_group
                .process_message(&charlie_provider, charlie_message)
                .is_err(),
            "Charlie must not decrypt messages after removal"
        );
    }

    #[test]
    fn concurrent_commits_on_same_epoch_are_detected() {
        let alice_provider = OpenMlsRustCrypto::default();
        let bob_provider = OpenMlsRustCrypto::default();
        let charlie_provider = OpenMlsRustCrypto::default();

        let suite = Ciphersuite::MLS_128_DHKEMX25519_AES128GCM_SHA256_Ed25519;

        let (alice_credential, alice_keys) = credential(&alice_provider, b"Alice", suite);
        let (bob_credential, bob_keys) = credential(&bob_provider, b"Bob", suite);
        let (charlie_credential, charlie_keys) = credential(&charlie_provider, b"Charlie", suite);

        let bob_key_package = KeyPackage::builder()
            .build(suite, &bob_provider, &bob_keys, bob_credential)
            .expect("Bob key package creation failed");

        let charlie_key_package = KeyPackage::builder()
            .build(suite, &charlie_provider, &charlie_keys, charlie_credential)
            .expect("Charlie key package creation failed");

        let create_config = MlsGroupCreateConfig::builder()
            .ciphersuite(suite)
            .use_ratchet_tree_extension(true)
            .build();

        let mut alice_group = MlsGroup::new(
            &alice_provider,
            &alice_keys,
            &create_config,
            alice_credential,
        )
        .expect("Alice group creation failed");

        // Bob tritt bei.
        let (_, bob_welcome, _) = alice_group
            .add_members(
                &alice_provider,
                &alice_keys,
                &[bob_key_package.key_package().clone()],
            )
            .expect("Adding Bob failed");
        alice_group
            .merge_pending_commit(&alice_provider)
            .expect("Alice could not merge Bob commit");

        let bob_welcome = match MlsMessageIn::from(bob_welcome).extract() {
            MlsMessageBodyIn::Welcome(welcome) => welcome,
            _ => panic!("Expected Bob Welcome"),
        };
        let mut bob_group = StagedWelcome::new_from_welcome(
            &bob_provider,
            &create_config.join_config(),
            bob_welcome,
            None,
        )
        .expect("Bob could not process Welcome")
        .into_group(&bob_provider)
        .expect("Bob could not join group");

        // Charlie tritt bei.
        let (add_charlie_commit, charlie_welcome, _) = alice_group
            .add_members(
                &alice_provider,
                &alice_keys,
                &[charlie_key_package.key_package().clone()],
            )
            .expect("Adding Charlie failed");
        alice_group
            .merge_pending_commit(&alice_provider)
            .expect("Alice could not merge Charlie commit");

        let bob_add_msg = MlsMessageIn::tls_deserialize_exact(
            add_charlie_commit
                .to_bytes()
                .expect("Commit serialization failed"),
        )
        .expect("Commit deserialization failed")
        .try_into_protocol_message()
        .expect("Invalid commit for Bob");
        match bob_group
            .process_message(&bob_provider, bob_add_msg)
            .expect("Bob could not process Charlie commit")
            .into_content()
        {
            ProcessedMessageContent::StagedCommitMessage(staged) => {
                bob_group
                    .merge_staged_commit(&bob_provider, *staged)
                    .expect("Bob could not merge Charlie commit");
            }
            _ => panic!("Expected staged commit for Bob"),
        }

        let charlie_welcome = match MlsMessageIn::from(charlie_welcome).extract() {
            MlsMessageBodyIn::Welcome(welcome) => welcome,
            _ => panic!("Expected Charlie Welcome"),
        };
        let mut charlie_group = StagedWelcome::new_from_welcome(
            &charlie_provider,
            &create_config.join_config(),
            charlie_welcome,
            None,
        )
        .expect("Charlie could not process Welcome")
        .into_group(&charlie_provider)
        .expect("Charlie could not join group");

        let epoch_before = charlie_group.epoch().as_u64();

        // Alice und Bob erzeugen unabhängig im selben Epoch einen Commit.
        let (alice_commit, _, _) = alice_group
            .self_update(&alice_provider, &alice_keys, LeafNodeParameters::default())
            .expect("Alice self_update failed")
            .into_contents();
        let (bob_commit, _, _) = bob_group
            .self_update(&bob_provider, &bob_keys, LeafNodeParameters::default())
            .expect("Bob self_update failed")
            .into_contents();

        let alice_msg = MlsMessageIn::tls_deserialize_exact(
            alice_commit
                .to_bytes()
                .expect("Alice commit serialize failed"),
        )
        .expect("Alice commit deserialize failed")
        .try_into_protocol_message()
        .expect("Invalid Alice commit");

        let bob_msg = MlsMessageIn::tls_deserialize_exact(
            bob_commit.to_bytes().expect("Bob commit serialize failed"),
        )
        .expect("Bob commit deserialize failed")
        .try_into_protocol_message()
        .expect("Invalid Bob commit");

        // Charlie verarbeitet zuerst Alices Commit -> Epoche steigt.
        let processed_alice = charlie_group
            .process_message(&charlie_provider, alice_msg)
            .expect("Charlie could not process Alice commit");
        match processed_alice.into_content() {
            ProcessedMessageContent::StagedCommitMessage(staged) => {
                charlie_group
                    .merge_staged_commit(&charlie_provider, *staged)
                    .expect("Charlie could not merge Alice commit");
            }
            _ => panic!("Expected staged commit from Alice"),
        }
        assert_eq!(charlie_group.epoch().as_u64(), epoch_before + 1);

        // Charlie verarbeitet danach Bobs Commit aus der alten Epoche.
        let bob_result = charlie_group.process_message(&charlie_provider, bob_msg);
        println!("CONCURRENT_BOB_RESULT: {bob_result:?}");
        assert!(
            bob_result.is_err(),
            "Expected stale concurrent commit from Bob to be rejected"
        );
    }

    #[test]
    fn concurrent_commit_recovery_after_wrong_epoch() {
        let alice_provider = OpenMlsRustCrypto::default();
        let bob_provider = OpenMlsRustCrypto::default();
        let charlie_provider = OpenMlsRustCrypto::default();

        let suite = Ciphersuite::MLS_128_DHKEMX25519_AES128GCM_SHA256_Ed25519;

        let (alice_credential, alice_keys) = credential(&alice_provider, b"Alice", suite);
        let (bob_credential, bob_keys) = credential(&bob_provider, b"Bob", suite);
        let (charlie_credential, charlie_keys) = credential(&charlie_provider, b"Charlie", suite);

        let bob_key_package = KeyPackage::builder()
            .build(suite, &bob_provider, &bob_keys, bob_credential)
            .expect("Bob key package creation failed");

        let charlie_key_package = KeyPackage::builder()
            .build(suite, &charlie_provider, &charlie_keys, charlie_credential)
            .expect("Charlie key package creation failed");

        let create_config = MlsGroupCreateConfig::builder()
            .ciphersuite(suite)
            .use_ratchet_tree_extension(true)
            .build();

        let mut alice_group = MlsGroup::new(
            &alice_provider,
            &alice_keys,
            &create_config,
            alice_credential,
        )
        .expect("Alice group creation failed");

        // Bob tritt bei.
        let (_, bob_welcome, _) = alice_group
            .add_members(
                &alice_provider,
                &alice_keys,
                &[bob_key_package.key_package().clone()],
            )
            .expect("Adding Bob failed");
        alice_group
            .merge_pending_commit(&alice_provider)
            .expect("Alice could not merge Bob commit");

        let bob_welcome = match MlsMessageIn::from(bob_welcome).extract() {
            MlsMessageBodyIn::Welcome(welcome) => welcome,
            _ => panic!("Expected Bob Welcome"),
        };
        let mut bob_group = StagedWelcome::new_from_welcome(
            &bob_provider,
            &create_config.join_config(),
            bob_welcome,
            None,
        )
        .expect("Bob could not process Welcome")
        .into_group(&bob_provider)
        .expect("Bob could not join group");

        // Charlie tritt bei.
        let (add_charlie_commit, charlie_welcome, _) = alice_group
            .add_members(
                &alice_provider,
                &alice_keys,
                &[charlie_key_package.key_package().clone()],
            )
            .expect("Adding Charlie failed");
        alice_group
            .merge_pending_commit(&alice_provider)
            .expect("Alice could not merge Charlie commit");

        let bob_add_msg = MlsMessageIn::tls_deserialize_exact(
            add_charlie_commit
                .to_bytes()
                .expect("Commit serialization failed"),
        )
        .expect("Commit deserialization failed")
        .try_into_protocol_message()
        .expect("Invalid commit for Bob");
        match bob_group
            .process_message(&bob_provider, bob_add_msg)
            .expect("Bob could not process Charlie commit")
            .into_content()
        {
            ProcessedMessageContent::StagedCommitMessage(staged) => {
                bob_group
                    .merge_staged_commit(&bob_provider, *staged)
                    .expect("Bob could not merge Charlie commit");
            }
            _ => panic!("Expected staged commit for Bob"),
        }

        let charlie_welcome = match MlsMessageIn::from(charlie_welcome).extract() {
            MlsMessageBodyIn::Welcome(welcome) => welcome,
            _ => panic!("Expected Charlie Welcome"),
        };
        let mut charlie_group = StagedWelcome::new_from_welcome(
            &charlie_provider,
            &create_config.join_config(),
            charlie_welcome,
            None,
        )
        .expect("Charlie could not process Welcome")
        .into_group(&charlie_provider)
        .expect("Charlie could not join group");

        let epoch_start = charlie_group.epoch().as_u64();

        // Konkurrierende Commits im selben Epoch.
        let (alice_commit, _, _) = alice_group
            .self_update(&alice_provider, &alice_keys, LeafNodeParameters::default())
            .expect("Alice self_update failed")
            .into_contents();
        let (_bob_stale_commit, _, _) = bob_group
            .self_update(&bob_provider, &bob_keys, LeafNodeParameters::default())
            .expect("Bob self_update failed")
            .into_contents();

        let alice_bytes = alice_commit
            .to_bytes()
            .expect("Alice commit serialize failed");

        // Alice und Charlie übernehmen Alices Commit.
        alice_group
            .merge_pending_commit(&alice_provider)
            .expect("Alice could not merge own commit");

        let charlie_alice_msg = MlsMessageIn::tls_deserialize_exact(alice_bytes.clone())
            .expect("Charlie deserialize Alice commit failed")
            .try_into_protocol_message()
            .expect("Charlie invalid Alice commit");
        match charlie_group
            .process_message(&charlie_provider, charlie_alice_msg)
            .expect("Charlie process Alice commit failed")
            .into_content()
        {
            ProcessedMessageContent::StagedCommitMessage(staged) => {
                charlie_group
                    .merge_staged_commit(&charlie_provider, *staged)
                    .expect("Charlie merge Alice commit failed");
            }
            _ => panic!("Expected staged commit for Charlie"),
        }

        // Bob verwirft seinen veralteten pending_commit und wendet Alices Commit an.
        bob_group
            .clear_pending_commit(bob_provider.storage())
            .expect("Bob could not clear pending commit");

        let bob_alice_msg = MlsMessageIn::tls_deserialize_exact(alice_bytes)
            .expect("Bob deserialize Alice commit failed")
            .try_into_protocol_message()
            .expect("Bob invalid Alice commit");
        match bob_group
            .process_message(&bob_provider, bob_alice_msg)
            .expect("Bob process Alice commit failed")
            .into_content()
        {
            ProcessedMessageContent::StagedCommitMessage(staged) => {
                bob_group
                    .merge_staged_commit(&bob_provider, *staged)
                    .expect("Bob merge Alice commit failed");
            }
            _ => panic!("Expected staged commit for Bob"),
        }

        assert_eq!(alice_group.epoch().as_u64(), epoch_start + 1);
        assert_eq!(bob_group.epoch().as_u64(), epoch_start + 1);
        assert_eq!(charlie_group.epoch().as_u64(), epoch_start + 1);

        // Recovery: Bob erzeugt einen neuen self_update in der neuen Epoche.
        let (bob_recovery_commit, _, _) = bob_group
            .self_update(&bob_provider, &bob_keys, LeafNodeParameters::default())
            .expect("Bob recovery self_update failed")
            .into_contents();
        bob_group
            .merge_pending_commit(&bob_provider)
            .expect("Bob could not merge recovery commit");

        let recovery_bytes = bob_recovery_commit
            .to_bytes()
            .expect("Bob recovery commit serialize failed");

        for (name, group, provider) in [
            ("Alice", &mut alice_group, &alice_provider),
            ("Charlie", &mut charlie_group, &charlie_provider),
        ] {
            let msg = MlsMessageIn::tls_deserialize_exact(recovery_bytes.clone())
                .unwrap_or_else(|_| panic!("{name} deserialize recovery commit failed"))
                .try_into_protocol_message()
                .unwrap_or_else(|_| panic!("{name} invalid recovery commit"));
            match group
                .process_message(provider, msg)
                .unwrap_or_else(|_| panic!("{name} process recovery commit failed"))
                .into_content()
            {
                ProcessedMessageContent::StagedCommitMessage(staged) => {
                    group
                        .merge_staged_commit(provider, *staged)
                        .unwrap_or_else(|_| panic!("{name} merge recovery commit failed"));
                }
                _ => panic!("Expected staged recovery commit for {name}"),
            }
        }

        assert_eq!(alice_group.epoch().as_u64(), epoch_start + 2);
        assert_eq!(bob_group.epoch().as_u64(), epoch_start + 2);
        assert_eq!(charlie_group.epoch().as_u64(), epoch_start + 2);
    }
    #[test]
    fn remove_member_enforces_forward_secrecy() {
        let ciphersuite = Ciphersuite::MLS_128_DHKEMX25519_AES128GCM_SHA256_Ed25519;

        let alice_provider = OpenMlsRustCrypto::default();
        let bob_provider = OpenMlsRustCrypto::default();
        let charlie_provider = OpenMlsRustCrypto::default();

        let (alice_cred, alice_signer) = credential(&alice_provider, b"alice", ciphersuite);
        let (bob_cred, bob_signer) = credential(&bob_provider, b"bob", ciphersuite);
        let (charlie_cred, charlie_signer) = credential(&charlie_provider, b"charlie", ciphersuite);

        let bob_kp = KeyPackage::builder()
            .build(ciphersuite, &bob_provider, &bob_signer, bob_cred)
            .expect("Bob KeyPackage");
        let charlie_kp = KeyPackage::builder()
            .build(
                ciphersuite,
                &charlie_provider,
                &charlie_signer,
                charlie_cred,
            )
            .expect("Charlie KeyPackage");

        let create_config = MlsGroupCreateConfig::builder()
            .ciphersuite(ciphersuite)
            .build();

        let mut alice_group = MlsGroup::new(
            &alice_provider,
            &alice_signer,
            &MlsGroupCreateConfig::builder()
                .ciphersuite(ciphersuite)
                .use_ratchet_tree_extension(true)
                .build(),
            alice_cred,
        )
        .expect("Alice should create group");

        let (_commit_add_bob, welcome_bob, _) = alice_group
            .add_members(
                &alice_provider,
                &alice_signer,
                &[bob_kp.key_package().clone()],
            )
            .expect("Alice should stage Add Bob");
        alice_group
            .merge_pending_commit(&alice_provider)
            .expect("Alice should merge Add Bob");

        let bob_welcome = match MlsMessageIn::from(welcome_bob).extract() {
            MlsMessageBodyIn::Welcome(welcome) => welcome,
            _ => panic!("Expected Bob Welcome"),
        };
        let bob_staged = StagedWelcome::new_from_welcome(
            &bob_provider,
            &create_config.join_config(),
            bob_welcome,
            None,
        )
        .expect("Bob could not process Welcome");
        let mut bob_group = bob_staged
            .into_group(&bob_provider)
            .expect("Bob could not join group");

        let (commit_add_charlie, welcome_charlie, _) = alice_group
            .add_members(
                &alice_provider,
                &alice_signer,
                &[charlie_kp.key_package().clone()],
            )
            .expect("Alice should stage Add Charlie");
        alice_group
            .merge_pending_commit(&alice_provider)
            .expect("Alice should merge Add Charlie");

        let bob_add_charlie_msg = MlsMessageIn::tls_deserialize_exact(
            commit_add_charlie
                .tls_serialize_detached()
                .expect("serialize"),
        )
        .expect("deserialize");
        let staged_bob = bob_group
            .process_message(
                &bob_provider,
                bob_add_charlie_msg
                    .try_into_protocol_message()
                    .expect("Invalid Add Charlie commit"),
            )
            .expect("Bob should process Add Charlie");
        if let ProcessedMessageContent::StagedCommitMessage(staged) = staged_bob.into_content() {
            bob_group
                .merge_staged_commit(&bob_provider, *staged)
                .expect("Bob should merge Add Charlie");
        }

        let charlie_welcome = match MlsMessageIn::from(welcome_charlie).extract() {
            MlsMessageBodyIn::Welcome(welcome) => welcome,
            _ => panic!("Expected Charlie Welcome"),
        };
        let charlie_staged = StagedWelcome::new_from_welcome(
            &charlie_provider,
            &create_config.join_config(),
            charlie_welcome,
            None,
        )
        .expect("Charlie could not process Welcome");
        let mut charlie_group = charlie_staged
            .into_group(&charlie_provider)
            .expect("Charlie could not join group");

        let charlie_leaf = alice_group
            .members()
            .find(|m| m.credential.serialized_content() == b"charlie")
            .expect("Charlie should be a member")
            .index;

        let (remove_commit, _, _) = alice_group
            .remove_members(&alice_provider, &alice_signer, &[charlie_leaf])
            .expect("Alice should stage Remove Charlie");
        alice_group
            .merge_pending_commit(&alice_provider)
            .expect("Alice should merge Remove Charlie");

        let remove_bytes = remove_commit
            .tls_serialize_detached()
            .expect("serialize remove");

        let bob_remove_msg =
            MlsMessageIn::tls_deserialize_exact(remove_bytes.clone()).expect("deserialize for Bob");
        let bob_staged = bob_group
            .process_message(
                &bob_provider,
                bob_remove_msg
                    .try_into_protocol_message()
                    .expect("Invalid removal commit for Bob"),
            )
            .expect("Bob should process Remove Charlie");
        if let ProcessedMessageContent::StagedCommitMessage(staged) = bob_staged.into_content() {
            bob_group
                .merge_staged_commit(&bob_provider, *staged)
                .expect("Bob should merge Remove Charlie");
        }

        let charlie_remove_msg =
            MlsMessageIn::tls_deserialize_exact(remove_bytes).expect("deserialize for Charlie");
        let charlie_staged = charlie_group
            .process_message(
                &charlie_provider,
                charlie_remove_msg
                    .try_into_protocol_message()
                    .expect("Invalid removal commit for Charlie"),
            )
            .expect("Charlie should process own removal");
        if let ProcessedMessageContent::StagedCommitMessage(staged) = charlie_staged.into_content()
        {
            charlie_group
                .merge_staged_commit(&charlie_provider, *staged)
                .expect("Charlie should apply removal");
        }

        let app_msg = alice_group
            .create_message(&alice_provider, &alice_signer, b"post-remove-secret")
            .expect("Alice should encrypt post-remove message");
        let wire_bytes = app_msg.tls_serialize_detached().expect("serialize app msg");

        let bob_in = MlsMessageIn::tls_deserialize_exact(wire_bytes.clone()).expect("deserialize");
        let bob_proc = bob_group
            .process_message(
                &bob_provider,
                bob_in
                    .try_into_protocol_message()
                    .expect("Invalid application message for Bob"),
            )
            .expect("Bob should decrypt");
        match bob_proc.into_content() {
            ProcessedMessageContent::ApplicationMessage(msg) => {
                assert_eq!(msg.into_bytes(), b"post-remove-secret");
            }
            _ => panic!("expected ApplicationMessage for Bob"),
        }

        let charlie_in = MlsMessageIn::tls_deserialize_exact(wire_bytes).expect("deserialize");
        let charlie_res = charlie_group.process_message(
            &charlie_provider,
            charlie_in
                .try_into_protocol_message()
                .expect("Invalid application message for Charlie"),
        );
        assert!(
            charlie_res.is_err(),
            "removed member must not decrypt messages in new epoch"
        );
    }
}
