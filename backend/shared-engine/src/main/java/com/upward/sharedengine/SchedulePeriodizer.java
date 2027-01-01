package com.upward.sharedengine;

import java.time.*;
import java.time.format.DateTimeFormatter;
import java.time.temporal.TemporalAdjusters;
import java.util.Objects;

/**
 * Derives the {@link PeriodOutcome} (or legacy {@link PeriodBoundary}) for a
 * habit described by a {@link ScheduleRule} and the skip/pause context for
 * that moment.
 *
 * <h2>Design contract</h2>
 * <ul>
 *   <li>All boundary calculations use the IANA time zone supplied in the
 *       {@link PeriodizationContext} (or the legacy single-zone constructor).
 *       The evaluator sees only UTC epoch-millisecond instants.</li>
 *   <li>The week-key uses the <em>Thursday rule</em>: the ISO week and year are
 *       taken from the Thursday that falls in the same configured week.  Both
 *       Java and Dart use this algorithm so keys are platform-identical
 *       regardless of week-start.</li>
 *   <li>Monthly periods span from the first instant of a calendar month to the
 *       first instant of the next month in the effective timezone.</li>
 *   <li>Custom-interval periods start at the anchor date and repeat every
 *       {@link ScheduleRule#intervalDays()} days.</li>
 * </ul>
 *
 * <h2>Typed outcome vs. legacy null API (Gap 2)</h2>
 * <p>Use {@link #outcomeFor(LocalDate, SkipContext)} for all new callers.
 * It returns a {@link PeriodOutcome} whose {@link PeriodOutcome.Kind}
 * distinguishes {@code PERIOD}, {@code REST_DAY}, {@code SKIPPED} and
 * {@code PAUSED} so the streak fold can persist the correct Excused reason.
 * The legacy {@link #periodForLocalDate(LocalDate, SkipContext)} returns
 * {@code null} for all three non-period cases; it is kept for backward
 * compatibility with existing call-sites but new code must use
 * {@code outcomeFor}.</p>
 *
 * <h2>Effective-dated rule and timezone history (Gap 1)</h2>
 * <p>Pass a {@link PeriodizationContext} to the constructor to pin the rule
 * version identifier and the timezone that was active when that version became
 * effective.  The caller (ledger service, issue #12) selects the correct
 * context for each historical date by walking the ordered version history.
 * The periodizer is a pure function and owns no history itself.</p>
 *
 * <h2>Partial first/resumed periods (FR-STK-07)</h2>
 * <p>When {@link ScheduleRule#effectiveStartEpochDay()} falls inside (not at
 * the start of) the period, {@link PeriodBoundary#isPartial()} is {@code true}.
 * A partial period is Excused unless the target is already met.</p>
 *
 * <h2>Thread safety</h2>
 * Instances are stateless and safe for concurrent use.
 */
public final class SchedulePeriodizer {

    private static final DateTimeFormatter DATE_FMT =
            DateTimeFormatter.ofPattern("yyyy-MM-dd");
    private static final DateTimeFormatter MONTH_FMT =
            DateTimeFormatter.ofPattern("yyyy-MM");

    // -------------------------------------------------------------------------
    // SkipContext
    // -------------------------------------------------------------------------

    /**
     * Describes active skips and pauses for a given evaluation.
     *
     * <p>A one-off skip covers exactly one local calendar date (epoch-day).
     * A pause covers a closed range of local calendar dates [startDay, endDay].
     */
    public static final class SkipContext {
        private static final long ABSENT = Long.MIN_VALUE;

        public final long skipEpochDay;
        public final long pauseStartEpochDay;
        public final long pauseEndEpochDay;

        private SkipContext(long skip, long pauseStart, long pauseEnd) {
            this.skipEpochDay      = skip;
            this.pauseStartEpochDay = pauseStart;
            this.pauseEndEpochDay   = pauseEnd;
        }

        public static final SkipContext NONE =
                new SkipContext(ABSENT, ABSENT, ABSENT);

        public static SkipContext skip(long epochDay) {
            return new SkipContext(epochDay, ABSENT, ABSENT);
        }

        public static SkipContext pause(long startDay, long endDay) {
            if (endDay < startDay) throw new IllegalArgumentException(
                    "pause endDay must be >= startDay");
            return new SkipContext(ABSENT, startDay, endDay);
        }

