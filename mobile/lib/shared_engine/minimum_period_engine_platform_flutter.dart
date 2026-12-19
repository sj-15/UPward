import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _androidChannel = MethodChannel('com.upward/shared_engine');

bool get isAndroid => defaultTargetPlatform == TargetPlatform.android;

Future<String> evaluate({
  required bool excused,
  required bool periodClosed,
  required int qualifyingTotal,
  required int target,
}) async {
  final result = await _androidChannel.invokeMethod<String>(
    'evaluate',
    {
      'excused': excused,
      'periodClosed': periodClosed,
      'qualifyingTotal': qualifyingTotal,
      'target': target,
    },
  );
  if (result == null) {
    throw StateError('Android shared engine returned no state.');
  }
  return result;
}
