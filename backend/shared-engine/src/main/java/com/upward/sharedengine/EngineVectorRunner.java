package com.upward.sharedengine;

public final class EngineVectorRunner {
    private EngineVectorRunner() {
    }

    public static void main(String[] args) {
        if (args.length != 4) {
            throw new IllegalArgumentException(
                    "Usage: EngineVectorRunner <excused> <periodClosed> <qualifyingTotal> <target>"
            );
        }

        boolean excused = Boolean.parseBoolean(args[0]);
        boolean periodClosed = Boolean.parseBoolean(args[1]);
        int qualifyingTotal = Integer.parseInt(args[2]);
        int target = Integer.parseInt(args[3]);

        MinimumPeriodEngine.State state =
                MinimumPeriodEngine.evaluate(excused, periodClosed, qualifyingTotal, target);
        System.out.print(state.name());
    }
}
