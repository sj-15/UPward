package com.upward.server.auth;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

import java.time.Clock;

@Configuration
class AuthConfiguration {
    @Bean
    Clock authClock() {
        return Clock.systemUTC();
    }
}
