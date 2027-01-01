package com.upward.sharedengine;

import java.time.ZoneId;
import java.util.Objects;

/**
 * Immutable context that pins an effective rule version and the timezone that
 * was active when that rule version was in force.
 *
 * <h2>Problem it solves (Gap 1)</h2>
 * <p>A user may change their profile timezone or their schedule parameters over
 * time.  Each change produces a new rule version with its own
 * {@link ScheduleRule#effectiveStartEpochDay()}.  A historical period must be
 * periodized with the rule version and timezone that were in effect when those
 * records were ingested, not with today's configuration.
 *
 * <p>This class represents <em>one version</em>.  The caller (ledger service,
 * issue #12) is responsible for maintaining the ordered list of
 * {@code PeriodizationContext} values and selecting the correct one for each
 * historical date.  This periodizer consumes one context at a time so it
 * remains a pure function and can be tested with no persistence layer.
 *
 * <h2>Ownership contract</h2>
 * <ul>
 *   <li>Each {@code PeriodizationContext} is valid from
 *       {@link #effectiveFromEpochDay()} (inclusive) until the
 *       {@code effectiveFromEpochDay} of the next version in the ordered
 *       history, exclusive.  The caller is responsible for that selection.</li>
 *   <li>The {@link #zone()} field is the timezone <em>as it was when this rule
 *       version became effective</em>.  Using the current profile timezone for
 *       historical periods would re-derive boundaries incorrectly after a
 *       timezone change.</li>
 *   <li>The {@link #effectiveRuleVersion()} string is opaque to the periodizer
 *       and is carried through to {@link PeriodBoundary} for downstream
 *       consumers such as the evaluator and streak fold.</li>
 * </ul>
 */
public final class PeriodizationContext {

    private final String effectiveRuleVersion;
    private final long   effectiveFromEpochDay;
    private final ZoneId zone;

    public PeriodizationContext(
            String effectiveRuleVersion,
            long   effectiveFromEpochDay,
            ZoneId zone) {
        if (effectiveRuleVersion == null || effectiveRuleVersion.isBlank()) {
            throw new IllegalArgumentException("effectiveRuleVersion must not be blank");
        }
        this.effectiveRuleVersion  = effectiveRuleVersion;
        this.effectiveFromEpochDay = effectiveFromEpochDay;
        this.zone                  = Objects.requireNonNull(zone, "zone");
    }

    /** Opaque version identifier, carried into {@link PeriodBoundary}. */
    public String effectiveRuleVersion()  { return effectiveRuleVersion; }

    /**
     * First local epoch-day for which this context is valid (inclusive).
     * The caller uses this to select the correct context for a given date.
     */
    public long effectiveFromEpochDay()   { return effectiveFromEpochDay; }

    /**
     * The IANA timezone that was active when this rule version became effective.
     * Must not be updated when the user later changes their profile timezone;
     * create a new {@code PeriodizationContext} for that change instead.
     */
    public ZoneId zone()                  { return zone; }

    @Override
    public String toString() {
        return "PeriodizationContext{version='" + effectiveRuleVersion
                + "', from=" + effectiveFromEpochDay
                + ", zone=" + zone.getId() + '}';
    }
}
