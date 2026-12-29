package com.upward.server.ledger;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

@SpringBootTest
@EnabledIfEnvironmentVariable(
        named = "UPWARD_TEST_DB_URL",
        matches = "jdbc:postgresql://.+")
class LedgerPersistencePostgresIntegrationTest {
    @Autowired
    private LedgerService ledgerService;

    @Autowired
    private JdbcTemplate jdbcTemplate;

    private UUID accountId;
    private UUID habitId;

    @DynamicPropertySource
    static void configurePostgres(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", () -> System.getenv("UPWARD_TEST_DB_URL"));
        registry.add("spring.datasource.username", () -> System.getenv("UPWARD_TEST_DB_USERNAME"));
        registry.add("spring.datasource.password", () -> System.getenv("UPWARD_TEST_DB_PASSWORD"));
    }

    @BeforeEach
    void createAccountAndHabit() {
        accountId = UUID.randomUUID();
        jdbcTemplate.update(
                "INSERT INTO accounts (id, google_subject) VALUES (?, ?)",
                accountId,
                "ledger-it-" + accountId);
        habitId = UUID.randomUUID();
        jdbcTemplate.update(
                "INSERT INTO user_habits "
                        + "(id, account_id, domain_key, name, behaviour_type, measurement_type, unit, "
                        + "target, target_operator, schedule_kind, frequency_count) "
                        + "VALUES (?, ?, 'career', 'Solve problems', 'POSITIVE', 'COUNT', "
                        + "'problems', 1, 'AT_LEAST', 'DAILY', 1)",
                habitId,
                accountId);
    }

    @AfterEach
    void deleteAccount() {
        jdbcTemplate.update("DELETE FROM accounts WHERE id = ?", accountId);
    }

    @Test
    void pullReturnsAccountScopedOrderedChangesAndCanResumeFromCursor() {
        UUID recordId = UUID.randomUUID();
        UUID operationId = UUID.randomUUID();
        Instant now = Instant.now();
        LedgerActivityPayload payload = payload(recordId, accountId, habitId, now);
        ledgerService.apply(
                accountId,
                operationId,
                new LedgerOperationRequest(
                        operationId.toString(),
                        recordId.toString(),
                        LedgerOperationType.CREATE,
                        payload,
                        now,
                        false,
                        null,
                        null));

        LedgerPullResponse firstPage = ledgerService.changes(accountId, 0, 1);
        assertEquals(1, firstPage.changes().size());
        assertEquals(1, firstPage.nextCursor());
        assertTrue(firstPage.changes().getFirst().record().modificationHistory().length > 0);

        LedgerPullResponse resumed = ledgerService.changes(accountId, firstPage.nextCursor(), 1);
        assertTrue(resumed.changes().isEmpty());
        assertEquals(firstPage.nextCursor(), resumed.nextCursor());

        UUID otherAccountId = UUID.randomUUID();
        jdbcTemplate.update(
                "INSERT INTO accounts (id, google_subject) VALUES (?, ?)",
                otherAccountId,
                "ledger-other-it-" + otherAccountId);
        try {
            assertTrue(ledgerService.changes(otherAccountId, 0, 10).changes().isEmpty());
        } finally {
            jdbcTemplate.update("DELETE FROM accounts WHERE id = ?", otherAccountId);
        }
    }

