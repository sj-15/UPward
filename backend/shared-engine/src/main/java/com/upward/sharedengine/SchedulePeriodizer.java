package com.upward.sharedengine;

import java.time.*;
import java.time.format.DateTimeFormatter;
import java.time.temporal.TemporalAdjusters;
import java.util.Objects;

/**
 * Derives the {@link PeriodBoundary} for a habit described by a
 * {@link ScheduleRule} and the skip/pause context for that moment.
 *
 * <h2>Design contract</h2>
 * <ul>
 *   <li>All boundary calculations use the IANA time zone supplied by the
 *       caller; the evaluator sees only UTC epoch-millisecond instants.</li>
 *   <li>Week-start is configurable.  ISO 8601 (Monday) is the default; Sunday
 *       is used for locales that prefer it.  The period key is derived by the
 *       <em>Thursday rule</em>: the ISO week and year are taken from the
 *       Thursday that falls in the same configured week, so the same algorithm
 *       runs on every platform and produces identical keys regardless of
 *       week-start (B1 fix).</li>
 *   <li>Monthly periods span from the first instant of a calendar month to the
 *       first instant of the next month in the user's time zone.</li>
 *   <li>Custom-interval periods start at the anchor date and repeat every
 *       {@link ScheduleRule#intervalDays()} days.</li>
 *   <li>SELECTED_WEEKDAYS: each active weekday is its own one-day period.
 *       Days not in the active set return {@code null} from
 *       {@link #periodFor(Instant, SkipContext)} — rest day, no obligation.</li>
 *   <li>Historical ledger records carry a fixed local activity date.  Use
 *       {@link #periodForLocalDate(LocalDate, SkipContext)} for those so that
 *       a later timezone change cannot move the record to another period (B2
 *       fix).</li>
 *   <li>One-off skips and date-ranged pauses are supplied as a
 *       {@link SkipContext}.  A period that overlaps an active skip or pause
 *       is returned with {@link PeriodBoundary#isPartial()} set to {@code
 *       false} but signals Excused via a {@code null} from SELECTED_WEEKDAYS
 *       or from the skip/pause check that the caller performs on the returned
 *       boundary (B4 contract — see class javadoc).</li>
 * </ul>
 *
 * <h2>Skip and pause semantics</h2>
 * <p>When the evaluation date falls inside an active skip or pause, this
 * periodizer returns {@code null} (same contract as a rest day).  The caller
 * (streak fold, issue #12) must record the period as Excused rather than
 * missing it from the timeline.</p>
 *
 * <h2>Partial first/resumed periods (FR-STK-07)</h2>
 * <p>When {@link ScheduleRule#effectiveStartEpochDay()} is set and falls
 * inside a period (not at its very start), the returned {@link PeriodBoundary}
 * carries {@link PeriodBoundary#isPartial()} {@code = true}.  The caller
 * treats such periods as Excused unless the target is already met.</p>
 *
 * <h2>Thread safety</h2>
 * Instances are stateless and safe for concurrent use.
 */
public final class SchedulePeriodizer {

    private static final DateTimeFormatter DATE_FMT =
            DateTimeFormatter.ofPattern("yyyy-MM-dd");
    private static final DateTimeFormatter MONTH_FMT =
            DateTimeFormatter.ofPattern("yyyy-MM");

    /**
     * Describes active skips and pauses for a given evaluation.
     *
     * <p>A one-off skip covers exactly one local calendar date (epoch-day).
     * A pause covers a closed range of local calendar dates [startDay, endDay].
     * When either overlaps the evaluation date the periodizer returns
     * {@code null}.
     */
    public static final class SkipContext {
        /** The one-off skip date as a local epoch-day, or {@code Long.MIN_VALUE} if absent. */
        public final long skipEpochDay;
        /** Start of an active pause (epoch-day), or {@code Long.MIN_VALUE} if absent. */
        public final long pauseStartEpochDay;
        /** End of an active pause (epoch-day, inclusive), or {@code Long.MIN_VALUE} if absent. */
        public final long pauseEndEpochDay;

