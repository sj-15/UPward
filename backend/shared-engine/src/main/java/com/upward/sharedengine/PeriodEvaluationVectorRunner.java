package com.upward.sharedengine;

import java.math.BigDecimal;

public final class PeriodEvaluationVectorRunner {
    private PeriodEvaluationVectorRunner() {
    }

    public static void main(String[] args) {
        if (args.length != 11) {
            throw new IllegalArgumentException(
                    "Usage: PeriodEvaluationVectorRunner <periodKey> <ruleVersion> <startMs> <endMs> "
                            + "<evaluationMs> <excused> <targetKind> <lowerBound|-> <upperBound|-> "
                            + "<qualifyingTotal> <dataAvailability>"
            );
        }

        PeriodEvaluationEngine.TargetKind targetKind =
                PeriodEvaluationEngine.TargetKind.valueOf(args[6]);
        BigDecimal lowerBound = decimalOrNull(args[7]);
        BigDecimal upperBound = decimalOrNull(args[8]);
        var target = new PeriodEvaluationEngine.Target(targetKind, lowerBound, upperBound);
        var input = new PeriodEvaluationEngine.Input(
                args[0],
                args[1],
                Long.parseLong(args[2]),
                Long.parseLong(args[3]),
                Long.parseLong(args[4]),
                Boolean.parseBoolean(args[5]),
                target,
                new BigDecimal(args[9]),
                PeriodEvaluationEngine.DataAvailability.valueOf(args[10])
        );
        var result = PeriodEvaluationEngine.evaluate(input);
        System.out.print(result.state().name() + "|" + result.reason().name());
    }

    private static BigDecimal decimalOrNull(String value) {
        return "-".equals(value) ? null : new BigDecimal(value);
    }
}