    @Test
    void editsAndVoidsKeepAppendOnlyHistoryWithActorAndChangeTime() {
        UUID recordId = UUID.randomUUID();
        Instant createdAt = Instant.now();
        applyOperation(
                accountId,
                habitId,
                recordId,
                UUID.randomUUID(),
                LedgerOperationType.CREATE,
                payload(recordId, accountId, habitId, createdAt),
                null,
                null);

        applyOperation(
                accountId,
                habitId,
                recordId,
                UUID.randomUUID(),
                LedgerOperationType.EDIT,
                payload(recordId, accountId, habitId, createdAt, BigDecimal.valueOf(8), "ACTIVE"),
                1L,
                null);

        applyOperation(
                accountId,
                habitId,
                recordId,
                UUID.randomUUID(),
                LedgerOperationType.VOID,
                payload(recordId, accountId, habitId, createdAt, BigDecimal.valueOf(8), "VOIDED"),
                2L,
                null);

        LedgerActivityPayload stored = ledgerService.changes(accountId, 0, 10)
                .changes()
                .getLast()
                .record();
        assertEquals(new BigDecimal("8.000000"), stored.quantity());
        assertEquals("VOIDED", stored.status());
        assertEquals(3, stored.modificationHistory().length);
        assertEquals(3L, stored.version());

        LedgerModificationPayload edit = stored.modificationHistory()[1];
        assertEquals("EDITED", edit.changeType());
        assertEquals(0, edit.previousValue().compareTo(BigDecimal.ONE));
        assertEquals(0, edit.resultingValue().compareTo(BigDecimal.valueOf(8)));
        assertTrue(edit.changeInstant().isAfter(createdAt));
        assertEquals(accountId.toString(), edit.actor());

        LedgerModificationPayload voidEntry = stored.modificationHistory()[2];
        assertEquals("VOIDED", voidEntry.changeType());
        assertEquals("ACTIVE", voidEntry.previousStatus());
        assertEquals("VOIDED", voidEntry.resultingStatus());
        assertEquals(accountId.toString(), voidEntry.actor());

        LedgerOperationResponse conflict = applyOperation(
                accountId,
                habitId,
                recordId,
                UUID.randomUUID(),
                LedgerOperationType.EDIT,
                payload(
                        recordId,
                        accountId,
                        habitId,
                        createdAt,
                        BigDecimal.valueOf(9),
                        "ACTIVE"),
                2L,
                null);
        assertEquals("CONFLICT", conflict.outcome());
        assertEquals("VOIDED", conflict.remoteRecord().status());
        assertEquals(3L, conflict.remoteRecord().version());
        assertEquals(1, ledgerService.conflicts(accountId).size());
        assertEquals(
                0,
                jdbcTemplate.queryForObject(
                        "SELECT count(*) FROM ledger_operations WHERE account_id = ? AND operation_id = ?",
                        Integer.class,
                        accountId,
                        UUID.fromString(conflict.operationId())));

        applyOperation(
                accountId,
                habitId,
                recordId,
                UUID.randomUUID(),
                LedgerOperationType.RESOLVE,
                payload(recordId, accountId, habitId, createdAt, BigDecimal.valueOf(9), "ACTIVE"),
                3L,
                conflict.conflictId());
        LedgerActivityPayload restored = ledgerService.changes(accountId, 0, 10)
                .changes()
                .getLast()
                .record();
        assertEquals("ACTIVE", restored.status());
        assertEquals("9.000000", restored.quantity().toPlainString());
        assertEquals("RESTORED", restored.modificationHistory()[3].changeType());
        assertEquals("VOIDED", restored.modificationHistory()[3].previousStatus());
        assertEquals("ACTIVE", restored.modificationHistory()[3].resultingStatus());
        assertEquals(
                1,
                jdbcTemplate.queryForObject(
                        "SELECT count(*) FROM ledger_conflicts WHERE id = ? "
                                + "AND resolution_payload IS NOT NULL AND resolved_at IS NOT NULL",
                        Integer.class,
                        UUID.fromString(conflict.conflictId())));
    }

    @Test
    void staleEditPreservesBothVersionsUntilExplicitResolution() {
        UUID recordId = UUID.randomUUID();
        Instant createdAt = Instant.now();
        applyOperation(
                accountId,
                habitId,
                recordId,
                UUID.randomUUID(),
                LedgerOperationType.CREATE,
                payload(recordId, accountId, habitId, createdAt),
                null,
                null);
        UUID deviceAEditOperationId = UUID.randomUUID();
        LedgerActivityPayload deviceAEdit = payload(
                recordId,
                accountId,
                habitId,
                createdAt,
                BigDecimal.valueOf(2),
                "ACTIVE");
        applyOperation(
                accountId,
                habitId,
                recordId,
                deviceAEditOperationId,
                LedgerOperationType.EDIT,
                deviceAEdit,
                1L,
                null);
        assertEquals(
                "ALREADY_ACKNOWLEDGED",
                applyOperation(
                        accountId,
                        habitId,
                        recordId,
                        deviceAEditOperationId,
                        LedgerOperationType.EDIT,
                        deviceAEdit,
                        1L,
                        null)
                        .outcome());

        LedgerOperationResponse conflict = applyOperation(
                accountId,
                habitId,
                recordId,
                UUID.randomUUID(),
                LedgerOperationType.EDIT,
                payload(recordId, accountId, habitId, createdAt, BigDecimal.valueOf(3), "ACTIVE"),
                1L,
                null);

        assertEquals("CONFLICT", conflict.outcome());
        assertEquals("2.000000", conflict.remoteRecord().quantity().toPlainString());
        assertEquals(2L, conflict.remoteRecord().version());
        assertEquals(1, ledgerService.conflicts(accountId).size());

        LedgerOperationResponse resolved = applyOperation(
                accountId,
                habitId,
                recordId,
                UUID.randomUUID(),
                LedgerOperationType.RESOLVE,
                payload(recordId, accountId, habitId, createdAt, BigDecimal.valueOf(3), "ACTIVE"),
                2L,
                conflict.conflictId());

        assertEquals("ACKNOWLEDGED", resolved.outcome());
        assertTrue(ledgerService.conflicts(accountId).isEmpty());
        LedgerActivityPayload current = ledgerService.changes(accountId, 0, 10)
                .changes()
                .getLast()
                .record();
        assertEquals("3.000000", current.quantity().toPlainString());
        assertEquals(3L, current.version());
        assertEquals(3, current.modificationHistory().length);

        LedgerOperationResponse lateResolution = applyOperation(
                accountId,
                habitId,
                recordId,
                UUID.randomUUID(),
                LedgerOperationType.RESOLVE,
                payload(recordId, accountId, habitId, createdAt, BigDecimal.valueOf(4), "ACTIVE"),
                2L,
                conflict.conflictId());
        assertEquals("CONFLICT", lateResolution.outcome());
        assertNotEquals(conflict.conflictId(), lateResolution.conflictId());
        assertEquals("3.000000", lateResolution.remoteRecord().quantity().toPlainString());
        assertEquals(1, ledgerService.conflicts(accountId).size());
    }

