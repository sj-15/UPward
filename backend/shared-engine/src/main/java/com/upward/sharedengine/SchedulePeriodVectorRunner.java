package com.upward.sharedengine;

import java.time.Instant;
import java.time.ZoneId;
import java.util.Arrays;
import java.util.List;
import java.util.stream.Collectors;

/**
 * CLI runner for parity testing.
 *
 * <p>Arguments (positional, 8 total):
 * <ol>
 *   <li>scheduleKind  — DAILY | TIMES_PER_WEEK | SELECTED_WEEKDAYS |
 *                       WEEKLY_TOTAL | MONTHLY_PERIODIC | CUSTOM_INTERVAL</li>
 *   <li>timeZone      — IANA zone id, e.g. UTC or Asia/Kolkata</li>
 *   <li>weekStart     — MONDAY | TUESDAY | … | SUNDAY</li>
 *   <li>frequencyCount — integer</li>
 *   <li>activeDays    — comma-separated MONDAY,… or "-" for none</li>
 *   <li>intervalDays  — integer (CUSTOM_INTERVAL); "1" otherwise</li>
 *   <li>anchorEpochDay — long (CUSTOM_INTERVAL); "0" otherwise</li>
 *   <li>evaluationInstantMs — long, UTC epoch-milliseconds</li>
 * </ol>
 *
 * <p>Output (stdout, no trailing newline):
 * <ul>
 *   <li>REST_DAY — when periodFor returns null</li>
 *   <li>periodKey|startMs|endMs|scheduleKind|frequencyCount — otherwise</li>
 * </ul>
 */
public final class SchedulePeriodVectorRunner {
    private SchedulePeriodVectorRunner() {}

    public static void main(String[] args) {
        if (args.length != 8) {
            throw new IllegalArgumentException(
                    "Usage: SchedulePeriodVectorRunner <scheduleKind> <timeZone> <weekStart> "
                            + "<frequencyCount> <activeDays|-> <intervalDays> <anchorEpochDay> "
                            + "<evaluationInstantMs>");
        }

        ScheduleRule.Kind kind = ScheduleRule.Kind.valueOf(args[0]);
        ZoneId zone            = ZoneId.of(args[1]);
        ScheduleRule.DayOfWeek weekStart = ScheduleRule.DayOfWeek.valueOf(args[2]);
        int frequencyCount     = Integer.parseInt(args[3]);
        List<ScheduleRule.DayOfWeek> activeDays = parseActiveDays(args[4]);
        int intervalDays       = Integer.parseInt(args[5]);
        long anchorEpochDay    = Long.parseLong(args[6]);
        long evaluationMs      = Long.parseLong(args[7]);

        ScheduleRule rule = switch (kind) {
            case DAILY            -> ScheduleRule.daily();
            case TIMES_PER_WEEK   -> ScheduleRule.timesPerWeek(frequencyCount, weekStart);
            case SELECTED_WEEKDAYS -> ScheduleRule.selectedWeekdays(activeDays, weekStart);
            case WEEKLY_TOTAL     -> ScheduleRule.weeklyTotal(frequencyCount, weekStart);
            case MONTHLY_PERIODIC -> ScheduleRule.monthlyPeriodic();
            case CUSTOM_INTERVAL  -> ScheduleRule.customInterval(intervalDays, anchorEpochDay);
        };

        SchedulePeriodizer periodizer = new SchedulePeriodizer(rule, zone);
        PeriodBoundary boundary = periodizer.periodFor(Instant.ofEpochMilli(evaluationMs));

        if (boundary == null) {
            System.out.print("REST_DAY");
        } else {
            System.out.print(
                    boundary.periodKey() + "|"
                    + boundary.startEpochMillis() + "|"
                    + boundary.endExclusiveEpochMillis() + "|"
                    + boundary.schedule().kind().name() + "|"
                    + boundary.schedule().frequencyCount()
            );
        }
    }

    private static List<ScheduleRule.DayOfWeek> parseActiveDays(String s) {
        if ("-".equals(s)) return List.of();
        return Arrays.stream(s.split(","))
                .map(String::trim)
                .map(ScheduleRule.DayOfWeek::valueOf)
                .collect(Collectors.toList());
    }
}
