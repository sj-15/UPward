package com.upward.sharedengine;

public final class MinimumPeriodEngine {
    public enum State {
        OPEN,
        MET,
        MISSED,
        EXCUSED
    }

    private MinimumPeriodEngine() {
    }

    public static State evaluate(
            boolean excused,
            boolean periodClosed,
            int qualifyingTotal,
            int target
    ) {
        if (excused) {
            return State.EXCUSED;
        }
        if (target < 0) {
            throw new IllegalArgumentException("target must not be negative");
        }
        if (qualifyingTotal < 0) {
            throw new IllegalArgumentException("qualifyingTotal must not be negative");
        }
        if (qualifyingTotal >= target) {
            return State.MET;
        }
        return periodClosed ? State.MISSED : State.OPEN;
    }
}
