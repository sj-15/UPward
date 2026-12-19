package com.upward.server.onboarding;

import org.springframework.stereotype.Component;

import java.math.BigDecimal;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;

@Component
class FirstHabitCatalog {
    private static final List<HabitSuggestion> SUGGESTIONS = List.of(
            new HabitSuggestion(
                    "career.solve_problem",
                    1,
                    "career",
                    "Solve a problem",
                    "Practice a problem-solving skill.",
                    HabitBehaviourType.POSITIVE,
                    HabitMeasurementType.COUNT,
                    "problems",
                    BigDecimal.ONE,
                    HabitTargetOperator.AT_LEAST,
                    HabitScheduleKind.DAILY,
                    1),
            new HabitSuggestion(
                    "health.gym",
                    1,
                    "health",
                    "Gym",
                    "Make time for a gym session.",
                    HabitBehaviourType.POSITIVE,
                    HabitMeasurementType.BOOLEAN,
                    "sessions",
                    BigDecimal.valueOf(4),
                    HabitTargetOperator.AT_LEAST,
                    HabitScheduleKind.TIMES_PER_WEEK,
                    4),
            new HabitSuggestion(
                    "knowledge.read",
                    1,
                    "knowledge",
                    "Read",
                    "Read a little each day.",
                    HabitBehaviourType.POSITIVE,
                    HabitMeasurementType.QUANTITY,
                    "pages",
                    BigDecimal.TEN,
                    HabitTargetOperator.AT_LEAST,
                    HabitScheduleKind.DAILY,
                    1));

    List<HabitSuggestion> forDomains(Set<String> domainKeys) {
        return SUGGESTIONS.stream()
                .filter(suggestion -> domainKeys.contains(suggestion.domainKey()))
                .toList();
    }

    Optional<HabitSuggestion> find(String templateKey) {
        return SUGGESTIONS.stream()
                .filter(suggestion -> suggestion.templateKey().equals(templateKey))
                .findFirst();
    }
}
