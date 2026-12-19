package com.upward.server.auth;

class GoogleVerificationUnavailableException extends RuntimeException {
    GoogleVerificationUnavailableException(Throwable cause) {
        super("Google token verification is temporarily unavailable", cause);
    }
}
