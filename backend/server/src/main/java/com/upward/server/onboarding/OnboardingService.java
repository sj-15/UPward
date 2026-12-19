package com.upward.server.onboarding;

import com.upward.server.onboarding.OnboardingState.DomainSelection;
import com.upward.server.onboarding.OnboardingState.Step;
import com.upward.server.onboarding.OnboardingState.WeekStartDay;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.DateTimeException;
import java.time.ZoneId;
import java.util.HashSet;
import java.util.Locale;
import java.util.Set;
import java.util.UUID;

@Service
class OnboardingService {
    private static final Set<String> PREDEFINED_DOMAINS = Set.of(
            "career", "academics", "health", "knowledge", "finance",
            "digital_wellness", "behaviour", "lifestyle");
    private static final int MAX_OBJECTIVE_LENGTH = 500;

    private final OnboardingRepository repository;
    private final FirstHabitRepository habitRepository;

    OnboardingService(OnboardingRepository repository, FirstHabitRepository habitRepository) {
        this.repository = repository;
        this.habitRepository = habitRepository;
    }

    OnboardingState get(UUID accountId) {
        return repository.find(accountId);
    }

    @Transactional
    OnboardingState save(UUID accountId, OnboardingState request) {
        validate(request);
        OnboardingState persisted = repository.findForUpdate(accountId);
        Step persistedStep = persisted == null ? Step.DOMAINS : persisted.currentStep();
        if (!isAllowedTransition(persistedStep, request.currentStep())) {
            throw new InvalidOnboardingStateException();
        }
        if (request.currentStep() == Step.COMPLETE
                && !request.skipForNow()
                && !habitRepository.hasActiveHabits(accountId)) {
            throw new InvalidOnboardingStateException();
        }
        return repository.save(accountId, request);
    }

    private static boolean isAllowedTransition(Step persisted, Step requested) {
        return requested.ordinal() >= persisted.ordinal()
                && requested.ordinal() <= persisted.ordinal() + 1;
    }

    private static void validate(OnboardingState state) {
        if (state == null || state.currentStep() == null || state.weekStartDay() == null
                || state.selectedDomains() == null) {
            throw new InvalidOnboardingStateException();
        }
        Set<String> keys = new HashSet<>();
        Set<String> names = new HashSet<>();
        for (DomainSelection domain : state.selectedDomains()) {
            if (domain == null || domain.domainKey() == null || !keys.add(domain.domainKey())) {
                throw new InvalidOnboardingStateException();
            }
            String key = domain.domainKey();
            if (PREDEFINED_DOMAINS.contains(key)) {
                if (domain.customName() != null) {
                    throw new InvalidOnboardingStateException();
                }
            } else if (key.matches("custom:[0-9a-fA-F-]{36}")) {
                try {
                    UUID.fromString(key.substring("custom:".length()));
                } catch (IllegalArgumentException exception) {
                    throw new InvalidOnboardingStateException();
                }
                String name = domain.customName() == null ? "" : domain.customName().trim();
                if (name.isEmpty() || name.length() > 40
                        || !names.add(name.toLowerCase(Locale.ROOT))) {
                    throw new InvalidOnboardingStateException();
                }
            } else {
                throw new InvalidOnboardingStateException();
            }
        }
        if (state.selectedDomains().size() > 32
                || (state.currentStep() != Step.DOMAINS && state.selectedDomains().isEmpty())) {
            throw new InvalidOnboardingStateException();
        }
        if (state.timeZoneId() != null) {
            try {
                ZoneId.of(state.timeZoneId());
            } catch (DateTimeException exception) {
                throw new InvalidOnboardingStateException();
            }
        }
        if (state.primaryObjective() != null
                && (state.primaryObjective().isBlank()
                || state.primaryObjective().length() > MAX_OBJECTIVE_LENGTH)) {
            throw new InvalidOnboardingStateException();
        }
        if (state.currentStep() == Step.FIRST_HABIT
                && (state.timeZoneId() == null || state.primaryObjective() == null
                || state.primaryObjective().isBlank())) {
            throw new InvalidOnboardingStateException();
        }
        if (state.currentStep() == Step.COMPLETE
                && (state.timeZoneId() == null || state.primaryObjective() == null
                || state.primaryObjective().isBlank())) {
            throw new InvalidOnboardingStateException();
        }
        if (state.skipForNow() && state.currentStep() != Step.COMPLETE) {
            throw new InvalidOnboardingStateException();
        }
    }
}

class InvalidOnboardingStateException extends RuntimeException {
}
