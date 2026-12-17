package com.upward.server.auth;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;

import java.sql.Timestamp;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

@Repository
class AuthRepository {
    private final JdbcTemplate jdbcTemplate;

    AuthRepository(JdbcTemplate jdbcTemplate) {
        this.jdbcTemplate = jdbcTemplate;
    }

    @Transactional
    UUID createAccountAndSession(String googleSubject, byte[] tokenHash, Instant expiresAt) {
        UUID accountId = createOrFindAccount(googleSubject);
        createSession(accountId, tokenHash, expiresAt);
        return accountId;
    }

    UUID createOrFindAccount(String googleSubject) {
        jdbcTemplate.update(
                "INSERT INTO accounts (id, google_subject) VALUES (?, ?) "
                        + "ON CONFLICT (google_subject) DO NOTHING",
                UUID.randomUUID(),
                googleSubject);
        return jdbcTemplate.queryForObject(
                "SELECT id FROM accounts WHERE google_subject = ?",
                (resultSet, rowNumber) -> resultSet.getObject("id", UUID.class),
                googleSubject);
    }

    void createSession(UUID accountId, byte[] tokenHash, Instant expiresAt) {
        jdbcTemplate.update(
                "INSERT INTO user_sessions (id, account_id, token_hash, expires_at) VALUES (?, ?, ?, ?)",
                UUID.randomUUID(),
                accountId,
                tokenHash,
                Timestamp.from(expiresAt));
    }

    Optional<AuthenticatedUser> findActiveSession(byte[] tokenHash, Instant now) {
        List<AuthenticatedUser> users = jdbcTemplate.query(
                """
                        SELECT accounts.id
                        FROM user_sessions
                        JOIN accounts ON accounts.id = user_sessions.account_id
                        WHERE user_sessions.token_hash = ?
                          AND user_sessions.revoked_at IS NULL
                          AND user_sessions.expires_at > ?
                        """,
                (resultSet, rowNumber) ->
                        new AuthenticatedUser(resultSet.getObject("id", UUID.class)),
                tokenHash,
                Timestamp.from(now));
        return users.stream().findFirst();
    }

    void revokeSession(byte[] tokenHash) {
        jdbcTemplate.update(
                "UPDATE user_sessions SET revoked_at = CURRENT_TIMESTAMP "
                        + "WHERE token_hash = ? AND revoked_at IS NULL",
                tokenHash);
    }
}
