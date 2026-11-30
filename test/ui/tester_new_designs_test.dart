import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:insync/core/auth_provider.dart';
import 'package:insync/core/socket_service.dart';
import 'package:insync/models/room_models.dart';
import 'package:insync/models/user.dart';
import 'package:insync/screens/messages/group_thread_screen.dart';
import 'package:insync/screens/notifications/notifications_screen.dart';
import 'package:insync/screens/party/chat_overlay.dart';
import 'package:insync/screens/party/host_request_tray.dart';
import 'package:insync/screens/party/room_event_screen.dart';
import 'package:insync/screens/party/room_socket_controller.dart';
import 'package:insync/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Draws the Nov 2026 designs with realistic data (fake server) so they can
/// be checked by eye: build/tester/*.png with --update-goldens. Also fails
/// on any layout overflow.
class _FakeAuth extends AuthProvider {
  final User _u = User.fromJson({'id': 'me', 'name': 'Me', 'isVip': false});
  @override
  User? get user => _u;
}

final _now = DateTime.now();
String _ago(Duration d) => _now.subtract(d).toUtc().toIso8601String();

final _notifications = [
  {
    'id': 'n1',
    'type': 'room_invite',
    'title': 'Riya invited you to a room',
    'body': 'Movie night',
    'isRead': false,
    'createdAt': _ago(const Duration(minutes: 2)),
    'data': {'roomId': 'r1', 'fromUserId': 'u1'},
    'actor': {'id': 'u1', 'name': 'Riya'}
  },
  {
    'id': 'n2',
    'type': 'room_join_ask',
    'title': 'Arjun Kumar wants to join your lobby',
    'body': 'Friday jam',
    'isRead': false,
    'createdAt': _ago(const Duration(minutes: 5)),
    'data': {'roomId': 'r2', 'userId': 'u2', 'name': 'Arjun Kumar'},
    'actor': {'id': 'u2', 'name': 'Arjun Kumar'}
  },
  {
    'id': 'n3',
    'type': 'gift_received',
    'title': 'Kavya sent you a Rose',
    'body': '+50 coins',
    'isRead': false,
    'createdAt': _ago(const Duration(minutes: 12)),
    'data': {'fromUserId': 'u3'},
    'actor': {'id': 'u3', 'name': 'Kavya'}
  },
  for (var i = 0; i < 4; i++)
    {
      'id': 'l$i',
      'type': 'like',
      'title': '${['Meera', 'Sam', 'Dev', 'Asha'][i]} liked your post',
      'body': '',
      'isRead': true,
      'createdAt': _ago(Duration(minutes: 60 + i)),
      'data': {'postId': 'p1', 'fromUserId': 'v$i'},
      'actor': {
        'id': 'v$i',
        'name': ['Meera', 'Sam', 'Dev', 'Asha'][i]
      }
    },
  {
    'id': 'n5',
    'type': 'mention',
    'title': 'Sam mentioned you',
    'body': '@me pick the next song',
    'isRead': true,
    'createdAt': _ago(const Duration(hours: 2)),
    'data': {'postId': 'p2', 'fromUserId': 'v1'},
    'actor': {'id': 'v1', 'name': 'Sam'}
  },
  {
    'id': 'n6',
    'type': 'follow',
    'title': 'Dev started following you',
    'body': '',
    'isRead': true,
    'createdAt': _ago(const Duration(hours: 3)),
    'data': {'fromUserId': 'v2'},
    'actor': {'id': 'v2', 'name': 'Dev'}
  },
  {
    'id': 'n7',
    'type': 'friend_request',
    'title': 'Priyadharshini Venkataraman sent you a friend request',
    'body': '',
    'isRead': true,
    'createdAt': _ago(const Duration(hours: 4)),
    'data': {'fromUserId': 'v4', 'requestId': 'fr1'},
    'actor': {'id': 'v4', 'name': 'Priyadharshini Venkataraman'}
  },
  {
    'id': 'n8',
    'type': 'admin_broadcast',
    'title': 'Weekend tournament starts Saturday',
    'body': 'Free entry',
    'isRead': true,
    'createdAt': _ago(const Duration(days: 2)),
    'data': {},
  },
];

