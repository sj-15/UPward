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
 *
 * <p>Aggregation is measurement-aware:
 * <ul>
 *   <li>{@link MeasurementKind#OCCURRENCE} — each distinct record contributes
 *       {@code 1} regardless of its stored value.  Use for boolean/occurrence
 *       habits (e.g. did the user perform the habit at all?).</li>
 *   <li>{@link MeasurementKind#VALUE} — each distinct record contributes its
 *       decimal value.  Use for countable, duration, quantity and currency
 *       habits (e.g. pages read, minutes exercised, litres drunk).</li>
 * </ul>
 */
public final class PeriodAggregator {

    /**
     * Controls how individual record values are combined into the period total.
     */
    public enum MeasurementKind {
        /**
         * Each distinct qualifying record counts as one occurrence regardless
         * of the value it carries.  Corresponds to the {@code BOOLEAN}
         * measurement type in the habit schema.
         */
        OCCURRENCE,

        /**
         * Each distinct qualifying record contributes its decimal value to the
         * total.  Corresponds to {@code COUNT}, {@code DURATION},
         * {@code QUANTITY} and {@code CURRENCY} measurement types.
         */
        VALUE,
    }

    private final String periodKey;
    private final MeasurementKind measurementKind;
    private final Map<String, BigDecimal> seen = new LinkedHashMap<>();

    public PeriodAggregator(String periodKey, MeasurementKind measurementKind) {
        if (periodKey == null || periodKey.isBlank()) {
            throw new IllegalArgumentException("periodKey must not be blank");
        }
        this.periodKey = periodKey;
        this.measurementKind = Objects.requireNonNull(measurementKind, "measurementKind");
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
        if (!seen.containsKey(record.recordId())) {
            BigDecimal contribution = measurementKind == MeasurementKind.OCCURRENCE
                    ? BigDecimal.ONE
                    : record.value();
            seen.put(record.recordId(), contribution);
        }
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
     * Returns the sum of all deduplicated contributions.
     * For {@link MeasurementKind#OCCURRENCE} this is the count of distinct records.
     * For {@link MeasurementKind#VALUE} this is the sum of their decimal values.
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
