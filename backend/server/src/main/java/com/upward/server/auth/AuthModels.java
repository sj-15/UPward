package com.upward.server.auth;

import java.time.Instant;
import java.time.LocalDate;

record GoogleSignInRequest(String idToken, LocalDate birthDate) {
}

record AuthSessionResponse(String token, Instant expiresAt, AuthenticatedUser user) {
}
