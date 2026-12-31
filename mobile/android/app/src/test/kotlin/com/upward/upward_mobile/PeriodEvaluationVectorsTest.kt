package com.upward.upward_mobile

import com.upward.sharedengine.PeriodEvaluationEngine
import java.math.BigDecimal
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PeriodEvaluationVectorsTest {
    @Test
    fun allSharedVectorsMatchTheAndroidNativeEngine() {
        val vectors = javaClass.getResourceAsStream("/period_evaluation_vectors.json")
            ?.bufferedReader()
            ?.use { it.readText() }
            ?: error("Shared period evaluation vector resource is missing")

        val vectorBlocks = Regex("""\{([^{}]+)}""").findAll(vectors)
        var vectorCount = 0
        vectorBlocks.forEach { match ->
            val block = match.groupValues[1]
            val id = field(block, "id")
            val targetKind = PeriodEvaluationEngine.TargetKind.valueOf(field(block, "targetKind"))
            val target = PeriodEvaluationEngine.Target(
                targetKind,
                decimalOrNull(block, "lowerBound"),
                decimalOrNull(block, "upperBound"),
            )
            val schedule = PeriodEvaluationEngine.Schedule(
                PeriodEvaluationEngine.ScheduleKind.valueOf(field(block, "scheduleKind")),
                field(block, "frequencyCount").toInt(),
            )
            val input = PeriodEvaluationEngine.Input(
                field(block, "periodKey"),
                field(block, "ruleVersion"),
                field(block, "periodStartMs").toLong(),
                field(block, "periodEndExclusiveMs").toLong(),
                field(block, "evaluationInstantMs").toLong(),
                booleanField(block, "excused"),
                target,
                BigDecimal(field(block, "qualifyingTotal")),
                PeriodEvaluationEngine.DataAvailability.valueOf(field(block, "dataAvailability")),
                schedule,
            )
            val actual = PeriodEvaluationEngine.evaluate(input)

            assertEquals("vector $id", field(block, "expectedState"), actual.state().name)
            assertEquals("vector $id", field(block, "expectedReason"), actual.reason().name)
            vectorCount++
        }

        assertTrue("Expected at least one shared period evaluation vector", vectorCount > 0)
    }

    private fun decimalOrNull(block: String, name: String): BigDecimal? =
        nullableField(block, name)?.let(::BigDecimal)

    private fun booleanField(block: String, name: String): Boolean {
        val value = field(block, name)
        assertTrue("Invalid boolean '$value' for $name", value == "true" || value == "false")
        return value == "true"
    }

    private fun field(block: String, name: String): String =
        nullableField(block, name)
            ?: error("Missing '$name'")

    private fun nullableField(block: String, name: String): String? {
        val match = Regex("\\\"$name\\\"\\s*:\\s*(?:\\\"([^\\\"]*)\\\"|(null|[^,\\s}]+))")
            .find(block)
            ?: error("Missing '$name'")
        val value = match.groupValues[1].ifEmpty { match.groupValues[2] }
        return if (value == "null") null else value
    }
}
