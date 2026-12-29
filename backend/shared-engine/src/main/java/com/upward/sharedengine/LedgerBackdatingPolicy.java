package com.upward.sharedengine;

import java.time.LocalDate;
import java.util.Objects;

public final class LedgerBackdatingPolicy {
    public enum QualifyingStatus {
        QUALIFYING,
        NON_QUALIFYING
    }

    public static final int BACKDATE_WINDOW_DAYS = 7;

    private LedgerBackdatingPolicy() {
    }

    public static QualifyingStatus evaluate(LocalDate activityDate, LocalDate effectiveToday) {
        Objects.requireNonNull(activityDate, "activityDate");
        Objects.requireNonNull(effectiveToday, "effectiveToday");

        if (activityDate.isAfter(effectiveToday)) {
            throw new IllegalArgumentException("activity date must not be in the future");
        }

        LocalDate oldestQualifyingDate = effectiveToday.minusDays(BACKDATE_WINDOW_DAYS);
        return activityDate.isBefore(oldestQualifyingDate)
                ? QualifyingStatus.NON_QUALIFYING
                : QualifyingStatus.QUALIFYING;
    }
}
