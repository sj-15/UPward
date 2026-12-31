package com.upward.sharedengine;

import java.time.*;
import java.time.format.DateTimeFormatter;
import java.time.temporal.IsoFields;
import java.time.temporal.TemporalAdjusters;
import java.util.Objects;

/**
 * Derives the {@link PeriodBoundary} that contains a given evaluation instant
 * for a habit described by a {@link ScheduleRule}.
 *
 * <h2>Design contract</h2>
 * <ul>
 *   <li>All boundary calculations use the IANA time zone supplied by the
 *       caller; the evaluator sees only UTC epoch-millisecond instants.</li>
 *   <li>Week-start is configurable.  ISO 8601 (Monday) is the default; Sunday
 *       is used for locales that prefer it.  The period key embeds a short
 *       tag so keys from different week-start configurations do not collide.</li>
 *   <li>Monthly periods span from the first instant of a calendar month to the
 *       first instant of the next month in the user's time zone.</li>
 *   <li>Custom-interval periods start at the anchor date and repeat every
 *       {@link ScheduleRule#intervalDays()} days.  The anchor is treated as
 *       epoch-day 0 for modulo arithmetic, so boundaries are always
 *       deterministic given the same anchor and interval.</li>
 *   <li>SELECTED_WEEKDAYS: each active weekday is its own one-day period,
 *       identical to DAILY.  Days not in the active set return
 *       {@code null} from {@link #periodFor} to signal "rest day — no
 *       obligation."</li>
 * </ul>
 *
 * <h2>Thread safety</h2>
 * Instances are stateless and safe for concurrent use.
 */
public final class SchedulePeriodizer {

    private static final DateTimeFormatter DATE_FMT =
            DateTimeFormatter.ofPattern("yyyy-MM-dd");
    private static final DateTimeFormatter MONTH_FMT =
            DateTimeFormatter.ofPattern("yyyy-MM");

    private final ScheduleRule rule;
    private final ZoneId zone;

    public SchedulePeriodizer(ScheduleRule rule, ZoneId zone) {
        this.rule = Objects.requireNonNull(rule, "rule");
        this.zone = Objects.requireNonNull(zone, "zone");
    }

    /**
     * Returns the {@link PeriodBoundary} that contains {@code evaluationInstant},
     * or {@code null} when the schedule has no obligation on the local calendar
     * date of the instant (rest day for SELECTED_WEEKDAYS or future custom
     * interval not yet started).
     *
     * @param evaluationInstant the moment to periodize (must not be null)
     */
    public PeriodBoundary periodFor(Instant evaluationInstant) {
        Objects.requireNonNull(evaluationInstant, "evaluationInstant");
        ZonedDateTime local = evaluationInstant.atZone(zone);
        return switch (rule.kind()) {
            case DAILY             -> dailyPeriod(local);
            case TIMES_PER_WEEK    -> weekPeriod(local, rule.frequencyCount(),
                                                 PeriodEvaluationEngine.ScheduleKind.TIMES_PER_WEEK);
            case SELECTED_WEEKDAYS -> selectedWeekdayPeriod(local);
            case WEEKLY_TOTAL      -> weekPeriod(local, rule.frequencyCount(),
                                                 PeriodEvaluationEngine.ScheduleKind.TIMES_PER_WEEK);
            case MONTHLY_PERIODIC  -> monthlyPeriod(local);
            case CUSTOM_INTERVAL   -> customIntervalPeriod(local);
        };
    }

    // -------------------------------------------------------------------------
    // DAILY
    // -------------------------------------------------------------------------

    private PeriodBoundary dailyPeriod(ZonedDateTime local) {
        LocalDate date = local.toLocalDate();
        long startMs  = dayStartMs(date);
        long endMs    = dayStartMs(date.plusDays(1));
        String key    = date.format(DATE_FMT);
        return new PeriodBoundary(key, startMs, endMs,
                new PeriodEvaluationEngine.Schedule(
                        PeriodEvaluationEngine.ScheduleKind.DAILY, 1));
    }

    // -------------------------------------------------------------------------
    // TIMES_PER_WEEK / WEEKLY_TOTAL
    // -------------------------------------------------------------------------

    private PeriodBoundary weekPeriod(
            ZonedDateTime local,
            int frequencyCount,
            PeriodEvaluationEngine.ScheduleKind scheduleKind) {
        LocalDate date     = local.toLocalDate();
        LocalDate weekStart = weekStartDate(date);
        LocalDate weekEnd   = weekStart.plusDays(7);

        long startMs = dayStartMs(weekStart);
        long endMs   = dayStartMs(weekEnd);

        // Key: ISO-week + week-start tag so Mon-start and Sun-start keys differ.
        // Format: 2026-W52-mon  or  2026-W52-sun
        // For mid-year dates the ISO year might differ from the calendar year;
        // we use the calendar year of weekStart to keep the key human-readable
        // and stable across the week.
        String weekTag  = weekStartTag(rule.weekStart());
        // Use the ISO week number of the week start date for consistency.
        int isoWeek     = weekStart.get(IsoFields.WEEK_OF_WEEK_BASED_YEAR);
        int isoYear     = weekStart.get(IsoFields.WEEK_BASED_YEAR);
        String key      = String.format("%04d-W%02d-%s", isoYear, isoWeek, weekTag);

        return new PeriodBoundary(key, startMs, endMs,
                new PeriodEvaluationEngine.Schedule(scheduleKind, frequencyCount));
    }

