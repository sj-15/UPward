package com.upward.server.auth;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertTrue;

class GoogleIdTokenIdentityVerifierTest {
    @Test
    void malformedGoogleTokenIsRejectedWithoutServerError() {
        GoogleIdTokenIdentityVerifier verifier =
                new GoogleIdTokenIdentityVerifier("test-client-id");

        assertTrue(verifier.verify("not-a-jwt").isEmpty());
    }
}
