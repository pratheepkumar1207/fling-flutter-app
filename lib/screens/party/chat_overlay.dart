import 'dart:ui' show ImageFilter;
import '../../widgets/insync_brand.dart';
import '../../widgets/animated_emoji.dart';
import '../../widgets/emoji_panel.dart';
import '../../widgets/sub_tiers.dart';
import 'pick_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/api_client.dart';
import '../../widgets/report_user_sheet.dart';
import '../../core/room_person_scope.dart';
import '../../core/room_prefs.dart';
import '../../models/room_models.dart';
import '../../theme/insync_icons.dart';
import '../../theme/app_colors.dart';
import '../../widgets/avatar.dart';
import '../../widgets/insync_attach_sheet.dart';
import '../../widgets/view_once.dart';
import '../../widgets/glass.dart';
import '../../widgets/insync_snack.dart';

// Deterministic per-sender name color, cycling through a small palette —
// matches WatchPartyDark.dc.html's floating chat, where each speaker's name
// is a distinct color instead of a uniform bubble color.
const _nameColors = [
  Color(0xFFDBB155), // gold
  Color(0xFFEE6373), // lilac
  Color(0xFF9DE8B8), // mint
  Color(0xFFEE6373), // rose
  Color(0xFFFFFFFF), // sky
];

/// Floating, translucent chat — meant to sit inside a Stack over a room's
/// "stage" area (video, game board, voice speaker grid). Used identically
/// by every room type now (Watch/Voice/Game) so the bottom-chat experience
/// reads the same everywhere, not just Watch Party.
class ChatOverlay extends StatefulWidget {
  final List<Map<String, dynamic>> messages;
  // mentionedUserIds are exactly the roster userIds picked via the @mention
  // suggestion list below (see _selectMention), not parsed back out of the
  // text — display names/handles can contain spaces or collide, so
  // regex-matching @handle tokens out of free text after the fact would be
  // unreliable. The server uses this list as-is (after validating each id
  // is actually in the room) to notify just those people.
  final void Function(String text, List<String> mentionedUserIds,
      {Map<String, dynamic>? replyTo}) onSend;
  // Long-press a message → pick an emoji: reacts to that message.
  final void Function(String messageId, String emoji)? onReact;
  // Room chat typing: who's typing now, and a ping while you type.
  final List<String> typingUserIds;
  final VoidCallback? onTyping;
  final String? myUserId;
  final Color primaryColor;
  final Color textColor;

  // Room roster, for the @mention suggestion list (handle + DP) shown
  // above the input while composing — see _mentionMatches/_selectMention.
  final List<RosterEntry> roster;

  final bool myMicOn;

  /// Off in live, which has separate camera and mic buttons.
  final bool showMic;

  /// The gift card with both people's photos.
  final bool showGiftCards;
  final bool myMicRequested;
  final VoidCallback onMicTap;
  final VoidCallback onPoll;
  final VoidCallback onGift;
  final VoidCallback onShare;
  final VoidCallback onInvite;
  // Lets the parent screen hide its own AppBar while the keyboard is up
  // composing a message (the video/audio player then slides up into that
  // freed space, chat gets the room below) — see party_screen.dart's
  // _chatFocused.
  final ValueChanged<bool>? onFocusChanged;
  // The vote for what plays next, shown right above the chat box.
  final DateTime? pickEndsAt;
  final bool pickWaiting;
  // For the "now playing" chat card's like icon (see syncHandler.js's
  // chat:message type:'nowPlaying') — reuses the same liked-songs set/
  // toggle the video players themselves use, so liking from chat and
  // liking from the player stay in sync.
  final Set<String> likedUrls;
  final void Function(Map<String, dynamic> item)? onToggleLike;

  /// Live: the host's fan club members, shown with a heart badge.
  final Set<String> fanIds;
  // Space kept clear on the right of the messages, for live's button rail.
  final double messagesRightInset;

  /// View-once photos: share one (from the camera or the gallery), open
  /// one (once, for 10 seconds), and — for your own — see who saw it.
  final void Function({required bool camera})? onViewOncePhoto;
  final Future<void> Function(String id, String senderName)? onOpenViewOnce;
  final void Function(String id)? onViewOnceSeen;

  /// The gift button in a room: who's tagged in the message box (if
  /// anyone) is who the gift is for; otherwise the gift sheet asks.
  final void Function(String? taggedUserId)? onGiftFor;

  /// The Now Playing line's skip: the host skips, everyone else votes.
  final bool isHost;
  final VoidCallback? onSkip;
  final VoidCallback? onVoteSkip;
  final int skipVoteCount;
  final int skipVoteRequired;

  /// Shown as the newest line in chat (the host's "Who can join?" card).
  final Widget? newestCard;

  /// The lobby's live poll, so a "started a poll" line can show the votes.
  final Map<String, dynamic>? poll;
  final void Function(int optionIndex)? onVotePoll;

  /// Narrow (the people panel is open): gift, invite and attach hide.
  final bool compact;

  const ChatOverlay({
    super.key,
    required this.messages,
    required this.onSend,
    this.onReact,
    this.typingUserIds = const [],
    this.onTyping,
    this.myUserId,
    required this.primaryColor,
    required this.textColor,
    required this.roster,
    required this.myMicOn,
    this.showMic = true,
    this.showGiftCards = true,
    required this.myMicRequested,
    required this.onMicTap,
    required this.onPoll,
    required this.onGift,
    required this.onShare,
    required this.onInvite,
    this.onFocusChanged,
    this.pickEndsAt,
    this.pickWaiting = false,
    this.likedUrls = const {},
    this.onToggleLike,
    this.fanIds = const {},
    this.messagesRightInset = 0,
    this.onViewOncePhoto,
    this.onOpenViewOnce,
    this.onViewOnceSeen,
    this.onGiftFor,
    this.isHost = false,
    this.onSkip,
    this.onVoteSkip,
    this.skipVoteCount = 0,
    this.skipVoteRequired = 1,
    this.poll,
    this.onVotePoll,
    this.newestCard,
    this.compact = false,
  });

  @override
  State<ChatOverlay> createState() => _ChatOverlayState();
}

class _ChatOverlayState extends State<ChatOverlay> with WidgetsBindingObserver {
  final _controller = TextEditingController();
  // View-once photos this person has opened (or tried to) here.
  final _openedViewOnce = <String>{};
  // The message being replied to (long-press or swipe a message).
  Map<String, dynamic>? _replyTo;

  void _startReply(Map<String, dynamic> m) {
    HapticFeedback.selectionClick();
    setState(() => _replyTo = m);
    _focusNode.requestFocus();
  }