    // -------------------------------------------------------------------------
    // SELECTED_WEEKDAYS
    // -------------------------------------------------------------------------

    /**
     * Returns {@code null} if the local date is not an active day for this
     * schedule (i.e. a rest day).
     */
    private PeriodBoundary selectedWeekdayPeriod(ZonedDateTime local) {
        LocalDate date     = local.toLocalDate();
        DayOfWeek javaDow  = date.getDayOfWeek();
        ScheduleRule.DayOfWeek dow =
                ScheduleRule.DayOfWeek.fromIso(javaDow.getValue());
        if (!rule.activeDays().contains(dow)) {
            return null; // rest day — no obligation
        }
        // Active day: same boundary as a plain DAILY period.
        long startMs = dayStartMs(date);
        long endMs   = dayStartMs(date.plusDays(1));
        String key   = date.format(DATE_FMT);
        return new PeriodBoundary(key, startMs, endMs,
                new PeriodEvaluationEngine.Schedule(
                        PeriodEvaluationEngine.ScheduleKind.DAILY, 1));
    }

    // -------------------------------------------------------------------------
    // MONTHLY_PERIODIC
    // -------------------------------------------------------------------------

    private PeriodBoundary monthlyPeriod(ZonedDateTime local) {
        LocalDate date       = local.toLocalDate();
        LocalDate monthStart = date.withDayOfMonth(1);
        LocalDate monthEnd   = monthStart.plusMonths(1);

        long startMs = dayStartMs(monthStart);
        long endMs   = dayStartMs(monthEnd);
        String key   = monthStart.format(MONTH_FMT);

        // A monthly period uses TIMES_PER_WEEK=1 as a passthrough; the evaluator
        // only needs to know the schedule kind for the streak fold (issue #12).
        // We repurpose TIMES_PER_WEEK with frequencyCount=1 as the wire-safe
        // ScheduleKind until issue #12 introduces MONTHLY_PERIODIC to the enum.
        // The key format "yyyy-MM" distinguishes it from weekly keys.
        return new PeriodBoundary(key, startMs, endMs,
                new PeriodEvaluationEngine.Schedule(
                        PeriodEvaluationEngine.ScheduleKind.TIMES_PER_WEEK, 1));
    }

    // -------------------------------------------------------------------------
    // CUSTOM_INTERVAL
    // -------------------------------------------------------------------------

    private PeriodBoundary customIntervalPeriod(ZonedDateTime local) {
        long epochDay      = local.toLocalDate().toEpochDay();
        long anchorDay     = rule.anchorEpochDay();
        int  intervalDays  = rule.intervalDays();

        // Position of epochDay relative to anchor, clamped to non-negative.
        long delta         = epochDay - anchorDay;
        // For dates before the anchor we treat the anchor as the first period start.
        if (delta < 0) delta = 0;

        long periodIndex   = delta / intervalDays;
        long periodStartDay= anchorDay + periodIndex * intervalDays;
        long periodEndDay  = periodStartDay + intervalDays;

        LocalDate startDate = LocalDate.ofEpochDay(periodStartDay);
        LocalDate endDate   = LocalDate.ofEpochDay(periodEndDay);

        long startMs = dayStartMs(startDate);
        long endMs   = dayStartMs(endDate);

        // Key: anchor-date/intervalDays  e.g.  "2026-12-29/2"
        String anchorStr = LocalDate.ofEpochDay(anchorDay).format(DATE_FMT);
        String key       = anchorStr + "/" + intervalDays;

        // The period key needs to be unique per period, not per anchor.
        // Append the period start date so each period has its own key.
        String uniqueKey = startDate.format(DATE_FMT) + "+" + anchorStr + "/" + intervalDays;

        return new PeriodBoundary(uniqueKey, startMs, endMs,
                new PeriodEvaluationEngine.Schedule(
                        PeriodEvaluationEngine.ScheduleKind.DAILY, 1));
    }

    // -------------------------------------------------------------------------
    // Helpers
    // -------------------------------------------------------------------------

    /** UTC epoch-milliseconds of midnight (00:00:00.000) in {@link #zone} for {@code date}. */
    private long dayStartMs(LocalDate date) {
        return date.atStartOfDay(zone).toInstant().toEpochMilli();
    }

    /**
     * Returns the Monday (or configured week-start day) on or before {@code date}.
     */
    private LocalDate weekStartDate(LocalDate date) {
        DayOfWeek targetJavaDow = DayOfWeek.of(rule.weekStart().isoValue());
        return date.with(TemporalAdjusters.previousOrSame(targetJavaDow));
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
