package com.upward.server.onboarding;

import com.upward.server.onboarding.OnboardingState.DomainSelection;
import com.upward.server.onboarding.OnboardingState.Step;
import com.upward.server.onboarding.OnboardingState.WeekStartDay;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.Set;
import java.util.UUID;

@Repository
class OnboardingRepository {
    private final JdbcTemplate jdbcTemplate;

    OnboardingRepository(JdbcTemplate jdbcTemplate) {
        this.jdbcTemplate = jdbcTemplate;
    }

    OnboardingState find(UUID accountId) {
        List<OnboardingState> headers = jdbcTemplate.query(
                "SELECT current_step, time_zone_id, week_start_day, primary_objective, skip_for_now "
                        + "FROM user_onboarding WHERE account_id = ?",
                (result, row) -> new OnboardingState(
                        Step.valueOf(result.getString("current_step")),
                        List.of(),
                        result.getString("time_zone_id"),
                        WeekStartDay.valueOf(result.getString("week_start_day")),
                        result.getString("primary_objective"),
                        result.getBoolean("skip_for_now")),
                accountId);
        return headers.isEmpty()
                ? new OnboardingState(Step.DOMAINS, List.of(), null, WeekStartDay.MONDAY, null, false)
                : withDomains(headers.getFirst(), findDomains(accountId));
    }

    OnboardingState findForUpdate(UUID accountId) {
        jdbcTemplate.queryForObject(
                "SELECT id FROM accounts WHERE id = ? FOR UPDATE",
                UUID.class,
                accountId);
        return find(accountId);
    }

    Set<String> selectedDomainKeys(UUID accountId) {
        return Set.copyOf(findDomains(accountId).stream().map(DomainSelection::domainKey).toList());
    }

    @Transactional
    OnboardingState save(UUID accountId, OnboardingState state) {
        jdbcTemplate.update(
                "INSERT INTO user_onboarding "
                        + "(account_id, current_step, time_zone_id, week_start_day, primary_objective, skip_for_now, updated_at) "
                        + "VALUES (?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP) "
                        + "ON CONFLICT (account_id) DO UPDATE SET "
                        + "current_step = EXCLUDED.current_step, "
                        + "time_zone_id = EXCLUDED.time_zone_id, "
                        + "week_start_day = EXCLUDED.week_start_day, "
                        + "primary_objective = EXCLUDED.primary_objective, "
                        + "skip_for_now = EXCLUDED.skip_for_now, "
                        + "updated_at = CURRENT_TIMESTAMP",
                accountId,
                state.currentStep().name(),
                state.timeZoneId(),
                state.weekStartDay().name(),
                state.primaryObjective(),
                state.skipForNow());

        jdbcTemplate.update("DELETE FROM user_onboarding_domains WHERE account_id = ?", accountId);
        for (DomainSelection domain : state.selectedDomains()) {
            jdbcTemplate.update(
                    "INSERT INTO user_onboarding_domains (account_id, domain_key, custom_name) VALUES (?, ?, ?)",
                    accountId,
                    domain.domainKey(),
                    domain.customName());
        }
        return find(accountId);
    }

    private List<DomainSelection> findDomains(UUID accountId) {
        return jdbcTemplate.query(
                "SELECT domain_key, custom_name FROM user_onboarding_domains "
                        + "WHERE account_id = ? ORDER BY domain_key",
                (result, row) -> new DomainSelection(
                        result.getString("domain_key"), result.getString("custom_name")),
                accountId);
    }

    private static OnboardingState withDomains(OnboardingState header, List<DomainSelection> domains) {
        return new OnboardingState(
                header.currentStep(), domains, header.timeZoneId(), header.weekStartDay(), header.primaryObjective(),
                header.skipForNow());
    }
}
