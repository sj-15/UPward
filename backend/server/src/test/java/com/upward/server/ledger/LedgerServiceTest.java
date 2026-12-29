package com.upward.server.ledger;

import org.junit.jupiter.api.Test;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoMoreInteractions;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

class LedgerServiceTest {
    private final LedgerRepository repository = mock(LedgerRepository.class);
    private final LedgerService service = new LedgerService(repository);

    @Test
    void repeatedOperationIsAcknowledgedWithoutReapplying() {
        UUID accountId = UUID.randomUUID();
        UUID operationId = UUID.randomUUID();
        UUID recordId = UUID.randomUUID();
        LedgerOperationRequest request = createRequest(accountId, operationId, recordId, "CREATE");
        LedgerExistingOperation existing = new LedgerExistingOperation(
                operationId,
                payloadHashForTest(request));

        when(repository.findOperation(accountId, operationId)).thenReturn(existing);

        LedgerOperationResponse response = service.apply(accountId, operationId, request);

        assertEquals("ALREADY_ACKNOWLEDGED", response.outcome());
        verify(repository).findOperation(accountId, operationId);
        verifyNoMoreInteractions(repository);
    }

    @Test
    void accountPayloadMismatchIsRejected() {
        UUID accountId = UUID.randomUUID();
        UUID operationId = UUID.randomUUID();
        UUID recordId = UUID.randomUUID();
        LedgerOperationRequest request = createRequest(UUID.randomUUID(), operationId, recordId, "CREATE");

        assertThrows(
                InvalidLedgerOperationException.class,
                () -> service.apply(accountId, operationId, request));
        verifyNoInteractions(repository);
    }

    @Test
    void futureLocalDateIsRejected() {
        UUID accountId = UUID.randomUUID();
        UUID operationId = UUID.randomUUID();
        UUID recordId = UUID.randomUUID();
        LedgerOperationRequest request = createRequest(
                accountId,
                operationId,
                recordId,
                "CREATE",
                LocalDate.now().plusDays(1));

        assertThrows(
                InvalidLedgerOperationException.class,
                () -> service.apply(accountId, operationId, request));
        verify(repository, org.mockito.Mockito.never()).insertRecord(
                any(), any(), any(), any());
    }

    @Test
    void activityDateMustMatchOccurrenceInstantInSourceTimeZone() {
        UUID accountId = UUID.randomUUID();
        UUID operationId = UUID.randomUUID();
        UUID recordId = UUID.randomUUID();
        LedgerOperationRequest request = createRequest(
                accountId,
                operationId,
                recordId,
                "CREATE",
                LocalDate.of(2026, 12, 20),
                true);

        assertThrows(
                InvalidLedgerOperationException.class,
                () -> service.apply(accountId, operationId, request));
        verify(repository, org.mockito.Mockito.never()).insertRecord(
                any(), any(), any(), any());
    }

    @Test
    void canonicalPayloadHashIncludesOccurrenceRecordingZoneAndHistory() {
        UUID accountId = UUID.randomUUID();
        UUID operationId = UUID.randomUUID();
        UUID recordId = UUID.randomUUID();
        LedgerOperationRequest original = createRequest(accountId, operationId, recordId, "CREATE");
        LedgerActivityPayload originalPayload = original.payload();
        LedgerActivityPayload changedPayload = new LedgerActivityPayload(
                originalPayload.id(),
                originalPayload.accountId(),
                originalPayload.habitId(),
                originalPayload.localActivityDate(),
                originalPayload.occurrenceInstant().plusSeconds(1),
                originalPayload.recordedInstant().plusSeconds(2),
                "Asia/Kolkata",
                originalPayload.quantity(),
                originalPayload.unit(),
                originalPayload.source(),
                originalPayload.verificationStatus(),
                originalPayload.status(),
                new LedgerModificationPayload[] {
                        new LedgerModificationPayload(
                                "CREATED",
                                null,
                                BigDecimal.ONE,
                                originalPayload.recordedInstant(),
                                accountId.toString(),
                                null,
                                "ACTIVE")
                },
                1L);
        LedgerOperationRequest changed = new LedgerOperationRequest(
                original.operationId(),
                original.recordId(),
                original.operationType(),
                changedPayload,
                original.createdAt(),
                original.acknowledged(),
                original.expectedVersion(),
                original.conflictId());

        org.junit.jupiter.api.Assertions.assertNotEquals(
                LedgerService.payloadHash(original),
                LedgerService.payloadHash(changed));
    }

    @Test
    void pullUsesTheAuthenticatedAccountCursorAndRequestedPageSize() {
        UUID accountId = UUID.randomUUID();
        LedgerPullResponse expected = new LedgerPullResponse(3, 5, false, java.util.List.of());
        when(repository.changes(accountId, 3, 20)).thenReturn(expected);

        assertEquals(expected, service.changes(accountId, 3, 20));
        verify(repository).changes(accountId, 3, 20);
    }

    @Test
    void pullRejectsNegativeCursorAndExcessivePageSize() {
        assertThrows(
                InvalidLedgerOperationException.class,
                () -> service.changes(UUID.randomUUID(), -1, 100));
        assertThrows(
                InvalidLedgerOperationException.class,
                () -> service.changes(UUID.randomUUID(), 0, 501));
        verifyNoInteractions(repository);
    }

    private static LedgerOperationRequest createRequest(
            UUID accountId,
            UUID operationId,
            UUID recordId,
            String operationType) {
        return createRequest(accountId, operationId, recordId, operationType, LocalDate.now());
    }

    private static LedgerOperationRequest createRequest(
            UUID accountId,
            UUID operationId,
            UUID recordId,
            String operationType,
            LocalDate activityDate) {
        return createRequest(accountId, operationId, recordId, operationType, activityDate, false);
    }

    private static LedgerOperationRequest createRequest(
            UUID accountId,
            UUID operationId,
            UUID recordId,
            String operationType,
            LocalDate activityDate,
            boolean mismatchedActivityDate) {
        LedgerActivityPayload payload = new LedgerActivityPayload(
                recordId.toString(),
                accountId.toString(),
                UUID.randomUUID().toString(),
                mismatchedActivityDate ? activityDate.plusDays(1) : activityDate,
                activityDate.atStartOfDay().toInstant(ZoneOffset.UTC),
                activityDate.atStartOfDay().plusMinutes(1).toInstant(ZoneOffset.UTC),
                "UTC",
                BigDecimal.ONE,
                "problems",
                "MANUAL",
                "USER_REPORTED",
                "ACTIVE",
                new LedgerModificationPayload[0],
                null);
        return new LedgerOperationRequest(
                operationId.toString(),
                recordId.toString(),
                LedgerOperationType.valueOf(operationType),
                payload,
                activityDate.atStartOfDay().plusMinutes(1).toInstant(ZoneOffset.UTC),
                false,
                null,
                null);
    }

    private static String payloadHashForTest(LedgerOperationRequest request) {
        return LedgerService.payloadHash(request);
    }
}
