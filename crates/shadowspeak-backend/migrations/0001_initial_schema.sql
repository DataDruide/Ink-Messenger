CREATE TABLE accounts (
    id UUID PRIMARY KEY,
    identity_public_key BYTEA NOT NULL UNIQUE
        CHECK (octet_length(identity_public_key) = 32),
    status TEXT NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'suspended', 'closed')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE devices (
    id UUID PRIMARY KEY,
    account_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    public_key BYTEA NOT NULL UNIQUE
        CHECK (octet_length(public_key) = 32),
    display_name VARCHAR(80),
    role TEXT NOT NULL DEFAULT 'admin'
        CHECK (role IN ('admin', 'member')),
    status TEXT NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'revoked')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_seen_at TIMESTAMPTZ,
    revoked_at TIMESTAMPTZ
);

CREATE INDEX devices_account_status_idx
    ON devices(account_id, status);

CREATE TABLE auth_challenges (
    id UUID PRIMARY KEY,
    purpose TEXT NOT NULL
        CHECK (purpose IN ('initial_registration', 'device_enrollment')),
    account_id UUID REFERENCES accounts(id) ON DELETE CASCADE,
    device_public_key BYTEA NOT NULL
        CHECK (octet_length(device_public_key) = 32),
    nonce BYTEA NOT NULL UNIQUE
        CHECK (octet_length(nonce) = 32),
    expires_at TIMESTAMPTZ NOT NULL,
    consumed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX auth_challenges_expiry_idx
    ON auth_challenges(expires_at);

CREATE TABLE sessions (
    id UUID PRIMARY KEY,
    account_id UUID NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    device_id UUID NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
    refresh_token_hash BYTEA NOT NULL UNIQUE
        CHECK (octet_length(refresh_token_hash) = 32),
    token_family_id UUID NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_used_at TIMESTAMPTZ,
    revoked_at TIMESTAMPTZ
);

CREATE INDEX sessions_device_active_idx
    ON sessions(device_id, revoked_at);

CREATE INDEX sessions_family_idx
    ON sessions(token_family_id);

CREATE TABLE contact_requests (
    id UUID PRIMARY KEY,
    sender_account_id UUID NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    recipient_account_id UUID NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'accepted', 'rejected', 'revoked')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (sender_account_id <> recipient_account_id)
);

CREATE INDEX contact_requests_recipient_status_idx
    ON contact_requests(recipient_account_id, status);

CREATE TABLE audit_events (
    id UUID PRIMARY KEY,
    account_id UUID REFERENCES accounts(id) ON DELETE SET NULL,
    device_id UUID REFERENCES devices(id) ON DELETE SET NULL,
    event_type VARCHAR(64) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX audit_events_account_created_idx
    ON audit_events(account_id, created_at DESC);
