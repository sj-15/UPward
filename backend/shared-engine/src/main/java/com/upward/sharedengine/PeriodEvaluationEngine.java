package com.upward.sharedengine;

import java.math.BigDecimal;
import java.util.Objects;

/** Pure period-state evaluator over an already normalized period snapshot. */
public final class PeriodEvaluationEngine {
    public enum State {
        OPEN,
        MET,
        MISSED,
        EXCUSED,
        UNCONFIRMED,
        AWAITING_DATA
    }

    public enum Reason {
        PERIOD_NOT_STARTED,
        PERIOD_OPEN,
        TARGET_REACHED,
        SOURCE_DATA_PENDING,
        CONFIRMATION_REQUIRED,
        TARGET_MET_AT_CLOSE,
        TARGET_NOT_MET_AT_CLOSE,
        EXCUSED_BY_RULE
    }

    public enum TargetKind {
        MINIMUM,
        MAXIMUM,
        RANGE
    }

    public enum DataAvailability {
        COMPLETE,
        UNCONFIRMED,
        AWAITING_DATA
    }

    public static final class Target {
        private final TargetKind kind;
        private final BigDecimal lowerBound;
        private final BigDecimal upperBound;

        public Target(TargetKind kind, BigDecimal lowerBound, BigDecimal upperBound) {
            this.kind = Objects.requireNonNull(kind, "kind");
            this.lowerBound = lowerBound;
            this.upperBound = upperBound;
            switch (kind) {
                case MINIMUM -> {
                    requireNonNegative(lowerBound, "minimum target");
                    if (upperBound != null) {
                        throw new IllegalArgumentException("minimum target must not have an upper bound");
                    }
                }
                case MAXIMUM -> {
                    requireNonNegative(upperBound, "maximum target");
                    if (lowerBound != null) {
                        throw new IllegalArgumentException("maximum target must not have a lower bound");
                    }
                }
                case RANGE -> {
                    requireNonNegative(lowerBound, "range lower bound");
                    requireNonNegative(upperBound, "range upper bound");
                    if (lowerBound.compareTo(upperBound) > 0) {
                        throw new IllegalArgumentException("range lower bound must not exceed upper bound");
                    }
                }
            }
        }

        public TargetKind kind() {
            return kind;
        }

        public BigDecimal lowerBound() {
            return lowerBound;
        }

        public BigDecimal upperBound() {
            return upperBound;
        }

        public static Target minimum(BigDecimal target) {
            return new Target(TargetKind.MINIMUM, target, null);
        }

        public static Target maximum(BigDecimal target) {
            return new Target(TargetKind.MAXIMUM, null, target);
        }

        public static Target range(BigDecimal lowerBound, BigDecimal upperBound) {
            return new Target(TargetKind.RANGE, lowerBound, upperBound);
        }
    }

    public static final class Input {
        private final String periodKey;
        private final String effectiveRuleVersion;
        private final long periodStartEpochMillis;
        private final long periodEndExclusiveEpochMillis;
        private final long evaluationInstantEpochMillis;
        private final boolean excused;
        private final Target target;
        private final BigDecimal qualifyingTotal;
        private final DataAvailability dataAvailability;

        public Input(
                String periodKey,
                String effectiveRuleVersion,
                long periodStartEpochMillis,
                long periodEndExclusiveEpochMillis,
                long evaluationInstantEpochMillis,
                boolean excused,
                Target target,
                BigDecimal qualifyingTotal,
                DataAvailability dataAvailability
        ) {
            if (periodKey == null || periodKey.isBlank()) {
                throw new IllegalArgumentException("periodKey must not be blank");
            }
            if (effectiveRuleVersion == null || effectiveRuleVersion.isBlank()) {
                throw new IllegalArgumentException("effectiveRuleVersion must not be blank");
            }
            if (periodEndExclusiveEpochMillis <= periodStartEpochMillis) {
                throw new IllegalArgumentException("period end must be after period start");
            }
            Objects.requireNonNull(target, "target");
            requireNonNegative(qualifyingTotal, "qualifying total");
            Objects.requireNonNull(dataAvailability, "dataAvailability");

            this.periodKey = periodKey;
            this.effectiveRuleVersion = effectiveRuleVersion;
            this.periodStartEpochMillis = periodStartEpochMillis;
            this.periodEndExclusiveEpochMillis = periodEndExclusiveEpochMillis;
            this.evaluationInstantEpochMillis = evaluationInstantEpochMillis;
            this.excused = excused;
            this.target = target;
            this.qualifyingTotal = qualifyingTotal;
            this.dataAvailability = dataAvailability;
        }

