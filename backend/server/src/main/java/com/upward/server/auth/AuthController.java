package com.upward.server.auth;

import jakarta.servlet.http.HttpServletRequest;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.bind.annotation.RestControllerAdvice;

import java.util.Map;

@RestController
@RequestMapping("/api/auth")
class AuthController {
    private final AuthService authService;

    AuthController(AuthService authService) {
        this.authService = authService;
    }

    @PostMapping("/google")
    AuthSessionResponse signIn(@RequestBody GoogleSignInRequest request) {
        return authService.signIn(request);
    }

    @GetMapping("/me")
    AuthenticatedUser currentUser(@RequestHeader(value = "Authorization", required = false) String authorization) {
        return authService.authenticate(bearerToken(authorization));
    }

    @PostMapping("/signout")
    ResponseEntity<Void> signOut(
            @RequestHeader(value = "Authorization", required = false) String authorization) {
        authService.signOut(bearerToken(authorization));
        return ResponseEntity.noContent().build();
    }

    private static String bearerToken(String authorization) {
        if (authorization == null || !authorization.regionMatches(true, 0, "Bearer ", 0, 7)) {
            throw new InvalidSessionException();
        }
        String token = authorization.substring(7).trim();
        if (token.isEmpty()) {
            throw new InvalidSessionException();
        }
        return token;
    }
}

@RestControllerAdvice
class AuthExceptionHandler {
    @ExceptionHandler(UnderageSignInException.class)
    ResponseEntity<Map<String, String>> underage() {
        return ResponseEntity.status(HttpStatus.FORBIDDEN)
                .body(Map.of("error", "age_restriction"));
    }

    @ExceptionHandler(InvalidBirthDateException.class)
    ResponseEntity<Map<String, String>> invalidBirthDate() {
        return ResponseEntity.badRequest().body(Map.of("error", "invalid_birth_date"));
    }

    @ExceptionHandler(InvalidGoogleTokenException.class)
    ResponseEntity<Map<String, String>> invalidGoogleToken() {
        return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                .body(Map.of("error", "invalid_google_token"));
    }

    @ExceptionHandler(InvalidSessionException.class)
    ResponseEntity<Void> invalidSession() {
        return ResponseEntity.status(HttpStatus.UNAUTHORIZED).build();
    }

    @ExceptionHandler(GoogleVerificationUnavailableException.class)
    ResponseEntity<Map<String, String>> googleVerificationUnavailable() {
        return ResponseEntity.status(HttpStatus.SERVICE_UNAVAILABLE)
                .body(Map.of("error", "google_verification_unavailable"));
    }

    @ExceptionHandler(HttpMessageNotReadableException.class)
    ResponseEntity<Map<String, String>> invalidRequest() {
        return ResponseEntity.badRequest().body(Map.of("error", "invalid_request"));
    }
}
