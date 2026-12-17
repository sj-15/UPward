import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upward_mobile/shared_engine/minimum_period_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.upward/shared_engine');

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('Android delegates evaluation to the shared JVM engine', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    MethodCall? receivedCall;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      receivedCall = call;
      return 'MISSED';
    });

    final state = await const MinimumPeriodEngine().evaluate(
      excused: false,
      periodClosed: true,
      qualifyingTotal: 4,
      target: 10,
    );

    expect(state, PeriodState.missed);
    expect(receivedCall?.method, 'evaluate');
    expect(receivedCall?.arguments, {
      'excused': false,
      'periodClosed': true,
      'qualifyingTotal': 4,
      'target': 10,
    });
  });

  test('non-Android platforms retain the Dart engine', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;

    final state = await const MinimumPeriodEngine().evaluate(
      excused: false,
      periodClosed: false,
      qualifyingTotal: 10,
      target: 10,
    );

    expect(state, PeriodState.met);
  });
}
