package com.upward.sharedengine;

import java.util.Objects;

/**
 * The boundaries, stable key and partial-period flag for one evaluated period.
 *
 * <p>A {@code PeriodBoundary} is produced by {@link SchedulePeriodizer}.  It
 * describes exactly one calendar period (day, week, month or custom interval)
 * normalised to UTC epoch-millisecond instants.
 *
 * <h2>Period key formats</h2>
 * <table border="1">
 *   <caption>Key format by schedule kind</caption>
 *   <tr><th>Schedule kind</th><th>Example key</th></tr>
 *   <tr><td>DAILY / SELECTED_WEEKDAYS</td><td>{@code 2026-12-31}</td></tr>
 *   <tr><td>TIMES_PER_WEEK / WEEKLY_TOTAL</td>
 *       <td>{@code 2026-W53-mon} (ISO week + week-start tag)</td></tr>
 *   <tr><td>MONTHLY_PERIODIC</td><td>{@code 2026-12}</td></tr>
 *   <tr><td>CUSTOM_INTERVAL</td>
 *       <td>{@code 2026-12-29+2026-12-29/2} (period-start + anchor/interval)</td></tr>
 * </table>
 *
 * <h2>Partial periods (FR-STK-07)</h2>
 * <p>{@link #isPartial()} is {@code true} when a habit became active or
 * resumed part-way through the period.  A partial period is classified as
 * Excused by the evaluator unless the target has already been met.  The flag
 * is set by the periodizer when {@link ScheduleRule#effectiveStartEpochDay()}
 * falls inside the period boundaries.
 */
public final class PeriodBoundary {

    private final String periodKey;
    private final long startEpochMillis;
    private final long endExclusiveEpochMillis;
    private final PeriodEvaluationEngine.Schedule schedule;
    /** True when the habit became active after this period started. */
    private final boolean partial;

    public PeriodBoundary(
            String periodKey,
            long startEpochMillis,
            long endExclusiveEpochMillis,
            PeriodEvaluationEngine.Schedule schedule,
            boolean partial) {
        if (periodKey == null || periodKey.isBlank()) {
            throw new IllegalArgumentException("periodKey must not be blank");
        }
        if (endExclusiveEpochMillis <= startEpochMillis) {
            throw new IllegalArgumentException("period end must be strictly after period start");
        }
        Objects.requireNonNull(schedule, "schedule");

        this.periodKey               = periodKey;
        this.startEpochMillis        = startEpochMillis;
        this.endExclusiveEpochMillis = endExclusiveEpochMillis;
        this.schedule                = schedule;
        this.partial                 = partial;
    }

    /** Convenience constructor for non-partial periods. */
    public PeriodBoundary(
            String periodKey,
            long startEpochMillis,
            long endExclusiveEpochMillis,
            PeriodEvaluationEngine.Schedule schedule) {
        this(periodKey, startEpochMillis, endExclusiveEpochMillis, schedule, false);
    }

    public String periodKey()               { return periodKey; }
    public long startEpochMillis()          { return startEpochMillis; }
    public long endExclusiveEpochMillis()   { return endExclusiveEpochMillis; }
    public PeriodEvaluationEngine.Schedule schedule() { return schedule; }

    /**
     * {@code true} when the habit became active or resumed after this period
     * started (FR-STK-07 partial period).  A partial period is Excused unless
     * the target is already met.
     */
    public boolean isPartial()              { return partial; }

    @Override
    public String toString() {
        return "PeriodBoundary{key='" + periodKey + "', start=" + startEpochMillis
                + ", end=" + endExclusiveEpochMillis
                + (partial ? ", PARTIAL" : "") + '}';
    }
}
