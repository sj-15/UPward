package com.upward.server.auth;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;

import java.time.Instant;
import java.util.Optional;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

@SpringBootTest
@EnabledIfEnvironmentVariable(
        named = "UPWARD_TEST_DB_URL",
        matches = "jdbc:postgresql://.+")
class AuthRepositoryPostgresIntegrationTest {
    @Autowired
    private AuthRepository repository;

    @Autowired
    private JdbcTemplate jdbcTemplate;

    @DynamicPropertySource
    static void configurePostgres(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", () -> System.getenv("UPWARD_TEST_DB_URL"));
        registry.add("spring.datasource.username", () -> System.getenv("UPWARD_TEST_DB_USERNAME"));
        registry.add("spring.datasource.password", () -> System.getenv("UPWARD_TEST_DB_PASSWORD"));
    }

    @BeforeEach
    void clearRecords() {
        jdbcTemplate.update("DELETE FROM user_sessions");
        jdbcTemplate.update("DELETE FROM accounts");
    }

    @Test
    void flywayMigrationsCreateAccountAndPersistSession() {
        byte[] tokenHash = new byte[32];
        UUID accountId = repository.createAccountAndSession(
                "integration-" + UUID.randomUUID(),
                tokenHash,
                Instant.now().plusSeconds(300));

        assertEquals(1, jdbcTemplate.queryForObject(
                "SELECT count(*) FROM accounts WHERE id = ?",
                Integer.class,
                accountId));
        assertEquals(1, jdbcTemplate.queryForObject(
                "SELECT count(*) FROM user_sessions WHERE account_id = ? AND token_hash = ?",
                Integer.class,
                accountId,
                tokenHash));
        assertTrue(jdbcTemplate.queryForObject(
                "SELECT count(*) FROM flyway_schema_history WHERE success",
                Integer.class) >= 2);
        assertEquals(
                accountId,
                repository.findActiveSession(tokenHash, Instant.now()).orElseThrow().id());
    }

    @Test
    void expiredSessionIsNotAuthenticated() {
        byte[] tokenHash = new byte[32];
        Instant expiry = Instant.now().plusSeconds(5);
        repository.createAccountAndSession(
                "expired-" + UUID.randomUUID(),
                tokenHash,
                expiry);

        Optional<AuthenticatedUser> found = repository.findActiveSession(
                tokenHash,
                expiry.plusSeconds(1));

        assertTrue(found.isEmpty());
    }

    @Test
    void revokedSessionIsNotAuthenticated() {
        byte[] tokenHash = new byte[32];
        repository.createAccountAndSession(
                "revoked-" + UUID.randomUUID(),
                tokenHash,
                Instant.now().plusSeconds(300));

        repository.revokeSession(tokenHash);

        assertTrue(repository.findActiveSession(tokenHash, Instant.now()).isEmpty());
        assertEquals(1, jdbcTemplate.queryForObject(
                "SELECT count(*) FROM user_sessions WHERE token_hash = ? AND revoked_at IS NOT NULL",
                Integer.class,
                tokenHash));
    }
}
