package com.upward.server.auth;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;

import java.time.Instant;
import java.util.Optional;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

@SpringBootTest
@Testcontainers(disabledWithoutDocker = true)
class AuthRepositoryPostgresIntegrationTest {
    @Container
    private static final PostgreSQLContainer<?> POSTGRES =
            new PostgreSQLContainer<>("postgres:16-alpine");

    @Autowired
    private AuthRepository repository;

    @Autowired
    private JdbcTemplate jdbcTemplate;

    @DynamicPropertySource
    static void configurePostgres(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", POSTGRES::getJdbcUrl);
        registry.add("spring.datasource.username", POSTGRES::getUsername);
        registry.add("spring.datasource.password", POSTGRES::getPassword);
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
