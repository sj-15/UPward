CREATE TABLE activity_records (
    id UUID PRIMARY KEY,
    account_id UUID NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    habit_id UUID NOT NULL REFERENCES user_habits (id) ON DELETE CASCADE,
    local_activity_date DATE NOT NULL,
    occurrence_instant TIMESTAMPTZ NOT NULL,
    recorded_instant TIMESTAMPTZ NOT NULL,
    source_time_zone VARCHAR(64) NOT NULL,
    quantity NUMERIC(18, 6) NOT NULL,
    unit VARCHAR(40) NOT NULL,
    source VARCHAR(24) NOT NULL,
    verification_status VARCHAR(24) NOT NULL,
    status VARCHAR(16) NOT NULL,
    external_reference VARCHAR(255),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT activity_records_quantity_check CHECK (quantity >= 0),
    CONSTRAINT activity_records_source_check CHECK (source = 'MANUAL'),
    CONSTRAINT activity_records_verification_check
        CHECK (verification_status = 'USER_REPORTED'),
    CONSTRAINT activity_records_status_check CHECK (status IN ('ACTIVE', 'VOIDED'))
);

CREATE INDEX activity_records_account_habit_date_idx
    ON activity_records (account_id, habit_id, local_activity_date);

CREATE TABLE activity_modifications (
    id UUID PRIMARY KEY,
    record_id UUID NOT NULL REFERENCES activity_records (id) ON DELETE CASCADE,
    account_id UUID NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    change_type VARCHAR(24) NOT NULL,
    previous_quantity NUMERIC(18, 6),
    resulting_quantity NUMERIC(18, 6) NOT NULL,
    previous_status VARCHAR(16),
    resulting_status VARCHAR(16) NOT NULL,
    change_instant TIMESTAMPTZ NOT NULL,
    actor_account_id UUID NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    CONSTRAINT activity_modifications_change_check
        CHECK (change_type IN ('CREATED', 'EDITED', 'VOIDED')),
    CONSTRAINT activity_modifications_status_check
        CHECK (resulting_status IN ('ACTIVE', 'VOIDED'))
);

CREATE INDEX activity_modifications_record_idx
    ON activity_modifications (record_id, change_instant);

CREATE TABLE ledger_operations (
    operation_id UUID PRIMARY KEY,
    account_id UUID NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    record_id UUID NOT NULL,
    operation_type VARCHAR(16) NOT NULL,
    payload_hash VARCHAR(64) NOT NULL,
    applied_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT ledger_operations_type_check CHECK (operation_type IN ('CREATE', 'EDIT', 'VOID')),
    CONSTRAINT ledger_operations_account_operation_unique UNIQUE (account_id, operation_id)
);

CREATE INDEX ledger_operations_account_applied_idx
    ON ledger_operations (account_id, applied_at);
