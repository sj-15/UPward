package com.upward.sharedengine;

import java.util.Objects;

/**
 * Typed result of {@link SchedulePeriodizer#outcomeFor}.
 *
 * <h2>Problem it solves (Gap 2)</h2>
 * <p>The previous API returned {@code null} for rest days, skips <em>and</em>
 * pauses.  A caller storing the reason for an Excused state in the streak fold
 * could not distinguish between these three cases from the return value alone.
 * This class makes the distinction explicit and serialisable.
 *
 * <h2>Kinds</h2>
 * <ul>
 *   <li>{@link Kind#PERIOD} — a concrete period with boundaries; the
 *       {@link #boundary()} field is non-null.</li>
 *   <li>{@link Kind#REST_DAY} — the schedule has no obligation on this date
 *       (SELECTED_WEEKDAYS only); boundary is null.</li>
 *   <li>{@link Kind#SKIPPED} — the date is covered by a one-off skip;
 *       boundary is null.</li>
 *   <li>{@link Kind#PAUSED} — the date falls inside a pause range;
 *       boundary is null.</li>
 * </ul>
 *
 * <p>All three non-PERIOD kinds should be persisted as Excused by the streak
 * fold.  The kind field lets the streak fold (and the S-07 explanation screen)
 * record a human-readable reason without needing to re-query the skip/pause
 * history.
 */
public final class PeriodOutcome {

    public enum Kind { PERIOD, REST_DAY, SKIPPED, PAUSED }

    private final Kind kind;
    private final PeriodBoundary boundary; // non-null only for PERIOD

    private PeriodOutcome(Kind kind, PeriodBoundary boundary) {
        this.kind     = Objects.requireNonNull(kind, "kind");
        this.boundary = boundary;
    }

    // -------------------------------------------------------------------------
    // Factories
    // -------------------------------------------------------------------------

    public static PeriodOutcome period(PeriodBoundary b) {
        return new PeriodOutcome(Kind.PERIOD,
                Objects.requireNonNull(b, "boundary must not be null for PERIOD outcome"));
    }

    public static final PeriodOutcome REST_DAY = new PeriodOutcome(Kind.REST_DAY, null);
    public static final PeriodOutcome SKIPPED  = new PeriodOutcome(Kind.SKIPPED,  null);
    public static final PeriodOutcome PAUSED   = new PeriodOutcome(Kind.PAUSED,   null);

    // -------------------------------------------------------------------------
    // Accessors
    // -------------------------------------------------------------------------

    public Kind kind() { return kind; }

    /**
     * The concrete period boundary; non-null only when {@link #kind()} is
     * {@link Kind#PERIOD}.
     */
    public PeriodBoundary boundary() { return boundary; }

    /** Convenience: returns {@code true} for all non-PERIOD outcomes. */
    public boolean isExcused() { return kind != Kind.PERIOD; }

    @Override
    public String toString() {
        return kind == Kind.PERIOD
                ? "PeriodOutcome{PERIOD, " + boundary + '}'
                : "PeriodOutcome{" + kind + '}';
    }
}