        private SkipContext(long skipEpochDay, long pauseStartEpochDay, long pauseEndEpochDay) {
            this.skipEpochDay      = skipEpochDay;
            this.pauseStartEpochDay = pauseStartEpochDay;
            this.pauseEndEpochDay   = pauseEndEpochDay;
        }

        /** No active skips or pauses. */
        public static final SkipContext NONE =
                new SkipContext(Long.MIN_VALUE, Long.MIN_VALUE, Long.MIN_VALUE);

        /** One-off skip for the given local epoch-day. */
        public static SkipContext skip(long epochDay) {
            return new SkipContext(epochDay, Long.MIN_VALUE, Long.MIN_VALUE);
        }

        /** Date-ranged pause covering [{@code startDay}, {@code endDay}] inclusive. */
        public static SkipContext pause(long startDay, long endDay) {
            if (endDay < startDay) throw new IllegalArgumentException(
                    "pause endDay must be >= startDay");
            return new SkipContext(Long.MIN_VALUE, startDay, endDay);
        }

        /** Returns {@code true} when the given epoch-day falls in an active skip or pause. */
        public boolean isExcused(long epochDay) {
            if (skipEpochDay != Long.MIN_VALUE && epochDay == skipEpochDay) return true;
            if (pauseStartEpochDay != Long.MIN_VALUE
                    && epochDay >= pauseStartEpochDay
                    && epochDay <= pauseEndEpochDay) return true;
            return false;
        }
    }

    private final ScheduleRule rule;
    private final ZoneId zone;

    public SchedulePeriodizer(ScheduleRule rule, ZoneId zone) {
        this.rule = Objects.requireNonNull(rule, "rule");
        this.zone = Objects.requireNonNull(zone, "zone");
    }

    // -------------------------------------------------------------------------
    // Primary API — for new evaluation instants
    // -------------------------------------------------------------------------

    /**
     * Returns the {@link PeriodBoundary} that contains {@code evaluationInstant},
     * or {@code null} when:
     * <ul>
     *   <li>the schedule has no obligation on the local date (rest day for
     *       SELECTED_WEEKDAYS), or</li>
     *   <li>the local date falls in an active skip or pause
     *       ({@code skipContext.isExcused()} is {@code true}).</li>
     * </ul>
     *
     * @param evaluationInstant the moment to periodize (UTC epoch-ms)
     * @param skipContext       active skips and pauses; use
     *                          {@link SkipContext#NONE} when there are none
     */
    public PeriodBoundary periodFor(Instant evaluationInstant, SkipContext skipContext) {
        Objects.requireNonNull(evaluationInstant, "evaluationInstant");
        Objects.requireNonNull(skipContext, "skipContext");
        LocalDate localDate = evaluationInstant.atZone(zone).toLocalDate();
        return periodForLocalDate(localDate, skipContext);
    }

    /** Convenience overload with no skip/pause context. */
    public PeriodBoundary periodFor(Instant evaluationInstant) {
        return periodFor(evaluationInstant, SkipContext.NONE);
    }

    // -------------------------------------------------------------------------
    // Historical API — for ingested ledger local activity dates (B2 fix)
    // -------------------------------------------------------------------------

    /**
     * Returns the {@link PeriodBoundary} for a <em>persisted local activity
     * date</em>.
     *
     * <p>This path must be used for historical ledger records whose local date
     * was fixed at ingestion time.  Unlike {@link #periodFor(Instant, SkipContext)},
     * it does not derive the local date from an instant + timezone, so a later
     * profile timezone change cannot move historical records to a different
     * period.
     *
     * @param localDate   the persisted local activity date (never null)
     * @param skipContext active skips and pauses
     */
    public PeriodBoundary periodForLocalDate(LocalDate localDate, SkipContext skipContext) {
        Objects.requireNonNull(localDate, "localDate");
        Objects.requireNonNull(skipContext, "skipContext");

        long epochDay = localDate.toEpochDay();

        // Skip / pause takes precedence over all schedule kinds.
        if (skipContext.isExcused(epochDay)) return null;

        return switch (rule.kind()) {
            case DAILY             -> dailyPeriod(localDate);
            case TIMES_PER_WEEK    -> weekPeriod(localDate, rule.frequencyCount(),
                                                 PeriodEvaluationEngine.ScheduleKind.TIMES_PER_WEEK);
            case SELECTED_WEEKDAYS -> selectedWeekdayPeriod(localDate);
            case WEEKLY_TOTAL      -> weekPeriod(localDate, rule.frequencyCount(),
                                                 PeriodEvaluationEngine.ScheduleKind.TIMES_PER_WEEK);
            case MONTHLY_PERIODIC  -> monthlyPeriod(localDate);
            case CUSTOM_INTERVAL   -> customIntervalPeriod(localDate);
        };
    }

