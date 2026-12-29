package com.upward.server.ledger;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;

@Repository
class LedgerRepository {
    private static final String CHANGE_SELECT = """
            SELECT modification.cursor,
                   record.id,
                   record.account_id,
                   record.habit_id,
                   record.local_activity_date,
                   record.occurrence_instant,
                   record.recorded_instant,
                   record.source_time_zone,
                   record.quantity,
                   record.unit,
                   record.source,
                   record.verification_status,
                   record.status,
                   record.version
            FROM activity_modifications modification
            JOIN activity_records record
              ON record.id = modification.record_id
             AND record.account_id = modification.account_id
            WHERE modification.account_id = ?
              AND modification.cursor > ?
            ORDER BY modification.cursor
            LIMIT ?
            """;

    private final JdbcTemplate jdbcTemplate;
    private final ObjectMapper objectMapper;

    LedgerRepository(JdbcTemplate jdbcTemplate, ObjectMapper objectMapper) {
        this.jdbcTemplate = jdbcTemplate;
        this.objectMapper = objectMapper;
    }

    LedgerExistingOperation findOperation(UUID accountId, UUID operationId) {
        List<LedgerExistingOperation> operations = jdbcTemplate.query(
                "SELECT operation_id, payload_hash FROM ledger_operations "
                        + "WHERE account_id = ? AND operation_id = ?",
                (result, row) -> new LedgerExistingOperation(
                        result.getObject("operation_id", UUID.class),
                        result.getString("payload_hash")),
                accountId,
                operationId);
        return operations.isEmpty() ? null : operations.getFirst();
    }

    LedgerHabitMeasurement findHabitMeasurement(UUID accountId, UUID habitId) {
        List<LedgerHabitMeasurement> measurements = jdbcTemplate.query(
                "SELECT measurement_type, unit FROM user_habits WHERE account_id = ? AND id = ?",
                (result, row) -> new LedgerHabitMeasurement(
                        result.getString("measurement_type"),
                        result.getString("unit")),
                accountId,
                habitId);
        return measurements.isEmpty() ? null : measurements.getFirst();
    }

    LedgerActivityRecord findRecord(UUID accountId, UUID recordId) {
        List<LedgerActivityRecord> records = jdbcTemplate.query(
                "SELECT id, habit_id, quantity, unit, status, version FROM activity_records "
                        + "WHERE account_id = ? AND id = ? FOR UPDATE",
                (result, row) -> new LedgerActivityRecord(
                        result.getObject("id", UUID.class),
                        result.getObject("habit_id", UUID.class),
                        result.getBigDecimal("quantity"),
                        result.getString("unit"),
                        result.getString("status"),
                        result.getLong("version")),
                accountId,
                recordId);
        return records.isEmpty() ? null : records.getFirst();
    }

    LedgerActivityPayload findCurrentRecord(UUID accountId, UUID recordId) {
        List<LedgerActivityPayload> records = jdbcTemplate.query(
                "SELECT id, account_id, habit_id, local_activity_date, occurrence_instant, "
                        + "recorded_instant, source_time_zone, quantity, unit, source, "
                        + "verification_status, status, version FROM activity_records "
                        + "WHERE account_id = ? AND id = ?",
                (result, row) -> new LedgerActivityPayload(
                        result.getObject("id", UUID.class).toString(),
                        result.getObject("account_id", UUID.class).toString(),
                        result.getObject("habit_id", UUID.class).toString(),
                        result.getDate("local_activity_date").toLocalDate(),
                        result.getTimestamp("occurrence_instant").toInstant(),
                        result.getTimestamp("recorded_instant").toInstant(),
                        result.getString("source_time_zone"),
                        result.getBigDecimal("quantity"),
                        result.getString("unit"),
                        result.getString("source"),
                        result.getString("verification_status"),
                        result.getString("status"),
                        new LedgerModificationPayload[0],
                        result.getLong("version")),
                accountId,
                recordId);
        if (records.isEmpty()) {
            return null;
        }
        LedgerActivityPayload record = records.getFirst();
        List<LedgerModificationPayload> modifications = findModifications(accountId, record.id());
        return new LedgerActivityPayload(
                record.id(),
                record.accountId(),
                record.habitId(),
                record.localActivityDate(),
                record.occurrenceInstant(),
                record.recordedInstant(),
                record.sourceTimeZone(),
                record.quantity(),
                record.unit(),
                record.source(),
                record.verificationStatus(),
                record.status(),
                modifications.toArray(LedgerModificationPayload[]::new),
                record.version());
    }

