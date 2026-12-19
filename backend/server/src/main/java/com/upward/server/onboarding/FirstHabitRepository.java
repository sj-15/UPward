package com.upward.server.onboarding;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import java.util.List;
import java.util.UUID;

@Repository
class FirstHabitRepository {
    private final JdbcTemplate jdbcTemplate;

    FirstHabitRepository(JdbcTemplate jdbcTemplate) {
        this.jdbcTemplate = jdbcTemplate;
    }

    FirstHabitResponse create(
            UUID accountId,
            CreateFirstHabitRequest request,
            String sourceTemplateKey,
            Integer sourceTemplateVersion) {
        UUID habitId = UUID.randomUUID();
        jdbcTemplate.update(
                "INSERT INTO user_habits "
                        + "(id, account_id, domain_key, name, description, behaviour_type, measurement_type, unit, "
                        + "target, target_operator, schedule_kind, frequency_count, source_template_key, "
                        + "source_template_version) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                habitId,
                accountId,
                request.domainKey(),
                request.name().trim(),
                normalizedDescription(request.description()),
                request.behaviourType().name(),
                request.measurementType().name(),
                request.unit().trim(),
                request.target(),
                request.targetOperator().name(),
                request.scheduleKind().name(),
                request.frequencyCount(),
                sourceTemplateKey,
                sourceTemplateVersion);
        return findOne(accountId, habitId);
    }

    List<FirstHabitResponse> findAll(UUID accountId) {
        return jdbcTemplate.query(
                "SELECT id, domain_key, name, description, behaviour_type, measurement_type, unit, target, "
                        + "target_operator, schedule_kind, frequency_count, source_template_key, "
                        + "source_template_version, created_at FROM user_habits "
                        + "WHERE account_id = ? ORDER BY created_at, id",
                (result, row) -> new FirstHabitResponse(
                        result.getObject("id", UUID.class),
                        result.getString("domain_key"),
                        result.getString("name"),
                        result.getString("description"),
                        HabitBehaviourType.valueOf(result.getString("behaviour_type")),
                        HabitMeasurementType.valueOf(result.getString("measurement_type")),
                        result.getString("unit"),
                        result.getBigDecimal("target"),
                        HabitTargetOperator.valueOf(result.getString("target_operator")),
                        HabitScheduleKind.valueOf(result.getString("schedule_kind")),
                        result.getInt("frequency_count"),
                        result.getString("source_template_key"),
                        (Integer) result.getObject("source_template_version"),
                        result.getTimestamp("created_at").toInstant()),
                accountId);
    }

    boolean hasActiveHabits(UUID accountId) {
        Integer count = jdbcTemplate.queryForObject(
                "SELECT COUNT(*) FROM user_habits WHERE account_id = ?",
                Integer.class,
                accountId);
        return count != null && count > 0;
    }

    private FirstHabitResponse findOne(UUID accountId, UUID habitId) {
        List<FirstHabitResponse> habits = jdbcTemplate.query(
                "SELECT id, domain_key, name, description, behaviour_type, measurement_type, unit, target, "
                        + "target_operator, schedule_kind, frequency_count, source_template_key, "
                        + "source_template_version, created_at FROM user_habits "
                        + "WHERE account_id = ? AND id = ?",
                (result, row) -> new FirstHabitResponse(
                        result.getObject("id", UUID.class),
                        result.getString("domain_key"),
                        result.getString("name"),
                        result.getString("description"),
                        HabitBehaviourType.valueOf(result.getString("behaviour_type")),
                        HabitMeasurementType.valueOf(result.getString("measurement_type")),
                        result.getString("unit"),
                        result.getBigDecimal("target"),
                        HabitTargetOperator.valueOf(result.getString("target_operator")),
                        HabitScheduleKind.valueOf(result.getString("schedule_kind")),
                        result.getInt("frequency_count"),
                        result.getString("source_template_key"),
                        (Integer) result.getObject("source_template_version"),
                        result.getTimestamp("created_at").toInstant()),
                accountId,
                habitId);
        return habits.getFirst();
    }

    private static String normalizedDescription(String description) {
        return description == null || description.isBlank() ? null : description.trim();
    }
}
