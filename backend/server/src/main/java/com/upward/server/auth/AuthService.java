package com.upward.server.auth;

import org.springframework.stereotype.Service;

import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.util.Base64;
import java.util.UUID;

@Service
public class AuthService {
    private static final int TOKEN_BYTES = 32;
    private static final long SESSION_LIFETIME_SECONDS = 30L * 24 * 60 * 60;

    private final AuthRepository repository;
    private final GoogleIdentityVerifier googleIdentityVerifier;
    private final Clock clock;
    private final SecureRandom secureRandom = new SecureRandom();

    AuthService(
            AuthRepository repository,
            GoogleIdentityVerifier googleIdentityVerifier,
            Clock clock) {
        this.repository = repository;
        this.googleIdentityVerifier = googleIdentityVerifier;
        this.clock = clock;
    }

    AuthSessionResponse signIn(GoogleSignInRequest request) {
        if (request == null || request.birthDate() == null) {
            throw new InvalidBirthDateException();
        }
        LocalDate today = LocalDate.now(clock);
        if (request.birthDate().isAfter(today)) {
            throw new InvalidBirthDateException();
        }
        if (request.birthDate().plusYears(18).isAfter(today)) {
            throw new UnderageSignInException();
        }

        String googleSubject = googleIdentityVerifier.verify(request.idToken())
                .orElseThrow(InvalidGoogleTokenException::new);

        byte[] tokenBytes = new byte[TOKEN_BYTES];
        secureRandom.nextBytes(tokenBytes);
        String token = Base64.getUrlEncoder().withoutPadding().encodeToString(tokenBytes);
        Instant expiresAt = Instant.now(clock).plusSeconds(SESSION_LIFETIME_SECONDS);
        UUID accountId = repository.createAccountAndSession(googleSubject, sha256(token), expiresAt);
        return new AuthSessionResponse(token, expiresAt, new AuthenticatedUser(accountId));
    }

    public AuthenticatedUser authenticate(String bearerToken) {
        return repository.findActiveSession(sha256(requireToken(bearerToken)), Instant.now(clock))
                .orElseThrow(InvalidSessionException::new);
    }

    public AuthenticatedUser authenticateAuthorization(String authorization) {
        if (authorization == null || !authorization.regionMatches(true, 0, "Bearer ", 0, 7)) {
            throw new InvalidSessionException();
        }
        return authenticate(authorization.substring(7).trim());
    }

    void signOut(String bearerToken) {
        repository.revokeSession(sha256(requireToken(bearerToken)));
    }

    private static String requireToken(String token) {
        if (token == null || token.isBlank()) {
            throw new InvalidSessionException();
        }
        return token;
    }

    private static byte[] sha256(String value) {
        try {
            return MessageDigest.getInstance("SHA-256").digest(value.getBytes(java.nio.charset.StandardCharsets.UTF_8));
        } catch (NoSuchAlgorithmException exception) {
            throw new IllegalStateException("SHA-256 is unavailable", exception);
        }
    }
}
