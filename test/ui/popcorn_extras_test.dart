import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insync/models/playlist.dart';
import 'package:insync/models/post.dart';
import 'package:insync/models/song.dart';
import 'package:insync/screens/profile/popcorn_recap.dart';
import 'package:insync/screens/profile/popcorn_tab.dart';
import 'package:insync/theme/app_theme.dart';
import 'package:insync/widgets/plan_lobby_sheet.dart';

/// Recap card, Plan a lobby, shared playlists, reel counts (Dec 2026).
void main() {
  setUpAll(() async {
    final loader = FontLoader('Roboto');
    loader.addFont(File('test/fixtures/roboto-regular.ttf')
        .readAsBytes()
        .then((b) => ByteData.sublistView(b)));
    await loader.load();
  });

  Future<GlobalKey> pump(WidgetTester t, Widget body, Size size, double scale) async {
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
        child: Scaffold(backgroundColor: Colors.black, body: body),
      ),
    ));
    await t.pump();
    return key;
  }

  for (final (size, scale) in [(const Size(390, 900), 1.0), (const Size(320, 700), 1.3)]) {
    testWidgets('Recap card ${size.width.toInt()}', (t) async {
      final key = await pump(
          t,
          SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: RecapCard(month: DateTime(2026, 12), data: {
              'videosWatched': 142,
              'differentVideos': 61,
              'lobbyMinutes': 754,
              'lobbies': 23,
              'activeDays': 19,
              'topVideos': [
                for (final (t, n) in [('Arabic Kuthu', 14), ('Hukum', 9), ('Vaathi coming', 7)])
                  {'videoUrl': 'https://youtu.be/$t', 'title': t, 'plays': n},
              ],
            }),
          ),
          size,
          scale);
      expect(t.takeException(), isNull);
      expect(find.text('142'), findsOneWidget);
      expect(find.text('12h 34m'), findsOneWidget);
      expect(find.text('MOST PLAYED'), findsOneWidget);
      if (autoUpdateGoldenFiles) {
        await expectLater(find.byKey(key),
            matchesGoldenFile('../../build/tester/recap-card-${size.width.toInt()}.png'));
      }
    });

    testWidgets('Plan a lobby ${size.width.toInt()}', (t) async {
      final key = await pump(
          t,
          Builder(
              builder: (c) => Center(
                  child: TextButton(
                      onPressed: () => showPlanLobby(c),
                      child: const Text('open')))),
          size,
          scale);
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('Plan a lobby'), findsOneWidget);
      expect(find.text('Tomorrow 9 PM'), findsOneWidget);
      expect(find.textContaining('Plan for '), findsOneWidget);
      if (autoUpdateGoldenFiles) {
        await expectLater(find.byKey(key),
            matchesGoldenFile('../../build/tester/plan-lobby-${size.width.toInt()}.png'));
      }
    });
  }

  test('Shared playlists say whose they are', () {
    final mine = Playlist.fromJson({
      'id': 'a',
      'name': 'Mix',
      'collaborators': [
        {'id': 'u2', 'name': 'Priya'},
        {'id': 'u3', 'name': 'Arun'},
      ],
    });
    expect(mine.isOwner, isTrue);
    expect(mine.subtitle, 'Shared · 3 people');
    final theirs = Playlist.fromJson({
      'id': 'b',
      'name': 'Road trip',
      'role': 'collaborator',
      'owner': {'id': 'u2', 'name': 'Priya Sharma'},
    });
    expect(theirs.isOwner, isFalse);
    expect(theirs.subtitle, 'with Priya');
  });

  test('Reel counts survive a like (copyWith)', () {
    final p = Post.fromJson({
      'id': 'r1',
      'author': {'id': 'u1', 'name': 'A'},
      'mediaType': 'reel',
      'followingAuthor': false,
      'savesCount': 4,
      'repostsCount': 2,
      'sharesCount': 9,
      'createdAt': '2026-12-01T00:00:00Z',
    });
    final liked = p.copyWith(likedByMe: true, likesCount: 1);
    expect(liked.followingAuthor, isFalse);
    expect(liked.savesCount, 4);
    expect(liked.repostsCount, 2);
    expect(liked.sharesCount, 9);
  });

  testWidgets('In a lobby, tapping a Popcorn video picks it for the queue',
      (t) async {
    final picked = <String>[];
    await pump(
        t,
        PopcornPickScope(
          onPick: (s) => picked.add(s.title ?? ''),
          child: PopcornTab(
            history: [Song(videoUrl: 'https://youtu.be/a', title: 'Hukum')],
            liked: const [],
            playlists: const [],
            watchLater: const [],
            onOpenPlaylist: (_) {},
            onEditPlaylist: (_) {},
            onOpenLiked: () {},
            onCreatePlaylist: (_) async {},
            onChanged: () {},
          ),
        ),
        const Size(390, 900),
        1);
    await t.tap(find.text('Hukum').first);
    expect(picked, ['Hukum']);
  });
}