        /** Returns the {@link PeriodOutcome.Kind} this context implies for the date,
         *  or {@code null} if the date is not covered by any skip or pause. */
        public PeriodOutcome.Kind excusedKind(long epochDay) {
            if (skipEpochDay != ABSENT && epochDay == skipEpochDay)
                return PeriodOutcome.Kind.SKIPPED;
            if (pauseStartEpochDay != ABSENT
                    && epochDay >= pauseStartEpochDay
                    && epochDay <= pauseEndEpochDay)
                return PeriodOutcome.Kind.PAUSED;
            return null;
        }

        /** Legacy helper — true when any excused kind applies. */
        public boolean isExcused(long epochDay) { return excusedKind(epochDay) != null; }
    }

    // -------------------------------------------------------------------------
    // Fields and constructors
    // -------------------------------------------------------------------------

    private final ScheduleRule rule;
    private final ZoneId zone;
    private final String effectiveRuleVersion; // may be null for legacy constructor

    /**
     * Preferred constructor.  The {@code context} pins the effective rule
     * version and the timezone that was active when this rule version became
     * effective.
     */
    public SchedulePeriodizer(ScheduleRule rule, PeriodizationContext context) {
        this.rule                 = Objects.requireNonNull(rule, "rule");
        Objects.requireNonNull(context, "context");
        this.zone                 = context.zone();
        this.effectiveRuleVersion = context.effectiveRuleVersion();
    }

    /**
     * Legacy / test constructor.  Callers that do not yet supply a full
     * {@link PeriodizationContext} may pass the zone directly.  The
     * {@code effectiveRuleVersion} in produced boundaries will be {@code "v0"}.
     */
    public SchedulePeriodizer(ScheduleRule rule, ZoneId zone) {
        this.rule                 = Objects.requireNonNull(rule, "rule");
        this.zone                 = Objects.requireNonNull(zone, "zone");
        this.effectiveRuleVersion = "v0";
    }

    // -------------------------------------------------------------------------
    // Primary typed API — Gap 2
    // -------------------------------------------------------------------------

    /**
     * Returns a {@link PeriodOutcome} with a distinct {@link PeriodOutcome.Kind}
     * for each non-obligation case.
     *
     * <ul>
     *   <li>{@link PeriodOutcome.Kind#PERIOD} — concrete boundary.</li>
     *   <li>{@link PeriodOutcome.Kind#REST_DAY} — SELECTED_WEEKDAYS rest day.</li>
     *   <li>{@link PeriodOutcome.Kind#SKIPPED} — one-off skip in context.</li>
     *   <li>{@link PeriodOutcome.Kind#PAUSED} — date inside a pause range.</li>
     * </ul>
     */
    public PeriodOutcome outcomeFor(LocalDate localDate, SkipContext skipContext) {
        Objects.requireNonNull(localDate, "localDate");
        Objects.requireNonNull(skipContext, "skipContext");
        long epochDay = localDate.toEpochDay();

        PeriodOutcome.Kind excused = skipContext.excusedKind(epochDay);
        if (excused != null) {
            return excused == PeriodOutcome.Kind.SKIPPED
                    ? PeriodOutcome.SKIPPED
                    : PeriodOutcome.PAUSED;
        }
        PeriodBoundary b = computeBoundary(localDate);
        return b == null ? PeriodOutcome.REST_DAY : PeriodOutcome.period(b);
    }

    /** Convenience overload with no skip/pause context. */
    public PeriodOutcome outcomeFor(LocalDate localDate) {
        return outcomeFor(localDate, SkipContext.NONE);
    }

    // -------------------------------------------------------------------------
    // Primary instant API
    // -------------------------------------------------------------------------

    /**
     * Derives the local date from the evaluation instant and the effective zone,
     * then delegates to {@link #outcomeFor(LocalDate, SkipContext)}.
     */
    public PeriodOutcome outcomeForInstant(Instant evaluationInstant, SkipContext skipContext) {
        Objects.requireNonNull(evaluationInstant, "evaluationInstant");
        LocalDate localDate = evaluationInstant.atZone(zone).toLocalDate();
        return outcomeFor(localDate, skipContext);
    }

    public PeriodOutcome outcomeForInstant(Instant evaluationInstant) {
        return outcomeForInstant(evaluationInstant, SkipContext.NONE);
    }

    // -------------------------------------------------------------------------
    // Legacy null API — kept for existing call-sites
    // -------------------------------------------------------------------------

    /** @deprecated Use {@link #outcomeFor(LocalDate, SkipContext)} instead. */
    @Deprecated
    public PeriodBoundary periodFor(Instant evaluationInstant, SkipContext skipContext) {
        PeriodOutcome o = outcomeForInstant(evaluationInstant, skipContext);
        return o.kind() == PeriodOutcome.Kind.PERIOD ? o.boundary() : null;
    }

