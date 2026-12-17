package com.upward.server.auth;

import java.util.Optional;

interface GoogleIdentityVerifier {
    Optional<String> verify(String idToken);
}
