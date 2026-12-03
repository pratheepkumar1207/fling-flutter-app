import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insync/models/room_models.dart';
import 'package:insync/screens/party/chat_overlay.dart';

/// Lobby chat inside a room's NestedScrollView (voice and watch lobbies):
/// dragging down shows older messages, like any chat.
void main() {
  testWidgets('Drag down in lobby chat shows older messages', (t) async {
    t.view.physicalSize = const Size(390, 760);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final controller = ScrollController();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.black,
        body: NestedScrollView(
          controller: controller,
          headerSliverBuilder: (_, __) =>
              [const SliverToBoxAdapter(child: SizedBox(height: 150))],
          body: ChatOverlay(
            messages: [
              for (var i = 0; i < 60; i++)
                {
                  'id': 'm$i',
                  'senderId': i.isEven ? 'a' : 'b',
                  'name': i.isEven ? 'Asha' : 'Bala',
                  'text': 'message $i',
                  'ts': i
                }
            ],
            onSend: (a, b, {replyTo}) {},
            myUserId: 'me',
            primaryColor: Colors.red,
            textColor: Colors.white,
            roster: [
              RosterEntry(userId: 'a', name: 'Asha', isHost: true, micOn: false),
              RosterEntry(userId: 'b', name: 'Bala', isHost: false, micOn: false),
            ],
            myMicOn: false,
            myMicRequested: false,
            onMicTap: () {},
            onPoll: () {},
            onGift: () {},
            onShare: () {},
            onInvite: () {},
          ),
        ),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('message 59'), findsOneWidget);
    expect(find.text('message 30'), findsNothing);
    // Finger moves down: older messages come into view.
    await t.drag(find.text('message 59'), const Offset(0, 500));
    await t.pumpAndSettle();
    expect(find.text('message 59'), findsNothing);
    expect(find.textContaining('message 4', findRichText: true), findsWidgets);
  });
}
