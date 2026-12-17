bool get isAndroid => false;

Future<String> evaluate({
  required bool excused,
  required bool periodClosed,
  required int qualifyingTotal,
  required int target,
}) {
  throw UnsupportedError('The JVM engine bridge is only available on Android.');
}
