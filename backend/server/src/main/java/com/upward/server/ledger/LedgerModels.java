package com.upward.server.ledger;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.UUID;

enum LedgerOperationType {
    CREATE,
    EDIT,
    VOID,
    RESOLVE
}

enum LedgerRecordStatus {
    ACTIVE,
    VOIDED
}

record LedgerOperationRequest(
        String operationId,
        String recordId,
        LedgerOperationType operationType,
        LedgerActivityPayload payload,
        Instant createdAt,
        Boolean acknowledged,
        Long expectedVersion,
        String conflictId) {
}

record LedgerActivityPayload(
        String id,
        String accountId,
        String habitId,
        LocalDate localActivityDate,
        Instant occurrenceInstant,
        Instant recordedInstant,
        String sourceTimeZone,
        BigDecimal quantity,
        String unit,
        String source,
        String verificationStatus,
        String status,
        LedgerModificationPayload[] modificationHistory,
        Long version) {
}

record LedgerModificationPayload(
        String changeType,
        BigDecimal previousValue,
        BigDecimal resultingValue,
        Instant changeInstant,
        String actor,
        String previousStatus,
        String resultingStatus) {
}

record LedgerOperationResponse(
        String operationId,
        String recordId,
        String outcome,
        String conflictId,
        LedgerActivityPayload remoteRecord) {
}

record LedgerConflictPayload(
        String conflictId,
        String recordId,
        Long expectedVersion,
        LedgerActivityPayload localRecord,
        LedgerActivityPayload remoteRecord) {
}

record LedgerChange(
        long cursor,
        LedgerActivityPayload record) {
}

record LedgerPullResponse(
        long cursor,
        long nextCursor,
        boolean hasMore,
        java.util.List<LedgerChange> changes) {
}
