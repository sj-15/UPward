package com.upward.server.onboarding;

import com.upward.server.onboarding.OnboardingState.DomainSelection;
import com.upward.server.onboarding.OnboardingState.Step;
import org.springframework.stereotype.Service;

import java.util.List;
import java.util.Set;
import java.util.UUID;

@Service
class FirstHabitService {
    private static final int MAX_NAME_LENGTH = 120;
    private static final int MAX_DESCRIPTION_LENGTH = 1000;
    private static final int MAX_UNIT_LENGTH = 40;

    private final FirstHabitRepository habitRepository;
    private final OnboardingService onboardingService;
    private final OnboardingRepository onboardingRepository;
    private final FirstHabitCatalog catalog;

    FirstHabitService(
            FirstHabitRepository habitRepository,
            OnboardingService onboardingService,
            OnboardingRepository onboardingRepository,
            FirstHabitCatalog catalog) {
        this.habitRepository = habitRepository;
        this.onboardingService = onboardingService;
        this.onboardingRepository = onboardingRepository;
        this.catalog = catalog;
    }

    List<HabitSuggestion> suggestions(UUID accountId) {
        Set<String> domainKeys = onboardingRepository.selectedDomainKeys(accountId);
        return catalog.forDomains(domainKeys);
    }

    List<FirstHabitResponse> findAll(UUID accountId) {
        return habitRepository.findAll(accountId);
    }

    FirstHabitResponse create(UUID accountId, CreateFirstHabitRequest request) {
        if (request == null) throw new InvalidFirstHabitException();
        var onboarding = onboardingService.get(accountId);
        if (onboarding.currentStep() != Step.FIRST_HABIT) {
            throw new InvalidFirstHabitException();
        }
        Set<String> selectedDomainKeys = onboardingRepository.selectedDomainKeys(accountId);
        if (request.domainKey() == null || !selectedDomainKeys.contains(request.domainKey())) {
            throw new InvalidFirstHabitException();
        }
        if (request.name() == null || request.name().isBlank()
                || request.name().trim().length() > MAX_NAME_LENGTH
                || request.description() != null
                && request.description().trim().length() > MAX_DESCRIPTION_LENGTH
                || request.unit() == null || request.unit().isBlank()
                || request.unit().trim().length() > MAX_UNIT_LENGTH
                || request.behaviourType() == null
                || request.measurementType() == null
                || request.target() == null || request.target().signum() < 0
                || request.targetOperator() == null
                || request.scheduleKind() == null
                || request.frequencyCount() == null) {
            throw new InvalidFirstHabitException();
        }
        if (request.scheduleKind() == HabitScheduleKind.DAILY
                && request.frequencyCount() != 1) {
            throw new InvalidFirstHabitException();
        }
        if (request.scheduleKind() == HabitScheduleKind.TIMES_PER_WEEK
                && (request.frequencyCount() < 1 || request.frequencyCount() > 7)) {
            throw new InvalidFirstHabitException();
        }

        String sourceTemplateKey = null;
        Integer sourceTemplateVersion = null;
        if (request.templateKey() != null) {
            HabitSuggestion suggestion = catalog.find(request.templateKey())
                    .orElseThrow(InvalidFirstHabitException::new);
            if (!suggestion.domainKey().equals(request.domainKey())) {
                throw new InvalidFirstHabitException();
            }
            sourceTemplateKey = suggestion.templateKey();
            sourceTemplateVersion = suggestion.templateVersion();
        }
        return habitRepository.create(
                accountId, request, sourceTemplateKey, sourceTemplateVersion);
    }
}

class InvalidFirstHabitException extends RuntimeException {
}
