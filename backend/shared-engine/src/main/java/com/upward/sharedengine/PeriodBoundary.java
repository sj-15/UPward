package com.upward.sharedengine;

import java.util.Objects;

/**
 * The boundaries and stable key for one evaluated period.
 *
 * <p>A {@code PeriodBoundary} is the output of {@link SchedulePeriodizer}: it
 * describes exactly one calendar period (day, week, month or custom interval)
 * normalised to epoch-millisecond UTC instants.
 *
 * <p>The {@code periodKey} is a stable, human-readable string that uniquely
 * identifies the period for a given schedule rule.  Callers use the key to
 * correlate ledger records to their period without re-deriving boundaries.
 *
 * <table border="1">
 *   <caption>Key format by schedule kind</caption>
 *   <tr><th>Schedule kind</th><th>Example key</th></tr>
 *   <tr><td>DAILY / SELECTED_WEEKDAYS</td><td>{@code 2026-12-31}</td></tr>
 *   <tr><td>TIMES_PER_WEEK / WEEKLY_TOTAL</td><td>{@code 2026-W52-mon} (ISO week + week-start tag)</td></tr>
 *   <tr><td>MONTHLY_PERIODIC</td><td>{@code 2026-12}</td></tr>
 *   <tr><td>CUSTOM_INTERVAL</td><td>{@code 2026-12-29/2}</td> (anchor date + interval length)</td></tr>
 * </table>
 */
public final class PeriodBoundary {

    private final String periodKey;
    private final long startEpochMillis;
    private final long endExclusiveEpochMillis;
    private final PeriodEvaluationEngine.Schedule schedule;

    public PeriodBoundary(
            String periodKey,
            long startEpochMillis,
            long endExclusiveEpochMillis,
            PeriodEvaluationEngine.Schedule schedule) {
        if (periodKey == null || periodKey.isBlank()) {
            throw new IllegalArgumentException("periodKey must not be blank");
        }
        if (endExclusiveEpochMillis <= startEpochMillis) {
            throw new IllegalArgumentException("period end must be strictly after period start");
        }
        Objects.requireNonNull(schedule, "schedule");

        this.periodKey                 = periodKey;
        this.startEpochMillis          = startEpochMillis;
        this.endExclusiveEpochMillis   = endExclusiveEpochMillis;
        this.schedule                  = schedule;
    }

    /** Stable, human-readable identifier for this period. */
    public String periodKey()               { return periodKey; }

    /** UTC epoch milliseconds of the first instant that belongs to this period. */
    public long startEpochMillis()          { return startEpochMillis; }

    /** UTC epoch milliseconds of the first instant that does NOT belong to this period. */
    public long endExclusiveEpochMillis()   { return endExclusiveEpochMillis; }

    /** The schedule that produced this boundary. */
    public PeriodEvaluationEngine.Schedule schedule() { return schedule; }

    @Override
    public String toString() {
        return "PeriodBoundary{key='" + periodKey + "', start=" + startEpochMillis
                + ", end=" + endExclusiveEpochMillis + '}';
    }
}
