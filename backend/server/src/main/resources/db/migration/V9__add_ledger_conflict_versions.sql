ALTER TABLE activity_records
    ADD COLUMN version BIGINT NOT NULL DEFAULT 0;

UPDATE activity_records AS record
SET version = (
    SELECT count(*)
    FROM activity_modifications AS modification
    WHERE modification.account_id = record.account_id
      AND modification.record_id = record.id
);

ALTER TABLE activity_modifications
    DROP CONSTRAINT activity_modifications_change_check;

ALTER TABLE activity_modifications
    ADD CONSTRAINT activity_modifications_change_check
        CHECK (change_type IN ('CREATED', 'EDITED', 'VOIDED', 'RESTORED'));

ALTER TABLE ledger_operations
    DROP CONSTRAINT ledger_operations_type_check;

ALTER TABLE ledger_operations
    ADD CONSTRAINT ledger_operations_type_check
        CHECK (operation_type IN ('CREATE', 'EDIT', 'VOID', 'RESOLVE'));

CREATE TABLE ledger_conflicts (
    id UUID PRIMARY KEY,
    account_id UUID NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    record_id UUID NOT NULL REFERENCES activity_records (id) ON DELETE CASCADE,
    operation_id UUID NOT NULL,
    expected_version BIGINT,
    local_payload JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    resolved_at TIMESTAMPTZ
);

CREATE UNIQUE INDEX ledger_conflicts_unresolved_record_unique
    ON ledger_conflicts (account_id, record_id)
    WHERE resolved_at IS NULL;

CREATE INDEX ledger_conflicts_account_unresolved_idx
    ON ledger_conflicts (account_id, created_at)
    WHERE resolved_at IS NULL;
