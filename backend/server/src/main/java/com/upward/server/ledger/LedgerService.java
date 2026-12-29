package com.upward.server.ledger;

import org.springframework.dao.DuplicateKeyException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.ZonedDateTime;
import java.util.HexFormat;
import java.util.List;
import java.util.UUID;

@Service
public class LedgerService {
    private final LedgerRepository repository;

    LedgerService(LedgerRepository repository) {
        this.repository = repository;
    }

    @Transactional
    public LedgerOperationResponse apply(UUID accountId, UUID operationId, LedgerOperationRequest request) {
        if (request == null || request.operationId() == null || request.recordId() == null ||
                request.operationType() == null || request.payload() == null) {
            throw new InvalidLedgerOperationException();
        }

        if (!operationId.toString().equals(request.operationId()) ||
                !request.recordId().equals(request.payload().id())) {
            throw new InvalidLedgerOperationException();
        }

        UUID recordId = UUID.fromString(requireUuid(request.recordId()));
        UUID habitId = UUID.fromString(requireUuid(request.payload().habitId()));
        LedgerActivityPayload payload = request.payload();
        if (!accountId.toString().equals(payload.accountId())) {
            throw new InvalidLedgerOperationException();
        }
        if (!"MANUAL".equals(payload.source()) ||
                !"USER_REPORTED".equals(payload.verificationStatus())) {
            throw new InvalidLedgerOperationException();
        }

        String payloadHash = payloadHash(request);
        LedgerExistingOperation existingOperation = repository.findOperation(accountId, operationId);
        if (existingOperation != null) {
            if (!existingOperation.payloadHash().equals(payloadHash)) {
                throw new ConflictingLedgerOperationException();
            }
            return response(operationId, recordId, "ALREADY_ACKNOWLEDGED");
        }

        LedgerHabitMeasurement habitMeasurement = repository.findHabitMeasurement(accountId, habitId);
        validateHabitPayload(habitMeasurement, payload);

        LedgerActivityRecord existingRecord = null;
        LedgerConflictPayload conflict = null;
        if (request.operationType() != LedgerOperationType.CREATE) {
            existingRecord = repository.findRecord(accountId, recordId);
            if (existingRecord == null || !existingRecord.habitId().equals(habitId)) {
                throw new InvalidLedgerOperationException();
            }
            if (!existingRecord.unit().trim().equals(payload.unit().trim())) {
                throw new InvalidLedgerOperationException();
            }
            LedgerExistingOperation operationAfterLock = repository.findOperation(accountId, operationId);
            if (operationAfterLock != null) {
                if (!operationAfterLock.payloadHash().equals(payloadHash)) {
                    throw new ConflictingLedgerOperationException();
                }
                return response(operationId, recordId, "ALREADY_ACKNOWLEDGED");
            }
            if (request.operationType() == LedgerOperationType.RESOLVE) {
                if (request.conflictId() == null) {
                    throw new InvalidLedgerOperationException();
                }
                conflict = repository.findConflict(
                        accountId,
                        UUID.fromString(requireUuid(request.conflictId())));
                if (conflict != null && !conflict.recordId().equals(recordId.toString())) {
                    throw new InvalidLedgerOperationException();
                }
                if (conflict == null) {
                    UUID newConflictId = repository.saveConflict(
                            accountId,
                            recordId,
                            operationId,
                            request.expectedVersion(),
                            payload);
                    conflict = repository.findConflict(accountId, newConflictId);
                    return new LedgerOperationResponse(
                            operationId.toString(),
                            recordId.toString(),
                            "CONFLICT",
                            conflict.conflictId(),
                            conflict.remoteRecord());
                }
            }
            if (request.expectedVersion() == null ||
                    request.expectedVersion() != existingRecord.version()) {
                if (request.operationType() == LedgerOperationType.RESOLVE) {
                    repository.updateConflict(
                            accountId,
                            UUID.fromString(requireUuid(request.conflictId())),
                            operationId,
                            request.expectedVersion(),
                            payload);
                    conflict = repository.findConflict(
                            accountId,
                            UUID.fromString(request.conflictId()));
                } else {
                    UUID conflictId = repository.saveConflict(
                            accountId,
                            recordId,
                            operationId,
                            request.expectedVersion(),
                            payload);
                    conflict = repository.findConflict(accountId, conflictId);
                }
                return new LedgerOperationResponse(
                        operationId.toString(),
                        recordId.toString(),
                        "CONFLICT",
                        conflict.conflictId(),
                        conflict.remoteRecord());
            }
        }

        try {
            repository.insertOperation(operationId, accountId, recordId, request.operationType(), payloadHash);
        } catch (DuplicateKeyException exception) {
            LedgerExistingOperation raced = repository.findOperation(accountId, operationId);
            if (raced != null && raced.payloadHash().equals(payloadHash)) {
                return response(operationId, recordId, "ALREADY_ACKNOWLEDGED");
            }
            throw new ConflictingLedgerOperationException();
        }

        switch (request.operationType()) {
            case CREATE -> applyCreate(accountId, recordId, habitId, payload);
            case EDIT -> applyEdit(accountId, recordId, existingRecord, payload);
            case VOID -> applyVoid(accountId, recordId, existingRecord);
            case RESOLVE -> {
                repository.saveResolutionPayload(
                        accountId,
                        UUID.fromString(request.conflictId()),
                        payload);
                applyResolution(accountId, recordId, existingRecord, payload);
                repository.resolveConflict(accountId, UUID.fromString(request.conflictId()));
            }
        }
        return response(operationId, recordId, "ACKNOWLEDGED");
    }

