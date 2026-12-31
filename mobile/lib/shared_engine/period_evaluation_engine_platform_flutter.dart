import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _androidChannel = MethodChannel('com.upward/shared_engine');

bool get isAndroid => defaultTargetPlatform == TargetPlatform.android;

Future<Map<Object?, Object?>?> evaluate(Map<String, Object?> arguments) async {
  final result = await _androidChannel.invokeMethod<Map<Object?, Object?>>(
    'evaluatePeriod',
    arguments,
  );
  return result;
}
