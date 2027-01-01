package com.upward.sharedengine;

import java.time.*;
import java.util.Arrays;
import java.util.List;
import java.util.stream.Collectors;

/**
 * CLI runner for schedule period parity testing.
 *
 * <p>Arguments (positional, 11 total):
 * <ol>
 *   <li>scheduleKind</li>
 *   <li>timeZone</li>
 *   <li>weekStart</li>
 *   <li>frequencyCount</li>
 *   <li>activeDays (comma-separated, or "-")</li>
 *   <li>intervalDays</li>
 *   <li>anchorEpochDay</li>
 *   <li>effectiveStartEpochDay (or "-" for none)</li>
 *   <li>skipEpochDay (or "-")</li>
 *   <li>pauseStartEpochDay (or "-")</li>
 *   <li>evaluationInstantMs</li>
 * </ol>
 *
 * <p>Output (stdout, no trailing newline):
 * <ul>
 *   <li>{@code REST_DAY} — null return (rest day, skip or pause)</li>
 *   <li>{@code PARTIAL:<key>|<start>|<end>|<scheduleKind>|<freq>} — partial period</li>
 *   <li>{@code <key>|<start>|<end>|<scheduleKind>|<freq>} — normal period</li>
 * </ul>
 */
public final class SchedulePeriodVectorRunner {
    private SchedulePeriodVectorRunner() {}

    public static void main(String[] args) {
        if (args.length != 11) {
            throw new IllegalArgumentException(
                    "Usage: SchedulePeriodVectorRunner <scheduleKind> <timeZone> <weekStart> "
                            + "<frequencyCount> <activeDays|-> <intervalDays> <anchorEpochDay> "
                            + "<effectiveStartEpochDay|-> <skipEpochDay|-> <pauseStartEpochDay|-> "
                            + "<evaluationInstantMs>");
        }

        ScheduleRule.Kind kind = ScheduleRule.Kind.valueOf(args[0]);
        ZoneId zone            = ZoneId.of(args[1]);
        ScheduleRule.DayOfWeek weekStart = ScheduleRule.DayOfWeek.valueOf(args[2]);
        int frequencyCount     = Integer.parseInt(args[3]);
        List<ScheduleRule.DayOfWeek> activeDays = parseActiveDays(args[4]);
        int intervalDays       = Integer.parseInt(args[5]);
        long anchorEpochDay    = Long.parseLong(args[6]);
        long effectiveStart    = parseLongOrMin(args[7]);
        long skipEpochDay      = parseLongOrMin(args[8]);
        long pauseStart        = parseLongOrMin(args[9]);
        long evaluationMs      = Long.parseLong(args[10]);

        ScheduleRule.Builder builder = new ScheduleRule.Builder(kind)
                .frequencyCount(frequencyCount)
                .weekStart(weekStart)
                .activeDays(activeDays.isEmpty() ? null : activeDays)
                .intervalDays(intervalDays)
                .anchorEpochDay(anchorEpochDay);
        if (effectiveStart != Long.MIN_VALUE) {
            builder.effectiveStartEpochDay(effectiveStart);
        }
        ScheduleRule rule = builder.build();

        SchedulePeriodizer.SkipContext skipCtx;
        if (skipEpochDay != Long.MIN_VALUE) {
            skipCtx = SchedulePeriodizer.SkipContext.skip(skipEpochDay);
        } else if (pauseStart != Long.MIN_VALUE) {
            // pauseEnd not in args for simplicity; use same day (one-day pause).
            skipCtx = SchedulePeriodizer.SkipContext.pause(pauseStart, pauseStart);
        } else {
            skipCtx = SchedulePeriodizer.SkipContext.NONE;
        }

        SchedulePeriodizer periodizer = new SchedulePeriodizer(rule, zone);
        PeriodOutcome outcome = periodizer.outcomeFor(
                Instant.ofEpochMilli(evaluationMs).atZone(zone).toLocalDate(), skipCtx);

        if (outcome.kind() != PeriodOutcome.Kind.PERIOD) {
            System.out.print(outcome.kind().name()); // REST_DAY, SKIPPED, PAUSED
        } else {
            PeriodBoundary boundary = outcome.boundary();
            String prefix = boundary.isPartial() ? "PARTIAL:" : "";
            System.out.print(
                    prefix
                    + boundary.periodKey() + "|"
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

    private static long parseLongOrMin(String s) {
        return "-".equals(s) ? Long.MIN_VALUE : Long.parseLong(s);
    }
}
