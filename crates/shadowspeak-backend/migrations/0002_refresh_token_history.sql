CREATE TABLE refresh_token_history (
    token_hash BYTEA PRIMARY KEY
        CHECK (octet_length(token_hash) = 32),
    session_id UUID NOT NULL
        REFERENCES sessions(id) ON DELETE CASCADE,
    used_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX refresh_token_history_session_idx
    ON refresh_token_history(session_id);
