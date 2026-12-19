package com.upward.server.onboarding;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;

enum HabitBehaviourType {
    POSITIVE,
    REDUCTION,
    ABSTINENCE
}

enum HabitMeasurementType {
    BOOLEAN,
    COUNT,
    DURATION,
    QUANTITY,
    CURRENCY,
    PERCENTAGE,
    FREQUENCY,
    MILESTONE,
    RATING
}

enum HabitTargetOperator {
    AT_LEAST,
    AT_MOST
}

enum HabitScheduleKind {
    DAILY,
    TIMES_PER_WEEK
}

record HabitSuggestion(
        String templateKey,
        int templateVersion,
        String domainKey,
        String name,
        String description,
        HabitBehaviourType behaviourType,
        HabitMeasurementType measurementType,
        String unit,
        BigDecimal target,
        HabitTargetOperator targetOperator,
        HabitScheduleKind scheduleKind,
        int frequencyCount) {
}

record CreateFirstHabitRequest(
        String templateKey,
        String domainKey,
        String name,
        String description,
        HabitBehaviourType behaviourType,
        HabitMeasurementType measurementType,
        String unit,
        BigDecimal target,
        HabitTargetOperator targetOperator,
        HabitScheduleKind scheduleKind,
        Integer frequencyCount) {
}

record FirstHabitResponse(
        UUID id,
        String domainKey,
        String name,
        String description,
        HabitBehaviourType behaviourType,
        HabitMeasurementType measurementType,
        String unit,
        BigDecimal target,
        HabitTargetOperator targetOperator,
        HabitScheduleKind scheduleKind,
        int frequencyCount,
        String sourceTemplateKey,
        Integer sourceTemplateVersion,
        Instant createdAt) {
}