    boolean insertRecord(
            UUID accountId,
            UUID recordId,
            UUID habitId,
            LedgerActivityPayload payload) {
        return jdbcTemplate.update(
                "INSERT INTO activity_records "
                        + "(id, account_id, habit_id, local_activity_date, occurrence_instant, "
                        + "recorded_instant, source_time_zone, quantity, unit, source, "
                        + "verification_status, status) "
                        + "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'MANUAL', 'USER_REPORTED', 'ACTIVE') "
                        + "ON CONFLICT (id) DO NOTHING",
                recordId,
                accountId,
                habitId,
                payload.localActivityDate(),
                payload.occurrenceInstant().atOffset(ZoneOffset.UTC),
                payload.recordedInstant().atOffset(ZoneOffset.UTC),
                payload.sourceTimeZone(),
                payload.quantity(),
                payload.unit().trim()) > 0;
    }

    void updateRecord(UUID recordId, UUID accountId, BigDecimal quantity, String status) {
        jdbcTemplate.update(
                "UPDATE activity_records SET quantity = ?, status = ?, updated_at = CURRENT_TIMESTAMP "
                        + "WHERE id = ? AND account_id = ?",
                quantity,
                status,
                recordId,
                accountId);
    }

    void updateRecordStatus(UUID recordId, UUID accountId, String status) {
        jdbcTemplate.update(
                "UPDATE activity_records SET status = ?, updated_at = CURRENT_TIMESTAMP "
                        + "WHERE id = ? AND account_id = ?",
                status,
                recordId,
                accountId);
    }

    void insertModification(
            UUID recordId,
            UUID accountId,
            String changeType,
            BigDecimal previousQuantity,
            BigDecimal resultingQuantity,
            String previousStatus,
            String resultingStatus,
            Instant changeInstant,
            UUID actorAccountId) {
        jdbcTemplate.update(
                "INSERT INTO ledger_sync_state (account_id, current_cursor) VALUES (?, 0) "
                        + "ON CONFLICT (account_id) DO NOTHING",
                accountId);
        Long cursor = jdbcTemplate.queryForObject(
                "UPDATE ledger_sync_state SET current_cursor = current_cursor + 1 "
                        + "WHERE account_id = ? RETURNING current_cursor",
                Long.class,
                accountId);
        jdbcTemplate.update(
                "INSERT INTO activity_modifications "
                        + "(id, record_id, account_id, change_type, previous_quantity, "
                        + "resulting_quantity, previous_status, resulting_status, change_instant, "
                        + "actor_account_id, cursor) "
                        + "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                UUID.randomUUID(),
                recordId,
                accountId,
                changeType,
                previousQuantity,
                resultingQuantity,
                previousStatus,
                resultingStatus,
                changeInstant.atOffset(ZoneOffset.UTC),
                actorAccountId,
                cursor);
        jdbcTemplate.update(
                "UPDATE activity_records SET version = version + 1 "
                        + "WHERE id = ? AND account_id = ?",
                recordId,
                accountId);
    }