    @Transactional(readOnly = true)
    public LedgerPullResponse changes(UUID accountId, long cursor, int limit) {
        if (cursor < 0 || limit < 1 || limit > 500) {
            throw new InvalidLedgerOperationException();
        }
        return repository.changes(accountId, cursor, limit);
    }

    @Transactional(readOnly = true)
    public List<LedgerConflictPayload> conflicts(UUID accountId) {
        return repository.findConflicts(accountId);
    }

    private void applyCreate(UUID accountId, UUID recordId, UUID habitId, LedgerActivityPayload payload) {
        validateCreatePayload(payload);
        LocalDate effectiveToday;
        try {
            ZoneId sourceTimeZone = ZoneId.of(payload.sourceTimeZone());
            LocalDate occurrenceDate = payload.occurrenceInstant()
                    .atZone(sourceTimeZone)
                    .toLocalDate();
            if (!payload.localActivityDate().equals(occurrenceDate)) {
                throw new InvalidLedgerOperationException();
            }
            effectiveToday = ZonedDateTime.now(sourceTimeZone).toLocalDate();
        } catch (InvalidLedgerOperationException exception) {
            throw exception;
        } catch (RuntimeException exception) {
            throw new InvalidLedgerOperationException();
        }
        if (payload.localActivityDate().isAfter(effectiveToday)) {
            throw new InvalidLedgerOperationException();
        }
        if (!repository.insertRecord(accountId, recordId, habitId, payload)) {
            LedgerActivityPayload stored = repository.findCurrentRecord(accountId, recordId);
            if (stored == null) {
                throw new InvalidLedgerOperationException();
            }
            if (!matchesCreatePayload(stored, accountId, recordId, habitId, payload)) {
                throw new ConflictingLedgerOperationException();
            }
            return;
        }
        repository.insertModification(
                recordId,
                accountId,
                "CREATED",
                null,
                payload.quantity(),
                null,
                "ACTIVE",
                payload.recordedInstant(),
                accountId);
    }

