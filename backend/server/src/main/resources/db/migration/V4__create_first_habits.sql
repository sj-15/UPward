CREATE TABLE user_habits (
    id UUID PRIMARY KEY,
    account_id UUID NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    domain_key VARCHAR(64) NOT NULL,
    name VARCHAR(120) NOT NULL,
    behaviour_type VARCHAR(16) NOT NULL,
    measurement_type VARCHAR(24) NOT NULL,
    unit VARCHAR(40) NOT NULL,
    target NUMERIC(12, 3) NOT NULL,
    target_operator VARCHAR(16) NOT NULL,
    schedule_kind VARCHAR(24) NOT NULL,
    frequency_count SMALLINT NOT NULL,
    source_template_key VARCHAR(64),
    source_template_version INTEGER,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT user_habits_name_check CHECK (length(btrim(name)) > 0),
    CONSTRAINT user_habits_unit_check CHECK (length(btrim(unit)) > 0),
    CONSTRAINT user_habits_behaviour_check
        CHECK (behaviour_type IN ('POSITIVE', 'REDUCTION', 'ABSTINENCE')),
    CONSTRAINT user_habits_measurement_check
        CHECK (measurement_type IN (
            'BOOLEAN', 'COUNT', 'DURATION', 'QUANTITY', 'CURRENCY',
            'PERCENTAGE', 'FREQUENCY', 'MILESTONE', 'RATING'
        )),
    CONSTRAINT user_habits_target_operator_check
        CHECK (target_operator IN ('AT_LEAST', 'AT_MOST')),
    CONSTRAINT user_habits_target_check CHECK (target >= 0),
    CONSTRAINT user_habits_schedule_check CHECK (
        (schedule_kind = 'DAILY' AND frequency_count = 1)
        OR (schedule_kind = 'TIMES_PER_WEEK' AND frequency_count BETWEEN 1 AND 7)
    ),
    CONSTRAINT user_habits_template_source_check CHECK (
        (source_template_key IS NULL AND source_template_version IS NULL)
        OR (source_template_key IS NOT NULL AND source_template_version > 0)
    )
);

CREATE INDEX user_habits_account_created_idx ON user_habits (account_id, created_at);
