package com.upward.server.ledger;

import com.upward.server.auth.AuthService;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.bind.annotation.RestControllerAdvice;

import java.util.Map;
import java.util.List;
import java.util.UUID;

@RestController
@RequestMapping("/api/ledger")
class LedgerController {
    private static final int DEFAULT_PAGE_SIZE = 100;
    private static final int MAX_PAGE_SIZE = 500;

    private final AuthService authService;
    private final LedgerService ledgerService;

    LedgerController(AuthService authService, LedgerService ledgerService) {
        this.authService = authService;
        this.ledgerService = ledgerService;
    }

    @PostMapping("/operations/{operationId}")
    LedgerOperationResponse apply(
            @RequestHeader(value = "Authorization", required = false) String authorization,
            @PathVariable("operationId") UUID operationId,
            @RequestBody LedgerOperationRequest request) {
        UUID accountId = authService.authenticateAuthorization(authorization).id();
        LedgerOperationResponse response = ledgerService.apply(accountId, operationId, request);
        if ("CONFLICT".equals(response.outcome())) {
            throw new LedgerConflictResponseException(response);
        }
        return response;
    }

    @GetMapping("/conflicts")
    List<LedgerConflictPayload> conflicts(
            @RequestHeader(value = "Authorization", required = false) String authorization) {
        UUID accountId = authService.authenticateAuthorization(authorization).id();
        return ledgerService.conflicts(accountId);
    }

    @GetMapping("/changes")
    LedgerPullResponse changes(
            @RequestHeader(value = "Authorization", required = false) String authorization,
            @RequestParam(value = "cursor", defaultValue = "0") long cursor,
            @RequestParam(value = "limit", defaultValue = "100") int limit) {
        UUID accountId = authService.authenticateAuthorization(authorization).id();
        if (cursor < 0 || limit < 1 || limit > MAX_PAGE_SIZE) {
            throw new InvalidLedgerOperationException();
        }
        return ledgerService.changes(
                accountId,
                cursor,
                Math.min(limit, MAX_PAGE_SIZE));
    }
}

@RestControllerAdvice
class LedgerExceptionHandler {
    @ExceptionHandler(LedgerConflictResponseException.class)
    ResponseEntity<LedgerOperationResponse> conflict(LedgerConflictResponseException exception) {
        return ResponseEntity.status(HttpStatus.CONFLICT).body(exception.response());
    }

    @ExceptionHandler(InvalidLedgerOperationException.class)
    ResponseEntity<Map<String, String>> invalidOperation() {
        return ResponseEntity.badRequest()
                .body(Map.of("error", "invalid_ledger_operation"));
    }

    @ExceptionHandler(ConflictingLedgerOperationException.class)
    ResponseEntity<Map<String, String>> conflictingOperation() {
        return ResponseEntity.status(HttpStatus.CONFLICT)
                .body(Map.of("error", "conflicting_ledger_operation"));
    }
}

class LedgerConflictResponseException extends RuntimeException {
    private final LedgerOperationResponse response;

    LedgerConflictResponseException(LedgerOperationResponse response) {
        this.response = response;
    }

    LedgerOperationResponse response() {
        return response;
    }
}
