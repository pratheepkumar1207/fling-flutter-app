import 'dart:io';
import 'dart:ui' as ui;

import 'package:insync/core/auth_provider.dart';
import 'package:insync/models/user.dart';
import 'package:insync/screens/discover/discover_screen.dart';
import 'package:insync/screens/feed/feed_screen.dart';
import 'package:insync/screens/calls/incoming_call_view.dart';
import 'package:insync/screens/messages/messages_screen.dart';
import 'package:insync/screens/lobby/lobby_create_screen.dart';
import 'package:insync/screens/live/live_ended_screen.dart';
import 'package:insync/screens/settings/settings_screen.dart';
import 'package:insync/screens/wallet/wallet_screen.dart';
import 'package:insync/screens/profile/profile_screen.dart';
import 'package:insync/screens/live/live_feed_screen.dart';
import 'package:insync/screens/lobby/source_picker_screen.dart';
import 'package:insync/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _FakeAuth extends AuthProvider {
  final User _u = User.fromJson({'id': 'me', 'name': 'Test User'});
  @override
  User? get user => _u;
}

Future<GlobalKey> _render(WidgetTester tester, Widget screen,
    {Size size = const Size(390, 844), double text = 1}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final key = GlobalKey();
  await tester.pumpWidget(ChangeNotifierProvider<AuthProvider>.value(
    value: _FakeAuth(),
    child: MaterialApp(
      theme: AppTheme.darkWithoutWebFonts(),
      home: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(text)),
        child: RepaintBoundary(key: key, child: Scaffold(body: screen)),
      ),
    ),
  ));
  // No server in tests: let the failed loads settle into empty states.
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(seconds: 1));
  return key;
}

