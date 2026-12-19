package com.upward.server.onboarding;

import com.upward.server.onboarding.OnboardingState.DomainSelection;
import com.upward.server.onboarding.OnboardingState.Step;
import com.upward.server.onboarding.OnboardingState.WeekStartDay;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.util.List;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

class OnboardingServiceTest {
    private final OnboardingRepository repository = mock(OnboardingRepository.class);
    private final FirstHabitRepository habitRepository = mock(FirstHabitRepository.class);
    private final OnboardingService service = new OnboardingService(repository, habitRepository);
    private final UUID accountId = UUID.randomUUID();

    @BeforeEach
    void setUp() {
        when(habitRepository.hasActiveHabits(accountId)).thenReturn(false);
        when(repository.findForUpdate(accountId)).thenReturn(domainsState());
    }

    @Test
    void completionWithoutHabitOrExplicitSkipIsRejected() {
        OnboardingState request = completeState(false);
        when(repository.findForUpdate(accountId)).thenReturn(firstHabitState());

        assertThrows(InvalidOnboardingStateException.class, () -> service.save(accountId, request));

        verify(repository, never()).save(accountId, request);
    }

    @Test
    void explicitSkipCompletesAndPersistsForAccountWithoutHabit() {
        OnboardingState request = completeState(true);
        when(repository.findForUpdate(accountId)).thenReturn(firstHabitState());
        when(repository.save(accountId, request)).thenReturn(request);

        OnboardingState saved = service.save(accountId, request);

        assertEquals(Step.COMPLETE, saved.currentStep());
        assertEquals(true, saved.skipForNow());
        verify(repository).save(accountId, request);
    }

    @Test
    void savedHabitAllowsCompletionWithoutSkip() {
        OnboardingState request = completeState(false);
        when(repository.findForUpdate(accountId)).thenReturn(firstHabitState());
        when(habitRepository.hasActiveHabits(accountId)).thenReturn(true);
        when(repository.save(accountId, request)).thenReturn(request);

        OnboardingState saved = service.save(accountId, request);

        assertEquals(Step.COMPLETE, saved.currentStep());
        assertEquals(false, saved.skipForNow());
        verify(repository).save(accountId, request);
    }

    @Test
    void skipChoiceCannotBeSavedBeforeCompletion() {
        OnboardingState request = new OnboardingState(
                Step.FIRST_HABIT,
                List.of(new DomainSelection("career", null)),
                "Asia/Kolkata",
                WeekStartDay.MONDAY,
                "Prepare for interviews",
                true);

        assertThrows(InvalidOnboardingStateException.class, () -> service.save(accountId, request));

        verify(repository, never()).save(accountId, request);
    }

    @Test
    void cannotSkipPersistedSteps() {
        OnboardingState request = firstHabitState();

        assertThrows(InvalidOnboardingStateException.class, () -> service.save(accountId, request));

        verify(repository, never()).save(accountId, request);
    }

    @Test
    void cannotRegressToAnEarlierPersistedStep() {
        OnboardingState persisted = firstHabitState();
        OnboardingState request = new OnboardingState(
                Step.BASICS,
                persisted.selectedDomains(),
                null,
                WeekStartDay.MONDAY,
                null,
                false);
        when(repository.findForUpdate(accountId)).thenReturn(persisted);

        assertThrows(InvalidOnboardingStateException.class, () -> service.save(accountId, request));

        verify(repository, never()).save(accountId, request);
    }

    @Test
    void canAdvanceOnlyOneStepFromPersistedState() {
        OnboardingState request = new OnboardingState(
                Step.BASICS,
                List.of(new DomainSelection("career", null)),
                null,
                WeekStartDay.MONDAY,
                null,
                false);
        when(repository.save(accountId, request)).thenReturn(request);

        assertEquals(Step.BASICS, service.save(accountId, request).currentStep());

        verify(repository).save(accountId, request);
    }

    private static OnboardingState domainsState() {
        return new OnboardingState(Step.DOMAINS, List.of(), null, WeekStartDay.MONDAY, null, false);
    }

    private static OnboardingState firstHabitState() {
        return new OnboardingState(
                Step.FIRST_HABIT,
                List.of(new DomainSelection("career", null)),
                "Asia/Kolkata",
                WeekStartDay.MONDAY,
                "Prepare for interviews",
                false);
    }

    private static OnboardingState completeState(boolean skipForNow) {
        return new OnboardingState(
                Step.COMPLETE,
                List.of(new DomainSelection("career", null)),
                "Asia/Kolkata",
                WeekStartDay.MONDAY,
                "Prepare for interviews",
                skipForNow);
    }
}
