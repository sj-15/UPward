CREATE TABLE ledger_sync_state (
    account_id UUID PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
    current_cursor BIGINT NOT NULL DEFAULT 0,
    CONSTRAINT ledger_sync_state_cursor_check CHECK (current_cursor >= 0)
);

ALTER TABLE activity_modifications
    ADD COLUMN cursor BIGINT;

WITH numbered_changes AS (
    SELECT id,
           account_id,
           row_number() OVER (
               PARTITION BY account_id
               ORDER BY change_instant, id
           ) AS cursor
    FROM activity_modifications
)
UPDATE activity_modifications AS modification
SET cursor = numbered_changes.cursor
FROM numbered_changes
WHERE modification.id = numbered_changes.id;

ALTER TABLE activity_modifications
    ALTER COLUMN cursor SET NOT NULL;

ALTER TABLE activity_modifications
    ADD CONSTRAINT activity_modifications_account_cursor_unique
        UNIQUE (account_id, cursor);

INSERT INTO ledger_sync_state (account_id, current_cursor)
SELECT account_id, max(cursor)
FROM activity_modifications
GROUP BY account_id
ON CONFLICT (account_id)
DO UPDATE SET current_cursor = GREATEST(
    ledger_sync_state.current_cursor,
    EXCLUDED.current_cursor
);
