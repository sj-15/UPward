package com.upward.server.auth;

import java.time.Clock;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.OptionalLong;

final class SignInRateLimiter {
    private static final int MAX_TRACKED_CLIENTS = 10_000;

    private final Clock clock;
    private final int maxRequests;
    private final long windowMillis;
    private final Map<String, Bucket> buckets = new LinkedHashMap<>();

    SignInRateLimiter(Clock clock, int maxRequests, long windowSeconds) {
        if (maxRequests < 1 || windowSeconds < 1) {
            throw new IllegalArgumentException("Rate limit and window must be positive");
        }
        this.clock = clock;
        this.maxRequests = maxRequests;
        this.windowMillis = Math.multiplyExact(windowSeconds, 1_000L);
    }

    synchronized OptionalLong retryAfterSeconds(String clientAddress) {
        String key = clientAddress == null || clientAddress.isBlank() ? "unknown" : clientAddress;
        long now = clock.millis();
        Bucket bucket = buckets.get(key);
        if (bucket == null || now - bucket.windowStartedAt >= windowMillis) {
            if (bucket == null && buckets.size() >= MAX_TRACKED_CLIENTS) {
                Iterator<String> oldest = buckets.keySet().iterator();
                oldest.next();
                oldest.remove();
            }
            buckets.put(key, new Bucket(now, 1));
            return OptionalLong.empty();
        }
        if (bucket.requestCount >= maxRequests) {
            long remainingMillis = windowMillis - (now - bucket.windowStartedAt);
            long remainingSeconds = remainingMillis / 1_000;
            if (remainingMillis % 1_000 != 0) {
                remainingSeconds++;
            }
            return OptionalLong.of(Math.max(1, remainingSeconds));
        }
        bucket.requestCount++;
        return OptionalLong.empty();
    }

    private static final class Bucket {
        private final long windowStartedAt;
        private int requestCount;

        private Bucket(long windowStartedAt, int requestCount) {
            this.windowStartedAt = windowStartedAt;
            this.requestCount = requestCount;
        }
    }
}
