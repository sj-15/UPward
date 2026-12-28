package com.upward.server.ledger;

import com.upward.server.auth.AuthService;
import com.upward.server.auth.AuthenticatedUser;
import org.junit.jupiter.api.Test;
import org.springframework.test.web.servlet.MockMvc;

import java.util.List;
import java.util.UUID;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;
import static org.springframework.test.web.servlet.setup.MockMvcBuilders.standaloneSetup;

class LedgerControllerTest {
    private final AuthService authService = mock(AuthService.class);
    private final LedgerService ledgerService = mock(LedgerService.class);
    private final MockMvc mockMvc = standaloneSetup(
            new LedgerController(authService, ledgerService))
            .setControllerAdvice(new LedgerExceptionHandler())
            .build();
    private final UUID accountId = UUID.randomUUID();

    @Test
    void operationEndpointBindsTheOperationPathVariable() throws Exception {
        UUID operationId = UUID.randomUUID();
        UUID recordId = UUID.randomUUID();
        when(authService.authenticateAuthorization("Bearer session"))
                .thenReturn(new AuthenticatedUser(accountId));
        when(ledgerService.apply(eq(accountId), eq(operationId), any()))
                .thenReturn(new LedgerOperationResponse(
                        operationId.toString(),
                        recordId.toString(),
                        "ACKNOWLEDGED",
                        null,
                        null));

        mockMvc.perform(post("/api/ledger/operations/{operationId}", operationId)
                        .header("Authorization", "Bearer session")
                        .contentType("application/json")
                        .content("{}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.outcome").value("ACKNOWLEDGED"));

        verify(ledgerService).apply(eq(accountId), eq(operationId), any());
    }

    @Test
    void changesEndpointBindsCursorAndLimitQueryParameters() throws Exception {
        when(authService.authenticateAuthorization("Bearer session"))
                .thenReturn(new AuthenticatedUser(accountId));
        when(ledgerService.changes(accountId, 17, 25))
                .thenReturn(new LedgerPullResponse(17, 17, false, List.of()));

        mockMvc.perform(get("/api/ledger/changes")
                        .header("Authorization", "Bearer session")
                        .param("cursor", "17")
                        .param("limit", "25"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.cursor").value(17))
                .andExpect(jsonPath("$.changes").isEmpty());

        verify(ledgerService).changes(accountId, 17, 25);
    }

    @Test
    void staleOperationUsesConflictStatusAndReturnsTheServerVersion() throws Exception {
        UUID operationId = UUID.randomUUID();
        UUID recordId = UUID.randomUUID();
        when(authService.authenticateAuthorization("Bearer session"))
                .thenReturn(new AuthenticatedUser(accountId));
        when(ledgerService.apply(eq(accountId), eq(operationId), any()))
                .thenReturn(new LedgerOperationResponse(
                        operationId.toString(),
                        recordId.toString(),
                        "CONFLICT",
                        "conflict-1",
                        null));

        mockMvc.perform(post("/api/ledger/operations/{operationId}", operationId)
                        .header("Authorization", "Bearer session")
                        .contentType("application/json")
                        .content("{}"))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.outcome").value("CONFLICT"))
                .andExpect(jsonPath("$.conflictId").value("conflict-1"));
    }

    @Test
    void conflictsEndpointUsesTheAuthenticatedAccount() throws Exception {
        when(authService.authenticateAuthorization("Bearer session"))
                .thenReturn(new AuthenticatedUser(accountId));
        when(ledgerService.conflicts(accountId)).thenReturn(List.of());

        mockMvc.perform(get("/api/ledger/conflicts")
                        .header("Authorization", "Bearer session"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$").isEmpty());

        verify(ledgerService).conflicts(accountId);
    }
}
