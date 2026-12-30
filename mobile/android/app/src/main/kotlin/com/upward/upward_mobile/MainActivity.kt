package com.upward.upward_mobile

import com.upward.sharedengine.MinimumPeriodEngine
import com.upward.sharedengine.PeriodEvaluationEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.math.BigDecimal
import java.util.TimeZone

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.upward/device",
        ).setMethodCallHandler { call, result ->
            if (call.method != "getTimeZoneOptions") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            result.success(
                mapOf(
                    "currentId" to TimeZone.getDefault().id,
                    "availableIds" to TimeZone.getAvailableIDs().toList().sorted(),
                ),
            )
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.upward/shared_engine",
        ).setMethodCallHandler { call, result ->
            if (call.method == "evaluatePeriod") {
                val arguments = call.arguments as? Map<*, *>
                try {
                    val input = periodEvaluationInput(arguments)
                    val evaluated = PeriodEvaluationEngine.evaluate(input)
                    result.success(
                        mapOf(
                            "periodKey" to evaluated.periodKey(),
                            "effectiveRuleVersion" to evaluated.effectiveRuleVersion(),
                            "state" to evaluated.state().name,
                            "reason" to evaluated.reason().name,
                        ),
                    )
                } catch (exception: IllegalArgumentException) {
                    result.error("invalid_arguments", exception.message, null)
                }
                return@setMethodCallHandler
            }
            if (call.method != "evaluate") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val arguments = call.arguments as? Map<*, *>
            val excused = arguments?.get("excused") as? Boolean
            val periodClosed = arguments?.get("periodClosed") as? Boolean
            val qualifyingTotal = arguments?.get("qualifyingTotal") as? Int
            val target = arguments?.get("target") as? Int
            if (excused == null || periodClosed == null ||
                qualifyingTotal == null || target == null
            ) {
                result.error("invalid_arguments", "All engine arguments are required.", null)
                return@setMethodCallHandler
            }

            try {
                result.success(
                    MinimumPeriodEngine.evaluate(
                        excused,
                        periodClosed,
                        qualifyingTotal,
                        target,
                    ).name,
                )
            } catch (exception: IllegalArgumentException) {
                result.error("invalid_arguments", exception.message, null)
            }
        }
    }

    private fun periodEvaluationInput(arguments: Map<*, *>?): PeriodEvaluationEngine.Input {
        fun requiredString(name: String): String =
            arguments?.get(name) as? String
                ?: throw IllegalArgumentException("$name is required.")

        fun requiredLong(name: String): Long =
            (arguments?.get(name) as? Number)?.toLong()
                ?: throw IllegalArgumentException("$name is required.")

        fun optionalDecimal(name: String): BigDecimal? = when (val value = arguments?.get(name)) {
            null -> null
            is String -> BigDecimal(value)
            else -> throw IllegalArgumentException("$name must be a decimal string or null.")
        }

        val excused = arguments?.get("excused") as? Boolean
            ?: throw IllegalArgumentException("excused is required.")
        val targetKind = PeriodEvaluationEngine.TargetKind.valueOf(requiredString("targetKind"))
        val target = PeriodEvaluationEngine.Target(
            targetKind,
            optionalDecimal("lowerBound"),
            optionalDecimal("upperBound"),
        )

        return PeriodEvaluationEngine.Input(
            requiredString("periodKey"),
            requiredString("effectiveRuleVersion"),
            requiredLong("periodStartEpochMillis"),
            requiredLong("periodEndExclusiveEpochMillis"),
            requiredLong("evaluationInstantEpochMillis"),
            excused,
            target,
            BigDecimal(requiredString("qualifyingTotal")),
            PeriodEvaluationEngine.DataAvailability.valueOf(requiredString("dataAvailability")),
        )
    }
}
