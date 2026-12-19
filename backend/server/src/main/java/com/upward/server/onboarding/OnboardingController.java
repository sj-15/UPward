package com.upward.server.onboarding;

import com.upward.server.auth.AuthService;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.bind.annotation.RestControllerAdvice;

import java.util.Map;

@RestController
@RequestMapping("/api/onboarding")
class OnboardingController {
    private final AuthService authService;
    private final OnboardingService onboardingService;

    OnboardingController(AuthService authService, OnboardingService onboardingService) {
        this.authService = authService;
        this.onboardingService = onboardingService;
    }

    @GetMapping
    OnboardingState get(@RequestHeader(value = "Authorization", required = false) String authorization) {
        return onboardingService.get(authService.authenticateAuthorization(authorization).id());
    }

    @PutMapping
    OnboardingState save(
            @RequestHeader(value = "Authorization", required = false) String authorization,
            @RequestBody OnboardingState request) {
        return onboardingService.save(authService.authenticateAuthorization(authorization).id(), request);
    }
}

@RestControllerAdvice
class OnboardingExceptionHandler {
    @ExceptionHandler(InvalidOnboardingStateException.class)
    ResponseEntity<Map<String, String>> invalidState() {
        return ResponseEntity.status(HttpStatus.BAD_REQUEST).body(Map.of("error", "invalid_onboarding_state"));
    }
}
