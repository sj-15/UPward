package com.upward.upward_mobile

import com.upward.sharedengine.MinimumPeriodEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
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
}