    private static boolean matchesCreatePayload(
            LedgerActivityPayload stored,
            UUID accountId,
            UUID recordId,
            UUID habitId,
            LedgerActivityPayload incoming) {
        LedgerModificationPayload[] history = stored.modificationHistory();
        if (history == null) {
            return false;
        }
        LedgerModificationPayload creation = null;
        for (LedgerModificationPayload modification : history) {
            if (modification != null && "CREATED".equals(modification.changeType())) {
                creation = modification;
                break;
            }
        }
        return creation != null
                && UUID.fromString(stored.id()).equals(recordId)
                && UUID.fromString(stored.accountId()).equals(accountId)
                && UUID.fromString(stored.habitId()).equals(habitId)
                && stored.localActivityDate().equals(incoming.localActivityDate())
                && sameDatabaseInstant(stored.occurrenceInstant(), incoming.occurrenceInstant())
                && sameDatabaseInstant(stored.recordedInstant(), incoming.recordedInstant())
                && stored.sourceTimeZone().equals(incoming.sourceTimeZone())
                && stored.unit().trim().equals(incoming.unit().trim())
                && stored.source().equals(incoming.source())
                && stored.verificationStatus().equals(incoming.verificationStatus())
                && creation.previousValue() == null
                && creation.resultingValue() != null
                && creation.resultingValue().compareTo(incoming.quantity()) == 0
                && "ACTIVE".equals(creation.resultingStatus())
                && sameDatabaseInstant(creation.changeInstant(), incoming.recordedInstant());
    }

    private static boolean sameDatabaseInstant(Instant left, Instant right) {
        return left != null && right != null
                && roundToDatabasePrecision(left).equals(roundToDatabasePrecision(right));
    }

    private static Instant roundToDatabasePrecision(Instant value) {
        long micros = (value.getNano() + 500L) / 1_000L;
        return Instant.ofEpochSecond(value.getEpochSecond(), micros * 1_000L);
    }

    private void applyEdit(
            UUID accountId,
            UUID recordId,
            LedgerActivityRecord existing,
            LedgerActivityPayload payload) {
        if (existing == null || !"ACTIVE".equals(existing.status()) ||
                !"ACTIVE".equals(payload.status())) {
            throw new InvalidLedgerOperationException();
        }
        applyChangedSnapshot(accountId, recordId, existing, payload);
    }

    private void applyVoid(UUID accountId, UUID recordId, LedgerActivityRecord existing) {
        if (existing == null || "VOIDED".equals(existing.status())) {
            return;
        }
        repository.updateRecordStatus(recordId, accountId, "VOIDED");
        repository.insertModification(
                recordId,
                accountId,
                "VOIDED",
                existing.quantity(),
                existing.quantity(),
                existing.status(),
                "VOIDED",
                Instant.now(),
                accountId);
    }

    private void applyResolution(
            UUID accountId,
            UUID recordId,
            LedgerActivityRecord existing,
            LedgerActivityPayload payload) {
        if (existing == null || payload.quantity() == null ||
                payload.quantity().compareTo(BigDecimal.ZERO) < 0 ||
                !List.of("ACTIVE", "VOIDED").contains(payload.status())) {
            throw new InvalidLedgerOperationException();
        }
        if (existing.quantity().compareTo(payload.quantity()) == 0 &&
                existing.status().equals(payload.status())) {
            return;
        }
        applyChangedSnapshot(accountId, recordId, existing, payload);
    }

    private void applyChangedSnapshot(
            UUID accountId,
            UUID recordId,
            LedgerActivityRecord existing,
            LedgerActivityPayload payload) {
        if (payload.quantity() == null || payload.quantity().compareTo(BigDecimal.ZERO) < 0 ||
                !List.of("ACTIVE", "VOIDED").contains(payload.status())) {
            throw new InvalidLedgerOperationException();
        }
        String changeType = "VOIDED".equals(payload.status())
                ? "VOIDED"
                : "VOIDED".equals(existing.status())
                        ? "RESTORED"
                        : "EDITED";
        repository.updateRecord(recordId, accountId, payload.quantity(), payload.status());
        repository.insertModification(
                recordId,
                accountId,
                changeType,
                existing.quantity(),
                payload.quantity(),
                existing.status(),
                payload.status(),
                Instant.now(),
                accountId);
    }

    private void validateCreatePayload(LedgerActivityPayload payload) {
        if (payload.quantity() == null ||
                payload.quantity().compareTo(BigDecimal.ZERO) < 0 ||
                payload.unit() == null || payload.unit().isBlank() ||
                payload.localActivityDate() == null ||
                payload.occurrenceInstant() == null ||
                payload.recordedInstant() == null ||
                payload.sourceTimeZone() == null || payload.sourceTimeZone().isBlank()) {
            throw new InvalidLedgerOperationException();
        }
        if (!"ACTIVE".equals(payload.status())) {
            throw new InvalidLedgerOperationException();
        }
    }

