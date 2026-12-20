package com.upward.server.onboarding;

import com.upward.server.onboarding.OnboardingState.DomainSelection;
import com.upward.server.onboarding.OnboardingState.Step;
import com.upward.server.onboarding.OnboardingState.WeekStartDay;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;

import java.math.BigDecimal;
import java.util.List;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

@SpringBootTest
@EnabledIfEnvironmentVariable(
        named = "UPWARD_TEST_DB_URL",
        matches = "jdbc:postgresql://.+")
class OnboardingPersistencePostgresIntegrationTest {
    @Autowired
    private OnboardingRepository onboardingRepository;

    @Autowired
    private FirstHabitRepository firstHabitRepository;

    @Autowired
    private FirstHabitService firstHabitService;

    @Autowired
    private OnboardingService onboardingService;

    @Autowired
    private JdbcTemplate jdbcTemplate;

    private UUID accountId;

    @DynamicPropertySource
    static void configurePostgres(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", () -> System.getenv("UPWARD_TEST_DB_URL"));
        registry.add("spring.datasource.username", () -> System.getenv("UPWARD_TEST_DB_USERNAME"));
        registry.add("spring.datasource.password", () -> System.getenv("UPWARD_TEST_DB_PASSWORD"));
    }

    @BeforeEach
    void createAccount() {
        accountId = UUID.randomUUID();
        insertAccount(accountId);
    }

    @AfterEach
    void deleteAccount() {
        jdbcTemplate.update("DELETE FROM accounts WHERE id = ?", accountId);
    }

    @Test
    void completedSkipAndDomainsPersistAndRemainAccountScoped() {
        String customDomainKey = "custom:123e4567-e89b-12d3-a456-426614174000";
        OnboardingState completedSkip = new OnboardingState(
                Step.COMPLETE,
                List.of(new DomainSelection(customDomainKey, "Creative work")),
                "Asia/Kolkata",
                WeekStartDay.MONDAY,
                "Prepare for interviews",
                true);
        onboardingRepository.save(accountId, completedSkip);

        assertEquals(completedSkip, onboardingRepository.find(accountId));

        UUID otherAccountId = UUID.randomUUID();
        insertAccount(otherAccountId);
        try {
            OnboardingState otherState = onboardingRepository.find(otherAccountId);
            assertEquals(Step.DOMAINS, otherState.currentStep());
            assertTrue(otherState.selectedDomains().isEmpty());
            assertFalse(otherState.skipForNow());
        } finally {
            jdbcTemplate.update("DELETE FROM accounts WHERE id = ?", otherAccountId);
        }
    }

    @Test
    void firstHabitExistenceIsScopedToItsOwner() {
        UUID otherAccountId = UUID.randomUUID();
        insertAccount(otherAccountId);
        try {
            CreateFirstHabitRequest habit = new CreateFirstHabitRequest(
                    null,
                    "career",
                    "Solve a problem",
                    "Practice a problem-solving skill.",
                    HabitBehaviourType.POSITIVE,
                    HabitMeasurementType.COUNT,
                    "problems",
                    BigDecimal.ONE,
                    HabitTargetOperator.AT_LEAST,
                    HabitScheduleKind.DAILY,
                    1);
            firstHabitRepository.create(accountId, habit, null, null);

            assertTrue(firstHabitRepository.hasActiveHabits(accountId));
            assertEquals("Practice a problem-solving skill.",
                    firstHabitRepository.findAll(accountId).getFirst().description());
            assertFalse(firstHabitRepository.hasActiveHabits(otherAccountId));
            assertEquals(1, firstHabitRepository.findAll(accountId).size());
            assertTrue(firstHabitRepository.findAll(otherAccountId).isEmpty());
        } finally {
            jdbcTemplate.update("DELETE FROM accounts WHERE id = ?", otherAccountId);
        }
    }

    @Test
    void customDomainOnlyHabitCanCompleteOnboarding() {
        String customDomainKey = "custom:123e4567-e89b-12d3-a456-426614174000";
        OnboardingState firstHabitStep = new OnboardingState(
                Step.FIRST_HABIT,
                List.of(new DomainSelection(customDomainKey, "Creative work")),
                "Asia/Kolkata",
                WeekStartDay.MONDAY,
                "Prepare for interviews",
                false);
        onboardingRepository.save(accountId, firstHabitStep);

        firstHabitService.create(accountId, new CreateFirstHabitRequest(
                null,
                customDomainKey,
                "Practice a presentation",
                "Rehearse a short presentation.",
                HabitBehaviourType.POSITIVE,
                HabitMeasurementType.COUNT,
                "rehearsals",
                BigDecimal.ONE,
                HabitTargetOperator.AT_LEAST,
                HabitScheduleKind.DAILY,
                1));

        OnboardingState complete = new OnboardingState(
                Step.COMPLETE,
                firstHabitStep.selectedDomains(),
                firstHabitStep.timeZoneId(),
                firstHabitStep.weekStartDay(),
                firstHabitStep.primaryObjective(),
                false);
        assertEquals(complete, onboardingService.save(accountId, complete));
        assertTrue(firstHabitRepository.hasActiveHabits(accountId));
        assertEquals(customDomainKey, firstHabitRepository.findAll(accountId).getFirst().domainKey());
        assertEquals("Rehearse a short presentation.",
                firstHabitRepository.findAll(accountId).getFirst().description());
    }

    private void insertAccount(UUID id) {
        jdbcTemplate.update(
                "INSERT INTO accounts (id, google_subject) VALUES (?, ?)",
                id,
                "onboarding-it-" + id);
    }
}
