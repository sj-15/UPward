package com.upward.server.onboarding;

import com.upward.server.onboarding.OnboardingState.DomainSelection;
import com.upward.server.onboarding.OnboardingState.Step;
import com.upward.server.onboarding.OnboardingState.WeekStartDay;
import org.junit.jupiter.api.Test;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

class FirstHabitServiceTest {
    private final FirstHabitRepository habitRepository = mock(FirstHabitRepository.class);
    private final OnboardingService onboardingService = mock(OnboardingService.class);
    private final OnboardingRepository onboardingRepository = mock(OnboardingRepository.class);
    private final FirstHabitCatalog catalog = mock(FirstHabitCatalog.class);
    private final FirstHabitService service = new FirstHabitService(
            habitRepository, onboardingService, onboardingRepository, catalog);
    private final UUID accountId = UUID.randomUUID();

    @Test
    void customDomainWithoutSuggestionsRemainsUsable() {
        String customKey = "custom:123e4567-e89b-12d3-a456-426614174000";
        when(onboardingRepository.selectedDomainKeys(accountId)).thenReturn(Set.of(customKey));
        when(catalog.forDomains(Set.of(customKey))).thenReturn(List.of());

        assertEquals(List.of(), service.suggestions(accountId));
        verify(catalog).forDomains(Set.of(customKey));
    }

    @Test
    void adoptingTemplatePersistsEditedValuesAsAnIndependentCopy() {
        when(onboardingService.get(accountId)).thenReturn(firstHabitState());
        when(onboardingRepository.selectedDomainKeys(accountId)).thenReturn(Set.of("career"));
        when(catalog.find("career.solve_problem")).thenReturn(Optional.of(suggestion()));
        CreateFirstHabitRequest edited = new CreateFirstHabitRequest(
                "career.solve_problem",
                "career",
                "Solve two problems",
                "Practice for an interview",
                HabitBehaviourType.POSITIVE,
                HabitMeasurementType.COUNT,
                "problems",
                BigDecimal.valueOf(2),
                HabitTargetOperator.AT_LEAST,
                HabitScheduleKind.DAILY,
                1);
        FirstHabitResponse saved = new FirstHabitResponse(
                UUID.randomUUID(), "career", edited.name(), edited.description(), edited.behaviourType(),
                edited.measurementType(), edited.unit(), edited.target(), edited.targetOperator(),
                edited.scheduleKind(), edited.frequencyCount(), "career.solve_problem", 1, Instant.now());
        when(habitRepository.create(accountId, edited, "career.solve_problem", 1)).thenReturn(saved);

        FirstHabitResponse result = service.create(accountId, edited);

        assertEquals("Solve two problems", result.name());
        assertEquals("Practice for an interview", result.description());
        assertEquals(BigDecimal.valueOf(2), result.target());
        verify(habitRepository).create(accountId, edited, "career.solve_problem", 1);
    }

    @Test
    void rejectsHabitOutsideSelectedDomains() {
        when(onboardingService.get(accountId)).thenReturn(firstHabitState());
        when(onboardingRepository.selectedDomainKeys(accountId)).thenReturn(Set.of("career"));
        CreateFirstHabitRequest request = new CreateFirstHabitRequest(
                null, "health", "Gym", null, HabitBehaviourType.POSITIVE, HabitMeasurementType.BOOLEAN,
                "sessions", BigDecimal.ONE, HabitTargetOperator.AT_LEAST, HabitScheduleKind.DAILY, 1);

        assertThrows(InvalidFirstHabitException.class, () -> service.create(accountId, request));

        verify(habitRepository, never()).create(accountId, request, null, null);
    }

    @Test
    void rejectsTemplateWhenSubmittedUnderAnotherSelectedDomain() {
        when(onboardingService.get(accountId)).thenReturn(firstHabitState());
        when(onboardingRepository.selectedDomainKeys(accountId)).thenReturn(Set.of("career", "health"));
        when(catalog.find("career.solve_problem")).thenReturn(Optional.of(suggestion()));
        CreateFirstHabitRequest request = new CreateFirstHabitRequest(
                "career.solve_problem", "health", "Solve a problem", null, HabitBehaviourType.POSITIVE,
                HabitMeasurementType.COUNT, "problems", BigDecimal.ONE, HabitTargetOperator.AT_LEAST,
                HabitScheduleKind.DAILY, 1);

        assertThrows(InvalidFirstHabitException.class, () -> service.create(accountId, request));

        verify(habitRepository, never()).create(accountId, request, null, null);
    }

    private OnboardingState firstHabitState() {
        return new OnboardingState(
                Step.FIRST_HABIT,
                List.of(new DomainSelection("career", null)),
                "Asia/Kolkata",
                WeekStartDay.MONDAY,
                "Prepare for interviews",
                false);
    }

    private static HabitSuggestion suggestion() {
        return new HabitSuggestion(
                "career.solve_problem", 1, "career", "Solve a problem", "Practice a skill.",
                HabitBehaviourType.POSITIVE, HabitMeasurementType.COUNT, "problems", BigDecimal.ONE,
                HabitTargetOperator.AT_LEAST, HabitScheduleKind.DAILY, 1);
    }
}
