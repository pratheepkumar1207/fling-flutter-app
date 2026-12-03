import 'dart:async';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: implementation_imports
import 'package:test_api/src/backend/invoker.dart';

import 'helpers/contrast_check.dart';

/// Runs for every test file. With CONTRAST_REPORT=1 in the environment, it
/// checks every frame of every test for unreadable text (white on white and
/// the like, see helpers/contrast_check.dart) and writes what it finds to
/// build/contrast-report.txt. Off otherwise, so normal runs stay fast.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  if (Platform.environment['CONTRAST_REPORT'] != '1') {
    await testMain();
    return;
  }
  final found = <String, Set<String>>{};
  var registered = false;
  setUp(() {
    if (registered) return;
    registered = true;
    SchedulerBinding.instance.addPersistentFrameCallback((_) {
      final test = Invoker.current?.liveTest.test.name ?? '?';
      for (final line in invisibleTextsIn(SchedulerBinding.instance)) {
        found.putIfAbsent(line, () => {}).add(test);
      }
    });
  });
  tearDownAll(() {
    if (found.isEmpty) return;
    final file = File('build/contrast-report.txt');
    file.parent.createSync(recursive: true);
    final lines = [
      for (final e in found.entries) '${e.key}    [${e.value.take(2).join(' | ')}]'
    ];
    file.writeAsStringSync('${lines.join('\n')}\n', mode: FileMode.append);
  });
  await testMain();
}
