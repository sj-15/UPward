package com.upward.server.auth;

import java.time.Instant;
import java.time.LocalDate;
import java.util.UUID;

record GoogleSignInRequest(String idToken, LocalDate birthDate) {
}

record AuthSessionResponse(String token, Instant expiresAt, AuthenticatedUser user) {
}

record AuthenticatedUser(UUID id) {
}