  final _focusNode = FocusNode();
  bool _focused = false;
  // Non-null while the text after the last '@' looks like an in-progress
  // handle (no whitespace yet) — drives the mention suggestion list. Empty
  // string matches "just typed @", not "no @ at all".
  String? _mentionQuery;
  // Accumulates as mentions get picked from the suggestion list — sent
  // alongside the message text so the server knows exactly who to notify
  // without having to parse it back out of the text (see the widget's
  // onSend doc). Not pruned if the user later deletes an @mention from the
  // text — an over-notify on an edited-out mention is a much smaller
  // problem than a missed one from imperfect text parsing, and editing
  // back out a just-inserted mention is a rare enough case not worth the
  // extra bookkeeping to track precisely.
  final Set<String> _mentionedUserIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_updateMentionQuery);
    _controller.addListener(() {
      if (_controller.text.trim().isNotEmpty) widget.onTyping?.call();
    });
    // Collapses the attachment/gift/share/invite row and hands the parent
    // screen's AppBar space back while typing — restored once focus is
    // lost so the full control set is there the rest of the time.
    _focusNode.addListener(() {
      setState(() => _focused = _focusNode.hasFocus);
      widget.onFocusChanged?.call(_focusNode.hasFocus);
    });
  }

  // Closing the keyboard with Android's back gesture keeps the text field
  // focused, which would leave the room in its typing layout.
  bool _keyboardUp = false;

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final up = View.of(context).viewInsets.bottom > 0;
    if (_keyboardUp && !up && _focusNode.hasFocus) _focusNode.unfocus();
    _keyboardUp = up;
  }

  void _updateMentionQuery() {
    final text = _controller.text;
    final cursor = _controller.selection.baseOffset;
    if (cursor < 0 || cursor > text.length) {
      if (_mentionQuery != null) setState(() => _mentionQuery = null);
      return;
    }
    final upToCursor = text.substring(0, cursor);
    final at = upToCursor.lastIndexOf('@');
    if (at == -1 || (at > 0 && !RegExp(r'\s').hasMatch(upToCursor[at - 1]))) {
      if (_mentionQuery != null) setState(() => _mentionQuery = null);
      return;
    }
    final query = upToCursor.substring(at + 1);
    if (RegExp(r'\s').hasMatch(query)) {
      if (_mentionQuery != null) setState(() => _mentionQuery = null);
      return;
    }
    setState(() => _mentionQuery = query);
  }

  // The person's name goes in the box (not their handle): tags read as
  // names everywhere in the chat.
  void _selectMention(RosterEntry participant) {
    final handle = participant.name;
    final text = _controller.text;
    final cursor = _controller.selection.baseOffset;
    final upToCursor = cursor >= 0 ? text.substring(0, cursor) : text;
    final at = upToCursor.lastIndexOf('@');
    if (at == -1) return;
    final before = text.substring(0, at);
    final after = cursor >= 0 ? text.substring(cursor) : '';
    final insert = '@$handle ';
    final newText = '$before$insert$after';
    _controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: (before + insert).length),
    );
    _mentionedUserIds.add(participant.userId);
    _lastTagged = participant.userId;
    setState(() => _mentionQuery = null);
  }

  // Who was tagged last in the message box — the gift button's person.
  String? _lastTagged;

  void _send() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    final r = _replyTo;
    widget.onSend(text, _mentionedUserIds.toList(),
        replyTo: r == null
            ? null
            : {
                'id': r['id'],
                'senderId': r['senderId'],
                'name': r['name'],
                'text': r['text'],
              });
    _controller.clear();
    _mentionedUserIds.clear();
    _lastTagged = null;
    setState(() {
      _mentionQuery = null;
      _replyTo = null;
    });
  }

  // Everyone in the room by the names a tag can use (name or handle),
  // longest first so "@Arun Kumar" wins over "@Arun".
  List<(String, String)> get _tagNames {
    final out = <(String, String)>[];
    for (final r in widget.roster) {
      out.add((r.name, r.userId));
      if (r.username != null) out.add((r.username!, r.userId));
    }
    out.sort((a, b) => b.$1.length.compareTo(a.$1.length));
    return out;
  }

  /// Message text with tags picked out by the person's name (yours gold).
  List<InlineSpan> _textSpans(String text) {
    final names = _tagNames.where((n) => n.$1.trim().isNotEmpty).toList();
    final pattern = names.isEmpty
        ? RegExp(r'@([A-Za-z0-9_.]+)')
        : RegExp(
            '@(${names.map((n) => RegExp.escape(n.$1)).join('|')}|[A-Za-z0-9_.]+)',
            caseSensitive: false);
    final spans = <InlineSpan>[];
    var last = 0;
    for (final m in pattern.allMatches(text)) {
      if (m.start > last) {
        spans.add(TextSpan(text: text.substring(last, m.start)));
      }
      final tag = m.group(1)!.toLowerCase();
      final hit = names.where((n) => n.$1.toLowerCase() == tag).firstOrNull;
      final me = hit != null && hit.$2 == widget.myUserId;
      final shown = hit == null
          ? m.group(0)!
          : '@${widget.roster.where((r) => r.userId == hit.$2).firstOrNull?.name ?? m.group(1)}';
      spans.add(TextSpan(
          text: shown,
          style: TextStyle(
              fontWeight: FontWeight.w800,
              color: me ? AppColors.gold : Colors.white)));
      last = m.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return spans;
  }

  static const _textShadow = [
    Shadow(color: Color(0xE6000000), blurRadius: 4, offset: Offset(0, 1)),
  ];

  RosterEntry? _person(String? userId) =>
      widget.roster.where((r) => r.userId == userId).firstOrNull;

  /// One chat message: yours on the right, everyone else's on the left,
  /// each with the person's picture. Plain white text, no bubble (a soft
  /// shadow keeps it readable over video). Long-press or swipe to reply.
  Widget _messageLine(Map<String, dynamic> m, String name, String? senderId,
      {bool continued = false, bool nextContinues = false}) {
    final mine = senderId != null && senderId == widget.myUserId;
    final vip = m['isVip'] == true;
    final text = m['text'] as String? ?? '';
    final quote = m['replyTo'] is Map
        ? Map<String, dynamic>.from(m['replyTo'] as Map)
        : null;
    final quoteMine = quote?['senderId'] == widget.myUserId;
    final person = _person(senderId);
    final first = name.trim().split(RegExp(r'\s+')).first;
    final nameColor = mine
        ? AppColors.lilac
        : vip
            ? AppColors.gold
            : _nameColor(senderId);
    const style =
        TextStyle(fontSize: 13, color: Colors.white, shadows: _textShadow);
    // Only the first of back-to-back messages carries the name, on its own
    // line above. Your own messages sit on the right with no name.
    final nameSpans = <InlineSpan>[
      if (!continued && !mine) ...[
        if (vip)
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              margin: const EdgeInsets.only(right: 4),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                  color: AppColors.gold,
                  borderRadius: BorderRadius.circular(5)),
              child: const Text('VIP',
                  style: TextStyle(
                      color: Color(0xFF3A2300),
                      fontSize: 9,
                      fontWeight: FontWeight.w800)),
            ),
          ),
        // The host's subscribers: their level's badge.
        if (m['subTier'] is String)
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: SubTierBadge(m['subTier'] as String),
          ),
        if (!mine && widget.fanIds.contains(senderId))
          const WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: EdgeInsets.only(right: 3),
              child: InIcon(InIcons.heart,
                  size: 12, color: AppColors.pink, filled: true),
            ),
          ),
        TextSpan(
            text: first,
            style: m['subTier'] == 'platinum'
                ? const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFFFCCD2),
                    shadows: [Shadow(color: Color(0xFFFFA7B1), blurRadius: 8)])
                : TextStyle(fontWeight: FontWeight.w700, color: nameColor)),
      ],
    ];
    // 1–3 emoji alone: big and animated after the name.
    final Widget header = nameSpans.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 1),
            child: Text.rich(TextSpan(children: nameSpans),
                style: style.copyWith(fontSize: 12)),
          );
    final Widget message = ChatEmojiText.isBigEmoji(text)
        ? ChatEmojiText(text,
            style: const TextStyle(fontSize: 13, color: Colors.white))
        : Text.rich(
            TextSpan(children: animateEmojiSpans(_textSpans(text), 13)),
            style: mine ? style.copyWith(shadows: const []) : style,
          );
    // Yours: a red bubble on the right, tighter corners between messages
    // of one run.
    final Widget textLine = mine
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(16),
                bottomLeft: const Radius.circular(16),
                topRight: Radius.circular(continued ? 5 : 16),
                bottomRight: Radius.circular(nextContinues ? 5 : 16),
              ),
            ),
            child: message,
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [header, message]);
    final body = Column(
        crossAxisAlignment:
            mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (quote != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                  '\u21AA ${quoteMine ? 'You' : quote['name'] ?? 'Someone'}${'${quote['text'] ?? ''}'.isEmpty ? '' : ': ${quote['text']}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white, fontSize: 11, shadows: _textShadow)),
            ),
          textLine,
          if (m['reactions'] is Map && (m['reactions'] as Map).isNotEmpty)
            _reactionChips(m, false),
        ]);
    final maxW = MediaQuery.sizeOf(context).width * 0.72;
    final line = mine
        ? ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxW), child: body)
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (continued)
                const SizedBox(width: 24)
              else
                GestureDetector(
                  onTap: mine ? null : () => openRoomPerson(context, senderId),
                  child: SizedBox.square(
                    dimension: 24,
                    child: FittedBox(
                        child: Avatar(
                            src: person?.avatarUrl ?? m['avatarUrl'] as String?,
                            name: name,
                            size: AvatarSize.sm)),
                  ),
                ),
              const SizedBox(width: 7),
              Flexible(child: body),
            ],
          );
    return Padding(
      padding: EdgeInsets.only(bottom: nextContinues ? 3 : 8),
      child: _SwipeToReply(
        mine: mine,
        onReply: () => _startReply(m),
        child: Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: Semantics(
            label:
                '${mine ? 'You' : first}: $text. Long-press to react or reply',
            child: Builder(
              builder: (lineContext) => GestureDetector(
                onLongPress: () => _openMessageSheet(m,
                    lineContext: lineContext,
                    preview: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox.square(
                            dimension: 24,
                            child: FittedBox(
                                child: Avatar(
                                    src: person?.avatarUrl ??
                                        m['avatarUrl'] as String?,
                                    name: name,
                                    size: AvatarSize.sm)),
                          ),
                          const SizedBox(width: 7),
                          Flexible(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text.rich(
                                TextSpan(children: [
                                  TextSpan(
                                      text: '$first: ',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: nameColor)),
                                  ...animateEmojiSpans(_textSpans(text), 13),
                                ]),
                                style: style,
                              ),
                            ),
                          ),
                        ])),
                child: line,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Joins, leaves, removals and other room notes: small and centred.
  Widget _queuedLine(Map<String, dynamic> m) {
    const dim = Color(0xFFFFFFFF);
    final by = m['addedBy'] as String?;
    final name = by != null && by == widget.myUserId
        ? 'You'
        : m['addedByName'] as String? ?? _person(by)?.name;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(
          padding: EdgeInsets.only(top: 1, right: 6),
          child: InIcon(InIcons.pin, size: 13, color: dim),
        ),
        Expanded(
          child: Text.rich(
            TextSpan(
              style: const TextStyle(
                  color: dim, fontSize: 12.5, shadows: _textShadow),
              children: [
                WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: _NowPlayingLine._source(m['sourceType'] as String?)),
                const TextSpan(text: 'Queued · '),
                TextSpan(
                    text: m['title'] as String? ?? 'A song',
                    style: const TextStyle(color: Color(0xFFFFFFFF))),
                if (name != null) TextSpan(text: ' · $name'),
              ],
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ]),
    );
  }

  // Joins whose "Say hi" was tapped (by message ts), so it shows once.
  final Set<Object?> _saidHi = {};

  /// Someone joined: a chat row like a message (photo, bold name, "joined
  /// the lobby") with a "Say hi" chip. A burst of joins: two photos
  /// stacked and "X, Y and N more joined the lobby".
  Widget _joinLine(Map<String, dynamic> m) {
    final many = m['event'] == 'joinedMany';
    final people = [
      for (final p in (m['people'] as List? ?? const []))
        if (p is Map) Map<String, dynamic>.from(p)
    ];
    final text = m['text'] as String? ?? '';
    final userId = m['userId'] as String?;
    final person = _person(userId);
    final name = many
        ? text.replaceFirst(RegExp(r' joined$'), '')
        : (person?.name ?? text.replaceFirst(RegExp(r' joined$'), ''));
    final first = name.trim().split(RegExp(r'\s+')).first;
    Widget face(String? src, String n) => Container(
          decoration: const BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: Colors.black, spreadRadius: 1.5)]),
          child: SizedBox.square(
              dimension: 24,
              child: FittedBox(
                  child: Avatar(src: src, name: n, size: AvatarSize.sm))),
        );
    final Widget photo = many
        ? SizedBox(
            width: 40,
            height: 24,
            child: Stack(children: [
              if (people.length > 1)
                Positioned(
                    left: 15,
                    child: face(people[1]['avatarUrl'] as String?,
                        '${people[1]['name'] ?? ''}')),
              face(people.isNotEmpty ? people[0]['avatarUrl'] as String? : null,
                  people.isNotEmpty ? '${people[0]['name'] ?? ''}' : name),
            ]),
          )
        : GestureDetector(
            onTap:
                userId == null ? null : () => openRoomPerson(context, userId),
            child: face(person?.avatarUrl ?? m['avatarUrl'] as String?, name),
          );
    final canWave = !many &&
        userId != null &&
        userId != widget.myUserId &&
        !_saidHi.contains(m['ts']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        photo,
        const SizedBox(width: 7),
        Flexible(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(
                  text: name,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const TextSpan(text: ' joined the lobby'),
            ]),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: Colors.white, fontSize: 12.5, shadows: _textShadow),
          ),
        ),
        if (canWave) ...[
          const SizedBox(width: 8),
          Semantics(
            button: true,
            label: 'Say hi to $first',
            child: Material(
              color: Colors.black,
              shape: const StadiumBorder(
                  side: BorderSide(color: AppColors.primary)),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () {
                  setState(() => _saidHi.add(m['ts']));
                  widget.onSend('Hi @$name 👋', [userId]);
                },
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('👋', style: TextStyle(fontSize: 12)),
                    SizedBox(width: 4),
                    Text('Say hi',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _badgedFace(Map<String, dynamic> m, InIconData badge) {
    final id = m['userId'] as String?;
    final p = _person(id);
    return GestureDetector(
      onTap: id == null ? null : () => openRoomPerson(context, id),
      child: SizedBox(
        width: 28,
        height: 26,
        child: Stack(clipBehavior: Clip.none, children: [
          SizedBox.square(
            dimension: 24,
            child: FittedBox(
                child: Avatar(
                    src: p?.avatarUrl ?? m['avatarUrl'] as String?,
                    name: p?.name ?? m['name'] as String? ?? '',
                    size: AvatarSize.sm)),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.black, width: 1.5)),
              alignment: Alignment.center,
              child: InIcon(badge, size: 8, color: Colors.white),
            ),
          ),
        ]),
      ),
    );
  }

  /// "Dev is the host now" / "Dev let Arjun on the mic": a chat row with
  /// the person's photo and a small red badge.
  Widget _roleLine(Map<String, dynamic> m) {
    final host = m['event'] == 'hostChanged';
    final text = m['text'] as String? ?? '';
    final p = _person(m['userId'] as String?);
    final actor = p?.name ??
        RegExp(host ? r'^(.*?) is ' : r'^(.*?) let ')
            .firstMatch(text)
            ?.group(1) ??
        '';
    final rest = actor.isNotEmpty && text.startsWith(actor)
        ? text.substring(actor.length)
        : ' $text';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        _badgedFace(m, host ? InIcons.crownMini : InIcons.mic),
        const SizedBox(width: 7),
        Flexible(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(
                  text: actor,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              if (m['coHost'] == true)
                const WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: EdgeInsets.only(left: 4),
                    child: _Tag('co-host'),
                  ),
                ),
              TextSpan(text: rest),
            ]),
            style: const TextStyle(
                color: Colors.white, fontSize: 12.5, shadows: _textShadow),
          ),
        ),
      ]),
    );
  }

  /// "Riya started a poll": a chat row with the poll's live votes. Tap an
  /// answer to vote. Older polls show as closed.
  Widget _pollLine(Map<String, dynamic> m) {
    final poll = widget.poll;
    final question = m['question'] as String? ?? '';
    final live =
        poll != null && poll['active'] == true && poll['question'] == question;
    final options = live
        ? (poll['options'] as List? ?? const []).map((o) => '$o').toList()
        : const <String>[];
    final votes = live
        ? Map<String, dynamic>.from(poll['votes'] as Map? ?? const {})
        : const <String, dynamic>{};
    final total = votes.length;
    final mineVote = votes[widget.myUserId];
    final name = _person(m['userId'] as String?)?.name ??
        m['name'] as String? ??
        'Someone';
    final footer = live
        ? '$total vote${total == 1 ? '' : 's'}${mineVote == null ? ' · tap to vote' : ''}'
        : 'Poll closed';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _badgedFace(m, InIcons.poll),
        const SizedBox(width: 7),
        Flexible(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text.rich(
                    TextSpan(children: [
                      TextSpan(
                          text: name.split(' ').first,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      const TextSpan(text: ' started a poll'),
                    ]),
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        shadows: _textShadow)),
                const SizedBox(height: 3),
                Container(
                  constraints: const BoxConstraints(maxWidth: 260),
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white),
                  ),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(question,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700)),
                        for (var k = 0; k < options.length; k++)
                          _pollOption(options[k], k,
                              share: total == 0
                                  ? 0
                                  : votes.values.where((v) => v == k).length /
                                      total,
                              picked: mineVote == k),
                        const SizedBox(height: 5),
                        Text(footer,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 11)),
                      ]),
                ),
              ]),
        ),
      ]),
    );
  }

  Widget _pollOption(String label, int index,
      {required double share, required bool picked}) {
    final pct = (share * 100).round();
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Semantics(
        button: true,
        selected: picked,
        label: '$label, $pct percent',
        child: GestureDetector(
          onTap: widget.onVotePoll == null
              ? null
              : () => widget.onVotePoll!(index),
          child: Container(
            height: 30,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border:
                  Border.all(color: picked ? AppColors.primary : Colors.white),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(children: [
              FractionallySizedBox(
                widthFactor: share.clamp(0, 1).toDouble(),
                heightFactor: 1,
                child: Container(
                    color:
                        picked ? AppColors.primary : const Color(0xFF3A0A12)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('$label · $pct%',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(color: Colors.white, fontSize: 12)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _eventLine(Map<String, dynamic> m) {
    final event = m['event'] as String?;
    // A Platinum subscriber joining: a purple banner, not a small note.
    if (event == 'joined' && m['subTier'] == 'platinum') {
      final who = _person(m['userId'] as String?);
      final name = (m['text'] as String? ?? '').replaceAll(' joined', '');
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          padding: const EdgeInsets.fromLTRB(4, 4, 24, 4),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
                colors: [Color(0xFFEA4457), Color(0x00EA4457)]),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(color: Color(0xFFFFCCD2), spreadRadius: 2)
                  ]),
              child: SizedBox.square(
                dimension: 26,
                child: FittedBox(
                    child: Avatar(
                        src: who?.avatarUrl ?? m['avatarUrl'] as String?,
                        name: name,
                        size: AvatarSize.sm)),
              ),
            ),
            const SizedBox(width: 8),
            Text(name,
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5)),
            const SizedBox(width: 6),
            const SubTierBadge('platinum'),
            const Text('joined',
                style: TextStyle(color: Colors.white, fontSize: 12)),
          ]),
        ),
      );
    }
    if (event == 'joined' || event == 'joinedMany') return _joinLine(m);
    if (event == 'hostChanged' || event == 'micApproved') {
      return _roleLine(m);
    }
    if (event == 'poll') return _pollLine(m);
    final text = m['text'] as String? ?? '';
    final removed = event == 'removed';
    final color = removed ? const Color(0xFFEE6373) : const Color(0xFFFFFFFF);
    final person = _person(m['userId'] as String?);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        if (event == 'joined')
          Padding(
            padding: const EdgeInsets.only(right: 5),
            child: SizedBox.square(
              dimension: 16,
              child: FittedBox(
                  child: Avatar(
                      src: person?.avatarUrl ?? m['avatarUrl'] as String?,
                      name: text,
                      size: AvatarSize.sm)),
            ),
          )
        else if (event == 'left' || removed)
          Padding(
            padding: const EdgeInsets.only(right: 5),
            child: InIcon(removed ? InIcons.block : InIcons.logout,
                size: 13, color: color),
          ),
        Flexible(
          child: Text(
              removed
                  ? text.replaceFirst(
                      ' was removed', ' was removed by the host')
                  : text,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: color, fontSize: 11.5, shadows: _textShadow)),
        ),
      ]),
    );
  }

  Widget _typingRow() {
    final people = [
      for (final id in widget.typingUserIds)
        if (id != widget.myUserId) _person(id)
    ].whereType<RosterEntry>().take(3).toList();
    final names = people.map((p) => p.name.split(' ').first).join(', ');
    return Semantics(
      label: '$names typing',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6, left: 2),
        child: Row(children: [
          SizedBox(
            width: people.isEmpty ? 0 : 20.0 + (people.length - 1) * 13,
            height: 20,
            child: Stack(children: [
              for (var i = 0; i < people.length; i++)
                Positioned(
                  left: i * 13.0,
                  child: SizedBox.square(
                    dimension: 20,
                    child: FittedBox(
                      child: Avatar(
                          src: people[i].avatarUrl,
                          name: people[i].name,
                          size: AvatarSize.sm),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(width: 7),
          const InsyncDots(size: 5),
        ]),
      ),
    );
  }

  // Long-press anything in chat (a message, Now Playing, a join or leave):
  // a black sheet with what you pressed, the actions, search and the emoji
  // 7 across, 4 rows showing, scrolling down.
  static const _watchEmoji = ['🎥', '💿', '🍿', '🎭', '🎬', '🎤', '🎶', '🎵'];

  void _openMessageSheet(Map<String, dynamic> m,
      {BuildContext? lineContext, Widget? preview}) {
    HapticFeedback.selectionClick();
    final id = m['id'] as String?;
    final canReact = id != null && widget.onReact != null;
    final np = m['type'] == 'nowPlaying';
    final event = m['system'] == true && !np;
    final title = m['title'] as String? ?? 'Untitled';
    final senderId = m['senderId'] as String?;
    final person = _person(senderId);
    final name = np
        ? 'Now playing'
        : event
            ? ''
            : (m['name'] as String? ?? 'Someone').split(' ').first;
    final body = np ? title : (m['text'] as String? ?? '');
    final ts = (m['ts'] as num?)?.toInt();
    final time = ts == null
        ? ''
        : TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(ts))
            .format(context);
    final pinner =
        m['pinnedByName'] as String? ?? _person(m['pinnedBy'] as String?)?.name;
    void reply() => _startReply(np
        ? {
            'id': id,
            'senderId': 'system',
            'name': 'Now Playing',
            'text': title,
          }
        : event
            ? {'id': id, 'senderId': 'system', 'name': body, 'text': ''}
            : m);
    final actions = <(InIconData, String, VoidCallback)>[
      if (np)
        (
          InIcons.send,
          'Share',
          () => Share.share('$title ${m['videoUrl'] ?? ''}'.trim())
        ),
      (
        InIcons.copy,
        'Copy',
        () => Clipboard.setData(ClipboardData(text: np ? title : body))
      ),
      (InIcons.reply, 'Reply', reply),
      if (np && m['pinnedBy'] is String)
        (
          InIcons.shield,
          'Report',
          () => showReportReasonSheet(context,
              userName: 'this video',
              onSubmit: (reason) =>
                  ApiClient.post('/social/report/${m['pinnedBy']}', body: {
                    'reason': 'Video "$title" ${m['videoUrl'] ?? ''}: $reason'
                  }).catchError((_) => null))
        ),
    ];
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.black,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheet) => Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.of(sheet).viewInsets.bottom),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 6),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              // What you pressed.
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (np)
                  Container(
                    width: 48,
                    height: 32,
                    margin: const EdgeInsets.only(top: 2),
                    decoration: BoxDecoration(
                        color: const Color(0xFF000000),
                        borderRadius: BorderRadius.circular(6)),
                    clipBehavior: Clip.antiAlias,
                    child: m['thumbnail'] is String
                        ? Image.network(m['thumbnail'] as String,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const SizedBox.shrink())
                        : const Center(
                            child: InIcon(InIcons.play,
                                size: 16, color: Colors.white)),
                  )
                else
                  SizedBox.square(
                    dimension: 40,
                    child: FittedBox(
                        child: Avatar(
                            src: person?.avatarUrl ?? m['avatarUrl'] as String?,
                            name: event ? body : (m['name'] as String?),
                            size: AvatarSize.md)),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(children: [
                            if (name.isNotEmpty)
                              TextSpan(
                                  text: np ? '$name ' : '$name: ',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700)),
                            TextSpan(text: body),
                          ]),
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 15, height: 1.3),
                        ),
                        const SizedBox(height: 3),
                        Text(
                            [
                              if (time.isNotEmpty) time,
                              if (np && pinner != null) 'by $pinner',
                            ].join(' \u00B7 '),
                            style: const TextStyle(
                                color: Color(0xFFFFFFFF), fontSize: 12)),
                      ]),
                ),
              ]),
              const SizedBox(height: 16),
              // Actions.
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  for (final (icon, label, action) in actions)
                    InkResponse(
                      radius: 34,
                      onTap: () {
                        Navigator.of(sheet).pop();
                        action();
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          InIcon(icon, size: 22, color: Colors.white),
                          const SizedBox(height: 5),
                          Text(label,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 13)),
                        ]),
                      ),
                    ),
                ],
              ),
              if (canReact) ...[
                const SizedBox(height: 10),
                EmojiSheetGrid(
                  leading: np ? _watchEmoji : const [],
                  onPick: (e) {
                    Navigator.of(sheet).pop();
                    widget.onReact?.call(id, e);
                  },
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  // Now Playing and join/leave lines work like messages: long-press for
  // the sheet, swipe to reply, reactions underneath.
  Widget _systemLine(Map<String, dynamic> m, Widget line,
      {bool centered = false}) {
    final hasReactions =
        m['reactions'] is Map && (m['reactions'] as Map).isNotEmpty;
    return _SwipeToReply(
      mine: false,
      onReply: () => _startReply(m['type'] == 'nowPlaying'
          ? {
              'id': m['id'],
              'senderId': 'system',
              'name': 'Now Playing',
              'text': m['title'] ?? 'Untitled',
            }
          : {
              'id': m['id'],
              'senderId': 'system',
              'name': m['text'] ?? '',
              'text': '',
            }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: () => _openMessageSheet(m),
        child: Column(
          crossAxisAlignment:
              centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            line,
            if (hasReactions)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Transform.translate(
                    offset: const Offset(0, -4),
                    child: _reactionChips(m, false, center: centered)),
              ),
          ],
        ),
      ),
    );
  }

  // Long-press a reaction: who reacted with what.
  void _showReactors(Map<String, dynamic> m) {
    final r = Map<String, dynamic>.from(m['reactions'] as Map);
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.black,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          children: [
            for (final e in r.entries)
              if (e.value is List)
                for (final uid in (e.value as List).whereType<String>())
                  ListTile(
                    dense: true,
                    leading: Avatar(
                        src: _person(uid)?.avatarUrl,
                        name: _person(uid)?.name ?? 'Someone',
                        size: AvatarSize.sm),
                    title: Text(
                        uid == widget.myUserId
                            ? 'You'
                            : _person(uid)?.name ?? 'Someone',
                        style: const TextStyle(color: Colors.white)),
                    trailing: AnimatedEmoji(e.key, size: 24, repeat: false),
                  ),
          ],
        ),
      ),
    );
  }

  // The emoji people reacted with, under the message; tap one to add or
  // take back yours.
  Widget _reactionChips(Map<String, dynamic> m, bool mine,
      {bool center = false}) {
    final r = Map<String, dynamic>.from(m['reactions'] as Map);
    final id = m['id'] as String?;
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        alignment: center
            ? WrapAlignment.center
            : mine
                ? WrapAlignment.end
                : WrapAlignment.start,
        children: [
          for (final e in r.entries)
            if (e.value is List && (e.value as List).isNotEmpty)
              GestureDetector(
                onTap:
                    id == null ? null : () => widget.onReact?.call(id, e.key),
                onLongPress: () => _showReactors(m),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: (e.value as List).contains(widget.myUserId)
                        ? const Color(0x66FF5266)
                        : const Color(0x33FFFFFF),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    // Just one person: their photo with the emoji.
                    if ((e.value as List).length == 1 && r.length == 1)
                      Padding(
                        padding: const EdgeInsets.only(right: 3),
                        child: SizedBox.square(
                          dimension: 16,
                          child: FittedBox(
                            child: Avatar(
                                src: _person((e.value as List).first as String?)
                                    ?.avatarUrl,
                                name:
                                    _person((e.value as List).first as String?)
                                            ?.name ??
                                        '?',
                                size: AvatarSize.sm),
                          ),
                        ),
                      ),
                    AnimatedEmoji(e.key, size: 15, repeat: false),
                    if ((e.value as List).length > 1) ...[
                      const SizedBox(width: 3),
                      Text('${(e.value as List).length}',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600)),
                    ],
                  ]),
                ),
              ),
        ],
      ),
    );
  }

  void _openEmoji() => showModalBottomSheet(
        context: context,
        backgroundColor: const Color(0xFF000000),
        isScrollControlled: true,
        builder: (sheet) => Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.of(sheet).viewInsets.bottom),
          child: SafeArea(
            child: EmojiPanel(onPick: (e) {
              final t = _controller.text;
              final at = _controller.selection.baseOffset;
              final pos = at < 0 ? t.length : at;
              _controller.value = TextEditingValue(
                text: t.substring(0, pos) + e + t.substring(pos),
                selection: TextSelection.collapsed(offset: pos + e.length),
              );
            }),
          ),
        ),
      );

  void _gift() {
    final giftFor = widget.onGiftFor;
    if (giftFor == null) {
      widget.onGift();
      return;
    }
    final tagged = _lastTagged;
    final stillTagged = tagged != null &&
        _mentionedUserIds.contains(tagged) &&
        _controller.text.contains('@${_person(tagged)?.name ?? ''}');
    giftFor(stillTagged ? tagged : null);
  }

  Future<void> _openAttach() async {
    final kind = await showInsyncAttachSheet(context, options: [
      if (widget.onViewOncePhoto != null) ...[
        AttachKind.gallery,
        AttachKind.camera,
      ],
      AttachKind.poll,
    ]);
    switch (kind) {
      case AttachKind.gallery:
        widget.onViewOncePhoto?.call(camera: false);
      case AttachKind.camera:
        widget.onViewOncePhoto?.call(camera: true);
      case AttachKind.poll:
        widget.onPoll();
      default:
        break;
    }
  }

  /// A view-once photo in the room chat. Others tap to open it once; after
  /// that it blows away. The sender sees how many people have seen it.
  Widget _viewOnceLine(
      Map<String, dynamic> m, String id, String name, String? senderId) {
    final mine = senderId == widget.myUserId;
    final opened = _openedViewOnce.contains(id);
    final seen = (m['seenCount'] as num?)?.toInt() ?? 0;
    Widget card(
            {required Widget icon,
            required Widget body,
            VoidCallback? onTap,
            bool chevron = false}) =>
        Semantics(
          button: onTap != null,
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 270),
              padding: const EdgeInsets.fromLTRB(8, 7, 10, 7),
              decoration: BoxDecoration(
                color: mine
                    ? const Color(0xFFB81427)
                    : AppColors.primary.withValues(alpha: 0.32),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.lilac, width: 1.2),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: mine ? Colors.black : const Color(0xFF000000)),
                  child: Center(child: icon),
                ),
                const SizedBox(width: 9),
                Flexible(child: body),
                if (chevron) ...[
                  const SizedBox(width: 6),
                  const InIcon(InIcons.right, size: 16, color: Colors.white),
                ],
              ]),
            ),
          ),
        );
    const sub = TextStyle(color: Color(0xFFFCD6DB), fontSize: 11.5);
    final Widget line;
    if (mine) {
      line = card(
        icon: const InIcon(InIcons.eye, size: 16, color: Colors.white),
        chevron: widget.onViewOnceSeen != null,
        onTap: widget.onViewOnceSeen == null
            ? null
            : () => widget.onViewOnceSeen!(id),
        body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Your photo',
                  style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 13)),
              Text(seen == 0 ? 'Not seen yet' : 'Seen by $seen', style: sub),
            ]),
      );
    } else {
      line = VanishOnce(
        gone: opened,
        after: ViewOnceGoneNote('$name’s photo · viewed'),
        child: card(
          icon: const InIcon(InIcons.eye, size: 16, color: AppColors.lilac),
          onTap: widget.onOpenViewOnce == null
              ? null
              : () async {
                  await widget.onOpenViewOnce!(id, name);
                  if (mounted) setState(() => _openedViewOnce.add(id));
                },
          body: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                RichText(
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  text: TextSpan(
                      style: const TextStyle(fontSize: 13, color: Colors.white),
                      children: [
                        TextSpan(
                            text: name,
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: _nameColor(senderId))),
                        const TextSpan(text: ' sent a photo'),
                      ]),
                ),
                const Text('Tap to open · 10 sec', style: sub),
              ]),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: line),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Color _nameColor(String? senderId) {
    if (senderId == null) return _nameColors[0];
    return _nameColors[senderId.hashCode.abs() % _nameColors.length];
  }

  List<RosterEntry> get _mentionMatches {
    final query = _mentionQuery;
    if (query == null) return const [];
    final q = query.toLowerCase();
    return widget.roster
        .where((p) {
          if (widget.myUserId != null && p.userId == widget.myUserId) {
            return false;
          }
          final handle = (p.username ?? p.name).toLowerCase();
          return handle.contains(q);
        })
        .take(6)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    // Everything that happened in the room, in order: messages, what
    // played, joins, leaves and removals. Gift cards where the room shows
    // them.
    final visible = widget.messages
        .where((m) => m['gift'] != true || widget.showGiftCards)
        // Who queued or picked what lives in the queue, not in chat.
        .where((m) => m['type'] != 'queued')
        .where((m) => !(m['system'] == true &&
            RegExp(r'^\S+ .+ (picked|queued) ').hasMatch('${m['text'] ?? ''}')))
        .where((m) =>
            m['system'] != true ||
            m['type'] == 'nowPlaying' ||
            m['gift'] == true ||
            '${m['text'] ?? ''}'.trim().isNotEmpty)
        .toList()
        .reversed
        .toList();
    // The newest Now Playing line is the one playing; older ones played.
    final current = visible
        .where((m) => m['type'] == 'nowPlaying')
        .map((m) => m['ts'])
        .firstOrNull;
    final matches = _mentionMatches;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: visible.isEmpty && widget.newestCard == null
              ? const SizedBox.shrink()
              : ListView.builder(
                  reverse: true,
                  // Scrolls on its own. Inside a room's NestedScrollView it
                  // used to be linked to the header above, and with the
                  // newest-at-the-bottom order that made swipes go the
                  // wrong way.
                  primary: false,
                  padding:
                      EdgeInsets.fromLTRB(0, 8, widget.messagesRightInset, 8),
                  itemCount:
                      visible.length + (widget.newestCard != null ? 1 : 0),
                  itemBuilder: (context, i) {
                    if (widget.newestCard != null) {
                      if (i == 0) return widget.newestCard!;
                      i -= 1;
                    }
                    final m = visible[i];
                    if (m['type'] == 'queued') return _queuedLine(m);
                    if (m['gift'] == true) {
                      return _GiftChatCard(message: m, roster: widget.roster);
                    }
                    if (m['type'] == 'nowPlaying') {
                      final pinnerId = m['pinnedBy'] as String?;
                      final onRoster = _person(pinnerId);
                      final playing = m['ts'] == current;
                      return _systemLine(
                          m,
                          _NowPlayingLine(
                            message: m,
                            playing: playing,
                            pinnerName:
                                m['pinnedByName'] as String? ?? onRoster?.name,
                            pinnerAvatar: m['pinnedByAvatar'] as String? ??
                                onRoster?.avatarUrl,
                            liked: widget.likedUrls
                                .contains(m['videoUrl'] as String?),
                            onToggleLike: widget.onToggleLike == null
                                ? null
                                : () => widget.onToggleLike!(m),
                            isHost: widget.isHost,
                            onSkip: playing ? widget.onSkip : null,
                            onVoteSkip: playing ? widget.onVoteSkip : null,
                            skipVoteCount: widget.skipVoteCount,
                            skipVoteRequired: widget.skipVoteRequired,
                          ));
                    }
                    if (m['system'] == true) {
                      final join = const {
                        'joined',
                        'joinedMany',
                        'hostChanged',
                        'micApproved',
                        'poll'
                      }.contains(m['event']);
                      return _systemLine(m, _eventLine(m),
                          centered: !join || m['subTier'] == 'platinum');
                    }
                    final name = m['name'] as String? ?? 'Someone';
                    final senderId = m['senderId'] as String?;
                    final viewOnceId = m['viewOnceId'] as String?;
                    if (viewOnceId != null) {
                      return _viewOnceLine(m, viewOnceId, name, senderId);
                    }
                    // Back-to-back messages from one person: photo and
                    // name only on the first.
                    bool plain(Map<String, dynamic>? x) =>
                        x != null &&
                        x['system'] != true &&
                        x['type'] == null &&
                        x['gift'] != true &&
                        x['viewOnceId'] == null;
                    final older =
                        i + 1 < visible.length ? visible[i + 1] : null;
                    final newer = i > 0 ? visible[i - 1] : null;
                    return _messageLine(m, name, senderId,
                        continued:
                            plain(older) && older!['senderId'] == senderId,
                        nextContinues:
                            plain(newer) && newer!['senderId'] == senderId);
                  },
                ),
        ),
        if (matches.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: Container(
                  constraints: const BoxConstraints(maxHeight: 200),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Padding(
                        padding: EdgeInsets.fromLTRB(14, 8, 14, 0),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text('Tap someone to tag them',
                              style:
                                  TextStyle(color: Colors.white, fontSize: 11)),
                        ),
                      ),
                      Flexible(
                        child: Container(
                          constraints: const BoxConstraints(maxHeight: 180),
                          child: ListView.builder(
                            shrinkWrap: true,
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            itemCount: matches.length,
                            itemBuilder: (context, i) {
                              final p = matches[i];
                              final handle = p.username ?? p.name;
                              return ListTile(
                                dense: true,
                                visualDensity: VisualDensity.compact,
                                leading: Avatar(
                                  src: p.avatarUrl,
                                  name: p.name,
                                  size: AvatarSize.sm,
                                ),
                                title: Text(p.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600)),
                                subtitle: Text('@$handle',
                                    style: const TextStyle(
                                        color: AppColors.lilac, fontSize: 12)),
                                trailing: p.isHost
                                    ? const InIcon(InIcons.crown,
                                        size: 14,
                                        color: AppColors.gold,
                                        filled: true)
                                    : null,
                                onTap: () => _selectMention(p),
                              );
                            },
                          ),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        if (widget.pickEndsAt != null || widget.pickWaiting)
          PickBanner(endsAt: widget.pickEndsAt, waiting: widget.pickWaiting),
        // Who's typing: their faces and the bouncing dots, no words.
        if (widget.typingUserIds
            .where((id) => id != widget.myUserId)
            .isNotEmpty)
          _typingRow(),
        if (_replyTo != null)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
              border: const Border(
                  left: BorderSide(color: AppColors.lilac, width: 3)),
            ),
            child: Row(children: [
              const InIcon(InIcons.reply, size: 16, color: AppColors.lilac),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                          _replyTo!['senderId'] == widget.myUserId
                              ? 'Replying to yourself'
                              : 'Replying to ${_replyTo!['name'] ?? 'Someone'}',
                          style: const TextStyle(
                              color: AppColors.lilac,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700)),
                      Text('${_replyTo!['text'] ?? ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12)),
                    ]),
              ),
              IconButton(
                tooltip: 'Cancel reply',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _replyTo = null),
                icon:
                    const InIcon(InIcons.close, size: 16, color: Colors.white),
              ),
            ]),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (widget.showMic)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: AnimatedBuilder(
                  animation: Listenable.merge(
                      [RoomPrefs.instance, RoomPrefs.instance.talking]),
                  builder: (context, _) {
                    final prefs = RoomPrefs.instance;
                    final ptt = prefs.pushToTalk && widget.myMicOn;
                    final talking = ptt && prefs.talking.value;
                    final button = GlassCircleButton(
                      size: 42,
                      onTap: ptt
                          ? () => ScaffoldMessenger.of(context).showSnackBar(
                              insyncSnackBar(
                                  content: Text(
                                      'Push to talk is on — hold the mic to speak.')))
                          : widget.onMicTap,
                      color: talking
                          ? AppColors.pink
                          : ptt
                              ? AppColors.primary.withValues(alpha: 0.55)
                              : widget.myMicOn
                                  ? AppColors.primary
                                  : (widget.myMicRequested
                                      ? widget.primaryColor
                                          .withValues(alpha: 0.6)
                                      : null),
                      child: InIcon(
                          widget.myMicOn && (!ptt || talking)
                              ? InIcons.mic
                              : InIcons.micoff,
                          color: Colors.white,
                          size: 20),
                    );
                    if (!ptt) return button;
                    return Semantics(
                      label: 'Hold to talk',
                      child: Listener(
                        onPointerDown: (_) => prefs.talking.value = true,
                        onPointerUp: (_) => prefs.talking.value = false,
                        onPointerCancel: (_) => prefs.talking.value = false,
                        child: button,
                      ),
                    );
                  },
                ),
              ),
            Expanded(
              child: Container(
                constraints: const BoxConstraints(minHeight: 42),
                padding: const EdgeInsets.only(left: 14, right: 6),
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(100),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        focusNode: _focusNode,
                        style:
                            const TextStyle(color: Colors.white, fontSize: 14),
                        // Otherwise picks up the app's default theme
                        // accent for the cursor/selection handles — a
                        // stray splash of color against this glass bar's
                        // neutral look while typing.
                        cursorColor: Colors.white,
                        onSubmitted: (_) => _send(),
                        decoration: const InputDecoration(
                          hintText: 'Message…',
                          hintStyle: TextStyle(color: Colors.white),
                          // No second box inside the bar: the app's
                          // filled field style is switched off here.
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(vertical: 9),
                        ),
                      ),
                    ),
                    _inlineIcon(InIcons.smile, 'Emoji', _openEmoji),
                    if (!widget.compact)
                      _inlineIcon(InIcons.clip, 'Attach', _openAttach),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            // While typing: just Send. Otherwise gift and invite.
            if (widget.compact && !_focused)
              const SizedBox.shrink()
            else if (_focused)
              GlassCircleButton(
                size: 42,
                onTap: _send,
                color: widget.primaryColor,
                child:
                    const InIcon(InIcons.send, color: Colors.white, size: 19),
              )
            else ...[
              Semantics(
                button: true,
                label: 'Send a gift',
                child: GlassCircleButton(
                  size: 42,
                  onTap: _gift,
                  color: const Color(0xFF2A2310),
                  child: const InIcon(InIcons.gift,
                      color: AppColors.gold, size: 20),
                ),
              ),
              const SizedBox(width: 6),
              Semantics(
                button: true,
                label: 'Invite people',
                child: GlassCircleButton(
                  size: 42,
                  onTap: widget.onInvite,
                  child: const InIcon(InIcons.useradd,
                      color: Colors.white, size: 20),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _inlineIcon(InIconData icon, String label, VoidCallback onTap) {
    return Semantics(
      button: true,
      label: label,
      child: InkResponse(
        onTap: onTap,
        radius: 20,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: InIcon(icon, color: Colors.white, size: 19),
        ),
      ),
    );
  }
}

// The "now playing" entry in chat itself — see syncHandler.js's
// chat:message type:'nowPlaying'. No box: the site's icon inside the text,
// "Now Playing" (or "Played" once something newer started), the title and
// the pinner's picture and name, at most 3 lines with the title cut so the
// name always shows. Like and skip sit on the right at the middle line.
class _NowPlayingLine extends StatelessWidget {
  final Map<String, dynamic> message;
  final bool playing;
  final String? pinnerName;
  final String? pinnerAvatar;
  final bool liked;
  final VoidCallback? onToggleLike;
  final bool isHost;
  final VoidCallback? onSkip;
  final VoidCallback? onVoteSkip;
  final int skipVoteCount;
  final int skipVoteRequired;

  const _NowPlayingLine({
    required this.message,
    required this.playing,
    required this.liked,
    this.pinnerName,
    this.pinnerAvatar,
    this.onToggleLike,
    this.isHost = false,
    this.onSkip,
    this.onVoteSkip,
    this.skipVoteCount = 0,
    this.skipVoteRequired = 1,
  });

  static const _shadow = [
    Shadow(color: Color(0xE6000000), blurRadius: 4, offset: Offset(0, 1)),
  ];

  // The site, as a small badge inside the text.
  static Widget _source(String? sourceType) {
    final (Color bg, Widget glyph) = switch (sourceType) {
      'youtube' || 'youtube_surf' => (
          const Color(0xFFFF001E),
          const InIcon(InIcons.play, size: 9, color: Colors.white, filled: true)
        ),
      'netflix' => (
          Colors.black,
          const Text('N',
              style: TextStyle(
                  color: Color(0xFFE50923),
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  height: 1))
        ),
      'amazon' => (
          const Color(0xFFFFFFFF),
          const Text('prime',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 6.5,
                  fontWeight: FontWeight.w800,
                  height: 1))
        ),
      'hotstar' => (
          const Color(0xFF000000),
          const Text('JH',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 7,
                  fontWeight: FontWeight.w900,
                  height: 1))
        ),
      'drive' => (
          const Color(0xFF1E8E3E),
          const InIcon(InIcons.cloud, size: 9, color: Colors.white)
        ),
      _ => (
          const Color(0xFFFFFFFF),
          const InIcon(InIcons.tv, size: 9, color: Colors.white)
        ),
    };
    return Container(
      width: 20,
      height: 14,
      margin: const EdgeInsets.only(right: 5),
      alignment: Alignment.center,
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(3.5)),
      child: glyph,
    );
  }

  InlineSpan _spans(String title, {required bool cut}) {
    const dim = Color(0xFFFFFFFF);
    return TextSpan(
      style:
          const TextStyle(color: Colors.white, fontSize: 13, shadows: _shadow),
      children: [
        WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: _source(message['sourceType'] as String?)),
        TextSpan(
            text: playing ? 'Now Playing' : 'Played',
            style: TextStyle(
                color: playing ? AppColors.lilac : dim,
                fontWeight: FontWeight.w700)),
        const TextSpan(text: '  ·  ', style: TextStyle(color: dim)),
        TextSpan(
            text: cut ? '$title…' : title,
            style: const TextStyle(fontWeight: FontWeight.w700)),
        if (pinnerName != null) ...[
          const TextSpan(text: '  by ', style: TextStyle(color: dim)),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.only(right: 4),
              child: SizedBox.square(
                dimension: 15,
                child: FittedBox(
                    child: Avatar(
                        src: pinnerAvatar,
                        name: pinnerName,
                        size: AvatarSize.sm)),
              ),
            ),
          ),
          TextSpan(
              text: pinnerName!.length > 16
                  ? '${pinnerName!.substring(0, 15)}…'
                  : pinnerName,
              style: const TextStyle(color: Color(0xFFFFFFFF))),
        ],
      ],
    );
  }

  // The longest title that keeps everything, name included, in 3 lines.
  InlineSpan _fit(String title, double width, TextScaler scaler) {
    bool fits(InlineSpan span) {
      final tp = TextPainter(
        text: span,
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 3,
      )..setPlaceholderDimensions(List.filled(
          pinnerName != null ? 2 : 1,
          const PlaceholderDimensions(
              size: Size(20, 15), alignment: PlaceholderAlignment.middle)));
      tp.layout(maxWidth: width);
      final over = tp.didExceedMaxLines;
      tp.dispose();
      return !over;
    }

    final whole = _spans(title, cut: false);
    if (fits(whole)) return whole;
    var lo = 0, hi = title.length;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (fits(_spans(title.substring(0, mid).trimRight(), cut: true))) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return _spans(title.substring(0, lo).trimRight(), cut: true);
  }

  @override
  Widget build(BuildContext context) {
    final title = message['title'] as String? ?? 'Untitled';
    final skip = isHost ? onSkip : onVoteSkip;
    final scaler = MediaQuery.textScalerOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Opacity(
        opacity: playing ? 1 : 0.6,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => Semantics(
                  label:
                      '${playing ? 'Now playing' : 'Played'}: $title${pinnerName == null ? '' : ', by $pinnerName'}',
                  child: Text.rich(
                    _fit(title, box.maxWidth, scaler),
                    maxLines: 3,
                    overflow: TextOverflow.clip,
                  ),
                ),
              ),
            ),
            if (onToggleLike != null)
              Semantics(
                button: true,
                label: liked ? 'Unlike' : 'Like',
                child: InkResponse(
                  onTap: onToggleLike,
                  radius: 18,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: InIcon(InIcons.heart,
                        size: 17,
                        filled: liked,
                        color: liked ? AppColors.pink : Colors.white),
                  ),
                ),
              ),
            if (playing && skip != null)
              Semantics(
                excludeSemantics: true,
                button: true,
                label: isHost
                    ? 'Skip to the next one'
                    : 'Vote to skip, $skipVoteCount of $skipVoteRequired',
                child: InkResponse(
                  onTap: skip,
                  radius: 18,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const InIcon(InIcons.skipNext,
                          size: 17, color: Colors.white),
                      if (!isHost) ...[
                        const SizedBox(width: 2),
                        Text('$skipVoteCount/$skipVoteRequired',
                            style: const TextStyle(
                                color: Color(0xFFFFFFFF), fontSize: 10.5)),
                      ],
                    ]),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A gift in the chat: both people's photos with the gift between them, and
