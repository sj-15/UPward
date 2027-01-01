package com.upward.sharedengine;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Objects;

/**
 * Immutable description of a habit's scheduling rule.
 *
 * <p>A {@code ScheduleRule} answers one question: "given a local calendar date,
 * does the user have an obligation today, and what period does that obligation
 * belong to?"  The rule does not evaluate whether the obligation was met; that
 * is the job of {@link PeriodEvaluationEngine}.
 *
 * <h2>Schedule kinds</h2>
 * <ul>
 *   <li>{@link Kind#DAILY} — one obligation every calendar day.</li>
 *   <li>{@link Kind#TIMES_PER_WEEK} — N obligations within a configured week
 *       window; the whole week is one period.</li>
 *   <li>{@link Kind#SELECTED_WEEKDAYS} — obligations on specific weekdays only;
 *       each active day is its own period.</li>
 *   <li>{@link Kind#WEEKLY_TOTAL} — a single value target over the full week;
 *       the week is one period.</li>
 *   <li>{@link Kind#MONTHLY_PERIODIC} — one obligation per calendar month.</li>
 *   <li>{@link Kind#CUSTOM_INTERVAL} — an obligation every N days from an anchor
 *       date; each N-day window is one period.</li>
 * </ul>
 *
 * <h2>Effective start</h2>
 * <p>{@link #effectiveStartEpochDay()} records the first local calendar day on
 * which this rule version was active.  The periodizer uses it to classify the
 * first (potentially partial) period as Excused when the habit started mid-period
 * (FR-STK-07).  A value of {@code Long.MIN_VALUE} means "no effective start
 * constraint" — the rule has always been active.
 */
public final class ScheduleRule {

    public enum Kind {
        DAILY,
        TIMES_PER_WEEK,
        SELECTED_WEEKDAYS,
        WEEKLY_TOTAL,
        MONTHLY_PERIODIC,
        CUSTOM_INTERVAL,
    }

    /**
     * ISO day-of-week number (1 = Monday … 7 = Sunday) matching
     * {@link java.time.DayOfWeek#getValue()}.
     */
    public enum DayOfWeek {
        MONDAY(1), TUESDAY(2), WEDNESDAY(3), THURSDAY(4),
        FRIDAY(5), SATURDAY(6), SUNDAY(7);

        private final int isoValue;

        DayOfWeek(int isoValue) {
            this.isoValue = isoValue;
        }

        public int isoValue() {
            return isoValue;
        }

        /** Returns the enum constant whose ISO value matches {@code value}. */
        public static DayOfWeek fromIso(int value) {
            for (DayOfWeek d : values()) {
                if (d.isoValue == value) return d;
            }
            throw new IllegalArgumentException("No DayOfWeek with ISO value " + value);
        }
    }

    private final Kind kind;

    // TIMES_PER_WEEK / WEEKLY_TOTAL
    private final int frequencyCount;
    private final DayOfWeek weekStart;

    // SELECTED_WEEKDAYS
    private final List<DayOfWeek> activeDays;

    // CUSTOM_INTERVAL
    private final int intervalDays;
    private final long anchorEpochDay;

    // Effective start (epoch-day). Long.MIN_VALUE = no constraint.
    private final long effectiveStartEpochDay;

    private ScheduleRule(Builder b) {
        this.kind                  = Objects.requireNonNull(b.kind, "kind");
        this.frequencyCount        = b.frequencyCount;
        this.weekStart             = b.weekStart != null ? b.weekStart : DayOfWeek.MONDAY;
        // Defensive copy before making unmodifiable (B-misc).
        this.activeDays            = b.activeDays != null
                ? Collections.unmodifiableList(new ArrayList<>(b.activeDays))
                : Collections.emptyList();
        this.intervalDays          = b.intervalDays;
        this.anchorEpochDay        = b.anchorEpochDay;
        this.effectiveStartEpochDay = b.effectiveStartEpochDay;
    }

