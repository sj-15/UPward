package com.upward.sharedengine;

import java.math.BigDecimal;
import java.util.Objects;

/**
 * A single qualifying record that contributes to a period's total.
 *
 * <p>Records are uniquely identified by their {@code recordId}.  The
 * aggregator deduplicates by id, so submitting the same record twice has the
 * same effect as submitting it once.
 *
 * <p>The {@code periodKey} must match the period being aggregated.  Records
 * from other periods are rejected.
 */
public final class QualifyingRecord {

    private final String recordId;
    private final String periodKey;
    private final BigDecimal value;

    public QualifyingRecord(String recordId, String periodKey, BigDecimal value) {
        if (recordId == null || recordId.isBlank()) {
            throw new IllegalArgumentException("recordId must not be blank");
        }
        if (periodKey == null || periodKey.isBlank()) {
            throw new IllegalArgumentException("periodKey must not be blank");
        }
        Objects.requireNonNull(value, "value");
        if (value.signum() < 0) {
            throw new IllegalArgumentException("value must not be negative");
        }
        this.recordId = recordId;
        this.periodKey = periodKey;
        this.value = value;
    }

    public String recordId() {
        return recordId;
    }

    public String periodKey() {
        return periodKey;
    }

    public BigDecimal value() {
        return value;
    }
}
