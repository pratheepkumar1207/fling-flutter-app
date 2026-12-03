import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:insync/core/upload_progress.dart';
import 'package:insync/theme/app_theme.dart';
import 'package:insync/widgets/upload_progress_bar.dart';

/// Posting like Instagram: the bar fills to 100%, says Posted, then goes;
/// a failure says Couldn't post with Retry.
void main() {
  UploadProgress.useHttpPackage = true;
  Future<void> show(WidgetTester t) => t.pumpWidget(MaterialApp(
      theme: AppTheme.darkWithoutWebFonts(),
      home: const Scaffold(body: Column(children: [UploadProgressBar()]))));

  testWidgets('progress, then Posted, then gone', (t) async {
    await show(t);
    final seen = <double>[];
    var done = false;
    await t.runAsync(() => http.runWithClient(() async {
          UploadProgress.current.addListener(() {
            final p = UploadProgress.current.value?.progress;
            if (p != null) seen.add(p);
          });
          final f = UploadProgress.start(
              path: '/feed',
              body: {'videoData': 'x' * 400000},
              label: 'Posting your reel',
              isVideo: true,
              onDone: () => done = true);
          await f;
        },
            () => MockClient(
                (req) async => http.Response(jsonEncode({'id': 'p1'}), 200))));
    await t.pump();
    expect(done, isTrue);
    expect(seen.any((p) => p > 0 && p < 1), isTrue); // went up in steps
    expect(find.text('Posted'), findsOneWidget);
    // It hides itself after 3 seconds (a real timer).
    await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 3200)));
    await t.pumpAndSettle();
    expect(find.text('Posted'), findsNothing);
  });

  testWidgets('failure offers Retry', (t) async {
    await show(t);
    await t.runAsync(() => http.runWithClient(
        () => UploadProgress.start(
            path: '/feed', body: {'imageData': 'x'}, label: 'Posting'),
        () => MockClient((req) async =>
            http.Response(jsonEncode({'error': 'Too large'}), 413))));
    await t.pump();
    expect(find.text('Couldn’t post'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    UploadProgress.dismiss();
    await t.pumpAndSettle();
  });
}
