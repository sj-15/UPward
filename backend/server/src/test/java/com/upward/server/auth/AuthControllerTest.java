package com.upward.server.auth;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.Optional;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

class AuthControllerTest {
    private final AuthRepository repository = mock(AuthRepository.class);
    private final GoogleIdentityVerifier googleIdentityVerifier = mock(GoogleIdentityVerifier.class);
    private MockMvc mockMvc;

    @BeforeEach
    void setUp() {
        AuthService authService = new AuthService(
                repository,
                googleIdentityVerifier,
                Clock.fixed(Instant.parse("2026-06-15T12:00:00Z"), ZoneOffset.UTC));
        mockMvc = MockMvcBuilders
                .standaloneSetup(new AuthController(authService))
                .setControllerAdvice(new AuthExceptionHandler())
                .build();
    }

    @Test
    void underageRequestReturnsForbiddenWithoutEchoingOrPersistingBirthDate() throws Exception {
        mockMvc.perform(post("/api/auth/google")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {"idToken":"unverified","birthDate":"2008-06-16"}
                                """))
                .andExpect(status().isForbidden())
                .andExpect(content().json("{\"error\":\"age_restriction\"}"))
                .andExpect(content().string(org.hamcrest.Matchers.not(
                        org.hamcrest.Matchers.containsString("2008-06-16"))));

        verifyNoInteractions(repository, googleIdentityVerifier);
    }

    @Test
    void signOutThenReplayAgainstProtectedEndpointIsUnauthorized() throws Exception {
        when(repository.findActiveSession(any(byte[].class), any(Instant.class)))
                .thenReturn(Optional.empty());

        mockMvc.perform(post("/api/auth/signout")
                        .header("Authorization", "Bearer replayed-session-token"))
                .andExpect(status().isNoContent());

        mockMvc.perform(get("/api/auth/me")
                        .header("Authorization", "Bearer replayed-session-token"))
                .andExpect(status().isUnauthorized());

        verify(repository).revokeSession(any(byte[].class));
    }

    @Test
    void googleSignInIsRateLimitedByClientAddress() throws Exception {
        AuthService authService = new AuthService(
                repository,
                googleIdentityVerifier,
                Clock.fixed(Instant.parse("2026-06-15T12:00:00Z"), ZoneOffset.UTC));
        MockMvc limitedMvc = MockMvcBuilders
                .standaloneSetup(new AuthController(authService))
                .addFilters(new GoogleSignInRateLimitFilter(
                        new SignInRateLimiter(Clock.systemUTC(), 1, 60)))
                .setControllerAdvice(new AuthExceptionHandler())
                .build();

        limitedMvc.perform(post("/api/auth/google")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{"))
                .andExpect(status().isBadRequest());

        limitedMvc.perform(post("/api/auth/google")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {"idToken":"unverified","birthDate":"2008-06-15"}
                                """))
                .andExpect(status().isTooManyRequests())
                .andExpect(content().json("{\"error\":\"rate_limit_exceeded\"}"))
                .andExpect(org.springframework.test.web.servlet.result.MockMvcResultMatchers
                        .header().exists("Retry-After"));

        verifyNoInteractions(repository, googleIdentityVerifier);
    }
}