    /** Convenience overload with no skip/pause context. */
    public PeriodBoundary periodForLocalDate(LocalDate localDate) {
        return periodForLocalDate(localDate, SkipContext.NONE);
    }

    // -------------------------------------------------------------------------
    // DAILY
    // -------------------------------------------------------------------------

    private PeriodBoundary dailyPeriod(LocalDate date) {
        long startMs = dayStartMs(date);
        long endMs   = dayStartMs(date.plusDays(1));
        String key   = date.format(DATE_FMT);
        boolean partial = isPartialPeriod(date.toEpochDay(), date.toEpochDay());
        return new PeriodBoundary(key, startMs, endMs,
                new PeriodEvaluationEngine.Schedule(PeriodEvaluationEngine.ScheduleKind.DAILY, 1),
                partial);
    }

    // -------------------------------------------------------------------------
    // TIMES_PER_WEEK / WEEKLY_TOTAL
    // -------------------------------------------------------------------------

    private PeriodBoundary weekPeriod(
            LocalDate date,
            int frequencyCount,
            PeriodEvaluationEngine.ScheduleKind scheduleKind) {
        LocalDate wStart = weekStartDate(date);
        LocalDate wEnd   = wStart.plusDays(7);

        long startMs = dayStartMs(wStart);
        long endMs   = dayStartMs(wEnd);

        // B1 fix: derive ISO week number via the Thursday-rule so Java and Dart
        // agree regardless of week-start setting.
        // Algorithm: find the Thursday in the same configured week, then read its
        // ISO week and year. "Same configured week" means the week that begins on
        // wStart; Thursday = wStart + (4 - weekStartIsoValue + 7) % 7 days.
        int daysToThursday = (DayOfWeek.THURSDAY.getValue() - rule.weekStart().isoValue() + 7) % 7;
        LocalDate thursday = wStart.plusDays(daysToThursday);
        // ISO week of the year for Thursday using the standard ISO definition.
        int isoYear = thursday.get(java.time.temporal.IsoFields.WEEK_BASED_YEAR);
        int isoWeek = thursday.get(java.time.temporal.IsoFields.WEEK_OF_WEEK_BASED_YEAR);

        String weekTag = weekStartTag(rule.weekStart());
        String key     = String.format("%04d-W%02d-%s", isoYear, isoWeek, weekTag);

        boolean partial = isPartialPeriod(wStart.toEpochDay(), wEnd.toEpochDay() - 1);
        return new PeriodBoundary(key, startMs, endMs,
                new PeriodEvaluationEngine.Schedule(scheduleKind, frequencyCount),
                partial);
    }

    // -------------------------------------------------------------------------
    // SELECTED_WEEKDAYS
    // -------------------------------------------------------------------------

    private PeriodBoundary selectedWeekdayPeriod(LocalDate date) {
        ScheduleRule.DayOfWeek dow =
                ScheduleRule.DayOfWeek.fromIso(date.getDayOfWeek().getValue());
        if (!rule.activeDays().contains(dow)) return null; // rest day

        long startMs  = dayStartMs(date);
        long endMs    = dayStartMs(date.plusDays(1));
        boolean partial = isPartialPeriod(date.toEpochDay(), date.toEpochDay());
        return new PeriodBoundary(date.format(DATE_FMT), startMs, endMs,
                new PeriodEvaluationEngine.Schedule(PeriodEvaluationEngine.ScheduleKind.DAILY, 1),
                partial);
    }

