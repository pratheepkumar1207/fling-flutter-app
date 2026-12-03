import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:insync/core/auth_provider.dart';
import 'package:insync/core/socket_service.dart';
import 'package:insync/models/user.dart';
import 'package:insync/screens/discover/discover_screen.dart';
import 'package:insync/screens/messages/messages_screen.dart';
import 'package:insync/screens/shell/liquid_glass_bottom_nav.dart';
import 'package:insync/models/post.dart';
import 'package:insync/widgets/reels_feed.dart';
import 'package:insync/theme/insync_icons.dart';
import 'package:insync/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pictures of the Discover and Chat tabs, as the app shows them (top bar
/// over the screen), with --update-goldens. Nothing is checked otherwise.
class _FakeAuth extends AuthProvider {
  final User _u = User.fromJson({'id': 'me', 'name': 'Me', 'isVip': false, 'coinBalance': 1250});
  @override
  User? get user => _u;
}

final _client = MockClient((req) async =>
    http.Response(jsonEncode(req.url.path.contains('conversations') || req.url.path.contains('messages') ? [] : []), 200,
        headers: {'content-type': 'application/json'}));

final _key = GlobalKey();

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    for (final c in ['com.llfbandit.record/messages', 'flutter.baseflow.com/geolocator', 'flutter.baseflow.com/permissions/methods']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(c), (_) async => null);
    }
    final loader = FontLoader('Roboto');
    loader.addFont(File('test/fixtures/roboto-regular.ttf').readAsBytes().then((b) => ByteData.sublistView(b)));
    await loader.load();
  });

  for (final (name, screen) in [('discover', const DiscoverScreen()), ('chat', const MessagesScreen())]) {
    testWidgets('$name tab', (t) async {
      if (!autoUpdateGoldenFiles) return;
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await http.runWithClient(() async {
        await t.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: _FakeAuth()),
            ChangeNotifierProvider<SocketService>(create: (_) => SocketService()),
          ],
          child: MaterialApp(
            theme: AppTheme.darkWithoutWebFonts(),
            builder: (c, child) => RepaintBoundary(key: _key, child: child),
            home: Scaffold(body: screen),
          ),
        ));
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
        await t.pump(const Duration(seconds: 1));
      }, () => _client);
      await expectLater(find.byKey(_key), matchesGoldenFile('../../build/tester/tab-$name.png'));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });
  }

  for (final sel in [0, 2, 3]) {
    testWidgets('bottom bar $sel', (t) async {
      if (!autoUpdateGoldenFiles) return;
      t.view.physicalSize = const Size(390, 120);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.darkWithoutWebFonts(),
        builder: (c, child) => RepaintBoundary(key: _key, child: child),
        home: Scaffold(
          bottomNavigationBar: LiquidGlassBottomNav(
            currentIndex: sel,
            onTap: (_) {},
            items: [
              const NavItemData(InIcons.home, 'Home'),
              const NavItemData(InIcons.reels, 'Reels'),
              const NavItemData(InIcons.popcorn, 'Popcorn',
                  image: 'assets/icon/popcorn-tab.png', plusWhenSelected: true),
              const NavItemData(InIcons.flame, 'Discover'),
              NavItemData(InIcons.chat, 'Chat', badge: ValueNotifier(3)),
            ],
          ),
        ),
      ));
      await t.pumpAndSettle();
      await expectLater(find.byKey(_key), matchesGoldenFile('../../build/tester/nav-$sel.png'));
    });
  }

  testWidgets('reel rail', (t) async {
    if (!autoUpdateGoldenFiles) return;
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final post = Post.fromJson({
      'id': 'p1',
      'mediaType': 'video',
      'text': 'Just vibing in my funk era',
      'likesCount': 110400,
      'commentsCount': 253,
      'canShare': true,
      'followingAuthor': false,
      'location': 'Pallavaram, Tambaram',
      'author': {'id': 'a', 'name': 'varun', 'username': 'varun'},
    });
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.darkWithoutWebFonts(),
      builder: (c, child) => RepaintBoundary(key: _key, child: child),
      home: Scaffold(
        backgroundColor: const Color(0xFF444444),
        body: ReelsFeed(
            reels: [post], onLike: (_) {}, onOpenComments: (_) {}, onSave: (_) {}),
      ),
    ));
    await t.pump(const Duration(milliseconds: 300));
    await expectLater(find.byKey(_key), matchesGoldenFile('../../build/tester/reel.png'));
    await t.longPress(find.byType(ReelsFeed));
    await t.pumpAndSettle();
    await expectLater(find.byKey(_key), matchesGoldenFile('../../build/tester/reel-menu.png'));
  });
}
