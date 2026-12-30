bool get isAndroid => false;

Future<Map<Object?, Object?>?> evaluate(Map<String, Object?> arguments) {
  throw UnsupportedError('The JVM engine bridge is only available on Android.');
}
