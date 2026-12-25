# ShadowSpeak – OpenMLS Group Messaging Prototype

## Status

**Research prototype – not production-ready.**

This package evaluates OpenMLS as a possible foundation for encrypted
group communication in ShadowSpeak. It is intentionally isolated from
the production application and the root Cargo workspace.

No production cryptographic, storage, relay, or Flutter code is changed
by this prototype.

## Goals

The prototype explores whether OpenMLS can provide:

- Creation of an MLS group.
- Invitation and joining of additional members.
- Encrypted group application messages.
- Group state synchronization.
- Detection and recovery from concurrent commits.
- Member removal and protection of subsequent messages.

The prototype is an evaluation of protocol functionality, not a
complete group messaging implementation.

## Technology

| Component | Version / configuration |
|---|---|
| OpenMLS | 0.10.0 |
| openmls_basic_credential | 0.7.0 |
| openmls_rust_crypto | 0.7.0 |
| openmls_traits | 0.7.0 |
| Rust edition | 2021 |
| Test cipher suite | MLS_128_DHKEMX25519_AES128GCM_SHA256_Ed25519 |

The exact dependency versions are pinned in `Cargo.toml`.
`Cargo.lock` records the resolved dependency graph.

## Isolation

The package has its own `[workspace]` declaration.

Location:

```text
research/openmls-prototype/
├── Cargo.toml
├── Cargo.lock
└── src/
    └── lib.rs
```

This separation is intentional. The prototype does not replace or
modify ShadowSpeak's existing Signal-based 1:1 communication.

## Implemented test scenarios

The current test suite contains five tests:

1. `two_members_can_create_join_and_exchange_encrypted_messages`
   - Creates a group with two members.
   - Tests joining and encrypted message exchange.

2. `three_members_can_join_and_share_group_state`
   - Tests a group with three members.
   - Checks that the members can share group state.

3. `concurrent_commits_on_same_epoch_are_detected`
   - Creates competing commits based on the same epoch.
   - Checks that a stale commit is rejected.

4. `concurrent_commit_recovery_after_wrong_epoch`
   - Exercises recovery after a wrong-epoch condition.

5. `remove_member_enforces_forward_secrecy`
   - Removes a member from the group.
   - Checks that the removed member cannot decrypt a subsequent
     application message from the new epoch.

## Running the tests

Run from the repository root:

```bash
CARGO_BUILD_JOBS=1 cargo test --offline \
  --manifest-path research/openmls-prototype/Cargo.toml \
  -- --nocapture
```

The prototype has passed all five tests in the local test environment.

Passing tests demonstrate the tested behavior only. They are not a
security audit or proof of protocol correctness in production.

## Important security limitations

### No post-quantum security demonstrated

The current test cipher suite uses X25519 and Ed25519.
This configuration does not provide post-quantum protection.

The existence of post-quantum-related crate features does not mean
that this prototype currently negotiates or uses a post-quantum suite.

A future suite selection requires compatibility checks, security
analysis, and interoperability testing.

### No production persistence

The tests use an in-memory provider.
There is no production-ready persistent MLS storage implementation.

A production design must address, among other things:

- Atomic persistence of group state.
- Safe recovery after application termination.
- Protection against rollback and state cloning.
- Backup and restore behavior.
- Device migration and multi-device semantics.
- Secure handling of credentials and private key material.

### No relay integration

The prototype does not communicate through the ShadowSpeak relay.
It does not define a production transport, message framing, retry
strategy, or offline delivery mechanism.

The relay must remain unable to decrypt MLS application messages.

### No application integration

There is currently no integration with:

- Flutter group conversations.
- ShadowSpeak contact management.
- The existing Vault.
- The existing Signal 1:1 protocol.
- The production relay client.
- Native platform key storage.

### No completed security review

The implementation has not undergone an independent security audit.
The tests do not establish resistance against malicious group members,
compromised devices, storage rollback, denial of service, or
implementation-specific vulnerabilities.

## Architecture considerations for ShadowSpeak

OpenMLS should be evaluated as a possible group protocol component,
not as a replacement for the complete ShadowSpeak security architecture.

The following boundaries should be preserved:

1. Group cryptography and group state remain client-side.
2. The relay transports opaque encrypted data only.
3. Private key material must never be sent to the relay.
4. MLS group state must be stored and recovered safely.
5. Signal-based 1:1 communication remains independent.
6. Group membership changes and epoch transitions must be handled
   consistently across devices.

The interface between the MLS layer, Vault, relay, and Flutter
application must be designed before production integration.

## Next steps

Before considering production use:

1. Review OpenMLS licensing and all transitive dependency licenses.
2. Review the selected MLS version, cipher suites, and protocol
   requirements.
3. Evaluate post-quantum options and their interoperability.
4. Design durable, rollback-resistant group state storage.
5. Define credential provisioning and device identity handling.
6. Define relay transport and message framing.
7. Add failure, restart, persistence, and adversarial tests.
8. Perform an independent security review.
9. Only then consider a controlled integration into ShadowSpeak.

## Conclusion

The prototype demonstrates basic MLS group operations and several
important epoch and membership behaviors in isolated tests.

It is a research foundation for evaluating encrypted group
communication. It is not yet suitable for production use and does
not change the security guarantees of the existing ShadowSpeak app.