    @Test
    void postgresAcceptsResolveOperationAndStoresItsResolutionPayload() {
        UUID recordId = UUID.randomUUID();
        Instant createdAt = Instant.now();
        applyOperation(
                accountId,
                habitId,
                recordId,
                UUID.randomUUID(),
                LedgerOperationType.CREATE,
                payload(recordId, accountId, habitId, createdAt),
                null,
                null);
        LedgerOperationResponse conflict = applyOperation(
                accountId,
                habitId,
                recordId,
                UUID.randomUUID(),
                LedgerOperationType.EDIT,
                payload(recordId, accountId, habitId, createdAt, BigDecimal.valueOf(2), "ACTIVE"),
                0L,
                null);

        assertEquals("CONFLICT", conflict.outcome());
        UUID resolutionOperationId = UUID.randomUUID();
        LedgerOperationResponse resolved = applyOperation(
                accountId,
                habitId,
                recordId,
                resolutionOperationId,
                LedgerOperationType.RESOLVE,
                payload(recordId, accountId, habitId, createdAt, BigDecimal.valueOf(2), "ACTIVE"),
                1L,
                conflict.conflictId());

        assertEquals("ACKNOWLEDGED", resolved.outcome());
        assertEquals(
                1,
                jdbcTemplate.queryForObject(
                        "SELECT count(*) FROM ledger_operations "
                                + "WHERE operation_id = ? AND operation_type = 'RESOLVE'",
                        Integer.class,
                        resolutionOperationId));
        assertEquals(
                1,
                jdbcTemplate.queryForObject(
                        "SELECT count(*) FROM ledger_conflicts "
                                + "WHERE id = ? AND resolution_payload IS NOT NULL AND resolved_at IS NOT NULL",
                        Integer.class,
                        UUID.fromString(conflict.conflictId())));
    }

    @Test
    void exactDuplicateCreateDoesNotAppendAnotherCreatedHistoryEntry() {
        UUID recordId = UUID.randomUUID();
        Instant createdAt = Instant.now();
        LedgerActivityPayload originalPayload = payload(recordId, accountId, habitId, createdAt);
        applyOperation(
                accountId,
                habitId,
                recordId,
                UUID.randomUUID(),
                LedgerOperationType.CREATE,
                originalPayload,
                null,
                null);

        LedgerOperationResponse duplicate = applyOperation(
                accountId,
                habitId,
                recordId,
                UUID.randomUUID(),
                LedgerOperationType.CREATE,
                originalPayload,
                null,
                null);

        assertEquals("ACKNOWLEDGED", duplicate.outcome());
        LedgerActivityPayload stored = ledgerService.changes(accountId, 0, 10)
                .changes()
                .getLast()
                .record();
        assertEquals(1, stored.modificationHistory().length);
        assertEquals(0, BigDecimal.ONE.compareTo(stored.quantity()));
        assertEquals(1, jdbcTemplate.queryForObject(
                "SELECT count(*) FROM activity_modifications WHERE record_id = ?",
                Integer.class,
                recordId));
    }

