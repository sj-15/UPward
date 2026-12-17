import 'minimum_period_engine_platform_stub.dart'
    if (dart.library.ui) 'minimum_period_engine_platform_flutter.dart'
    as platform;

enum PeriodState { open, met, missed, excused }

class MinimumPeriodEngine {
  const MinimumPeriodEngine();

  Future<PeriodState> evaluate({
    required bool excused,
    required bool periodClosed,
    required int qualifyingTotal,
    required int target,
  }) async {
    if (platform.isAndroid) {
      final result = await platform.evaluate(
        excused: excused,
        periodClosed: periodClosed,
        qualifyingTotal: qualifyingTotal,
        target: target,
      );
      return PeriodState.values.byName(result.toLowerCase());
    }

    if (excused) {
      return PeriodState.excused;
    }
    if (target < 0) {
      throw ArgumentError.value(target, 'target', 'must not be negative');
    }
    if (qualifyingTotal < 0) {
      throw ArgumentError.value(
        qualifyingTotal,
        'qualifyingTotal',
        'must not be negative',
      );
    }
    if (qualifyingTotal >= target) {
      return PeriodState.met;
    }
    return periodClosed ? PeriodState.missed : PeriodState.open;
  }
}