/// who got it @mentioned.
class _GiftChatCard extends StatelessWidget {
  final Map<String, dynamic> message;
  final List<RosterEntry> roster;
  const _GiftChatCard({required this.message, required this.roster});

  Widget _photo(String? userId, String? name) {
    final person = roster.where((r) => r.userId == userId).firstOrNull;
    return SizedBox.square(
      dimension: 30,
      child: FittedBox(
        child: Avatar(src: person?.avatarUrl, name: person?.name ?? name),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final from = message['fromName'] as String? ?? 'Someone';
    final to = message['toName'] as String?;
    final qty = (message['quantity'] as num?)?.toInt() ?? 1;
    final diamonds = (message['diamonds'] as num?)?.round() ?? 0;
    final gift = message['giftName'] as String? ?? 'a gift';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
          builder: (_, t, child) => Opacity(
            opacity: t,
            child: Transform.translate(
                offset: Offset(-36 * (1 - t), 0), child: child),
          ),
          child: Container(
            padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
            decoration: BoxDecoration(
              color: const Color(0xE6000000),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0x66FFA8B2)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              _photo(message['fromUserId'] as String?, from),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(message['emoji'] as String? ?? '🎁',
                    style: const TextStyle(fontSize: 20, height: 1)),
              ),
              _photo(message['toUserId'] as String?, to),
              const SizedBox(width: 7),
              Flexible(
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                            style: const TextStyle(
                                color: Colors.white, fontSize: 12),
                            children: [
                              TextSpan(
                                  text: from,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700)),
                              TextSpan(
                                  text:
                                      ' sent $gift${qty > 1 ? ' ×$qty' : ''}${to == null ? '' : ' to '}'),
                              if (to != null)
                                TextSpan(
                                    text: '@$to',
                                    style: const TextStyle(
                                        color: Color(0xFFFFA8B2))),
                            ]),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (diamonds > 0)
                        Text('+$diamonds 💎',
                            style: const TextStyle(
                                color: Color(0xFFFFFFFF), fontSize: 11)),
                    ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Swipe a message sideways to reply. The message itself stays still; a
/// small reply arrow fades in at the side while you swipe.
class _SwipeToReply extends StatefulWidget {
  final bool mine;
  final VoidCallback onReply;
  final Widget child;
  const _SwipeToReply(
      {required this.mine, required this.onReply, required this.child});

  @override
  State<_SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<_SwipeToReply> {
  double _dx = 0;

  // Yours swipe left, everyone else's right.
  double get _pull => widget.mine ? -_dx : _dx;

  @override
  Widget build(BuildContext context) {
    final t = (_pull / 60).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: (d) => setState(() => _dx += d.delta.dx),
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (_pull > 50 || (widget.mine ? -v : v) > 500) widget.onReply();
        setState(() => _dx = 0);
      },
      onHorizontalDragCancel: () => setState(() => _dx = 0),
      child: Stack(clipBehavior: Clip.none, children: [
        widget.child,
        if (t > 0)
          Positioned(
            top: 0,
            bottom: 0,
            left: widget.mine ? 0 : null,
            right: widget.mine ? null : 0,
            child: Center(
              child: Opacity(
                opacity: t,
                child:
                    const InIcon(InIcons.reply, size: 18, color: Colors.white),
              ),
            ),
          ),
      ]),
    );
  }
}

class _Tag extends StatelessWidget {
  final String label;
  const _Tag(this.label);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(6)),
        child: Text(label,
            style: const TextStyle(
                color: Colors.black,
                fontSize: 10,
                fontWeight: FontWeight.w700)),
      );
}