    public Kind kind()                    { return kind; }
    public int frequencyCount()           { return frequencyCount; }
    public DayOfWeek weekStart()          { return weekStart; }
    public List<DayOfWeek> activeDays()   { return activeDays; }
    public int intervalDays()             { return intervalDays; }
    public long anchorEpochDay()          { return anchorEpochDay; }
    public long effectiveStartEpochDay()  { return effectiveStartEpochDay; }

    // -------------------------------------------------------------------------
    // Factory helpers
    // -------------------------------------------------------------------------

    public static ScheduleRule daily() {
        return new Builder(Kind.DAILY).build();
    }

    public static ScheduleRule timesPerWeek(int sessionsPerWeek, DayOfWeek weekStart) {
        return new Builder(Kind.TIMES_PER_WEEK)
                .frequencyCount(sessionsPerWeek)
                .weekStart(weekStart)
                .build();
    }

    public static ScheduleRule selectedWeekdays(List<DayOfWeek> activeDays, DayOfWeek weekStart) {
        return new Builder(Kind.SELECTED_WEEKDAYS)
                .activeDays(activeDays)
                .weekStart(weekStart)
                .build();
    }

    public static ScheduleRule weeklyTotal(int sessionsPerWeek, DayOfWeek weekStart) {
        return new Builder(Kind.WEEKLY_TOTAL)
                .frequencyCount(sessionsPerWeek)
                .weekStart(weekStart)
                .build();
    }

    public static ScheduleRule monthlyPeriodic() {
        return new Builder(Kind.MONTHLY_PERIODIC).build();
    }

    public static ScheduleRule customInterval(int intervalDays, long anchorEpochDay) {
        return new Builder(Kind.CUSTOM_INTERVAL)
                .intervalDays(intervalDays)
                .anchorEpochDay(anchorEpochDay)
                .build();
    }

    // -------------------------------------------------------------------------
    // Builder
    // -------------------------------------------------------------------------

    public static final class Builder {
        private final Kind kind;
        private int frequencyCount = 1;
        private DayOfWeek weekStart;
        private List<DayOfWeek> activeDays;
        private int intervalDays = 1;
        private long anchorEpochDay = 0;
        private long effectiveStartEpochDay = Long.MIN_VALUE;

        public Builder(Kind kind) {
            this.kind = kind;
        }

        public Builder frequencyCount(int v)           { this.frequencyCount = v; return this; }
        public Builder weekStart(DayOfWeek v)          { this.weekStart = v; return this; }
        public Builder activeDays(List<DayOfWeek> v)   { this.activeDays = v; return this; }
        public Builder intervalDays(int v)             { this.intervalDays = v; return this; }
        public Builder anchorEpochDay(long v)          { this.anchorEpochDay = v; return this; }
        public Builder effectiveStartEpochDay(long v)  { this.effectiveStartEpochDay = v; return this; }

        public ScheduleRule build() {
            validate();
            return new ScheduleRule(this);
        }

        private void validate() {
            switch (kind) {
                case TIMES_PER_WEEK, WEEKLY_TOTAL -> {
                    if (frequencyCount < 1 || frequencyCount > 7)
                        throw new IllegalArgumentException(
                                kind + " frequencyCount must be 1–7, got " + frequencyCount);
                }
                case SELECTED_WEEKDAYS -> {
                    if (activeDays == null || activeDays.isEmpty())
                        throw new IllegalArgumentException(
                                "SELECTED_WEEKDAYS requires at least one active day");
                }
                case CUSTOM_INTERVAL -> {
                    if (intervalDays < 1)
                        throw new IllegalArgumentException(
                                "CUSTOM_INTERVAL intervalDays must be >= 1, got " + intervalDays);
                }
                default -> { /* DAILY, MONTHLY_PERIODIC need no extra fields */ }
            }
        }
    }
}