    // -------------------------------------------------------------------------
    // MONTHLY_PERIODIC
    // -------------------------------------------------------------------------

    private PeriodBoundary monthlyPeriod(LocalDate date) {
        LocalDate monthStart = date.withDayOfMonth(1);
        LocalDate monthEnd   = monthStart.plusMonths(1);

        long startMs = dayStartMs(monthStart);
        long endMs   = dayStartMs(monthEnd);
        String key   = monthStart.format(MONTH_FMT);

        boolean partial = isPartialPeriod(monthStart.toEpochDay(), monthEnd.toEpochDay() - 1);
        return new PeriodBoundary(key, startMs, endMs,
                new PeriodEvaluationEngine.Schedule(
                        PeriodEvaluationEngine.ScheduleKind.TIMES_PER_WEEK, 1),
                partial);
    }

    // -------------------------------------------------------------------------
    // CUSTOM_INTERVAL
    // -------------------------------------------------------------------------

    private PeriodBoundary customIntervalPeriod(LocalDate date) {
        long epochDay     = date.toEpochDay();
        long anchorDay    = rule.anchorEpochDay();
        int  intervalDays = rule.intervalDays();

        long delta        = epochDay - anchorDay;
        if (delta < 0) delta = 0;

        long periodIndex    = delta / intervalDays;
        long periodStartDay = anchorDay + periodIndex * intervalDays;
        long periodEndDay   = periodStartDay + intervalDays;

        LocalDate startDate = LocalDate.ofEpochDay(periodStartDay);
        LocalDate endDate   = LocalDate.ofEpochDay(periodEndDay);

        long startMs  = dayStartMs(startDate);
        long endMs    = dayStartMs(endDate);

        String anchorStr = LocalDate.ofEpochDay(anchorDay).format(DATE_FMT);
        String key       = startDate.format(DATE_FMT) + "+" + anchorStr + "/" + intervalDays;

        boolean partial = isPartialPeriod(periodStartDay, periodEndDay - 1);
        return new PeriodBoundary(key, startMs, endMs,
                new PeriodEvaluationEngine.Schedule(PeriodEvaluationEngine.ScheduleKind.DAILY, 1),
                partial);
    }

    // -------------------------------------------------------------------------
    // Partial-period detection (B3 / B5 fix)
    // -------------------------------------------------------------------------

    /**
     * Returns {@code true} when the effective start of this rule version falls
     * inside [{@code periodFirstDay}, {@code periodLastDay}] but is not the
     * first day of the period (i.e. the habit started mid-period).
     */
    private boolean isPartialPeriod(long periodFirstDay, long periodLastDay) {
        long eff = rule.effectiveStartEpochDay();
        if (eff == Long.MIN_VALUE) return false;
        return eff > periodFirstDay && eff <= periodLastDay;
    }

    // -------------------------------------------------------------------------
    // Helpers
    // -------------------------------------------------------------------------

    /** UTC epoch-milliseconds of midnight in {@link #zone} for {@code date}. */
    private long dayStartMs(LocalDate date) {
        return date.atStartOfDay(zone).toInstant().toEpochMilli();
    }

    /** Returns the configured week-start day on or before {@code date}. */
    private LocalDate weekStartDate(LocalDate date) {
        DayOfWeek targetDow = DayOfWeek.of(rule.weekStart().isoValue());
        return date.with(TemporalAdjusters.previousOrSame(targetDow));
    }

    private static String weekStartTag(ScheduleRule.DayOfWeek dow) {
        return switch (dow) {
            case MONDAY    -> "mon";
            case TUESDAY   -> "tue";
            case WEDNESDAY -> "wed";
            case THURSDAY  -> "thu";
            case FRIDAY    -> "fri";
            case SATURDAY  -> "sat";
            case SUNDAY    -> "sun";
        };
    }
}