final _group = [
  for (final (i, s, t) in [
    (0, 'u1', 'who is coming tonight'),
    (1, 'u1', '8 pm'),
    (
      2,
      'u1',
      'usual place, bring snacks and the speaker please, it is going to be a long one'
    ),
    (3, 'u2', 'in'),
    (4, 'me', 'me too'),
    (5, 'me', 'leaving now'),
    (6, 'u2', 'see you'),
  ])
    {
      'id': 'g$i',
      'senderId': s,
      'senderName': s == 'u1'
          ? 'Riya Sharma'
          : s == 'u2'
              ? 'Arjun'
              : 'Me',
      'text': t,
      'messageType': 'text',
      'createdAt': _ago(Duration(minutes: 10 - i)),
    }
];

final _client = MockClient((req) async {
  final p = req.url.path;
  Object body = const [];
  if (p.endsWith('/notifications')) body = _notifications;
  if (p.endsWith('/groups/g1/messages')) body = _group;
  if (p.endsWith('/groups/g1')) {
    body = {
      'name': 'Weekend crew',
      'members': [1, 2, 3]
    };
  }
  return http.Response(jsonEncode(body), 200,
      headers: {'content-type': 'application/json'});
});

final _key = GlobalKey();

Future<void> _show(WidgetTester t, Widget w,
    {Size size = const Size(390, 844), double text = 1}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthProvider>.value(value: _FakeAuth()),
      ChangeNotifierProvider<SocketService>(create: (_) => SocketService()),
    ],
    child: MaterialApp(
      theme: AppTheme.darkWithoutWebFonts(),
      builder: (c, child) => RepaintBoundary(key: _key, child: child),
      home: MediaQuery(
          data: MediaQueryData(size: size, textScaler: TextScaler.linear(text)),
          child: w),
    ),
  ));
  await t
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  await t.pump(const Duration(milliseconds: 50));
  await t.pump(const Duration(seconds: 1));
}

// Pictures only with --update-goldens (to look at); a design change
// shouldn't fail the normal run.
Future<void> _snap(String name) async {
  if (!autoUpdateGoldenFiles) return;
  await expectLater(
      find.byKey(_key), matchesGoldenFile('../../build/tester/$name.png'));
}

List<RosterEntry> get _roster => [
      RosterEntry(userId: 'me', name: 'Me', isHost: false, micOn: false),
      RosterEntry(userId: 'u1', name: 'Riya Sharma', isHost: true, micOn: true),
      RosterEntry(userId: 'u2', name: 'Arjun', isHost: false, micOn: false),
      RosterEntry(userId: 'u3', name: 'Dev', isHost: false, micOn: false),
    ];

