CREATE TABLE user_onboarding (
    account_id UUID PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
    current_step VARCHAR(24) NOT NULL DEFAULT 'DOMAINS',
    time_zone_id VARCHAR(64),
    week_start_day VARCHAR(9) NOT NULL DEFAULT 'MONDAY',
    primary_objective VARCHAR(500),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT user_onboarding_step_check
        CHECK (current_step IN ('DOMAINS', 'BASICS', 'FIRST_HABIT', 'COMPLETE')),
    CONSTRAINT user_onboarding_week_start_check
        CHECK (week_start_day IN ('MONDAY', 'SUNDAY'))
);

CREATE TABLE user_onboarding_domains (
    account_id UUID NOT NULL REFERENCES user_onboarding (account_id) ON DELETE CASCADE,
    domain_key VARCHAR(64) NOT NULL,
    custom_name VARCHAR(40),
    PRIMARY KEY (account_id, domain_key),
    CONSTRAINT user_onboarding_domain_key_check
        CHECK (domain_key IN (
            'career', 'academics', 'health', 'knowledge', 'finance',
            'digital_wellness', 'behaviour', 'lifestyle'
        ) OR domain_key ~ '^custom:[0-9a-fA-F-]{36}$'),
    CONSTRAINT user_onboarding_custom_name_check
        CHECK (
            (domain_key LIKE 'custom:%' AND custom_name IS NOT NULL AND length(btrim(custom_name)) > 0)
            OR (domain_key NOT LIKE 'custom:%' AND custom_name IS NULL)
        )
);

CREATE UNIQUE INDEX user_onboarding_custom_name_idx
    ON user_onboarding_domains (account_id, lower(custom_name))
    WHERE custom_name IS NOT NULL;