    /** @deprecated Use {@link #outcomeForInstant(Instant)} instead. */
    @Deprecated
    public PeriodBoundary periodFor(Instant evaluationInstant) {
        return periodFor(evaluationInstant, SkipContext.NONE);
    }

    /** @deprecated Use {@link #outcomeFor(LocalDate, SkipContext)} instead. */
    @Deprecated
    public PeriodBoundary periodForLocalDate(LocalDate localDate, SkipContext skipContext) {
        PeriodOutcome o = outcomeFor(localDate, skipContext);
        return o.kind() == PeriodOutcome.Kind.PERIOD ? o.boundary() : null;
    }

    /** @deprecated Use {@link #outcomeFor(LocalDate)} instead. */
    @Deprecated
    public PeriodBoundary periodForLocalDate(LocalDate localDate) {
        return periodForLocalDate(localDate, SkipContext.NONE);
    }

    // -------------------------------------------------------------------------
    // Core boundary computation
    // -------------------------------------------------------------------------

    /** Returns null only for SELECTED_WEEKDAYS rest days. */
    private PeriodBoundary computeBoundary(LocalDate date) {
        return switch (rule.kind()) {
            case DAILY             -> dailyPeriod(date);
            case TIMES_PER_WEEK    -> weekPeriod(date, rule.frequencyCount(),
                                                 PeriodEvaluationEngine.ScheduleKind.TIMES_PER_WEEK);
            case SELECTED_WEEKDAYS -> selectedWeekdayPeriod(date);
            case WEEKLY_TOTAL      -> weekPeriod(date, rule.frequencyCount(),
                                                 PeriodEvaluationEngine.ScheduleKind.TIMES_PER_WEEK);
            case MONTHLY_PERIODIC  -> monthlyPeriod(date);
            case CUSTOM_INTERVAL   -> customIntervalPeriod(date);
        };
    }

    // -------------------------------------------------------------------------
    // DAILY
    // -------------------------------------------------------------------------

    private PeriodBoundary dailyPeriod(LocalDate date) {
        long startMs = dayStartMs(date);
        long endMs   = dayStartMs(date.plusDays(1));
        boolean partial = isPartialPeriod(date.toEpochDay(), date.toEpochDay());
        return new PeriodBoundary(date.format(DATE_FMT), startMs, endMs,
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

        // Thursday rule: find Thursday in the configured week, then read ISO fields.
        int daysToThursday = (DayOfWeek.THURSDAY.getValue() - rule.weekStart().isoValue() + 7) % 7;
        LocalDate thursday = wStart.plusDays(daysToThursday);
        int isoYear = thursday.get(java.time.temporal.IsoFields.WEEK_BASED_YEAR);
        int isoWeek = thursday.get(java.time.temporal.IsoFields.WEEK_OF_WEEK_BASED_YEAR);

        String key = String.format("%04d-W%02d-%s", isoYear, isoWeek, weekStartTag(rule.weekStart()));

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
        if (!rule.activeDays().contains(dow)) return null; // REST_DAY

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
        boolean partial = isPartialPeriod(monthStart.toEpochDay(), monthEnd.toEpochDay() - 1);
        return new PeriodBoundary(monthStart.format(MONTH_FMT), startMs, endMs,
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

        long startMs = dayStartMs(startDate);
        long endMs   = dayStartMs(endDate);

        String anchorStr = LocalDate.ofEpochDay(anchorDay).format(DATE_FMT);
        String key       = startDate.format(DATE_FMT) + "+" + anchorStr + "/" + intervalDays;

        boolean partial = isPartialPeriod(periodStartDay, periodEndDay - 1);
        return new PeriodBoundary(key, startMs, endMs,
                new PeriodEvaluationEngine.Schedule(PeriodEvaluationEngine.ScheduleKind.DAILY, 1),
                partial);
    }

    // -------------------------------------------------------------------------
    // Partial-period detection
    // -------------------------------------------------------------------------

    private boolean isPartialPeriod(long periodFirstDay, long periodLastDay) {
        long eff = rule.effectiveStartEpochDay();
        if (eff == Long.MIN_VALUE) return false;
        return eff > periodFirstDay && eff <= periodLastDay;
    }

    // -------------------------------------------------------------------------
    // Helpers
    // -------------------------------------------------------------------------

    private long dayStartMs(LocalDate date) {
        return date.atStartOfDay(zone).toInstant().toEpochMilli();
    }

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
