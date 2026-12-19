ALTER TABLE user_habits
    ADD COLUMN description VARCHAR(1000);

ALTER TABLE user_habits
    ADD CONSTRAINT user_habits_description_length_check
        CHECK (description IS NULL OR length(description) <= 1000);
