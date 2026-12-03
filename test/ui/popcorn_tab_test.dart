import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insync/models/playlist.dart';
import 'package:insync/models/song.dart';
import 'package:insync/screens/profile/popcorn_tab.dart';
import 'package:insync/theme/app_theme.dart';

/// The profile's Popcorn tab: sections show, nothing overflows on a small
/// phone with big text. A picture with --update-goldens.
void main() {
  setUpAll(() async {
    final loader = FontLoader('Roboto');
    loader.addFont(File('test/fixtures/roboto-regular.ttf')
        .readAsBytes()
        .then((b) => ByteData.sublistView(b)));
    await loader.load();
  });
  final now = DateTime.now();
  Song song(String t, {int plays = 1, int daysAgo = 0}) => Song(
      videoUrl: 'https://youtu.be/$t',
      title: t,
      watchCount: plays,
      watchedAt: now.subtract(Duration(days: daysAgo)));

  for (final (size, scale) in [(const Size(390, 900), 1.0), (const Size(320, 700), 1.3)]) {
    testWidgets('Popcorn tab ${size.width.toInt()}', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final key = GlobalKey();
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.darkWithoutWebFonts(),
        builder: (c, child) => RepaintBoundary(key: key, child: child),
        home: MediaQuery(
          data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            backgroundColor: Colors.black,
            body: PopcornTab(
              history: [
                song('Arabic Kuthu video song', plays: 6),
                song('Hukum lyric video', daysAgo: 1),
                song('Vaathi coming', plays: 4, daysAgo: 3),
              ],
              liked: [song('Rowdy baby')],
              playlists: [
                Playlist(id: 'p3', name: 'Road trip', role: 'collaborator', owner: {'id': 'u2', 'name': 'Priya S'}),
                Playlist(id: 'p1', name: 'Party mix', songs: [song('a'), song('b')]),
                Playlist(id: 'p2', name: 'Night drive', visibility: 'friends'),
              ],
              watchLater: [song('Kaavaalaa')],
              onOpenPlaylist: (_) {},
              onEditPlaylist: (_) {},
              onOpenLiked: () {},
              onCreatePlaylist: (_) async {},
              onChanged: () {},
            ),
          ),
        ),
      ));
      await t.pump();
      expect(t.takeException(), isNull);
      expect(find.text('History'), findsWidgets);
      expect(find.text('Liked'), findsWidgets);
      expect(find.textContaining('recap'), findsOneWidget);
      expect(find.text('with Priya'), findsOneWidget);
      if (autoUpdateGoldenFiles) {
        await expectLater(find.byKey(key),
            matchesGoldenFile('../../build/tester/popcorn-tab-${size.width.toInt()}.png'));
      }
    });
  }
}