Future<void> _snap(WidgetTester tester, GlobalKey key, String name) async {
  await tester.pump();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('build/design-preview/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(() async {
    final loader = FontLoader('Roboto');
    loader.addFont(File('test/fixtures/roboto-regular.ttf')
        .readAsBytes()
        .then((bytes) => ByteData.sublistView(bytes)));
    await loader.load();
  });

  testWidgets('Feed: stories and posts, no tab row or floating button',
      (t) async {
    final key = await _render(t, const FeedScreen());
    expect(t.takeException(), isNull);
    // Reels has its own tab and create is the top bar's ＋.
    expect(find.text('Reels'), findsNothing);
    expect(find.bySemanticsLabel('New post'), findsNothing);
    await _snap(t, key, 'feed');
  });

  testWidgets('Discover header and filters sheet', (t) async {
    final key = await _render(t, const DiscoverScreen());
    expect(t.takeException(), isNull);
    await t.tap(find.byTooltip('Filters'));
    await t.pumpAndSettle();
    expect(find.text('Show me'), findsOneWidget);
    expect(t.takeException(), isNull);
    await _snap(t, key, 'discover-filters');
  });

  testWidgets('Messages renders search, filters and empty state', (t) async {
    final key = await _render(t, const MessagesScreen());
    expect(t.takeException(), isNull);
    expect(find.text('Chats'), findsWidgets); // title and tab
    for (final tab in ['Stories', 'Communities', 'Calls']) {
      expect(find.bySemanticsLabel(tab), findsOneWidget);
    }
    // Blends moved to the header, next to the bell.
    expect(find.byTooltip('Blends'), findsOneWidget);
    expect(find.byTooltip('New chat, group, community or blend'), findsOneWidget);
    // No title bar: search sits at the top of the chats list.
    expect(find.text('People, groups, communities'), findsOneWidget);
    // Each top tab switches the title.
    for (final tab in ['Stories', 'Communities', 'Calls']) {
      await t.ensureVisible(find.bySemanticsLabel(tab));
      await t.tap(find.bySemanticsLabel(tab));
      await t.pumpAndSettle();
      expect(find.text(tab), findsWidgets);
      expect(t.takeException(), isNull);
    }
    await _snap(t, key, 'messages');
  });

  testWidgets('Chat tabs change with a swipe', (t) async {
    await _render(t, const MessagesScreen());
    bool selected(String tab) =>
        t
            .getSemantics(find.bySemanticsLabel(tab).last)
            .flagsCollection
            .isSelected ==
        ui.Tristate.isTrue;
    expect(selected('Chats'), isTrue);
    // All five tabs fit on a normal phone: no hidden Calls.
    expect(t.getRect(find.bySemanticsLabel('Calls')).right,
        lessThanOrEqualTo(390));
    // Right to left: the next tab.
    await t.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await t.pumpAndSettle();
    expect(selected('Stories'), isTrue);
    expect(selected('Chats'), isFalse);
    // And back.
    await t.fling(find.byType(PageView), const Offset(300, 0), 1000);
    await t.pumpAndSettle();
    expect(selected('Chats'), isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('Incoming call shows both actions', (t) async {
    var accepted = 0, declined = 0;
    final key = await _render(
        t,
        IncomingCallView(
            name: 'Chitra',
            video: true,
            onAccept: () => accepted++,
            onDecline: () => declined++));
    await t.tap(find.text('Accept'));
    await t.tap(find.text('Decline'));
    expect([accepted, declined], [1, 1]);
    await _snap(t, key, 'incoming-call');
  });

  testWidgets('Start a room shows all four types and the theme picker',
      (t) async {
    final key = await _render(t, const LobbyCreateScreen());
    expect(t.takeException(), isNull);
    expect(find.text('Go live'), findsOneWidget);
    expect(find.text('Lobby theme'), findsOneWidget);
    await _snap(t, key, 'start-room');
    await t.tap(find.text('Game room'));
    await t.pump();
    expect(find.text('Choose a game'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Source picker groups free and subscription sources', (t) async {
    final key =
        await _render(t, const SourcePickerScreen(visibility: 'public'));
    expect(t.takeException(), isNull);
    expect(find.text('FREE'), findsOneWidget);
    await _snap(t, key, 'source-picker');
  });

  testWidgets('Live tab and live ended summary', (t) async {
    var key = await _render(t, const LiveFeedScreen());
    expect(t.takeException(), isNull);
    expect(find.text('Go live'), findsWidgets);
    await _snap(t, key, 'live-feed');
    key = await _render(
        t,
        const LiveEndedScreen(
            title: 'Singing your requests',
            duration: Duration(minutes: 72),
            viewers: 1086,
            peak: 312));
    expect(find.text('Live ended'), findsOneWidget);
    await _snap(t, key, 'live-ended');
  });

  testWidgets('Profile, wallet and settings', (t) async {
    var key = await _render(t, const WalletScreen());
    expect(t.takeException(), isNull);
    await _snap(t, key, 'wallet');
    key = await _render(t, const SettingsScreen());
    expect(t.takeException(), isNull);
    await _snap(t, key, 'settings');
    key = await _render(t, const ProfileScreen());
    expect(t.takeException(), isNull);
    await _snap(t, key, 'profile');
  });

  for (final s in [
    const WalletScreen(),
    const SettingsScreen(),
    const ProfileScreen(),
    const LiveFeedScreen(),
    const LiveEndedScreen(
        title: 'A very long live title that keeps going and going',
        duration: Duration(hours: 2),
        viewers: 123456,
        peak: 99999),
    const LobbyCreateScreen(initialRoomType: 'live'),
    const LobbyCreateScreen(),
    const SourcePickerScreen(visibility: 'public'),
    const FeedScreen(),
    const DiscoverScreen(),
    const MessagesScreen(),
    IncomingCallView(
        name: 'Venkatalakshmi Ramasubramanian',
        video: false,
        onAccept: () {},
        onDecline: () {}),
  ]) {
    testWidgets('${s.runtimeType} fits a small phone with large text',
        (t) async {
      await _render(t, s, size: const Size(320, 640), text: 1.6);
      expect(t.takeException(), isNull);
    });
  }
}
