package com.upward.server.onboarding;

import com.upward.server.auth.AuthService;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.bind.annotation.RestControllerAdvice;

import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/onboarding")
class FirstHabitController {
    private final AuthService authService;
    private final FirstHabitService firstHabitService;

    FirstHabitController(AuthService authService, FirstHabitService firstHabitService) {
        this.authService = authService;
        this.firstHabitService = firstHabitService;
    }

    @GetMapping("/first-habit-suggestions")
    List<HabitSuggestion> suggestions(
            @RequestHeader(value = "Authorization", required = false) String authorization) {
        return firstHabitService.suggestions(authService.authenticateAuthorization(authorization).id());
    }

    @GetMapping("/first-habits")
    List<FirstHabitResponse> habits(
            @RequestHeader(value = "Authorization", required = false) String authorization) {
        return firstHabitService.findAll(authService.authenticateAuthorization(authorization).id());
    }

    @PostMapping("/first-habits")
    FirstHabitResponse create(
            @RequestHeader(value = "Authorization", required = false) String authorization,
            @RequestBody CreateFirstHabitRequest request) {
        return firstHabitService.create(authService.authenticateAuthorization(authorization).id(), request);
    }
}

@RestControllerAdvice
class FirstHabitExceptionHandler {
    @ExceptionHandler(InvalidFirstHabitException.class)
    ResponseEntity<Map<String, String>> invalidHabit() {
        return ResponseEntity.status(HttpStatus.BAD_REQUEST).body(Map.of("error", "invalid_first_habit"));
    }
}
