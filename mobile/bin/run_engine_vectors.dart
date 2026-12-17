import 'dart:io';

import 'package:upward_mobile/shared_engine/minimum_period_engine.dart';

Future<void> main(List<String> args) async {
  if (args.length != 4) {
    throw ArgumentError(
      'Usage: dart run bin/run_engine_vectors.dart <excused> '
      '<periodClosed> <qualifyingTotal> <target>',
    );
  }

  final engine = const MinimumPeriodEngine();
  final state = await engine.evaluate(
    excused: args[0].toLowerCase() == 'true',
    periodClosed: args[1].toLowerCase() == 'true',
    qualifyingTotal: int.parse(args[2]),
    target: int.parse(args[3]),
  );
  final output = switch (state) {
    PeriodState.open => 'OPEN',
    PeriodState.met => 'MET',
    PeriodState.missed => 'MISSED',
    PeriodState.excused => 'EXCUSED',
  };
  stdout.write(output);
}