Widget _chat({Map<String, dynamic>? poll}) => Scaffold(
      backgroundColor: const Color(0xFF202020),
      body: SafeArea(
        child: ChatOverlay(
          messages: [
            {
              'system': true,
              'event': 'joined',
              'userId': 'u2',
              'text': 'Arjun joined',
              'ts': 1
            },
            {
              'system': true,
              'event': 'joinedMany',
              'count': 14,
              'ts': 2,
              'text': 'Kavya, Sam and 12 others joined',
              'people': [
                {'userId': 'x1', 'name': 'Kavya'},
                {'userId': 'x2', 'name': 'Sam'}
              ]
            },
            {
              'id': 'a',
              'senderId': 'u1',
              'name': 'Riya Sharma',
              'text': 'who is up for round 2',
              'ts': 3
            },
            {
              'id': 'b',
              'senderId': 'u1',
              'name': 'Riya Sharma',
              'text': 'I will pick the song',
              'ts': 4
            },
            {
              'id': 'c',
              'senderId': 'u2',
              'name': 'Arjun',
              'text': 'yes!!',
              'ts': 5
            },
            {
              'id': 'd',
              'senderId': 'me',
              'name': 'Me',
              'text': 'me too',
              'ts': 6
            },
            {
              'id': 'e',
              'senderId': 'me',
              'name': 'Me',
              'text':
                  'and a really long message that has to wrap onto a second line',
              'ts': 7
            },
            {
              'system': true,
              'event': 'micApproved',
              'userId': 'u3',
              'coHost': true,
              'targetUserId': 'u2',
              'text': 'Dev let Arjun on the mic',
              'ts': 8
            },
            {
              'system': true,
              'event': 'hostChanged',
              'userId': 'u3',
              'text': 'Dev is the host now',
              'ts': 9
            },
            {
              'system': true,
              'event': 'poll',
              'userId': 'u1',
              'name': 'Riya Sharma',
              'question': 'What next?',
              'text': 'Riya Sharma started a poll',
              'ts': 10
            },
          ],
          onSend: (a, b, {replyTo}) {},
          myUserId: 'me',
          primaryColor: Colors.red,
          textColor: Colors.white,
          roster: _roster,
          myMicOn: false,
          myMicRequested: false,
          onMicTap: () {},
          onPoll: () {},
          onGift: () {},
          onShare: () {},
          onInvite: () {},
          poll: poll,
          onVotePoll: (_) {},
        ),
      ),
    );

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    // The voice-note recorder has no test version.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('com.llfbandit.record/messages'),
            (_) async => null);
    final loader = FontLoader('Roboto');
    loader.addFont(File('test/fixtures/roboto-regular.ttf')
        .readAsBytes()
        .then((bytes) => ByteData.sublistView(bytes)));
    await loader.load();
  });

  for (final (label, size, text) in [
    ('phone', const Size(390, 844), 1.0),
    ('small-big-text', const Size(320, 640), 1.3),
  ]) {
    testWidgets('Bell list $label', (t) async {
      await http.runWithClient(() async {
        await _show(t, const NotificationsScreen(), size: size, text: text);
      }, () => _client);
      await _snap('bell-$label');
      if (label != 'phone') return; // Further down the list there.
      expect(find.textContaining('and 3 others', findRichText: true),
          findsOneWidget);
      expect(find.text('Let in'), findsOneWidget);
      expect(find.text('Accept'), findsOneWidget);
      expect(find.text('Follow back'), findsOneWidget);
      expect(find.text('Requests 1'), findsOneWidget);
    });

    testWidgets('Lobby chat $label', (t) async {
      await _show(
          t,
          _chat(poll: {
            'active': true,
            'question': 'What next?',
            'options': ['Movie', 'Ludo'],
            'votes': {'u1': 0, 'u2': 0, 'u3': 1, 'me': 0},
          }),
          size: size,
          text: text);
      await _snap('lobby-chat-$label');
    });

    testWidgets('Group chat $label', (t) async {
      await http.runWithClient(() async {
        await _show(
            t, const GroupThreadScreen(groupId: 'g1', name: 'Weekend crew'),
            size: size, text: text);
      }, () => _client);
      await _snap('group-chat-$label');
    });

    testWidgets('Host cards $label', (t) async {
      final rs =
          RoomSocketController(socket: null, roomId: 'r1', myUserId: 'me')
            ..hostId = 'me'
            ..roster = _roster
            ..call = {
              'pendingRequests': ['u2', 'u3', 'u1']
            }
            ..joinAsks = [
              {
                'userId': 'z',
                'name': 'Priyadharshini Venkataraman',
                'avatarUrl': null
              }
            ];
      await _show(
          t,
          Scaffold(
              backgroundColor: const Color(0xFF202020),
              body:
                  SafeArea(child: Column(children: [HostRequestTray(rs: rs)]))),
          size: size,
          text: text);
      await _snap('host-cards-$label');
    });

    testWidgets('Lobby ended $label', (t) async {
      await _show(
          t, RoomEventScreen.ended(by: 'Riya Sharma', roomTitle: 'Movie night'),
          size: size, text: text);
      await _snap('lobby-ended-$label');
    });
  }
}