    private static void validateHabitPayload(
            LedgerHabitMeasurement habit,
            LedgerActivityPayload payload) {
        if (habit == null || payload.quantity() == null ||
                payload.quantity().compareTo(BigDecimal.ZERO) < 0 ||
                payload.unit() == null || payload.unit().isBlank() ||
                !habit.unit().trim().equals(payload.unit().trim())) {
            throw new InvalidLedgerOperationException();
        }
        if ("BOOLEAN".equals(habit.measurementType()) &&
                payload.quantity().compareTo(BigDecimal.ONE) != 0) {
            throw new InvalidLedgerOperationException();
        }
        if ("COUNT".equals(habit.measurementType()) &&
                payload.quantity().stripTrailingZeros().scale() > 0) {
            throw new InvalidLedgerOperationException();
        }
    }

    static String payloadHash(LedgerOperationRequest request) {
        StringBuilder canonical = new StringBuilder();
        append(canonical, request.operationId());
        append(canonical, request.recordId());
        append(canonical, request.operationType() == null ? null : request.operationType().name());
        append(canonical, request.createdAt() == null ? null : request.createdAt().toString());
        append(canonical, request.acknowledged() == null ? null : request.acknowledged().toString());
        append(canonical, request.expectedVersion() == null ? null : request.expectedVersion().toString());
        append(canonical, request.conflictId());
        LedgerActivityPayload payload = request.payload();
        if (payload == null) {
            append(canonical, null);
        } else {
            append(canonical, payload.id());
            append(canonical, payload.accountId());
            append(canonical, payload.habitId());
            append(canonical, payload.localActivityDate() == null ? null : payload.localActivityDate().toString());
            append(canonical, payload.occurrenceInstant() == null ? null : payload.occurrenceInstant().toString());
            append(canonical, payload.recordedInstant() == null ? null : payload.recordedInstant().toString());
            append(canonical, payload.sourceTimeZone());
            append(canonical, canonicalDecimal(payload.quantity()));
            append(canonical, payload.unit());
            append(canonical, payload.source());
            append(canonical, payload.verificationStatus());
            append(canonical, payload.status());
            LedgerModificationPayload[] history = payload.modificationHistory();
            append(canonical, history == null ? null : Integer.toString(history.length));
            if (history != null) {
                for (LedgerModificationPayload modification : history) {
                    if (modification == null) {
                        append(canonical, null);
                        continue;
                    }
                    append(canonical, modification.changeType());
                    append(canonical, canonicalDecimal(modification.previousValue()));
                    append(canonical, canonicalDecimal(modification.resultingValue()));
                    append(canonical, modification.changeInstant() == null
                            ? null
                            : modification.changeInstant().toString());
                    append(canonical, modification.actor());
                    append(canonical, modification.previousStatus());
                    append(canonical, modification.resultingStatus());
                }
            }
            append(canonical, payload.version() == null ? null : payload.version().toString());
        }
        return sha256(canonical.toString());
    }

    private static String canonicalDecimal(BigDecimal value) {
        return value == null ? null : value.stripTrailingZeros().toPlainString();
    }

    private static void append(StringBuilder target, String value) {
        if (value == null) {
            target.append("-1:");
        } else {
            target.append(value.length()).append(':').append(value);
        }
    }

    private static LedgerOperationResponse response(UUID operationId, UUID recordId, String outcome) {
        return new LedgerOperationResponse(
                operationId.toString(),
                recordId.toString(),
                outcome,
                null,
                null);
    }

    private static String requireUuid(String value) {
        if (value == null || value.isBlank()) {
            throw new InvalidLedgerOperationException();
        }
        return value;
    }

    private static String sha256(String value) {
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            return HexFormat.of().formatHex(digest.digest(value.getBytes(StandardCharsets.UTF_8)));
        } catch (NoSuchAlgorithmException exception) {
            throw new IllegalStateException("SHA-256 is unavailable", exception);
        }
    }
}