    @Test
    void duplicateCreateWithChangedPayloadIsRejectedWithoutAcknowledgement() {
        UUID recordId = UUID.randomUUID();
        UUID originalOperationId = UUID.randomUUID();
        Instant createdAt = Instant.now();
        applyOperation(
                accountId,
                habitId,
                recordId,
                originalOperationId,
                LedgerOperationType.CREATE,
                payload(recordId, accountId, habitId, createdAt),
                null,
                null);

        UUID changedOperationId = UUID.randomUUID();
        assertThrows(
                ConflictingLedgerOperationException.class,
                () -> applyOperation(
                        accountId,
                        habitId,
                        recordId,
                        changedOperationId,
                        LedgerOperationType.CREATE,
                        payload(recordId, accountId, habitId, createdAt,
                                BigDecimal.valueOf(9), "ACTIVE"),
                        null,
                        null));

        assertEquals(
                0,
                jdbcTemplate.queryForObject(
                        "SELECT count(*) FROM ledger_operations "
                                + "WHERE account_id = ? AND operation_id = ?",
                        Integer.class,
                        accountId,
                        changedOperationId));
        LedgerActivityPayload stored = ledgerService.changes(accountId, 0, 10)
                .changes()
                .getFirst()
                .record();
        assertEquals(0, BigDecimal.ONE.compareTo(stored.quantity()));
        assertEquals(1, stored.modificationHistory().length);
    }

    @Test
    void createRejectsQuantityOrUnitThatDoesNotMatchHabitConfiguration() {
        UUID fractionalCountId = UUID.randomUUID();
        UUID fractionalCountOperationId = UUID.randomUUID();
        assertThrows(
                InvalidLedgerOperationException.class,
                () -> applyOperation(
                        accountId,
                        habitId,
                        fractionalCountId,
                        fractionalCountOperationId,
                        LedgerOperationType.CREATE,
                        payloadWithUnit(fractionalCountId, accountId, habitId, Instant.now(),
                                new BigDecimal("1.5"), "problems"),
                        null,
                        null));

        UUID wrongUnitId = UUID.randomUUID();
        assertThrows(
                InvalidLedgerOperationException.class,
                () -> applyOperation(
                        accountId,
                        habitId,
                        wrongUnitId,
                        UUID.randomUUID(),
                        LedgerOperationType.CREATE,
                        payloadWithUnit(wrongUnitId, accountId, habitId, Instant.now(),
                                BigDecimal.ONE, "hours"),
                        null,
                        null));

        UUID booleanHabitId = UUID.randomUUID();
        jdbcTemplate.update(
                "INSERT INTO user_habits "
                        + "(id, account_id, domain_key, name, behaviour_type, measurement_type, unit, "
                        + "target, target_operator, schedule_kind, frequency_count) "
                        + "VALUES (?, ?, 'health', 'Workout', 'POSITIVE', 'BOOLEAN', "
                        + "'session', 1, 'AT_LEAST', 'DAILY', 1)",
                booleanHabitId,
                accountId);
        UUID booleanRecordId = UUID.randomUUID();
        assertThrows(
                InvalidLedgerOperationException.class,
                () -> applyOperation(
                        accountId,
                        booleanHabitId,
                        booleanRecordId,
                        UUID.randomUUID(),
                        LedgerOperationType.CREATE,
                        payloadWithUnit(booleanRecordId, accountId, booleanHabitId, Instant.now(),
                                BigDecimal.ZERO, "session"),
                        null,
                        null));
    }