    LedgerPullResponse changes(UUID accountId, long cursor, int limit) {
        List<LedgerChangeRow> rows = jdbcTemplate.query(
                CHANGE_SELECT,
                (result, row) -> new LedgerChangeRow(
                        result.getLong("cursor"),
                        new LedgerActivityPayload(
                                result.getObject("id", UUID.class).toString(),
                                result.getObject("account_id", UUID.class).toString(),
                                result.getObject("habit_id", UUID.class).toString(),
                                result.getDate("local_activity_date").toLocalDate(),
                                result.getTimestamp("occurrence_instant").toInstant(),
                                result.getTimestamp("recorded_instant").toInstant(),
                                result.getString("source_time_zone"),
                                result.getBigDecimal("quantity"),
                                result.getString("unit"),
                                result.getString("source"),
                                result.getString("verification_status"),
                                result.getString("status"),
                                new LedgerModificationPayload[0],
                                result.getLong("version"))),
                accountId,
                cursor,
                limit + 1);
        boolean hasMore = rows.size() > limit;
        List<LedgerChange> changes = new ArrayList<>();
        for (int index = 0; index < Math.min(rows.size(), limit); index++) {
            LedgerChangeRow row = rows.get(index);
            List<LedgerModificationPayload> modifications = findModifications(
                    accountId,
                    row.record().id());
            LedgerActivityPayload payload = new LedgerActivityPayload(
                    row.record().id(),
                    row.record().accountId(),
                    row.record().habitId(),
                    row.record().localActivityDate(),
                    row.record().occurrenceInstant(),
                    row.record().recordedInstant(),
                    row.record().sourceTimeZone(),
                    row.record().quantity(),
                    row.record().unit(),
                    row.record().source(),
                    row.record().verificationStatus(),
                    row.record().status(),
                    modifications.toArray(LedgerModificationPayload[]::new),
                    row.record().version());
            changes.add(new LedgerChange(row.cursor(), payload));
        }
        long nextCursor = changes.isEmpty() ? cursor : changes.getLast().cursor();
        return new LedgerPullResponse(cursor, nextCursor, hasMore, List.copyOf(changes));
    }

    private List<LedgerModificationPayload> findModifications(UUID accountId, String recordId) {
        return jdbcTemplate.query(
                "SELECT change_type, previous_quantity, resulting_quantity, change_instant, "
                        + "actor_account_id, previous_status, resulting_status "
                        + "FROM activity_modifications "
                        + "WHERE account_id = ? AND record_id = ? ORDER BY cursor",
                (result, row) -> new LedgerModificationPayload(
                        result.getString("change_type"),
                        result.getBigDecimal("previous_quantity"),
                        result.getBigDecimal("resulting_quantity"),
                        result.getTimestamp("change_instant").toInstant(),
                        result.getObject("actor_account_id", UUID.class).toString(),
                        result.getString("previous_status"),
                        result.getString("resulting_status")),
                accountId,
                UUID.fromString(recordId));
    }

    UUID saveConflict(
            UUID accountId,
            UUID recordId,
            UUID operationId,
            Long expectedVersion,
            LedgerActivityPayload localPayload) {
        String payloadJson;
        try {
            payloadJson = objectMapper.writeValueAsString(localPayload);
        } catch (JsonProcessingException exception) {
            throw new IllegalStateException("Could not serialize ledger conflict", exception);
        }
        return jdbcTemplate.queryForObject(
                """
                        INSERT INTO ledger_conflicts
                            (id, account_id, record_id, operation_id, expected_version, local_payload)
                        VALUES (?, ?, ?, ?, ?, ?::jsonb)
                        ON CONFLICT (account_id, record_id) WHERE resolved_at IS NULL
                        DO UPDATE SET operation_id = EXCLUDED.operation_id,
                                      expected_version = EXCLUDED.expected_version,
                                      local_payload = EXCLUDED.local_payload
                        RETURNING id
                        """,
                UUID.class,
                UUID.randomUUID(),
                accountId,
                recordId,
                operationId,
                expectedVersion,
                payloadJson);
    }

