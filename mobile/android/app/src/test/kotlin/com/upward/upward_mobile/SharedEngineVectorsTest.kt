package com.upward.upward_mobile

import com.upward.sharedengine.MinimumPeriodEngine
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SharedEngineVectorsTest {
    @Test
    fun allSharedVectorsMatchTheAndroidNativeEngine() {
        val vectors = javaClass.getResourceAsStream("/minimum_period_vectors.json")
            ?.bufferedReader()
            ?.use { it.readText() }
            ?: error("Shared engine vector resource is missing")

        val vectorBlocks = Regex("""\{([^{}]+)}""").findAll(vectors)
        var vectorCount = 0
        vectorBlocks.forEach { match ->
            val block = match.groupValues[1]
            val id = field(block, "id")
            val excused = booleanField(block, "excused")
            val periodClosed = booleanField(block, "periodClosed")
            val qualifyingTotal = field(block, "qualifyingTotal").toInt()
            val target = field(block, "target").toInt()
            val expected = field(block, "expected")
            val actual = MinimumPeriodEngine.evaluate(
                excused,
                periodClosed,
                qualifyingTotal,
                target,
            ).name

            assertEquals("vector $id", expected, actual)
            vectorCount++
        }

        assertTrue("Expected at least one shared-engine vector", vectorCount > 0)
    }

    private fun booleanField(block: String, name: String): Boolean {
        val value = field(block, name)
        assertTrue("Invalid boolean '$value' for $name", value == "true" || value == "false")
        return value == "true"
    }

    private fun field(block: String, name: String): String =
        Regex("\"$name\"\\s*:\\s*\"?([^\",\\s}]+)\"?")
            .find(block)
            ?.groupValues
            ?.get(1)
            ?: error("Missing '$name' in shared-engine vector")
}