        public String periodKey() {
            return periodKey;
        }

        public String effectiveRuleVersion() {
            return effectiveRuleVersion;
        }

        public long periodStartEpochMillis() {
            return periodStartEpochMillis;
        }

        public long periodEndExclusiveEpochMillis() {
            return periodEndExclusiveEpochMillis;
        }

        public long evaluationInstantEpochMillis() {
            return evaluationInstantEpochMillis;
        }

        public boolean excused() {
            return excused;
        }

        public Target target() {
            return target;
        }

        public BigDecimal qualifyingTotal() {
            return qualifyingTotal;
        }

        public DataAvailability dataAvailability() {
            return dataAvailability;
        }
    }

    public static final class Result {
        private final String periodKey;
        private final String effectiveRuleVersion;
        private final State state;
        private final Reason reason;

        public Result(String periodKey, String effectiveRuleVersion, State state, Reason reason) {
            this.periodKey = Objects.requireNonNull(periodKey, "periodKey");
            this.effectiveRuleVersion = Objects.requireNonNull(effectiveRuleVersion, "effectiveRuleVersion");
            this.state = Objects.requireNonNull(state, "state");
            this.reason = Objects.requireNonNull(reason, "reason");
        }

        public String periodKey() {
            return periodKey;
        }

        public String effectiveRuleVersion() {
            return effectiveRuleVersion;
        }

        public State state() {
            return state;
        }

        public Reason reason() {
            return reason;
        }
    }

    private PeriodEvaluationEngine() {
    }

    public static Result evaluate(Input input) {
        Objects.requireNonNull(input, "input");

        if (input.evaluationInstantEpochMillis() < input.periodStartEpochMillis()) {
            return result(input, State.OPEN, Reason.PERIOD_NOT_STARTED);
        }
        if (input.excused()) {
            return result(input, State.EXCUSED, Reason.EXCUSED_BY_RULE);
        }

        boolean closed = input.evaluationInstantEpochMillis() >= input.periodEndExclusiveEpochMillis();
        Target target = input.target();

        // A minimum target is monotonic: once its qualifying total is reached,
        // later data cannot make the period unmet.
        if (target.kind() == TargetKind.MINIMUM
                && input.qualifyingTotal().compareTo(target.lowerBound()) >= 0) {
            return result(input, State.MET, Reason.TARGET_REACHED);
        }

        if (input.dataAvailability() == DataAvailability.AWAITING_DATA) {
            return result(input, State.AWAITING_DATA, Reason.SOURCE_DATA_PENDING);
        }
        if (!closed) {
            return result(input, State.OPEN, Reason.PERIOD_OPEN);
        }
        if (input.dataAvailability() == DataAvailability.UNCONFIRMED) {
            return result(input, State.UNCONFIRMED, Reason.CONFIRMATION_REQUIRED);
        }

        boolean met = switch (target.kind()) {
            case MINIMUM -> input.qualifyingTotal().compareTo(target.lowerBound()) >= 0;
            case MAXIMUM -> input.qualifyingTotal().compareTo(target.upperBound()) <= 0;
            case RANGE -> input.qualifyingTotal().compareTo(target.lowerBound()) >= 0
                    && input.qualifyingTotal().compareTo(target.upperBound()) <= 0;
        };
        return met
                ? result(input, State.MET, Reason.TARGET_MET_AT_CLOSE)
                : result(input, State.MISSED, Reason.TARGET_NOT_MET_AT_CLOSE);
    }

    private static Result result(Input input, State state, Reason reason) {
        return new Result(input.periodKey(), input.effectiveRuleVersion(), state, reason);
    }

    private static void requireNonNegative(BigDecimal value, String name) {
        if (value == null) {
            throw new IllegalArgumentException(name + " is required");
        }
        if (value.signum() < 0) {
            throw new IllegalArgumentException(name + " must not be negative");
        }
    }
}