    void updateConflict(
            UUID accountId,
            UUID conflictId,
            UUID operationId,
            Long expectedVersion,
            LedgerActivityPayload localPayload) {
        String payloadJson;
        try {
            payloadJson = objectMapper.writeValueAsString(localPayload);
        } catch (JsonProcessingException exception) {
            throw new IllegalStateException("Could not serialize ledger conflict", exception);
        }
        jdbcTemplate.update(
                "UPDATE ledger_conflicts SET operation_id = ?, expected_version = ?, "
                        + "local_payload = ?::jsonb WHERE account_id = ? AND id = ? "
                        + "AND resolved_at IS NULL",
                operationId,
                expectedVersion,
                payloadJson,
                accountId,
                conflictId);
    }

    LedgerConflictPayload findConflict(UUID accountId, UUID conflictId) {
        List<LedgerConflictPayload> conflicts = jdbcTemplate.query(
                "SELECT id, record_id, expected_version, local_payload::text "
                        + "FROM ledger_conflicts WHERE account_id = ? AND id = ? "
                        + "AND resolved_at IS NULL",
                (result, row) -> {
                    UUID recordId = result.getObject("record_id", UUID.class);
                    LedgerActivityPayload localRecord;
                    try {
                        localRecord = objectMapper.readValue(
                                result.getString("local_payload"),
                                LedgerActivityPayload.class);
                    } catch (JsonProcessingException exception) {
                        throw new IllegalStateException("Could not read ledger conflict", exception);
                    }
                    return new LedgerConflictPayload(
                            result.getObject("id", UUID.class).toString(),
                            recordId.toString(),
                            (Long) result.getObject("expected_version"),
                            localRecord,
                            findCurrentRecord(accountId, recordId));
                },
                accountId,
                conflictId);
        return conflicts.isEmpty() ? null : conflicts.getFirst();
    }

    List<LedgerConflictPayload> findConflicts(UUID accountId) {
        List<UUID> conflictIds = jdbcTemplate.query(
                "SELECT id FROM ledger_conflicts WHERE account_id = ? "
                        + "AND resolved_at IS NULL ORDER BY created_at",
                (result, row) -> result.getObject("id", UUID.class),
                accountId);
        return conflictIds.stream()
                .map(conflictId -> findConflict(accountId, conflictId))
                .toList();
    }

    void resolveConflict(UUID accountId, UUID conflictId) {
        jdbcTemplate.update(
                "UPDATE ledger_conflicts SET resolved_at = CURRENT_TIMESTAMP "
                        + "WHERE account_id = ? AND id = ? AND resolved_at IS NULL",
                accountId,
                conflictId);
    }

    void saveResolutionPayload(
            UUID accountId,
            UUID conflictId,
            LedgerActivityPayload payload) {
        String payloadJson;
        try {
            payloadJson = objectMapper.writeValueAsString(payload);
        } catch (JsonProcessingException exception) {
            throw new IllegalStateException("Could not serialize ledger resolution", exception);
        }
        jdbcTemplate.update(
                "UPDATE ledger_conflicts SET resolution_payload = ?::jsonb "
                        + "WHERE account_id = ? AND id = ? AND resolved_at IS NULL",
                payloadJson,
                accountId,
                conflictId);
    }

    void insertOperation(
            UUID operationId,
            UUID accountId,
            UUID recordId,
            LedgerOperationType operationType,
            String payloadHash) {
        jdbcTemplate.update(
                "INSERT INTO ledger_operations "
                        + "(operation_id, account_id, record_id, operation_type, payload_hash) "
                        + "VALUES (?, ?, ?, ?, ?)",
                operationId,
                accountId,
                recordId,
                operationType.name(),
                payloadHash);
    }
}

record LedgerChangeRow(long cursor, LedgerActivityPayload record) {
}

record LedgerExistingOperation(UUID operationId, String payloadHash) {
}

record LedgerActivityRecord(
        UUID id,
        UUID habitId,
        BigDecimal quantity,
        String unit,
        String status,
        long version) {
}

record LedgerHabitMeasurement(String measurementType, String unit) {
}
