package com.upward.server.auth;

import com.google.api.client.googleapis.auth.oauth2.GoogleIdToken;
import com.google.api.client.googleapis.auth.oauth2.GoogleIdTokenVerifier;
import com.google.api.client.googleapis.javanet.GoogleNetHttpTransport;
import com.google.api.client.json.gson.GsonFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import java.io.IOException;
import java.security.GeneralSecurityException;
import java.util.List;
import java.util.Optional;

@Component
class GoogleIdTokenIdentityVerifier implements GoogleIdentityVerifier {
    private final GoogleIdTokenVerifier verifier;

    GoogleIdTokenIdentityVerifier(@Value("${auth.google.client-id:}") String clientId) {
        if (clientId == null || clientId.isBlank()) {
            verifier = null;
            return;
        }
        try {
            verifier = new GoogleIdTokenVerifier.Builder(
                    GoogleNetHttpTransport.newTrustedTransport(),
                    GsonFactory.getDefaultInstance())
                    .setAudience(List.of(clientId))
                    .build();
        } catch (GeneralSecurityException | IOException exception) {
            throw new IllegalStateException("Unable to initialize Google token verification", exception);
        }
    }

    @Override
    public Optional<String> verify(String idToken) {
        if (verifier == null || idToken == null || idToken.isBlank()) {
            return Optional.empty();
        }
        try {
            GoogleIdToken verifiedToken = verifier.verify(idToken);
            if (verifiedToken == null || verifiedToken.getPayload().getSubject() == null
                    || verifiedToken.getPayload().getSubject().isBlank()) {
                return Optional.empty();
            }
            return Optional.of(verifiedToken.getPayload().getSubject());
        } catch (IllegalArgumentException exception) {
            return Optional.empty();
        } catch (GeneralSecurityException | IOException exception) {
            throw new GoogleVerificationUnavailableException(exception);
        }
    }
}
