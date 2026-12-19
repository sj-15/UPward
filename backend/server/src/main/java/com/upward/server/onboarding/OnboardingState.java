package com.upward.server.onboarding;

import java.util.List;

public record OnboardingState(
        Step currentStep,
        List<DomainSelection> selectedDomains,
        String timeZoneId,
        WeekStartDay weekStartDay,
        String primaryObjective,
        boolean skipForNow) {

    public enum Step {
        DOMAINS,
        BASICS,
        FIRST_HABIT,
        COMPLETE
    }

    public enum WeekStartDay {
        MONDAY,
        SUNDAY
    }

    public record DomainSelection(String domainKey, String customName) {
    }
}