    @Test
    void concurrentClientEditsConflictAndCanBeResolvedOnPostgres() throws Exception {
        UUID recordId = UUID.randomUUID();
        Instant createdAt = Instant.now();
        applyOperation(
                accountId,
                habitId,
                recordId,
                UUID.randomUUID(),
                LedgerOperationType.CREATE,
                payload(recordId, accountId, habitId, createdAt),
                null,
                null);

        CountDownLatch ready = new CountDownLatch(2);
        CountDownLatch start = new CountDownLatch(1);
        var executor = Executors.newFixedThreadPool(2);
        try {
            var clientA = executor.submit(() -> {
                ready.countDown();
                start.await();
                return applyOperation(
                        accountId,
                        habitId,
                        recordId,
                        UUID.randomUUID(),
                        LedgerOperationType.EDIT,
                        payload(recordId, accountId, habitId, createdAt,
                                BigDecimal.valueOf(2), "ACTIVE"),
                        1L,
                        null);
            });
            var clientB = executor.submit(() -> {
                ready.countDown();
                start.await();
                return applyOperation(
                        accountId,
                        habitId,
                        recordId,
                        UUID.randomUUID(),
                        LedgerOperationType.EDIT,
                        payload(recordId, accountId, habitId, createdAt,
                                BigDecimal.valueOf(3), "ACTIVE"),
                        1L,
                        null);
            });
            assertTrue(ready.await(10, TimeUnit.SECONDS));
            start.countDown();
            LedgerOperationResponse resultA = clientA.get(20, TimeUnit.SECONDS);
            LedgerOperationResponse resultB = clientB.get(20, TimeUnit.SECONDS);

            assertNotEquals(resultA.outcome(), resultB.outcome());
            LedgerOperationResponse conflict = "CONFLICT".equals(resultA.outcome())
                    ? resultA
                    : resultB;
            assertEquals("CONFLICT", conflict.outcome());
            assertEquals(1, ledgerService.conflicts(accountId).size());
            LedgerOperationResponse resolution = applyOperation(
                    accountId,
                    habitId,
                    recordId,
                    UUID.randomUUID(),
                    LedgerOperationType.RESOLVE,
                    payload(recordId, accountId, habitId, createdAt,
                            BigDecimal.valueOf(4), "ACTIVE"),
                    2L,
                    conflict.conflictId());
            assertEquals("ACKNOWLEDGED", resolution.outcome());
            assertTrue(ledgerService.conflicts(accountId).isEmpty());
        } finally {
            executor.shutdownNow();
        }
    }

    @Test
    void acceptsBackdatedRecordWhenOccurrenceMatchesItsLocalDate() {
        UUID recordId = UUID.randomUUID();
        UUID operationId = UUID.randomUUID();
        LocalDate activityDate = LocalDate.now(ZoneId.of("UTC")).minusDays(9);
        Instant occurrence = activityDate.atTime(12, 30).atZone(ZoneId.of("UTC")).toInstant();
        Instant recorded = Instant.now();
        LedgerActivityPayload backdated = new LedgerActivityPayload(
                recordId.toString(),
                accountId.toString(),
                habitId.toString(),
                activityDate,
                occurrence,
                recorded,
                "UTC",
                BigDecimal.ONE,
                "problems",
                "MANUAL",
                "USER_REPORTED",
                "ACTIVE",
                new LedgerModificationPayload[0],
                null);

        LedgerOperationResponse response = applyOperation(
                accountId,
                habitId,
                recordId,
                operationId,
                LedgerOperationType.CREATE,
                backdated,
                null,
                null);

        assertEquals("ACKNOWLEDGED", response.outcome());
        assertEquals(
                activityDate,
                ledgerService.changes(accountId, 0, 10)
                        .changes()
                        .getFirst()
                        .record()
                        .localActivityDate());
    }

    private LedgerOperationResponse applyOperation(
            UUID ownerId,
            UUID ownerHabitId,
            UUID recordId,
            UUID operationId,
            LedgerOperationType operationType,
            LedgerActivityPayload payload,
            Long expectedVersion,
            String conflictId) {
        return ledgerService.apply(
                ownerId,
                operationId,
                new LedgerOperationRequest(
                        operationId.toString(),
                        recordId.toString(),
                        operationType,
                        payload,
                        payload.recordedInstant(),
                        false,
                        expectedVersion,
                        conflictId));
    }

    private static LedgerActivityPayload payload(
            UUID recordId,
            UUID ownerId,
            UUID habitId,
            Instant now) {
        return payload(recordId, ownerId, habitId, now, BigDecimal.ONE, "ACTIVE");
    }

    private static LedgerActivityPayload payload(
            UUID recordId,
            UUID ownerId,
            UUID habitId,
            Instant now,
            BigDecimal quantity,
            String status) {
        return new LedgerActivityPayload(
                recordId.toString(),
                ownerId.toString(),
                habitId.toString(),
                LocalDate.now(ZoneId.of("UTC")),
                now,
                now,
                "UTC",
                quantity,
                "problems",
                "MANUAL",
                "USER_REPORTED",
                status,
                new LedgerModificationPayload[0],
                null);
    }

    private static LedgerActivityPayload payloadWithUnit(
            UUID recordId,
            UUID ownerId,
            UUID habitId,
            Instant now,
            BigDecimal quantity,
            String unit) {
        return new LedgerActivityPayload(
                recordId.toString(),
                ownerId.toString(),
                habitId.toString(),
                LocalDate.now(ZoneId.of("UTC")),
                now,
                now,
                "UTC",
                quantity,
                unit,
                "MANUAL",
                "USER_REPORTED",
                "ACTIVE",
                new LedgerModificationPayload[0],
                null);
    }
}
