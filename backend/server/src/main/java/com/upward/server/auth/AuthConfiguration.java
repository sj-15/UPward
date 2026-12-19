package com.upward.server.auth;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

import java.time.Clock;

@Configuration
class AuthConfiguration {
    @Bean
    Clock authClock() {
        return Clock.systemUTC();
    }

    @Bean
    SignInRateLimiter signInRateLimiter(
            Clock authClock,
            @Value("${auth.google.rate-limit.max-requests:5}") int maxRequests,
            @Value("${auth.google.rate-limit.window-seconds:60}") long windowSeconds) {
        return new SignInRateLimiter(authClock, maxRequests, windowSeconds);
    }
}
