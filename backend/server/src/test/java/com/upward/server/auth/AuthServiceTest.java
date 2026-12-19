package com.upward.server.auth;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.Optional;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class AuthServiceTest {
    private static final Instant NOW = Instant.parse("2026-06-15T12:00:00Z");
    private static final UUID ACCOUNT_ID = UUID.fromString("6d3bf790-95d8-47d2-8d81-5ab1dd7dad77");

    @Mock
    private AuthRepository repository;

    @Mock
    private GoogleIdentityVerifier googleIdentityVerifier;

    private AuthService authService;

    @BeforeEach
    void setUp() {
        authService = new AuthService(
                repository,
                googleIdentityVerifier,
                Clock.fixed(NOW, ZoneOffset.UTC));
    }

    @Test
    void underageRequestIsRejectedBeforeGoogleVerificationOrDatabaseAccess() {
        GoogleSignInRequest request = new GoogleSignInRequest("untrusted-token", LocalDate.of(2008, 6, 16));

        assertThrows(UnderageSignInException.class, () -> authService.signIn(request));

        verifyNoInteractions(googleIdentityVerifier, repository);
    }

    @Test
    void eligibleRequestVerifiesGoogleAndStoresOnlySessionHash() throws Exception {
        when(googleIdentityVerifier.verify("verified-token")).thenReturn(Optional.of("google-subject"));
        when(repository.createAccountAndSession(
                org.mockito.ArgumentMatchers.eq("google-subject"),
                any(byte[].class),
                any(Instant.class))).thenReturn(ACCOUNT_ID);
        GoogleSignInRequest request = new GoogleSignInRequest("verified-token", LocalDate.of(2008, 6, 15));

        AuthSessionResponse response = authService.signIn(request);

        assertEquals(ACCOUNT_ID, response.user().id());
        assertEquals(NOW.plusSeconds(30L * 24 * 60 * 60), response.expiresAt());
        ArgumentCaptor<String> googleSubject = ArgumentCaptor.forClass(String.class);
        ArgumentCaptor<byte[]> tokenHash = ArgumentCaptor.forClass(byte[].class);
        ArgumentCaptor<Instant> expiry = ArgumentCaptor.forClass(Instant.class);
        verify(repository).createAccountAndSession(
                googleSubject.capture(),
                tokenHash.capture(),
                expiry.capture());
        assertEquals("google-subject", googleSubject.getValue());
        assertEquals(response.expiresAt(), expiry.getValue());
        verify(googleIdentityVerifier).verify("verified-token");
        assertEquals(32, tokenHash.getValue().length);
        assertArrayEquals(
                MessageDigest.getInstance("SHA-256").digest(response.token().getBytes(StandardCharsets.UTF_8)),
                tokenHash.getValue());
    }

    @Test
    void signOutRevokesHashedTokenAndRevokedTokenCannotAuthenticate() {
        String sessionToken = "issued-session-token";
        authService.signOut(sessionToken);

        ArgumentCaptor<byte[]> tokenHash = ArgumentCaptor.forClass(byte[].class);
        verify(repository).revokeSession(tokenHash.capture());
        when(repository.findActiveSession(any(byte[].class), any(Instant.class))).thenReturn(Optional.empty());

        assertThrows(InvalidSessionException.class, () -> authService.authenticate(sessionToken));
        ArgumentCaptor<byte[]> authenticationHash = ArgumentCaptor.forClass(byte[].class);
        verify(repository).findActiveSession(authenticationHash.capture(), org.mockito.ArgumentMatchers.eq(NOW));
        org.junit.jupiter.api.Assertions.assertArrayEquals(tokenHash.getValue(), authenticationHash.getValue());
    }

    @Test
    void invalidGoogleTokenDoesNotCreateAnAccountOrSession() {
        when(googleIdentityVerifier.verify(anyString())).thenReturn(Optional.empty());

        assertThrows(
                InvalidGoogleTokenException.class,
                () -> authService.signIn(new GoogleSignInRequest("invalid", LocalDate.of(1990, 1, 1))));

        verify(repository, never()).createAccountAndSession(
                anyString(),
                any(byte[].class),
                any(Instant.class));
    }

    @Test
    void leapDayBirthdayMatchesServerAgeBoundaryOnFebruaryTwentyEighth() {
        AuthService leapDayService = new AuthService(
                repository,
                googleIdentityVerifier,
                Clock.fixed(Instant.parse("2026-02-28T12:00:00Z"), ZoneOffset.UTC));
        when(googleIdentityVerifier.verify("verified-token")).thenReturn(Optional.of("leap-day-subject"));
        when(repository.createAccountAndSession(
                org.mockito.ArgumentMatchers.eq("leap-day-subject"),
                any(byte[].class),
                any(Instant.class))).thenReturn(ACCOUNT_ID);

        AuthSessionResponse response = leapDayService.signIn(
                new GoogleSignInRequest("verified-token", LocalDate.of(2008, 2, 29)));

        assertEquals(ACCOUNT_ID, response.user().id());
        verify(googleIdentityVerifier).verify("verified-token");
    }

    @Test
    void dateAfterLeapDayAgeBoundaryIsRejected() {
        AuthService leapDayService = new AuthService(
                repository,
                googleIdentityVerifier,
                Clock.fixed(Instant.parse("2026-02-28T12:00:00Z"), ZoneOffset.UTC));

        assertThrows(
                UnderageSignInException.class,
                () -> leapDayService.signIn(
                        new GoogleSignInRequest("untrusted-token", LocalDate.of(2008, 3, 1))));

        verifyNoInteractions(googleIdentityVerifier, repository);
    }
}
