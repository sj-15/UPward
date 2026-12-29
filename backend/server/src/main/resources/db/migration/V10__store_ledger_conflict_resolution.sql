ALTER TABLE ledger_operations
    DROP CONSTRAINT IF EXISTS ledger_operations_type_check;

ALTER TABLE ledger_operations
    ADD CONSTRAINT ledger_operations_type_check
        CHECK (operation_type IN ('CREATE', 'EDIT', 'VOID', 'RESOLVE'));

ALTER TABLE ledger_conflicts
    ADD COLUMN resolution_payload JSONB;
