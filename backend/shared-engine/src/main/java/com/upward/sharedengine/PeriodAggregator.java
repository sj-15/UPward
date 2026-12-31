package com.upward.sharedengine;

import java.math.BigDecimal;
import java.util.Collection;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Objects;

/**
 * Aggregates qualifying records for one period into the {@code qualifyingTotal}
 * consumed by {@link PeriodEvaluationEngine}.
 *
 * <p>Deduplication is by record id: if the same id appears more than once (for
 * example because an offline sync delivered duplicate entries) only the first
 * occurrence is counted.  Later occurrences with the same id are silently
 * ignored regardless of their value.
 *
 * <p>All records must carry the same {@code periodKey}.  Records for a
 * different period are rejected immediately so a caller cannot accidentally
 * contaminate a period's total with data from an adjacent one.
 */
public final class PeriodAggregator {

    private final String periodKey;
    private final Map<String, BigDecimal> seen = new LinkedHashMap<>();

    public PeriodAggregator(String periodKey) {
        if (periodKey == null || periodKey.isBlank()) {
            throw new IllegalArgumentException("periodKey must not be blank");
        }
        this.periodKey = periodKey;
    }

    /**
     * Adds one record.  Returns {@code this} for fluent chaining.
     *
     * @throws IllegalArgumentException if the record's period key does not
     *         match this aggregator's period key
     */
    public PeriodAggregator add(QualifyingRecord record) {
        Objects.requireNonNull(record, "record");
        if (!periodKey.equals(record.periodKey())) {
            throw new IllegalArgumentException(
                    "record period key '" + record.periodKey()
                            + "' does not match aggregator period key '" + periodKey + "'");
        }
        seen.putIfAbsent(record.recordId(), record.value());
        return this;
    }

    /**
     * Adds all records in the collection.  Returns {@code this} for fluent
     * chaining.
     */
    public PeriodAggregator addAll(Collection<QualifyingRecord> records) {
        Objects.requireNonNull(records, "records");
        for (QualifyingRecord r : records) {
            add(r);
        }
        return this;
    }

    /**
     * Returns the sum of all deduplicated record values.
     */
    public BigDecimal total() {
        return seen.values().stream()
                .reduce(BigDecimal.ZERO, BigDecimal::add);
    }

    /**
     * Returns the number of distinct records (after deduplication).
     */
    public int distinctCount() {
        return seen.size();
    }
}
