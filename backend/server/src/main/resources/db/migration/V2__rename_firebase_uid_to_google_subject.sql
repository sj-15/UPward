ALTER TABLE accounts RENAME COLUMN firebase_uid TO google_subject;
ALTER TABLE accounts ALTER COLUMN google_subject TYPE VARCHAR(255);
