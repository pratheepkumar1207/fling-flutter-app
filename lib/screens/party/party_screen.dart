import '../../widgets/chat_media.dart' show pickChatPhoto;
import '../tournaments/tournament_match_strip.dart';
import '../../widgets/view_once.dart';
import '../../widgets/gift_fx.dart';
import '../../widgets/permission_primer.dart';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import '../../core/volume_keys.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'privacy_pick_card.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:provider/provider.dart';
import '../../core/active_room_holder.dart';
import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/auth_provider.dart';
import '../../core/pip_service.dart';
import '../../core/room_prefs.dart';
import '../../core/api_exception.dart';
import '../../widgets/report_user_sheet.dart';
import '../../widgets/guest_settings_sheet.dart';
import '../../core/room_source_types.dart';
import '../../core/socket_service.dart';
import '../../models/room_models.dart';
import '../../theme/insync_icons.dart';
import '../../widgets/room_sheet.dart';
import '../../widgets/in_icon_button.dart';
import '../../theme/app_colors.dart';
import '../lobby/source_picker_screen.dart';
import '../../theme/vola_party_colors.dart';
import '../../widgets/gift_bottom_sheet.dart';
import '../../widgets/game_board_view.dart';
import '../../widgets/game_computer.dart';
import '../../widgets/game_seat.dart';
import '../../widgets/avatar.dart';
import '../../core/profile_nav.dart';
import '../live/live_ended_screen.dart';
import '../live/live_feed_screen.dart' show LiveTag;
import '../../widgets/glass.dart';
import '../../widgets/live_video_view.dart';
import '../../widgets/participant_avatar_row.dart';
import '../../widgets/poll_bottom_sheet.dart';
import '../../widgets/poll_creator_bottom_sheet.dart';
import '../settings/room_moderation_screen.dart';
import '../../widgets/room_settings_sheet.dart';
import '../../widgets/share_bottom_sheet.dart';
import '../../widgets/spinner.dart';
import '../../widgets/snap_lens_row.dart';
import '../../core/snap_lens_engine.dart';
import '../../widgets/voice_stage_view.dart';
import '../lobby/invite_screen.dart';
import '../lobby/youtube_browse_screen.dart';
import '../../features/party/data/party_engine_impl.dart';
import 'chat_overlay.dart';
import 'drive_video_player.dart';
import 'game_room_body.dart';
import 'game_seat_prompts.dart';
import 'live_broadcast_controller.dart';
import '../../core/youtube_util.dart';
import 'autoplay_feed.dart';
import 'queue_sheet.dart';
import 'roster_sheet.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'room_person_sheets.dart';
import '../../core/room_person_scope.dart';
import 'host_request_tray.dart';
import 'room_event_screen.dart';
import 'room_socket_controller.dart';
import 'sync_video_player.dart';
import 'video_suggestions_panel.dart';
import 'voice_chat_controller.dart';
import 'webview_room_player.dart';
import '../../widgets/live_extras.dart';
import '../../theme/room_themes.dart';
import '../../widgets/insync_snack.dart';

class PartyScreen extends StatefulWidget {
  final String roomId;
  // "Play vs computer": sit down and add one computer at this level as
  // soon as the game is ready.
  final String? vsComputerLevel;
  const PartyScreen({super.key, required this.roomId, this.vsComputerLevel});

  @override
  State<PartyScreen> createState() => _PartyScreenState();
}

class _PartyScreenState extends State<PartyScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  // The people panel: 0 closed, 1 open (the room in the left half, the
  // list in the right). Unbounded so the spring can overshoot a little.
  late final AnimationController _people =
      AnimationController.unbounded(vsync: this);
  bool _peopleOpen = false;
  bool _vsComputerStarted = false;
  // A room sheet is up (queue, settings): the top bar hides so the video
  // and the sheet get its space; it comes back when the sheet closes.
  bool _sheetOpen = false;
  bool _peopleDragging = false;
  // The host chose who can join (or the time ran out).
  bool _privacyHandled = false;
  final _hostKey = GlobalKey();
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  // The player widget (WebviewRoomPlayer/DriveVideoPlayer/SyncVideoPlayer)
  // gets built from three structurally different spots in _buildRoom's
  // tree depending on PiP/landscape/normal state — see player() below.
  // A GlobalKey is what actually lets Flutter carry the same Element (and
  // therefore the same live WebView/native player, mid-playback) across
  // that move instead of tearing it down and building a fresh one each
  // time; a ValueKey only matches siblings within the same parent, which
  // these three spots never are. Confirmed live: without this, every
  // rotation and every PIP transition reloaded the player from scratch —
  // a real ~2s stall each time (YouTube embed reload, IFrame API
  // handshake, reseek), not a fleeting resize hiccup. Cached per video
  // identity (not created fresh every build, which would defeat the
  // point — a new GlobalKey() object matches nothing from the last frame)
  // and left to grow for this screen's lifetime; a single room session
  // realistically plays too few distinct videos for that to matter, and
  // the whole map goes away when this State does.
  final Map<String, GlobalKey> _playerKeys = {};
  GlobalKey _playerKeyFor(String identity) =>
      _playerKeys.putIfAbsent(identity, () => GlobalKey());
  Map<String, dynamic>? _room;
  bool _loading = true;
  String? _error;
  RoomSocketController? _rs;
  bool _leftCardShown = false;
  String? _lastHostId;
  // Host: tells the server what the lobby suggests next, for Autoplay.
  AutoplayFeed? _autoplayFeed;
  VoiceChatController? _voice;
  LiveBroadcastController? _live;

  /// Swiped away, leaving only the live's video.
  bool _liveChromeHidden = false;
  bool _stageInviteOpen = false;
  LiveExtrasController? _extras;
  bool _pkDialogOpen = false;
  Set<String> _likedUrls = {};
  String? _loggedHistoryFor;
  bool _seededQueue = false;
  Map<String, dynamic>? _lastHandledTypeChange;
  // True while the chat input has focus (keyboard up) — hides the AppBar
  // so the video/audio player slides up into its old spot and chat gets
  // the freed-up space below instead of fighting that chrome for room.
  // See ChatOverlay.onFocusChanged.
  bool _chatFocused = false;
  void _setChatFocused(bool v) {
    if (_chatFocused != v) setState(() => _chatFocused = v);
    // Typing done: bring the seats or player back into view.
    if (!v && _playerCollapsed) _scrollWatchHeaderToTop();
  }

  // Right-to-left swipe ON THE PLAYER ITSELF shrinks it into a corner and
  // shows a "pin something to play next" suggestion grid — a different
  // gesture target than the existing right-to-left-anywhere-else swipe that
  // opens the Queue sheet (see the body GestureDetector below), so a drag's
  // start position decides which one it means instead of both firing.
  bool _suggestionsMode = false;
  // See the auto-return check next to promptPin in build().
  bool _wasNothingPlaying = false;
  final _playerAreaKey = GlobalKey();
  // The suggestions list around the player: carried across rotation so the
  // list isn't fetched again.
  final _suggestionsKey = GlobalKey();
  Offset? _dragStartGlobal;
  // Last queue:promptPin token this screen has already reacted to — see
  // room_socket_controller.dart's promptPinToken. Compared (not just
  // read) so a second dry queue after the first prompt was dismissed
  // still reopens the grid.
  int _lastPromptPinToken = 0;
  // A next-track vote only runs for 10s — waiting for someone to notice and
  // tap the small "Poll Active" banner (the normal way to open it) would
  // burn a chunk of that window, so this pops the sheet open immediately
  // instead. Guards against reopening it every rebuild while the same vote
  // is still active, and resets once it isn't so the next one still opens.
  bool _nextTrackVoteShown = false;

  // Watch Party's collapsing header — scrolling the chat below up hides the
  // player/banners toward the top (see the NestedScrollView in build()); the
  // down-arrow button restores it. _playerCollapsed just drives whether that
  // button shows, based on the controller's own offset.
  final _watchScrollController = ScrollController();
  bool _playerCollapsed = false;
  // Whatever video was showing last time we checked — a change means a new
  // video started playing (queue advanced, host switched source, etc.), so
  // the header should snap back open instead of staying collapsed on
  // whatever the viewer scrolled to before.
  String? _lastSeenPlayerVideoUrl;

  void _onWatchScroll() {
    final collapsed =
        _watchScrollController.hasClients && _watchScrollController.offset > 40;
    if (collapsed != _playerCollapsed) {
      setState(() => _playerCollapsed = collapsed);
    }
  }

  void _scrollWatchHeaderToTop() {
    if (!_watchScrollController.hasClients) return;
    _watchScrollController.animateTo(0,
        duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  // Watch rooms: drag the video up to tuck it away under the top bar
  // (sound keeps playing); the half-circle ▾ on the bar brings it back.
  bool _videoHidden = false;

  // On the video, or just under it (Hotstar and the other sites take every
  // touch on the video itself).
  bool _dragStartedNearPlayer() {
    final global = _dragStartGlobal;
    if (global == null) return false;
    final box = _playerAreaKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return false;
    final r = box.localToGlobal(Offset.zero) & box.size;
    return Rect.fromLTRB(r.left, r.top, r.right, r.bottom + 56)
        .contains(global);
  }

  bool _dragStartedOnPlayer() {
    final global = _dragStartGlobal;
    if (global == null) return false;
    final box = _playerAreaKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return false;
    return (box.localToGlobal(Offset.zero) & box.size).contains(global);
  }

  // Tracks what we last told the native PIP channel, so we only call it on
  // an actual change instead of every rebuild.
  bool? _lastAutoPipEnabled;
  void _syncAutoPip(bool enabled) {
    if (_lastAutoPipEnabled == enabled) return;
    _lastAutoPipEnabled = enabled;
    PipService.setAutoPipEnabled(enabled);
  }

  // Native auto-PIP (MainActivity.kt's onUserLeaveHint) hasn't been firing
  // reliably on every device (confirmed live: zero "FlingPip" logs on a
  // Home-button press) — this is a separate, more reliable trigger that
  // doesn't depend on that native callback at all. Flutter's own lifecycle
  // observer already has to work correctly for the video players' own
  // backgrounded/resumed handling, so driving PIP entry from here instead
  // sidesteps whatever's wrong with onUserLeaveHint on some devices.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // `inactive` (not `paused`) — the Activity is still resumed/visible at
    // that point, which entering PIP requires; by `paused` it's too late.
    if (state == AppLifecycleState.inactive && (_lastAutoPipEnabled ?? false)) {
      PipService.enterPip();
    }
  }

  // True once minimizing was rejected in favor of an explicit "Leave Room"
  // — see _leaveRoom(). Guards dispose() from tearing down a connection
  // that a plain back-navigation/tab-switch should leave alone.
  bool _didLeaveRoom = false;
  late final PartyEngineImpl _partyEngine;

  @override
  void initState() {
    super.initState();
    VolumeKeys.setEnabled(true);
    _dmSocket = context.read<SocketService>().socket;
    _dmSocket?.on('dm:message', _onRoomDm);
    WidgetsBinding.instance.addObserver(this);
    RoomPrefs.instance.load();
    RoomPrefs.instance.addListener(_onPrefs);
    RoomPrefs.instance.talking.addListener(_onPrefs);
    _watchScrollController.addListener(_onWatchScroll);
    _partyEngine = PartyEngineImpl(
      socketService: context.read<SocketService>(),
      currentUserId: () => context.read<AuthProvider>().user?.id,
    );
    // Tells persistent_room_audio.dart's hidden player it can stand down —
    // this screen's own (visible, full-UI) player is about to be the one
    // actually producing audio. Cleared in dispose().
    ActiveRoomHolder.isRoomScreenVisible.value = true;
    // Reattaching to a room already kept alive by ActiveRoomHolder (the
    // user minimized it earlier, not left it) — reuse everything instead
    // of rejoining from scratch, which would otherwise show a blank
    // "joining…" state and briefly desync from whatever's already playing.
    final activeSession = ActiveRoomHolder.session;
    if (activeSession?.roomId == widget.roomId &&
        activeSession?.roomController != null) {
      _room = activeSession!.room;
      _rs = activeSession.roomController;
      _voice = activeSession.voice;
      _live = activeSession.live;
      _loading = false;
      _rs!.addListener(_onRoomStateChanged);
      _loadLiked();
      return;
    }
    _loadLiked();
    WidgetsBinding.instance.addPostFrameCallback((_) => _joinParty());
  }

  Future<void> _joinParty() async {
    try {
      await _partyEngine.join(widget.roomId);
      if (!mounted) return;
      setState(() {
        final runtime = ActiveRoomHolder.session;
        _room = runtime?.room;
        _rs = runtime?.roomController;
        _voice = runtime?.voice;
        _live = runtime?.live;
        _loading = false;
      });
      _rs?.addListener(_onRoomStateChanged);
      _maybeInitLive();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadLiked() async {
    try {
      final data = await ApiClient.get('/liked-songs');
      if (!mounted) return;
      setState(() {
        _likedUrls = (data as List)
            .map((s) => (s as Map)['videoUrl'] as String? ?? '')
            .toSet();
      });
    } catch (_) {}
  }

  Future<void> _showStageInvite(RoomSocketController rs) async {
    _stageInviteOpen = true;
    final join = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Join this live?'),
        content: const Text(
            'The host invited you on. Everyone watching will see and hear you.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Not now')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Join')),
        ],
      ),
    );
    _stageInviteOpen = false;
    if (!mounted) return;
    final allowed =
        join == true && await checkPermissionsOrExplain(context, camera: true);
    if (!mounted) return;
    rs.answerStageInvite(allowed);
  }

  // One button in live's right-hand rail: a dark glass circle with the
  // app's line icon, and its name underneath.
  /// The lens row for whoever is on camera in a live room. Everyone
  /// watching sees the lens.
  Future<void> _openLiveLenses() async {
    final live = _live;
    final bridge = live?.lens;
    if (bridge == null) return;
    if (!await bridge.supported()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(insyncSnackBar(
          content: Text('Lenses aren’t available on this phone.')));
      return;
    }
    try {
      await bridge.loadLenses();
    } catch (_) {}
    if (!mounted) return;
    Future<void> choose(SnapLens? lens) async {
      try {
        await bridge.choose(lens);
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(insyncSnackBar(
              content: Text('That lens couldn’t start. Try another.')));
        }
      }
    }

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xE6000000),
      barrierColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: ListenableBuilder(
            listenable: bridge,
            builder: (_, __) =>
                Column(mainAxisSize: MainAxisSize.min, children: [
              SnapLensStrip(
                lenses: bridge.lenses,
                selected: bridge.lens,
                onChanged: choose,
                onMore: () async {
                  final r = await showSnapLensPicker(sheet, bridge.lens);
                  if (r.picked) await choose(r.lens);
                },
              ),
              const SizedBox(height: 6),
              const Text('Everyone watching sees your lens',
                  style: TextStyle(color: Colors.white, fontSize: 11)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _railButton(
          {required InIconData icon,
          required String label,
          required VoidCallback onTap,
          bool off = false,
          bool active = false}) =>
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: GestureDetector(
            onTap: onTap,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: off
                      ? Colors.white
                      : active
                          ? AppColors.pink
                          : Colors.black.withValues(alpha: 0.42),
                  border: Border.all(color: Colors.white),
                ),
                alignment: Alignment.center,
                child: InIcon(icon,
                    size: 20, color: off ? Colors.black : Colors.white),
              ),
              const SizedBox(height: 3),
              Text(label,
                  style: const TextStyle(
                      color: AppColors.inkMuted,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      shadows: [Shadow(blurRadius: 4)])),
            ]),
          ),
        ),
      );

  /// Everyone in the room, host first, for "To ▾" on the gift sheet.
  List<GiftRecipient> _giftRecipients() {
    final rs = _rs;
    if (rs == null) return const [];
    final me = rs.myUserId;
    final people = [
      for (final r in rs.roster)
        if (r.userId != me)
          GiftRecipient(
              r.userId, r.userId == rs.hostId ? '${r.name} (host)' : r.name,
              avatarUrl: r.avatarUrl),
    ];
    people.sort(
        (a, b) => (b.id == rs.hostId ? 1 : 0) - (a.id == rs.hostId ? 1 : 0));
    return people;
  }

  void _maybeInitLive() {
    final runtime = ActiveRoomHolder.session;
    if (runtime == null) return;
    runtime.ensureLive();
    ActiveRoomHolder.refreshSessionReferences();
    if (_live != runtime.live && mounted) {
      setState(() => _live = runtime.live);
    }
  }

  // Live summary: everyone seen while live, and the most at once.
  final Set<String> _liveSeen = {};
  int _livePeak = 0;
  final DateTime _openedAt = DateTime.now();

  void _onRoomStateChanged() {
    if (!mounted) return;
    final rs = _rs!;
    for (final r in rs.roster) {
      if (r.userId != rs.hostId) _liveSeen.add(r.userId);
    }
    final watching = rs.memberCount - 1;
    if (watching > _livePeak) _livePeak = watching;

    // The host left and the role passed to me.
    if (_lastHostId != null &&
        _lastHostId != rs.hostId &&
        rs.hostId != null &&
        rs.hostId == rs.myUserId &&
        // The owner getting host back after a dropped connection isn't news.
        _room?['hostId'] != rs.myUserId) {
      final room = _room;
      ScaffoldMessenger.of(context).showSnackBar(insyncSnackBar(
        title: 'You\u2019re the host now',
        icon: InIcons.crown,
        duration: const Duration(seconds: 6),
        content: const Text('The host left. You run the lobby.'),
        action: room == null
            ? null
            : SnackBarAction(
                label: 'Settings',
                textColor: const Color(0xFFFF9AA6),
                onPressed: () => _openHostSettings(rs, room,
                    hasVideo: room['roomType'] == 'watch')),
      ));
    }
    _lastHostId = rs.hostId;
    // Removed, or the lobby ended: one full card with where to go next.
    if (rs.kicked || (rs.endedBy != null && !rs.isHost)) {
      if (_leftCardShown) return;
      _leftCardShown = true;
      _didLeaveRoom =
          true; // A real removal, not a minimize — tear the connection down too.
      Navigator.of(context).pushReplacement(MaterialPageRoute(
          builder: (_) => rs.kicked
              ? RoomEventScreen.removed()
              : RoomEventScreen.ended(
                  by: rs.endedBy!, roomTitle: _room?['title'] as String?)));
      return;
    }
    final isLive = _room?['roomType'] == 'live';
    if (rs.bigGift != null) {
      final g = rs.bigGift!;
      rs.bigGift = null;
      if (isLive) _showBigGift(g);
    }
    if (rs.gifts.isNotEmpty) {
      final waiting = List.of(rs.gifts);
      rs.gifts.clear();
      if (!isLive) {
        final media = MediaQuery.of(context);
        final fullScreen = media.orientation == Orientation.landscape;
        // A watch party's video stays clear.
        final isWatch = _room?['roomType'] == 'watch';
        for (final g in waiting) {
          GiftFx.play(context, GiftEvent.fromMap(g),
              keepTop:
                  isWatch ? media.padding.top + media.size.width * 9 / 16 : 0,
              bannerOnly: fullScreen || !RoomPrefs.instance.giftAnimations);
        }
      }
    }
    if (rs.chatDenied != null) {
      ScaffoldMessenger.of(context).showSnackBar(insyncSnackBar(
          title: 'Chat is off',
          icon: InIcons.chat,
          content: Text(rs.chatDenied!)));
      rs.chatDenied = null;
    }
    if (rs.joinError != null) {
      ScaffoldMessenger.of(context).showSnackBar(insyncSnackBar(
          title: 'Couldn’t join',
          icon: InIcons.block,
          content: Text(rs.joinError!)));
    }
    if (rs.stageInvite && !_stageInviteOpen) _showStageInvite(rs);
    if (rs.micDenied != null) {
      ScaffoldMessenger.of(context).showSnackBar(insyncSnackBar(
          title: 'Mic request declined',
          icon: InIcons.micoff,
          content: Text(rs.micDenied!)));
      rs.clearMicDenied();
    }
    if (rs.queueDenied != null) {
      ScaffoldMessenger.of(context).showSnackBar(insyncSnackBar(
          title: 'Song not added',
          icon: InIcons.music,
          content: Text(rs.queueDenied!)));
      rs.clearQueueDenied();
    }
    if (widget.vsComputerLevel != null &&
        !_vsComputerStarted &&
        rs.game != null &&
        rs.isHost) {
      _vsComputerStarted = true;
      rs.gamePlayComputer(widget.vsComputerLevel!);
    }
    if (rs.gameSeatDenied != null) {
      ScaffoldMessenger.of(context).showSnackBar(insyncSnackBar(
          title: 'Seat not available',
          icon: InIcons.game,
          content: Text(rs.gameSeatDenied!)));
      rs.clearGameSeatDenied();
    }
    // @mention pop-up/sound is handled globally now (see
    // mention_notifier.dart, mounted in AppShell) — that fires no matter
    // which screen is showing, not just while this one is mounted.

    // The host changed the room's type elsewhere (or another device) — pick
    // up the new fields so the video/voice/game UI switches over live.
    if (rs.typeChange != null &&
        !identical(rs.typeChange, _lastHandledTypeChange)) {
      _lastHandledTypeChange = rs.typeChange;
      setState(() => _room = {...?_room, ...rs.typeChange!});
    }

    // Seed the queue with the room's own video once, host-only — mirrors
    // PartyPage.jsx's seededQueue effect. Skipped entirely for WebView-only
    // platforms (Netflix/Hotstar/etc.): those never have a real fetched
    // video title, and falling back to room['title'] (the room's own
    // auto-generated name, e.g. "Alex's Watch Party") made "now playing"
    // show the room name instead of an actual song — which then got
    // permanently logged into the viewer's song-history below. There's no
    // synced "song" for these platforms at all, so showing nothing is
    // correct, not a gap.
    final room = _room;
    final items = (rs.queue['items'] as List?) ?? [];
    final roomSourceType = room?['sourceType'] as String?;
    if (room != null &&
        room['roomType'] == 'watch' &&
        rs.isHost &&
        !_seededQueue &&
        items.isEmpty &&
        !webviewSourceTypes.contains(roomSourceType) &&
        room['videoTitle'] != null) {
      rs.queueInit({
        'sourceType': roomSourceType,
        'videoUrl': room['videoUrl'],
        'title': room['videoTitle'],
        'thumbnail': room['videoThumbnail'],
      });
      _seededQueue = true;
    }

    // Per-viewer watch history, logged whenever the current item changes.
    final currentIndex = rs.queue['currentIndex'] as int? ?? 0;
    if (items.isNotEmpty && currentIndex < items.length) {
      final current = Map<String, dynamic>.from(items[currentIndex] as Map);
      final videoUrl = current['videoUrl'] as String?;
      if (videoUrl != null && videoUrl != _loggedHistoryFor) {
        _loggedHistoryFor = videoUrl;
        ApiClient.post('/song-history', body: {
          'videoUrl': videoUrl,
          'title': current['title'],
          'thumbnail': current['thumbnail'],
          'sourceType': current['sourceType'],
          if (_isMusicRoom || current['mediaMode'] == 'audio') 'music': true,
        }).catchError((_) => null);
      }
    }

    setState(() {});
  }

  // Voice and game rooms play YouTube Music; what's played or liked
  // there shows in those rooms' Liked, History and Playlists.
  bool get _isMusicRoom =>
      _room?['roomType'] == 'voice' || _room?['roomType'] == 'game';

  Future<void> _toggleLike(Map<String, dynamic>? item) async {
    final videoUrl = item?['videoUrl'] as String?;
    if (videoUrl == null) return;
    final isLiked = _likedUrls.contains(videoUrl);
    setState(() {
      if (isLiked) {
        _likedUrls.remove(videoUrl);
      } else {
        _likedUrls.add(videoUrl);
      }
    });
    try {
      if (isLiked) {
        await ApiClient.delete('/liked-songs', body: {'videoUrl': videoUrl});
      } else {
        await ApiClient.post('/liked-songs', body: {
          'videoUrl': videoUrl,
          'title': item?['title'],
          'thumbnail': item?['thumbnail'],
          'sourceType': item?['sourceType'],
          if (_isMusicRoom || item?['mediaMode'] == 'audio') 'music': true,
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (isLiked) {
          _likedUrls.add(videoUrl);
        } else {
          _likedUrls.remove(videoUrl);
        }
      });
    }
  }

  Future<void> _shareViewOncePhoto({required bool camera}) async {
    final uri = await pickChatPhoto(
        source: camera ? ImageSource.camera : ImageSource.gallery);
    if (uri == null || !mounted) return;
    try {
      await ApiClient.post('/rooms/${widget.roomId}/view-once',
          body: {'mediaUrl': uri});
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(insyncSnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _openRoomViewOnce(String id, String senderName) =>
      openViewOncePhoto(context, '/rooms/${widget.roomId}/view-once/$id/open',
          title: '${senderName.split(' ').first}’s photo');

  void _showViewOnceSeen(String id) =>
      showRoomViewOnceSeen(context, roomId: widget.roomId, photoId: id);

  Future<void> _shareRoom() async {
    // The room's own control-bar share action — was a plain clipboard copy,
    // now opens the same "Share to" bottom sheet (apps + Copy Link) the
    // AppBar's share icon used to, since that one's been removed in favor
    // of this being the room's single share entry point.
    final room = _room;
    await showShareBottomSheet(
      context,
      text: 'Join "${room?['title'] ?? 'my room'}" on Insync',
      url: '${ApiClient.baseUrl}/r/${widget.roomId}',
    );
  }

  void _openInvite() {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => InviteScreen(
            roomId: widget.roomId, roomTitle: _room?['title'] as String?)));
  }

  /// Live rooms only: diamonds, fans, fan club and PK (see live_extras.dart).
  LiveExtrasController _extrasFor(RoomSocketController rs) {
    final existing = _extras;
    if (existing != null) return existing;
    final e = LiveExtrasController(roomId: widget.roomId, socket: rs.socket)
      ..start();
    e.addListener(_onExtras);
    return _extras = e;
  }

  void _onExtras() {
    final e = _extras;
    if (e == null || !mounted) return;
    // During a PK, also receive the other host's video.
    _live?.watchOpponent(e.pkActive || e.pkEnded ? e.opponentRoomId : null);
    final invite = e.incomingInvite;
    if (invite != null && _rs?.isHost == true && !_pkDialogOpen) {
      _pkDialogOpen = true;
      showIncomingPkDialog(context, invite: invite, extras: e)
          .whenComplete(() => _pkDialogOpen = false);
    }
  }

  void _onPrefs() {
    if (mounted) setState(() {});
  }

  void _openRoster() {
    if (_room?['roomType'] == 'live') {
      _scaffoldKey.currentState?.openEndDrawer();
    } else {
      _setPeople(true);
    }
  }

  void _togglePeople() => _setPeople(!_peopleOpen);

  // Settle the panel open or shut on a spring, carrying the finger's speed.
  void _setPeople(bool open, {double velocity = 0}) {
    if (_peopleOpen != open) setState(() => _peopleOpen = open);
    _people.animateWith(SpringSimulation(
      const SpringDescription(mass: 1, stiffness: 400, damping: 32),
      _people.value,
      open ? 1 : 0,
      velocity,
    ));
  }

  // The room narrows into the left half (top bar and video on top, chat at
  // the bottom, all laid out again for the width) and the people list fills
  // the right half.
  Widget _peopleSplit(Widget panel, Widget room) {
    return PopScope(
      canPop: !_peopleOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _peopleOpen) _setPeople(false);
      },
      child: LayoutBuilder(builder: (context, box) {
        final full = box.maxWidth;
        final half = full / 2;
        return ColoredBox(
          color: Colors.black,
          child: AnimatedBuilder(
            animation: _people,
            builder: (context, _) {
              final p = _people.value.clamp(-0.06, 1.05);
              final shown = p.clamp(0.0, 1.0);
              final roomWidth = full - p * half;
              final mq = MediaQuery.of(context);
              return Stack(children: [
                if (shown > 0.001)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    right: 0,
                    width: half,
                    // Drag the list right to put it away.
                    child: GestureDetector(
                      onHorizontalDragStart: (_) => _people.stop(),
                      onHorizontalDragUpdate: (d) {
                        var next = _people.value - d.delta.dx / half;
                        if (next > 1) next = 1 + (next - 1) * 0.25;
                        _people.value = next < 0 ? 0 : next;
                      },
                      onHorizontalDragEnd: (d) {
                        final v = d.primaryVelocity ?? 0;
                        _setPeople(v.abs() > 500 ? v < 0 : _people.value > 0.5,
                            velocity: -v / half);
                      },
                      child: MediaQuery(
                        data: mq.copyWith(size: Size(half, mq.size.height)),
                        child: panel,
                      ),
                    ),
                  ),
                Positioned(
                  top: 0,
                  bottom: 0,
                  left: 0,
                  width: roomWidth,
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      border: Border(
                          right: BorderSide(
                              color:
                                  Colors.white.withValues(alpha: 0.1 * shown))),
                    ),
                    child: MediaQuery(
                      data: mq.copyWith(size: Size(roomWidth, mq.size.height)),
                      child: room,
                    ),
                  ),
                ),
              ]);
            },
          ),
        );
      }),
    );
  }

  Widget? _privacyCard(
      bool isHost, Map<String, dynamic> room, Map<String, dynamic> settings) {
    if (!isHost || _privacyHandled || settings['privacyPending'] == false) {
      return null;
    }
    final until =
        DateTime.tryParse(room['privacyPendingUntil'] as String? ?? '')
            ?.toLocal();
    if (until == null || !until.isAfter(DateTime.now())) return null;
    return PrivacyPickCard(
      key: const ValueKey('privacy-pick'),
      until: until,
      onTimeUp: () {
        if (mounted) setState(() => _privacyHandled = true);
      },
      onPick: (visibility) async {
        try {
          await ApiClient.patch('/rooms/${widget.roomId}/settings',
              body: {'visibility': visibility});
          if (!mounted) return;
          setState(() => _privacyHandled = true);
          final label = switch (visibility) {
            'friends' => 'Friends only',
            'private' => 'Private',
            _ => 'Public',
          };
          ScaffoldMessenger.of(context).showSnackBar(
              insyncSnackBar(content: Text('Room is now $label')));
          _refreshRoom();
        } on ApiException catch (e) {
          if (!mounted) return;
          ScaffoldMessenger.of(context)
              .showSnackBar(insyncSnackBar(content: Text(e.message)));
        }
      },
    );
  }

  // Lets the unified source picker's in-room "switch source" tiles (see
  // SourcePickerBody) replace what a streaming-platform room is set to
  // without everyone leaving — mirrors RoomSettingsSheet's own PATCH
  // /rooms/:id/type call. Reloads afterward rather than trusting the
  // socket round-trip alone, same as RoomSettingsSheet's onChanged does.
  Future<void> _switchRoomSource(String sourceType, String videoUrl,
      {String? videoTitle, String? videoThumbnail}) async {
    await ApiClient.patch('/rooms/${widget.roomId}/type', body: {
      'roomType': 'watch',
      'sourceType': sourceType,
      'videoUrl': videoUrl,
      // Explicit null, not omitted, when the caller has no real title
      // (streaming platforms) — omitting would leave whatever title the
      // room had *before* the switch attached to a now-unrelated video
      // (the backend only preserves a field when it's genuinely absent
      // from the request, not when it's null). The YouTube Surf upgrade
      // path (webview_browse_screen.dart) supplies a real title/thumbnail
      // here instead of null.
      'videoTitle': videoTitle,
      'videoThumbnail': videoThumbnail,
    });
    await _refreshRoom();
  }

  // The room's mode — Watch, Talk or Game — as an icon in the top bar. The
  // host taps it to change the mode for everyone (a sheet: Watch · Talk ·
  // Game, then which game or what to watch); guests just see it.
  Widget _modeButton(Map<String, dynamic> room, RoomSocketController rs) {
    final type = room['roomType'] as String?;
    final (icon, label) = switch (type) {
      'voice' => (InIcons.mic, 'Talk'),
      'game' => (InIcons.game, 'Game'),
      _ => (InIcons.film, 'Watch'),
    };
    final box = Container(
      width: 32,
      height: 32,
      margin: const EdgeInsets.only(left: 2),
      decoration: BoxDecoration(
        color: const Color(0xFF000000),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFFF5266)),
      ),
      child: Center(child: InIcon(icon, size: 17, color: Colors.white)),
    );
    return Semantics(
      button: rs.isHost,
      label: rs.isHost ? '$label mode. Change mode' : '$label mode',
      excludeSemantics: true,
      child: rs.isHost
          ? GestureDetector(onTap: () => _openModeSheet(room, rs), child: box)
          : box,
    );
  }

  void _openModeSheet(Map<String, dynamic> room, RoomSocketController rs) {
    final type = room['roomType'] as String?;
    var games = false;
    _withRoomSheet((half) => showRoomSheet(
          context,
          halfFraction: 0.42,
          builder: (sheet, scroll) => StatefulBuilder(
            builder: (sheet, setSheet) {
              Widget grid(List<Widget> cards) => LayoutBuilder(
                    builder: (context, box) => Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final c in cards)
                          SizedBox(width: (box.maxWidth - 12) / 3, child: c),
                      ],
                    ),
                  );
              return ListView(
                controller: scroll,
                padding: EdgeInsets.fromLTRB(
                    16, 0, 16, 16 + MediaQuery.of(sheet).padding.bottom),
                children: [
                  const RoomSheetHandle(),
                  if (!games)
                    grid([
                      RoomToggleCard(
                        icon: InIcons.film,
                        label: 'Watch',
                        on: type == 'watch',
                        onChanged: (_) {
                          Navigator.of(sheet).pop();
                          if (type != 'watch') _pickWatchSource();
                        },
                      ),
                      RoomToggleCard(
                        icon: InIcons.mic,
                        label: 'Talk',
                        on: type == 'voice',
                        onChanged: (_) {
                          Navigator.of(sheet).pop();
                          if (type != 'voice') {
                            _changeType({'roomType': 'voice'});
                          }
                        },
                      ),
                      RoomToggleCard(
                        icon: InIcons.game,
                        label: 'Game',
                        on: type == 'game',
                        onChanged: (_) => setSheet(() => games = true),
                      ),
                    ])
                  else ...[
                    Row(children: [
                      IconButton(
                        tooltip: 'Back',
                        onPressed: () => setSheet(() => games = false),
                        icon: const InIcon(InIcons.back,
                            size: 20, color: Colors.white),
                      ),
                      const Text('Pick a game',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 14)),
                    ]),
                    const SizedBox(height: 6),
                    grid([
                      for (final (id, icon, label) in _kGames)
                        RoomToggleCard(
                          icon: icon,
                          label: label,
                          on: type == 'game' && room['gameType'] == id,
                          onChanged: (_) {
                            Navigator.of(sheet).pop();
                            if (type == 'game') {
                              if (room['gameType'] != id) {
                                _switchGame(
                                    rs, id, label, room['gameType'] as String?);
                              }
                            } else {
                              _changeType({'roomType': 'game', 'gameType': id});
                            }
                          },
                        ),
                    ]),
                  ],
                ],
              );
            },
          ),
        ));
  }

  Future<void> _changeType(Map<String, dynamic> body) async {
    try {
      await ApiClient.patch('/rooms/${widget.roomId}/type', body: body);
      await _refreshRoom();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            insyncSnackBar(content: Text("Couldn't change the room: $e")));
      }
    }
  }

  // Watch mode: pick what to play; the room becomes a watch party with it.
  void _pickWatchSource() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (page) => Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(title: const Text('What are we watching?')),
        body: SourcePickerBody(
          roomId: widget.roomId,
          onSwitchSource: _switchRoomSource,
          onAddToQueue: (
              {required videoUrl,
              required title,
              thumbnail,
              required mediaMode,
              sourceType = 'youtube'}) async {
            if (Navigator.of(page).canPop()) Navigator.of(page).pop();
            try {
              await _switchRoomSource(sourceType, videoUrl,
                  videoTitle: title.isEmpty ? null : title,
                  videoThumbnail: thumbnail);
            } catch (e) {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(insyncSnackBar(
                    content: Text("Couldn't switch the room: $e")));
              }
            }
          },
        ),
      ),
    ));
  }

  static const _kGames = [
    ('chess', InIcons.game, 'Chess'),
    ('ludo', InIcons.dice, 'Ludo'),
    ('uno', InIcons.ticket, 'UNO'),
    ('tictactoe', InIcons.hash, 'Tic Tac Toe'),
    ('truth_or_dare', InIcons.flame, 'Truth or Dare'),
  ];

  // Host: the switch button in a game room. Pick another game and the room
  // changes to it for everyone (a fresh board); asks first when a game is
  // being played.
  void _openGamePicker(Map<String, dynamic> room, RoomSocketController rs) {
    final current = room['gameType'] as String?;
    _withRoomSheet((half) => showRoomSheet(
          context,
          halfFraction: 0.42,
          builder: (sheet, scroll) => ListView(
            controller: scroll,
            padding: EdgeInsets.fromLTRB(
                16, 0, 16, 16 + MediaQuery.of(sheet).padding.bottom),
            children: [
              const RoomSheetHandle(),
              LayoutBuilder(
                builder: (context, box) => Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (id, icon, label) in _kGames)
                      SizedBox(
                        width: (box.maxWidth - 12) / 3,
                        child: RoomToggleCard(
                          icon: icon,
                          label: label,
                          on: id == current,
                          onChanged: (_) {
                            if (id == current) return;
                            Navigator.of(sheet).pop();
                            _switchGame(rs, id, label, current);
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ));
  }

  Future<void> _switchGame(RoomSocketController rs, String gameType,
      String label, String? current) async {
    if (rs.game?['status'] == 'playing') {
      final oldLabel =
          _kGames.where((g) => g.$1 == current).map((g) => g.$3).firstOrNull ??
              'game';
      final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text('Switch to $label?'),
          content: Text('This $oldLabel game ends for everyone.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(d).pop(false),
                child: const Text('Keep playing')),
            TextButton(
                onPressed: () => Navigator.of(d).pop(true),
                child: const Text('Switch')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    await _changeType({'roomType': 'game', 'gameType': gameType});
  }

  Future<void> _refreshRoom() async {
    final runtime = ActiveRoomHolder.session;
    if (runtime == null) return;
    try {
      await runtime.refreshRoom();
      ActiveRoomHolder.refreshSessionReferences();
      if (!mounted) return;
      setState(() {
        _room = runtime.room;
        _rs = runtime.roomController;
        _voice = runtime.voice;
        _live = runtime.live;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            insyncSnackBar(content: Text('Could not refresh room: $e')));
      }
    }
  }

  // Add-a-song buttons in voice, game and music rooms skip the source
  // picker: YouTube Music is the only source there.
  void _openYoutubeMusic() {
    final rs = _rs!;
    if (rs.settings['songPermission'] == 'host' && !rs.isHost) {
      ScaffoldMessenger.of(context).showSnackBar(insyncSnackBar(
          content: Text('Only the host can add songs right now')));
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
      builder: (route) => YoutubeBrowseScreen(
        visibility: 'public',
        music: true,
        onSelectOverride: (item) {
          Navigator.of(route).pop();
          rs.queueAdd({
            'sourceType': 'youtube',
            'videoUrl': youtubeWatchUrl(item['videoId'],
                playlistId: item['playlistId']),
            'title': item['title'] as String? ?? '',
            'thumbnail': item['thumbnail'],
            'mediaMode': 'audio',
          });
        },
      ),
    ));
  }

  // Where the video will end once the top bar is gone: a room sheet fills
  // the rest of the screen under it.
  double _sheetHalfFraction() {
    final mq = MediaQuery.of(context);
    final box = _playerAreaKey.currentContext?.findRenderObject() as RenderBox?;
    final usable = mq.size.height - mq.padding.top;
    if (box == null || !box.attached || box.size.height <= 0) return 0.62;
    final videoBottom = box.localToGlobal(Offset.zero).dy +
        box.size.height -
        (_sheetOpen ? 0 : kToolbarHeight) -
        mq.padding.top;
    return ((usable - videoBottom) / usable).clamp(0.4, 0.85);
  }

  // Opens a room sheet with the top bar hidden until it closes.
  Future<void> _withRoomSheet(Future<void> Function(double half) open) async {
    final half = _sheetHalfFraction();
    setState(() => _sheetOpen = true);
    try {
      await open(half);
    } finally {
      if (mounted) setState(() => _sheetOpen = false);
    }
  }

  void _openHostSettings(RoomSocketController rs, Map<String, dynamic> room,
          {required bool hasVideo}) =>
      _withRoomSheet((half) => showRoomSettingsSheet(context,
          room: room,
          onChanged: _refreshRoom,
          hasVideo: hasVideo,
          halfFraction: half,
          onModeration: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const RoomModerationScreen())),
          onEndRoom: _confirmEndRoom));

  void _openGuestSettings(RoomSocketController rs, Map<String, dynamic> room,
          {required bool hasVideo}) =>
      _withRoomSheet((half) => showGuestSettingsSheet(context,
          hasVideo: hasVideo,
          halfFraction: half,
          onReport: () => _reportRoom(room)));

  Future<void> _openQueue() async {
    final rs = _rs!;
    final halfFraction = _sheetHalfFraction();
    setState(() => _sheetOpen = true);
    final roomType = _room?['roomType'];
    // Voice and Game rooms both have no video to show — see
    // SourcePickerBody.audioOnly's comment for why this restricts the
    // picker to just YouTube Music instead of the full source grid.
    final audioOnly = roomType == 'voice' || roomType == 'game';
    await showQueueSheet(
      context,
      sheet: AnimatedBuilder(
        animation: rs,
        builder: (context, _) => QueueSheetScreen(
          roomId: widget.roomId,
          queue: rs.queue,
          isHost: rs.isHost,
          participantCount: rs.memberCount,
          onAdd: rs.queueAdd,
          onJump: rs.queueJump,
          onRemove: rs.queueRemove,
          onReorder: rs.queueReorder,
          onOpenRoster: _openRoster,
          onSwitchSource: _switchRoomSource,
          audioOnly: audioOnly,
          canPin: rs.canPin,
          canAddSongs: rs.settings['songPermission'] != 'host' || rs.isHost,
          onAddMany: (items) => rs.queueAddMany(items),
          onQueueMany: (items) => rs.queueAddMany(items, playNow: false),
          nameFor: (id) => rs.roster
              .where((r) => r.userId == id)
              .map((r) => r.name)
              .firstOrNull,
          halfFraction: halfFraction,
        ),
      ),
    );
    if (mounted) setState(() => _sheetOpen = false);
  }

  // Watch/voice/game rooms get the theme's backdrop; other room types keep
  // the app's plain background.
  Widget _maybeBackdrop(RoomTheme? theme, String? imageUrl, Widget child) =>
      theme == null
          ? child
          : RoomBackdrop(theme: theme, imageUrl: imageUrl, child: child);

  @override
  Widget build(BuildContext context) {
    final page = _buildPage(context);
    final rs = _rs;
    if (rs == null || _loading || _room == null) return page;
    // The host's requests (mic, ask to join) sit just under the top bar,
    // over whichever layout this room uses.
    return Stack(children: [
      page,
      Positioned(
        left: 0,
        right: 0,
        top: MediaQuery.paddingOf(context).top + 64,
        child: Material(
            type: MaterialType.transparency, child: HostRequestTray(rs: rs)),
      ),
    ]);
  }

  Widget _buildPage(BuildContext context) {
    if (_loading) {
      return const Scaffold(
          backgroundColor: AppColors.bg,
          body: Center(child: Spinner(size: 28)));
    }
    if (_error != null || _room == null) {
      return Scaffold(
        backgroundColor: AppColors.bg,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                    _rs?.joinError ??
                        "This room doesn't exist or you can't access it.",
                    style: const TextStyle(color: AppColors.textDim),
                    textAlign: TextAlign.center),
                const SizedBox(height: 16),
                ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Back to rooms')),
              ],
            ),
          ),
        ),
      );
    }

    final rs = _rs;
    if (rs == null) {
      return const Scaffold(
          backgroundColor: AppColors.bg,
          body: Center(child: Spinner(size: 28)));
    }

    final bubble = _dmBubble;
    return RoomPersonScope(
      onTap: _openPerson,
      onLongPress: _openPersonActions,
      child: Stack(fit: StackFit.expand, children: [
        AnimatedBuilder(
          animation: rs,
          builder: (context, _) => _buildRoom(context, rs),
        ),
        Positioned(
          top: MediaQuery.paddingOf(context).top + 2,
          left: 48,
          right: 48,
          child: IgnorePointer(
            child: ValueListenableBuilder<double?>(
              valueListenable: VolumeKeys.level,
              builder: (_, level, __) => AnimatedOpacity(
                opacity: level == null ? 0 : 1,
                duration: const Duration(milliseconds: 250),
                child: LinearProgressIndicator(
                  value: level ?? 0,
                  minHeight: 3,
                  borderRadius: BorderRadius.circular(2),
                  backgroundColor: Colors.white24,
                  valueColor: const AlwaysStoppedAnimation(Colors.white),
                ),
              ),
            ),
          ),
        ),
        if (bubble != null)
          Positioned(
            right: 14,
            bottom: MediaQuery.viewInsetsOf(context).bottom + 84,
            child: RoomDmBubble(
              name: bubble.name,
              avatarUrl: bubble.avatarUrl,
              count: bubble.count,
              onTap: () {
                setState(() => _dmBubble = null);
                _openDm(bubble.userId, bubble.name, bubble.avatarUrl);
              },
              onDismiss: () => setState(() => _dmBubble = null),
            ),
          ),
      ]),
    );
  }

  Widget _buildRoom(BuildContext context, RoomSocketController rs) {
    final room = _room!;
    final items = (rs.queue['items'] as List?) ?? [];
    final currentIndex = rs.queue['currentIndex'] as int? ?? 0;
    final currentItem = (items.isNotEmpty && currentIndex < items.length)
        ? Map<String, dynamic>.from(items[currentIndex] as Map)
        : null;
    if (_autoplayFeed?.rs != rs) {
      _autoplayFeed?.dispose();
      _autoplayFeed = AutoplayFeed(rs);
    }
    if (currentItem != null && rs.settings['nextTrackMode'] == 'autoFill') {
      final item = currentItem;
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _autoplayFeed?.update(item));
    }
    final playerVideoUrl =
        currentItem?['videoUrl'] as String? ?? room['videoUrl'] as String?;
    final playerSourceType =
        currentItem?['sourceType'] as String? ?? room['sourceType'] as String?;
    final isWatch = room['roomType'] == 'watch';
    final isGame = room['roomType'] == 'game';
    final isVoice = room['roomType'] == 'voice';
    // The queue just ran dry with nothing pinned — see
    // syncHandler.js's queue:promptPin. Reacting here (not via a separate
    // listener) means it's applied before this same build renders, same
    // pattern _syncAutoPip below uses for a server-driven side effect.
    if (isWatch && rs.promptPinToken != _lastPromptPinToken) {
      _lastPromptPinToken = rs.promptPinToken;
      _suggestionsMode = true;
    }
    // ...and once the room's pick starts playing (playback goes from
    // nothing to something), go back to the full-size player.
    final nothingPlaying = rs.playback == null;
    if (_suggestionsMode && _wasNothingPlaying && !nothingPlaying) {
      _suggestionsMode = false;
    }
    _wasNothingPlaying = nothingPlaying;
    // Picks the player widget by the current queue item's (or the room's,
    // for a plain single-video watch party) sourceType — 'drive' streams
    // through a native VideoPlayerController (see drive_video_player.dart),
    // everything else still goes through the YouTube-embedded SyncVideoPlayer.
    // Both share the same constructor shape and the same host-emits/
    // guest-applies sync contract, so this is the only place that branches.
    Widget player({required String mediaMode, bool compact = false}) {
      final liked =
          currentItem != null && _likedUrls.contains(currentItem['videoUrl']);
      final onSkipPrevious = (rs.isHost && currentIndex > 0)
          ? () => rs.queueJump(currentIndex - 1)
          : null;
      // Keyed by the video itself (not by room type/layout), so switching
      // room types — which only changes mediaMode/compact — reads to
      // Flutter as "update this element's props", not "remove this
      // element, mount a new one". A GlobalKey (see _playerKeyFor's own
      // comment above) — not a ValueKey — is what actually makes that
      // hold true across PiP/rotation, since those move the player to a
      // genuinely different parent, not just different props at the same
      // spot.
      final playerKey =
          _playerKeyFor('player-$playerSourceType-$playerVideoUrl');
      final nextItem = currentIndex + 1 < items.length
          ? items[currentIndex + 1] as Map?
          : null;
      final addedBy = rs.roster
          .where((r) => r.userId == currentItem?['addedBy'])
          .map((r) => r.name.split(' ').first)
          .firstOrNull;
      final musicCard = (
        subtitle: addedBy == null ? null : 'Added by $addedBy',
        next: nextItem?['title'] as String?,
      );
      if (webviewSourceTypes.contains(playerSourceType)) {
        return WebviewRoomPlayer(
          anySite: playerSourceType == 'web',
          key: playerKey,
          videoUrl: playerVideoUrl,
          knownAspect: rs.videoAspects[playerVideoUrl],
          onAspect: playerVideoUrl == null
              ? null
              : (a) => rs.shareAspect(playerVideoUrl, a),
          title: currentItem?['title'] as String? ?? room['title'] as String?,
          compact: compact,
          // Always the standard 16:9 box, same as YouTube — not full-bleed. Full-bleed
          // stretched the video across however tall the screen is (often
          // much taller than 16:9), which just leaves visible blank
          // letterbox space around the actual video instead of the tight
          // "16:9 box, exact video fit" look wanted here.
          fillHeight: false,
          isHost: rs.isHost,
          playback: rs.playback,
          onPlay: rs.play,
          onPause: rs.pause,
          onSeek: rs.seek,
          onRate: rs.setRate,
          onRequestState: rs.requestState,
          onSkip: rs.isHost ? rs.queueSkip : null,
          onVoteSkip: rs.isHost ? null : rs.voteSkip,
          skipVoteCount: (rs.skipVote['count'] as int?) ?? 0,
          skipVoteRequired: (rs.skipVote['required'] as int?) ?? 1,
          ottStatuses: rs.ottStatuses,
          onOttStatus: rs.sendOttStatus,
          waitForAds: rs.settings['waitForAds'] != false,
          liked: _likedUrls.contains(currentItem?['videoUrl']),
          onToggleLike: () => _toggleLike(currentItem),
          // The host moved to another title or episode on the site: every
          // phone switches to it.
          onHostNavigate: rs.isHost
              ? (url, title) => rs.queueAddMany([
                    {
                      'videoUrl': url,
                      'title': title ?? currentItem?['title'] ?? '',
                      'sourceType': playerSourceType,
                      'mediaMode': 'video',
                    }
                  ], playNow: true)
              : null,
        );
      }
      if (playerSourceType == 'drive') {
        return DriveVideoPlayer(
          key: playerKey,
          subtitle: musicCard.subtitle,
          nextTitle: musicCard.next,
          onOpenQueue: _openQueue,
          listeners: rs.roster,
          videoUrl: playerVideoUrl,
          roomId: widget.roomId,
          isHost: rs.isHost,
          playback: rs.playback,
          mediaMode: mediaMode,
          compact: compact,
          title: currentItem?['title'] as String? ?? room['title'] as String?,
          thumbnail: currentItem?['thumbnail'] as String?,
          onPlay: rs.play,
          onPause: rs.pause,
          onSeek: rs.seek,
          onRequestState: rs.requestState,
          onEnded: rs.queueNext,
          onSkip: rs.queueSkip,
          onSkipPrevious: onSkipPrevious,
          onVoteSkip: rs.isHost ? null : rs.voteSkip,
          skipVoteCount: (rs.skipVote['count'] as int?) ?? 0,
          skipVoteRequired: (rs.skipVote['required'] as int?) ?? 1,
          liked: liked,
          onToggleLike: () => _toggleLike(currentItem),
        );
      }
      return SyncVideoPlayer(
        key: playerKey,
        onDuration: rs.reportDuration,
        subtitle: musicCard.subtitle,
        nextTitle: musicCard.next,
        onOpenQueue: _openQueue,
        listeners: rs.roster,
        videoUrl: playerVideoUrl,
        isHost: rs.isHost,
        playback: rs.playback,
        mediaMode: mediaMode,
        compact: compact,
        title: currentItem?['title'] as String? ?? room['title'] as String?,
        thumbnail: currentItem?['thumbnail'] as String?,
        onPlay: rs.play,
        onPause: rs.pause,
        onSeek: rs.seek,
        onRate: rs.setRate,
        onRequestState: rs.requestState,
        onEnded: rs.queueNext,
        onSkip: rs.queueSkip,
        onSkipPrevious: onSkipPrevious,
        onVoteSkip: rs.isHost ? null : rs.voteSkip,
        skipVoteCount: (rs.skipVote['count'] as int?) ?? 0,
        skipVoteRequired: (rs.skipVote['required'] as int?) ?? 1,
        liked: liked,
        onToggleLike: () => _toggleLike(currentItem),
      );
    }

    // Auto-PIP only while there's actually a watch-party video up — pressing
    // home from Home/Feed/chat/etc. shouldn't pop a PIP window with nothing
    // worth watching in it.
    _syncAutoPip(isWatch && currentItem != null && RoomPrefs.instance.autoPip);
    // Watch/Voice/Game all share Watch Party's Vola reskin now — same
    // background gradient, same text/accent colors — instead of Voice
    // having its own separate ClubRoomColors look. Only room types outside
    // these three (e.g. 'live') keep the app's normal claymorphism theme
    // via AppColors.
    final useVolaTheme = isWatch || isVoice || isGame;
    const roomBg = AppColors.bg;
    // The host's lobby theme (Room settings -> Theme); Midnight by default.
    // Each game has its own look, unless the host picked another theme.
    final chosenTheme = (rs.settings['theme'] ?? room['theme']) as String?;
    final roomTheme = isGame &&
            (chosenTheme == null ||
                chosenTheme == 'midnight' ||
                chosenTheme == 'dark')
        ? RoomTheme.forGame(room['gameType'] as String?)
        : RoomTheme.byId(chosenTheme);
    final roomTextDim = useVolaTheme ? roomTheme.textDim : AppColors.textDim;
    final roomPrimary = useVolaTheme ? roomTheme.primary : AppColors.primary;
    final roomGold = useVolaTheme ? VolaPartyColors.gold : AppColors.gold;
    final roomText = useVolaTheme ? roomTheme.text : AppColors.text;
    final myId = context.read<AuthProvider>().user?.id;
    final boostedUntilRaw = room['boostedUntil'] as String?;
    final isBoosted = boostedUntilRaw != null &&
        (DateTime.tryParse(boostedUntilRaw)?.isAfter(DateTime.now()) ?? false);
    final activeMics = (rs.call['activeMics'] as List? ?? []).cast<String>();
    final pendingRequests =
        (rs.call['pendingRequests'] as List? ?? []).cast<String>();
    final mutedMics = (rs.call['mutedMics'] as List? ?? []).cast<String>();
    final maxSlots = rs.call['maxSlots'] as int? ?? 8;
    final myMicForceMuted = myId != null && mutedMics.contains(myId);
    final myMicOn =
        myId != null && activeMics.contains(myId) && !myMicForceMuted;
    final myMicRequested = myId != null && pendingRequests.contains(myId);

    // Agora only actually connects the instant someone's mic is really on
    // (see VoiceChatController.ensureInitialized's comment) — safe to call
    // on every build while myMicOn is true: it's memoized, and
    // setMicEnabled itself no-ops once already in the requested state.
    // myMicOn already folds in myMicForceMuted, so a host force-mute is
    // enforced here the same way losing a stage slot already is — the
    // client can't just re-enable its own mic against server state.
    _voice?.onLocalSpeakingChanged = rs.setSpeaking;
    // Live guests publish video through the live engine, not a second
    // voice engine on the same channel.
    final prefs = RoomPrefs.instance;
    _voice?.setPlaybackVolume(prefs.voiceVolume);
    rs.askBeforeStage = room['roomType'] == 'live';
    if (room['roomType'] == 'live') {
      _live?.setGuest(myMicOn && !rs.isHost);
    } else if (myMicOn) {
      // Push to talk: on stage, but only sending while the mic is held.
      final talk = !prefs.pushToTalk || prefs.talking.value;
      _voice?.ensureInitialized().then((_) => _voice?.setMicEnabled(talk));
    } else {
      // Listeners join too, or they'd hear nobody until their own mic is on.
      if (room['roomType'] == 'voice' || activeMics.isNotEmpty) {
        _voice?.ensureInitialized();
      }
      _voice?.setMicEnabled(false);
    }

    void openHostSettings(RoomSocketController rs) =>
        _openHostSettings(rs, room, hasVideo: isWatch);

    Widget voiceTypingRow(RoomSocketController rs) {
      final byId = {for (final r in rs.roster) r.userId: r};
      final seats = voiceSeatOrder(
          inRoom: byId.keys,
          hostId: rs.hostId,
          coHostId: rs.coHostId,
          activeMics: activeMics);
      final talking =
          seats.where(rs.speaking.contains).map((id) => byId[id]!).firstOrNull;
      return VoiceTypingRow(
        onStage: [
          for (final id in seats)
            if (byId[id] != null) byId[id]!
        ],
        talkingName: talking?.name.split(' ').first,
        listening: rs.memberCount - seats.length,
      );
    }

    Future<void> handleMicTap() async {
      final messenger = ScaffoldMessenger.of(context);
      // Turning the mic on (or joining a live on camera) needs it allowed;
      // turning it off never does.
      if (!myMicOn &&
          !myMicForceMuted &&
          !await checkPermissionsOrExplain(context,
              camera: room['roomType'] == 'live')) {
        return;
      }
      if (!mounted) return;
      if (myMicForceMuted) {
        messenger.showSnackBar(
            insyncSnackBar(content: Text('The host has muted you')));
      } else if (myMicOn) {
        rs.micOff();
      } else if (rs.canApproveMics) {
        rs.micOn();
      } else if (myMicRequested) {
        _showRaiseHand(rs, place: pendingRequests.indexOf(myId) + 1);
      } else if (rs.settings['micEnabled'] == false) {
        messenger.showSnackBar(insyncSnackBar(
            content: Text('The host has disabled mics for now')));
      } else if (rs.settings['micApproval'] == 'everyone') {
        rs.requestMic(); // goes straight onto the stage
      } else {
        _showRaiseHand(rs);
      }
    }

    // The player inside its suggestions list (loaded behind it all along;
    // see VideoSuggestionsPanel). [rows]: 2 portrait, 3 landscape.
    Widget playerWithSuggestions({int rows = 2}) => VideoSuggestionsPanel(
          key: _suggestionsKey,
          open: _suggestionsMode,
          rows: rows,
          showNowPlaying: rs.playback != null,
          roster: rs.roster,
          sourceType: playerSourceType,
          videoUrl: playerVideoUrl,
          nowPlayingTitle:
              currentItem?['title'] as String? ?? room['title'] as String?,
          player: player(
            mediaMode: currentItem?['mediaMode'] as String? ?? 'video',
            compact: _suggestionsMode,
          ),
          onPin: (
                  {required videoUrl,
                  required title,
                  thumbnail,
                  required sourceType}) =>
              rs.queueAdd({
            'videoUrl': videoUrl,
            'title': title,
            'thumbnail': thumbnail,
            'sourceType': sourceType,
            'mediaMode': 'video',
          }, position: 'top'),
          isHost: rs.isHost,
          onVoteAdd: (
                  {required videoUrl,
                  required title,
                  thumbnail,
                  required sourceType}) =>
              rs.voteAdd({
            'videoUrl': videoUrl,
            'title': title,
            'thumbnail': thumbnail,
            'sourceType': sourceType,
            'mediaMode': 'video',
          }),
          onUnvoteAdd: rs.unvoteAdd,
          myUserId: myId,
          addVotes: rs.addVotes,
          onRestore: () => setState(() => _suggestionsMode = false),
        );

    // Shared by the Watch collapsing header (see the NestedScrollView below)
    // and the plain unconditional spot every other room type still uses —
    // same widget either way, just two different places it can end up in
    // the tree, so this stays a single source of truth instead of two
    // copies drifting apart.
    Widget boostedBanner() => Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: GlassPanel(
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  InIcon(InIcons.star, size: 20, color: roomGold, filled: true),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Featured',
                            style: TextStyle(
                                color: roomGold,
                                fontWeight: FontWeight.w700,
                                fontSize: 13)),
                        Text('This watch party is featured',
                            style: TextStyle(color: roomTextDim, fontSize: 11)),
                      ],
                    ),
                  ),
                  InIcon(InIcons.chev, size: 18, color: roomTextDim),
                ],
              ),
            ),
          ),
        );

    Widget pollBanner() => Builder(builder: (context) {
          final isNextTrackVote = rs.poll['isNextTrackVote'] == true;
          if (isNextTrackVote && !_nextTrackVoteShown) {
            _nextTrackVoteShown = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              showPollBottomSheet(context,
                  poll: rs.poll,
                  myUserId: myId ?? '',
                  isHost: rs.isHost,
                  roster: rs.roster,
                  onVote: rs.votePoll,
                  onReset: rs.resetPoll);
            });
          } else if (!isNextTrackVote) {
            _nextTrackVoteShown = false;
          }
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: GestureDetector(
              onTap: () => showPollBottomSheet(context,
                  poll: rs.poll,
                  myUserId: myId ?? '',
                  isHost: rs.isHost,
                  roster: rs.roster,
                  onVote: rs.votePoll,
                  onReset: rs.resetPoll),
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                    color: roomPrimary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border:
                        Border.all(color: roomPrimary.withValues(alpha: 0.3))),
                child: Row(
                  children: [
                    const Text('📊', style: TextStyle(fontSize: 16)),
                    const SizedBox(width: 8),
                    Text('Poll Active',
                        style: TextStyle(
                            color: roomPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 13)),
                  ],
                ),
              ),
            ),
          );
        });

    // A new video started (queue advanced, host switched source, a fresh
    // room load) — snap the collapsing header back open instead of leaving
    // it wherever the viewer had scrolled to for the previous video.
    if (isWatch && playerVideoUrl != _lastSeenPlayerVideoUrl) {
      _lastSeenPlayerVideoUrl = playerVideoUrl;
      // A new video shows itself again.
      _videoHidden = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollWatchHeaderToTop();
      });
    }

    final rosterById = {for (final r in rs.roster) r.userId: r};

    // App bar centre: who's on mic, each lit with a green ring while their
    // voice is actually coming through.
    Widget micSpeakers() {
      final onMic = [
        for (final id in activeMics)
          if (rosterById[id] != null) rosterById[id]!
      ];
      if (onMic.isEmpty) return const SizedBox.shrink();
      const maxShown = 3;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final r in onMic.take(maxShown))
            Builder(builder: (context) {
              final talking = rs.speaking.contains(r.userId) &&
                  !mutedMics.contains(r.userId);
              return Semantics(
                label: '${r.name}${talking ? ' speaking' : ' on mic'}',
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: talking ? AppColors.success : Colors.transparent,
                        width: 2),
                  ),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: FittedBox(
                        child: GiftTarget(
                            userId: r.userId,
                            child: Avatar(src: r.avatarUrl, name: r.name))),
                  ),
                ),
              );
            }),
          if (onMic.length > maxShown)
            Container(
              margin: const EdgeInsets.only(left: 3),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                  color: Colors.black, borderRadius: BorderRadius.circular(10)),
              child: Text('+${onMic.length - maxShown}',
                  style: const TextStyle(color: Colors.white, fontSize: 10.5)),
            ),
        ],
      );
    }

    // Game rooms — who's seated, and the request/invite prompts above
    // the board.
    final gamePlayers = ((rs.game?['players'] as List?) ?? []).cast<Map>();
    final gamePlayerIds = {
      for (final p in gamePlayers)
        if (p['userId'] is String) p['userId'] as String
    };
    void openGameInvite() => showGameInvitePicker(
          context,
          roster: rs.roster,
          playerIds: gamePlayerIds,
          invitedIds: rs.gameInvites.toSet(),
          myUserId: myId,
          onInvite: rs.gameInvite,
        );
    final gameType = room['gameType'] as String?;
    final tournamentId = room['tournamentId'] as String?;
    final computerGame =
        kComputerGames.contains(gameType) && tournamentId == null;
    final gameStatus = rs.game?['status'] as String?;
    final hasBots = gamePlayerIds.any(isBotId);
    Future<void> addComputer() async {
      final level = await showComputerLevelSheet(context);
      if (level != null) rs.gameAddBot(level);
    }

    Future<void> removeBot(String botId, String name) async {
      if (gameStatus == 'playing') {
        ScaffoldMessenger.of(context).showSnackBar(insyncSnackBar(
            content: Text('You can remove a computer after this game')));
        return;
      }
      final ok = await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: const Color(0xFF000000),
        builder: (sheet) => SafeArea(
          child: ListTile(
            leading: const BotAvatar(size: 26),
            title: Text('Remove $name'),
            subtitle: const Text('Its seat opens for someone else',
                style: TextStyle(color: AppColors.textDim, fontSize: 12)),
            onTap: () => Navigator.of(sheet).pop(true),
          ),
        ),
      );
      if (ok == true) rs.gameRemoveBot(botId);
    }

    List<Widget> gameBanners() {
      if (tournamentId != null) {
        return [
          TournamentMatchStrip(
              key: ValueKey('tour-${widget.roomId}'),
              tournamentId: tournamentId,
              roomId: widget.roomId,
              myId: myId),
        ];
      }
      if (rs.isHost && computerGame) {
        // Alone at the table for 30 s: offer a computer.
        if (gameStatus == 'waiting' &&
            gamePlayers.length == 1 &&
            myId != null &&
            gamePlayerIds.contains(myId) &&
            rs.gameRequests.isEmpty) {
          return [
            ComputerOfferBanner(
                key: ValueKey('offer-${widget.roomId}'), onAccept: addComputer),
          ];
        }
        // A game with computers just ended: rematch, or bring a friend.
        if (hasBots && (gameStatus == 'won' || gameStatus == 'draw')) {
          return [
            GameComputerBanner(
              text: 'Good game! Play again, or invite a friend for a rematch',
              primaryLabel: 'Play again',
              onPrimary: rs.gameReset,
              secondaryLabel: 'Invite a friend',
              onSecondary: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => InviteScreen(
                      roomId: widget.roomId,
                      roomTitle: room['title'] as String?))),
            ),
          ];
        }
      }
      if (rs.isHost) {
        final waiting = [
          for (final id in rs.gameRequests)
            if (!gamePlayerIds.contains(id)) id
        ];
        if (waiting.isEmpty) return const [];
        final person = rosterById[waiting.first];
        return [
          GameSeatBanner(
            person: person,
            text: '${person?.name ?? 'Someone'} wants to play',
            acceptLabel: 'Let in',
            onAccept: () => rs.gameApprove(waiting.first),
            onDecline: () => rs.gameDeny(waiting.first),
            more: waiting.length - 1,
          ),
        ];
      }
      if (myId != null &&
          rs.gameInvites.contains(myId) &&
          !gamePlayerIds.contains(myId)) {
        final host = rs.hostId == null ? null : rosterById[rs.hostId];
        return [
          GameSeatBanner(
            person: host,
            text: '${host?.name ?? 'The host'} invited you to play',
            acceptLabel: 'Join game',
            onAccept: rs.gameJoin,
            onDecline: rs.gameDeclineInvite,
          ),
        ];
      }
      return const [];
    }

    Widget gameBoard() => GameSeatScope(
          isHost: rs.isHost,
          requested: myId != null && rs.gameRequests.contains(myId),
          invited: myId != null && rs.gameInvites.contains(myId),
          onSit: rs.gameJoin,
          onRequest: () {
            rs.gameRequest();
            ScaffoldMessenger.of(context).showSnackBar(insyncSnackBar(
                content: Text('Asked the host to let you play')));
          },
          onCancelRequest: rs.gameCancelRequest,
          onInvite: rs.isHost ? openGameInvite : null,
          onAddComputer: rs.isHost && computerGame ? addComputer : null,
          onRemoveBot: rs.isHost ? removeBot : null,
          avatarFor: (id) => id == null ? null : rosterById[id]?.avatarUrl,
          child: GameBoardView(
            gameType: room['gameType'] as String?,
            game: rs.game,
            myUserId: myId,
            isHost: rs.isHost,
            onJoin: rs.gameJoin,
            onMove: rs.gameMove,
            onReset: rs.gameReset,
          ),
        );

    return RoomThemeScope(
        theme: roomTheme,
        child: ValueListenableBuilder<bool>(
          valueListenable: PipService.isInPip,
          builder: (context, inPip, _) {
            if (inPip && isWatch) {
              // The real Android PIP window is tiny — no room for the app bar,
              // chat, or controls, just the video itself.
              return Scaffold(
                backgroundColor: Colors.black,
                body: player(
                    mediaMode: currentItem?['mediaMode'] as String? ?? 'video'),
              );
            }
            // Landscape (device rotated, or the player's own fullscreen button
            // for platforms that trigger it — see _requestFullscreen in each
            // player) drops the app bar/chat/queue/collapsing-header entirely
            // for just the video, full-bleed, no scrolling. Reverts the moment
            // the phone goes back to portrait.
            if (isWatch &&
                !inPip &&
                MediaQuery.orientationOf(context) == Orientation.landscape) {
              return Scaffold(
                backgroundColor: Colors.black,
                body: _ImmersiveWhileShown(
                  child: Stack(children: [
                    Center(child: playerWithSuggestions(rows: 3)),
                    // Clear of the player's own buttons above and time below.
                    if (RoomPrefs.instance.chatOverVideo)
                      Positioned(
                        left: 12,
                        top: 56,
                        bottom: 56,
                        width: 280,
                        child: _ChatOverVideo(messages: rs.messages),
                      ),
                    Positioned(
                      right: 16,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: GlassCircleButton(
                          onTap: handleMicTap,
                          child: InIcon(myMicOn ? InIcons.mic : InIcons.micoff,
                              size: 20, color: Colors.white),
                        ),
                      ),
                    ),
                  ]),
                ),
              );
            }
            // _chatFocused alone isn't enough — dismissing the keyboard via
            // Android's swipe-down gesture (or the back button, on some
            // versions) hides the IME without actually clearing the TextField's
            // FocusNode.hasFocus, so _chatFocused can stay stuck true with no
            // keyboard on screen, leaving the AppBar/icons hidden with nothing
            // to show for it. viewInsets.bottom is the OS's own ground truth
            // for whether the keyboard is actually visible right now — combine
            // both so the chrome reliably comes back the instant the keyboard
            // does, regardless of what focus state Flutter thinks it's in.
            final hideChromeForChat =
                _chatFocused && MediaQuery.of(context).viewInsets.bottom > 0;
            final privacyCard = _privacyCard(rs.isHost, room, rs.settings);
            final rosterSheet = RosterSheet(
              roster: rs.roster,
              roomId: widget.roomId,
              totalCount: rs.memberCount,
              hostId: rs.hostId,
              isHost: rs.isHost,
              myUserId: myId,
              roomType: room['roomType'] as String?,
              activeMics: activeMics,
              mutedMics: mutedMics,
              onInvite: _openInvite,
            );
            // Live: Tango-style full-screen video with everything on top.
            if (room['roomType'] == 'live' && _live != null) {
              final host = rs.roster
                  .where((r) => r.userId == rs.hostId)
                  .cast<RosterEntry?>()
                  .firstWhere((_) => true, orElse: () => null);
              final viewers =
                  rs.roster.where((r) => r.userId != rs.hostId).toList();
              final extras = _extrasFor(rs);
              final hostId = rs.hostId ?? room['hostId'] as String? ?? '';
              final hostName =
                  host?.name ?? (room['hostName'] as String? ?? 'Host');
              final guests = [
                for (final id in activeMics)
                  if (id != rs.hostId)
                    rs.roster
                            .where((r) => r.userId == id)
                            .cast<RosterEntry?>()
                            .firstWhere((_) => true, orElse: () => null) ??
                        RosterEntry(
                            userId: id,
                            name: 'Guest',
                            isHost: false,
                            micOn: true),
              ];
              return Scaffold(
                key: _scaffoldKey,
                backgroundColor: Colors.black,
                endDrawer: rosterSheet,
                endDrawerEnableOpenDragGesture: false,
                body: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  // Left to right clears the screen for the video. Right to
                  // left brings it back, then opens the people list.
                  onHorizontalDragEnd: (d) {
                    final v = d.primaryVelocity ?? 0;
                    if (v > 300 && !_liveChromeHidden) {
                      setState(() => _liveChromeHidden = true);
                    } else if (v < -300) {
                      if (_liveChromeHidden) {
                        setState(() => _liveChromeHidden = false);
                      } else {
                        _openRoster();
                      }
                    }
                  },
                  child: AnimatedBuilder(
                    animation: extras,
                    builder: (context, _) {
                      final battle = extras.pk;
                      final inPk = battle != null;
                      final topInset = MediaQuery.of(context).padding.top;
                      final width = MediaQuery.of(context).size.width;
                      // Every child is positioned, so the Stack takes the whole
                      // screen; one unpositioned child would shrink it to that
                      // child's height and pull the bottom bar up to the top.
                      return Stack(fit: StackFit.expand, children: [
                        if (inPk)
                          Positioned(
                            left: 0,
                            right: 0,
                            top: topInset + 60,
                            height: width * 0.72,
                            child: PkSplitView(
                                live: _live!,
                                pk: battle,
                                roomId: widget.roomId,
                                isHost: rs.isHost),
                          )
                        else
                          Positioned.fill(
                            child: LiveVideoView(
                                controller: _live!,
                                isHost: rs.isHost,
                                fill: true,
                                hostUserId: rs.hostId),
                          ),
                        if (!_liveChromeHidden)
                          const Positioned(
                            left: 0,
                            right: 0,
                            top: 0,
                            height: 140,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                    Color(0x99000000),
                                    Colors.transparent
                                  ])),
                            ),
                          ),
                        if (!_liveChromeHidden)
                          const Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: 360,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                      begin: Alignment.bottomCenter,
                                      end: Alignment.topCenter,
                                      colors: [
                                    Color(0xCC000000),
                                    Colors.transparent
                                  ])),
                            ),
                          ),
                        Positioned(
                          left: 0,
                          right: 0,
                          top: 0,
                          child: Offstage(
                            offstage: _liveChromeHidden,
                            child: SafeArea(
                              bottom: false,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
                                child: Row(children: [
                                  Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      KeyedSubtree(
                                        key: _hostKey,
                                        child: _LiveHostChip(
                                          name: hostName,
                                          avatarUrl: host?.avatarUrl,
                                          isMe: rs.isHost,
                                          onTap: host == null || rs.isHost
                                              ? null
                                              : () => _openPerson(host.userId),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      LiveDiamondsPill(
                                        diamonds: extras.diamonds,
                                        onTap: () => showLiveFansSheet(context,
                                            extras: extras,
                                            hostId: hostId,
                                            hostName: hostName,
                                            isHost: rs.isHost),
                                      ),
                                    ],
                                  ),
                                  const Spacer(),
                                  _LiveViewers(
                                      viewers: viewers,
                                      count: rs.memberCount - 1,
                                      onTap: _openRoster),
                                  const SizedBox(width: 4),
                                  if (rs.isHost)
                                    FilledButton(
                                      onPressed: _leaveRoom,
                                      style: FilledButton.styleFrom(
                                          backgroundColor: AppColors.danger,
                                          minimumSize: const Size(0, 34),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 14)),
                                      child: const Text('End'),
                                    )
                                  else
                                    InIconButton(InIcons.close,
                                        tooltip: 'Leave live',
                                        size: 36,
                                        iconSize: 18,
                                        background: Colors.black38,
                                        color: Colors.white,
                                        onPressed: _leaveRoom),
                                ]),
                              ),
                            ),
                          ),
                        ),
                        if (inPk &&
                            !_liveChromeHidden &&
                            battle['status'] == 'ended')
                          Positioned(
                            left: 12,
                            right: 12,
                            top: topInset + 60,
                            bottom: MediaQuery.paddingOf(context).bottom + 70,
                            child: Center(
                              child: SingleChildScrollView(
                                child: PkResultCard(
                                    pk: battle,
                                    roomId: widget.roomId,
                                    isHost: rs.isHost,
                                    onClose: extras.closeResult),
                              ),
                            ),
                          )
                        else if (inPk && !_liveChromeHidden)
                          Positioned(
                            left: 12,
                            right: 12,
                            top: topInset + 60 + width * 0.72 + 8,
                            child: PkBattleBar(
                                pk: battle,
                                roomId: widget.roomId,
                                isHost: rs.isHost,
                                onClose: extras.closeResult),
                          ),
                        if (!inPk && guests.isNotEmpty)
                          Positioned(
                            right: 10,
                            top: topInset + 110,
                            child: LiveGuestTiles(
                              live: _live!,
                              guests: guests,
                              myUserId: myId,
                              isHost: rs.isHost,
                              onRemove: (id) =>
                                  id == myId ? rs.micOff() : rs.removeMic(id),
                            ),
                          ),
                        // Actions, in one labelled column on the right,
                        // just above the chat box: the host's camera
                        // controls and battle; viewers' join and fan club.
                        if (!_liveChromeHidden)
                          Positioned(
                            right: 12,
                            bottom: MediaQuery.paddingOf(context).bottom + 66,
                            child: AnimatedBuilder(
                              animation: Listenable.merge([_live!, extras]),
                              builder: (context, _) => Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (!rs.isHost &&
                                        rs.settings['micEnabled'] != false)
                                      _railButton(
                                          icon: myMicOn
                                              ? InIcons.logout
                                              : InIcons.useradd,
                                          label: myMicOn
                                              ? 'Leave'
                                              : myMicRequested
                                                  ? 'Asked'
                                                  : 'Join',
                                          active: myMicRequested,
                                          onTap: () {
                                            if (myMicOn) {
                                              rs.micOff();
                                            } else if (myMicRequested) {
                                              rs.cancelMicRequest();
                                            } else {
                                              rs.requestMic();
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(insyncSnackBar(
                                                      content: Text(
                                                          'Asked $hostName to join the live')));
                                            }
                                          }),
                                    if (rs.isHost || myMicOn) ...[
                                      _railButton(
                                          icon: InIcons.flip,
                                          label: 'Flip',
                                          onTap: _live!.flipCamera),
                                      _railButton(
                                          icon: InIcons.spark,
                                          label: 'Lenses',
                                          active: _live!.lens?.active ?? false,
                                          onTap: _openLiveLenses),
                                      _railButton(
                                          icon: InIcons.video,
                                          label: 'Camera',
                                          off: !_live!.cameraOn,
                                          onTap: () => _live!
                                              .setCameraOn(!_live!.cameraOn)),
                                      _railButton(
                                          icon: _live!.micOn
                                              ? InIcons.mic
                                              : InIcons.micoff,
                                          label: 'Mic',
                                          off: !_live!.micOn,
                                          onTap: () =>
                                              _live!.setMicOn(!_live!.micOn)),
                                    ],
                                    if (rs.isHost && !inPk)
                                      _railButton(
                                          icon: InIcons.swords,
                                          label: extras.pendingInvite != null
                                              ? 'Cancel'
                                              : 'Battle',
                                          active: extras.pendingInvite != null,
                                          onTap: () =>
                                              extras.pendingInvite != null
                                                  ? _cancelPk(extras)
                                                  : showPkInviteSheet(context,
                                                      extras: extras)),
                                    if (!rs.isHost)
                                      _railButton(
                                          icon: InIcons.heart,
                                          label:
                                              extras.fanClub['joined'] == true
                                                  ? 'Fan'
                                                  : 'Fan club',
                                          active:
                                              extras.fanClub['joined'] == true,
                                          onTap: () => showLiveFansSheet(
                                              context,
                                              extras: extras,
                                              hostId: hostId,
                                              hostName: hostName,
                                              isHost: false)),
                                  ]),
                            ),
                          ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Offstage(
                            offstage: _liveChromeHidden,
                            child: SafeArea(
                              top: false,
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(12, 0, 12, 10),
                                child: SizedBox(
                                  height: inPk ? 230 : 300,
                                  child: ChatOverlay(
                                    newestCard: privacyCard,
                                    compact: _peopleOpen,
                                    poll: rs.poll,
                                    onVotePoll: rs.votePoll,
                                    showMic: false,
                                    showGiftCards: false,
                                    fanIds: extras.fanIds,
                                    messagesRightInset: 62,
                                    messages: rs.messages,
                                    typingUserIds: rs.typingUserIds,
                                    onTyping: rs.sendTyping,
                                    onReact: rs.reactToMessage,
                                    onSend: (text, mentionedUserIds,
                                            {replyTo}) =>
                                        rs.sendMessage(text,
                                            mentionedUserIds: mentionedUserIds,
                                            replyTo: replyTo),
                                    myUserId: myId,
                                    primaryColor: AppColors.primary,
                                    textColor: Colors.white,
                                    roster: rs.roster,
                                    myMicOn: myMicOn,
                                    myMicRequested: myMicRequested,
                                    onMicTap: handleMicTap,
                                    onPoll: () {
                                      if (rs.isHost) {
                                        showPollCreatorBottomSheet(context,
                                            onCreate: rs.createPoll);
                                      } else if (rs.poll['active'] == true) {
                                        showPollBottomSheet(context,
                                            poll: rs.poll,
                                            myUserId: myId ?? '',
                                            isHost: rs.isHost,
                                            roster: rs.roster,
                                            onVote: rs.votePoll,
                                            onReset: rs.resetPoll);
                                      }
                                    },
                                    onGift: () => showGiftBottomSheet(context,
                                        toUserId:
                                            room['hostId'] as String? ?? '',
                                        roomId: widget.roomId,
                                        recipients: _giftRecipients()),
                                    onShare: _shareRoom,
                                    onInvite: _openInvite,
                                    onFocusChanged: _setChatFocused,
                                    pickEndsAt: rs.pickVoteEndsAt,
                                    pickWaiting: rs.pickWaiting,
                                    onViewOncePhoto: _shareViewOncePhoto,
                                    onOpenViewOnce: _openRoomViewOnce,
                                    onViewOnceSeen: _showViewOnceSeen,
                                    likedUrls: _likedUrls,
                                    onToggleLike: _toggleLike,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ]);
                    },
                  ),
                ),
              );
            }
            return _peopleSplit(
                RosterSheet(
                  roster: rs.roster,
                  hostId: rs.hostId,
                  isHost: rs.isHost,
                  myUserId: myId,
                  roomType: room['roomType'] as String?,
                  activeMics: activeMics,
                  mutedMics: mutedMics,
                  onInvite: _openInvite,
                  inline: true,
                  onClose: () => _setPeople(false),
                  reveal: _people,
                ),
                Scaffold(
                  key: _scaffoldKey,
                  backgroundColor: useVolaTheme ? Colors.transparent : roomBg,
                  // Hidden while composing a chat message — see hideChromeForChat —
                  // so chat gets the full screen instead of sharing it with chrome
                  // nobody's looking at mid-type.
                  appBar: hideChromeForChat || _sheetOpen
                      ? null
                      : AppBar(
                          // Plain: a blurred picture of whatever played before
                          // used to show through here.
                          backgroundColor: Colors.black,
                          surfaceTintColor: Colors.transparent,
                          elevation: 0,
                          shape: const Border(
                              bottom: BorderSide(color: Color(0x14FFFFFF))),
                          foregroundColor:
                              useVolaTheme ? VolaPartyColors.text : null,
                          // Leave, not back — a plain pop/minimize still works via the
                          // system back gesture (ActiveRoomHolder keeps the room running
                          // either way), but this top-left slot is now the explicit,
                          // always-visible way to actually leave.
                          // Leave first, settings (host) right beside it — the
                          // two "room" controls together on the left.
                          leadingWidth: room['roomType'] != 'live' ? 160 : 78,
                          leading: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(left: 10),
                                child: Semantics(
                                  button: true,
                                  label: 'Leave room',
                                  excludeSemantics: true,
                                  child: GestureDetector(
                                    onTap: _leaveRoom,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 11, vertical: 6),
                                      decoration: BoxDecoration(
                                          color: const Color(0x33FF5266),
                                          borderRadius:
                                              BorderRadius.circular(14)),
                                      child: const Text('Leave',
                                          style: TextStyle(
                                              color: Color(0xFFFF5266),
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700)),
                                    ),
                                  ),
                                ),
                              ),
                              if (rs.isHost && isVoice)
                                const SizedBox.shrink()
                              else if (rs.isHost && room['roomType'] != 'live')
                                InIconButton(InIcons.gear,
                                    tooltip: 'Room settings',
                                    color: Colors.white,
                                    onPressed: () => _openHostSettings(rs, room,
                                        hasVideo: isWatch))
                              else if (room['roomType'] != 'live')
                                InIconButton(InIcons.gear,
                                    tooltip: 'Your settings',
                                    color: Colors.white,
                                    onPressed: () => _openGuestSettings(
                                        rs, room,
                                        hasVideo: isWatch)),
                              if (room['roomType'] != 'live')
                                _modeButton(room, rs),
                            ],
                          ),
                          // Who's on mic, lit while talking. _hostKey stays on this
                          // slot — showGiftBottomSheet flies gift animations toward
                          // it, so it needs a real widget in the AppBar.
                          centerTitle: true,
                          title: GestureDetector(
                            onTap: _openRoster,
                            child: KeyedSubtree(
                                key: _hostKey,
                                child: _peopleOpen
                                    ? const SizedBox.shrink()
                                    : micSpeakers()),
                          ),
                          actions: [
                            // The single search+queue entry point for every room type —
                            // used to be a separate search icon here plus its own queue
                            // icon in each room type's floating rail; merged into just
                            // this one (search icon, still opens the same _openQueue
                            // screen) so there's one obvious place to add a song and see
                            // what's queued, not two icons doing overlapping things.
                            if ((isWatch || isGame || isVoice) && !_peopleOpen)
                              Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: GestureDetector(
                                  onTap: _openQueue,
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      InIconButton(InIcons.queue,
                                          tooltip: 'Search & queue',
                                          color: Colors.white,
                                          onPressed: _openQueue),
                                      if (items.isNotEmpty)
                                        Positioned(
                                          top: 4,
                                          right: 4,
                                          child: Container(
                                            padding: const EdgeInsets.all(3),
                                            decoration: BoxDecoration(
                                                color: roomPrimary,
                                                shape: BoxShape.circle),
                                            constraints: const BoxConstraints(
                                                minWidth: 16, minHeight: 16),
                                            child: Text('${items.length}',
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 9,
                                                    fontWeight:
                                                        FontWeight.bold)),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            // Pill-styled participant count, matching the redesign's .pill
                            // component (WatchPartyDark.dc.html) instead of a plain TextButton.
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InIconButton(InIcons.users,
                                  tooltip: 'People in the room',
                                  color: Colors.white,
                                  badge: rs.memberCount,
                                  onPressed: _togglePeople),
                            ),
                          ],
                        ),
                  // Normally the AppBar itself accounts for the status bar/notch —
                  // once it's hidden (see hideChromeForChat above), the video would
                  // otherwise render right up under it, so this picks up that inset
                  // only while typing, letting the video slide up into the AppBar's
                  // old spot instead of leaving a dead gap.
                  body: SafeArea(
                    top: hideChromeForChat || _sheetOpen,
                    bottom: false,
                    child: GestureDetector(
                      // Left to right goes Home with the room still running (or
                      // closes the people list when it's open; it opens only from
                      // the count in the top bar), and an upward swipe starting
                      // around the chat box opens Search & queue. Right to left on
                      // the player itself still shrinks it and shows suggestions
                      // (see _suggestionsMode). Swiping a chat message stays Reply,
                      // and scrolling stays with whatever scrolls.
                      onHorizontalDragStart: (details) {
                        _dragStartGlobal = details.globalPosition;
                        _people.stop();
                        // The people list opens only from the count in the top
                        // bar; a swipe can only close it.
                        _peopleDragging = !hideChromeForChat && _peopleOpen;
                      },
                      onHorizontalDragUpdate: (details) {
                        if (!_peopleDragging) return;
                        final half = MediaQuery.sizeOf(this.context).width / 2;
                        var next = _people.value - details.delta.dx / half;
                        // A little stretch past either end.
                        if (next > 1) next = 1 + (next - 1) * 0.25;
                        if (next < 0) {
                          next = _people.value > 0 ? 0 : next * 0.25;
                        }
                        _people.value = next;
                        final open = _people.value > 0.08;
                        if (open != _peopleOpen) {
                          setState(() => _peopleOpen = open);
                        }
                      },
                      onHorizontalDragEnd: (details) {
                        if (hideChromeForChat) return;
                        final v = details.primaryVelocity ?? 0;
                        final half = MediaQuery.sizeOf(this.context).width / 2;
                        if (_peopleDragging &&
                            (_people.value > 0.02 || _peopleOpen)) {
                          _peopleDragging = false;
                          final open =
                              v.abs() > 500 ? v < 0 : _people.value > 0.5;
                          _setPeople(open, velocity: -v / half);
                          return;
                        }
                        _peopleDragging = false;
                        if (_people.value != 0) _setPeople(false);
                        if (v > 250) {
                          Navigator.of(context).maybePop();
                        } else if (v < -250) {
                          if (isWatch &&
                              !_suggestionsMode &&
                              _dragStartedOnPlayer()) {
                            setState(() => _suggestionsMode = true);
                          }
                        }
                      },
                      onVerticalDragStart: (details) =>
                          _dragStartGlobal = details.globalPosition,
                      onVerticalDragEnd: (details) {
                        if (hideChromeForChat) return;
                        if (isWatch &&
                            !_videoHidden &&
                            (details.primaryVelocity ?? 0) < -250 &&
                            _dragStartedNearPlayer()) {
                          setState(() => _videoHidden = true);
                          return;
                        }
                        final fromBottom = MediaQuery.sizeOf(context).height -
                            (_dragStartGlobal?.dy ?? 0);
                        if ((details.primaryVelocity ?? 0) < -250 &&
                            fromBottom < 140) {
                          _openQueue();
                        }
                      },
                      child: _maybeBackdrop(
                        useVolaTheme ? roomTheme : null,
                        // Glass blurs what's playing, else the host's photo.
                        // Streaming sites' pictures are usually their own logo,
                        // which looked messy blurred behind the room, so those
                        // rooms keep the plain background.
                        webviewSourceTypes.contains(playerSourceType)
                            ? null
                            : currentItem?['thumbnail'] as String? ??
                                rs.roster
                                    .where((r) => r.userId == rs.hostId)
                                    .map((r) => r.avatarUrl)
                                    .firstOrNull,
                        Column(
                          children: [
                            // Room-type-specific content — free to change shape however it
                            // needs to, since none of it holds long-lived playback state.
                            // Wrapped in Expanded+scroll (not just Padding) now that chat no
                            // longer eats the remaining space below for these types — same
                            // exact position in the Column either way, so this doesn't touch
                            // the player-identity invariant described below.
                            if (isGame)
                              Expanded(
                                child: GameRoomBody(
                                  songPlayer: currentItem != null
                                      ? player(
                                          mediaMode: 'audio', compact: true)
                                      : null,
                                  onAddSong: _openYoutubeMusic,
                                  banners: gameBanners(),
                                  board: gameBoard(),
                                  messages: rs.messages,
                                  onSwitchGame: rs.isHost
                                      ? () => _openGamePicker(room, rs)
                                      : null,
                                  chat: ChatOverlay(
                                    newestCard: privacyCard,
                                    compact: _peopleOpen,
                                    poll: rs.poll,
                                    onVotePoll: rs.votePoll,
                                    messages: rs.messages,
                                    typingUserIds: rs.typingUserIds,
                                    onTyping: rs.sendTyping,
                                    onReact: rs.reactToMessage,
                                    onSend: (text, mentionedUserIds,
                                            {replyTo}) =>
                                        rs.sendMessage(text,
                                            mentionedUserIds: mentionedUserIds,
                                            replyTo: replyTo),
                                    myUserId: myId,
                                    primaryColor: roomPrimary,
                                    textColor: roomText,
                                    roster: rs.roster,
                                    myMicOn: myMicOn,
                                    myMicRequested: myMicRequested,
                                    onMicTap: handleMicTap,
                                    onPoll: () {
                                      if (rs.isHost) {
                                        showPollCreatorBottomSheet(context,
                                            onCreate: rs.createPoll);
                                      } else if (rs.poll['active'] == true) {
                                        showPollBottomSheet(context,
                                            poll: rs.poll,
                                            myUserId: myId ?? '',
                                            isHost: rs.isHost,
                                            roster: rs.roster,
                                            onVote: rs.votePoll,
                                            onReset: rs.resetPoll);
                                      }
                                    },
                                    onGift: () => showGiftBottomSheet(context,
                                        toUserId:
                                            room['hostId'] as String? ?? '',
                                        roomId: widget.roomId,
                                        recipients: _giftRecipients()),
                                    onShare: _shareRoom,
                                    onInvite: _openInvite,
                                    onGiftFor: (taggedUserId) =>
                                        showGiftBottomSheet(context,
                                            toUserId: taggedUserId ?? '',
                                            roomId: widget.roomId,
                                            recipients: _giftRecipients(),
                                            requirePick: true),
                                    isHost: rs.isHost,
                                    onSkip: rs.isHost ? rs.queueSkip : null,
                                    onVoteSkip: rs.isHost ? null : rs.voteSkip,
                                    skipVoteCount:
                                        (rs.skipVote['count'] as int?) ?? 0,
                                    skipVoteRequired:
                                        (rs.skipVote['required'] as int?) ?? 1,
                                    onFocusChanged: _setChatFocused,
                                    pickEndsAt: rs.pickVoteEndsAt,
                                    pickWaiting: rs.pickWaiting,
                                    onViewOncePhoto: _shareViewOncePhoto,
                                    onOpenViewOnce: _openRoomViewOnce,
                                    onViewOnceSeen: _showViewOnceSeen,
                                  ),
                                ),
                              )
                            else if (isVoice)
                              // Same layout as Watch Party: chat owns the rest of
                              // the screen under the stage. Scrolling the chat up
                              // slides the stage away (NestedScrollView), and the
                              // down-arrow brings it back. The slim music bar sits
                              // right under the app bar.
                              Expanded(
                                child: Column(children: [
                                  // Clipped rather than removed while typing, so
                                  // the song keeps playing.
                                  if (currentItem != null)
                                    ClipRect(
                                      child: Align(
                                        alignment: Alignment.topCenter,
                                        heightFactor: hideChromeForChat ? 0 : 1,
                                        child: Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                              12, 6, 12, 0),
                                          child: player(
                                              mediaMode: 'audio',
                                              compact: true),
                                        ),
                                      ),
                                    ),
                                  Expanded(
                                    child: Stack(
                                      children: [
                                        NestedScrollView(
                                          controller: _watchScrollController,
                                          // The stage stays put; only chat scrolls.
                                          physics:
                                              const NeverScrollableScrollPhysics(),
                                          headerSliverBuilder: (context, _) => [
                                            SliverToBoxAdapter(
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.fromLTRB(
                                                        12, 12, 12, 4),
                                                child: hideChromeForChat
                                                    ? voiceTypingRow(rs)
                                                    : VoiceStageView(
                                                        roster: rs.roster,
                                                        activeMics: activeMics,
                                                        pendingRequests:
                                                            pendingRequests,
                                                        mutedMics: mutedMics,
                                                        speaking: rs.speaking,
                                                        maxSlots: maxSlots,
                                                        hostId: rs.hostId,
                                                        coHostId: rs.coHostId,
                                                        myUserId: myId,
                                                        myMicRequested:
                                                            myMicRequested,
                                                        onApprove:
                                                            rs.approveMic,
                                                        onDeny: rs.denyMic,
                                                        onOpenListeners:
                                                            _openListeners,
                                                        onAskToSpeak:
                                                            handleMicTap,
                                                        onSettings: () =>
                                                            openHostSettings(
                                                                rs),
                                                      ),
                                              ),
                                            ),
                                          ],
                                          body: Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                                12, 4, 12, 12),
                                            child: ChatOverlay(
                                              newestCard: privacyCard,
                                              compact: _peopleOpen,
                                              poll: rs.poll,
                                              onVotePoll: rs.votePoll,
                                              messages: rs.messages,
                                              typingUserIds: rs.typingUserIds,
                                              onTyping: rs.sendTyping,
                                              onReact: rs.reactToMessage,
                                              onSend: (text, mentionedUserIds,
                                                      {replyTo}) =>
                                                  rs.sendMessage(text,
                                                      mentionedUserIds:
                                                          mentionedUserIds,
                                                      replyTo: replyTo),
                                              myUserId: myId,
                                              primaryColor: roomPrimary,
                                              textColor: roomText,
                                              roster: rs.roster,
                                              myMicOn: myMicOn,
                                              myMicRequested: myMicRequested,
                                              onMicTap: handleMicTap,
                                              onPoll: () {
                                                if (rs.isHost) {
                                                  showPollCreatorBottomSheet(
                                                      context,
                                                      onCreate: rs.createPoll);
                                                } else if (rs.poll['active'] ==
                                                    true) {
                                                  showPollBottomSheet(context,
                                                      poll: rs.poll,
                                                      myUserId: myId ?? '',
                                                      isHost: rs.isHost,
                                                      roster: rs.roster,
                                                      onVote: rs.votePoll,
                                                      onReset: rs.resetPoll);
                                                }
                                              },
                                              onGift: () => showGiftBottomSheet(
                                                  context,
                                                  toUserId: room['hostId']
                                                          as String? ??
                                                      '',
                                                  roomId: widget.roomId,
                                                  recipients:
                                                      _giftRecipients()),
                                              onShare: _shareRoom,
                                              onInvite: _openInvite,
                                              onGiftFor: (taggedUserId) =>
                                                  showGiftBottomSheet(context,
                                                      toUserId:
                                                          taggedUserId ?? '',
                                                      roomId: widget.roomId,
                                                      recipients:
                                                          _giftRecipients(),
                                                      requirePick: true),
                                              isHost: rs.isHost,
                                              onSkip: rs.isHost
                                                  ? rs.queueSkip
                                                  : null,
                                              onVoteSkip: rs.isHost
                                                  ? null
                                                  : rs.voteSkip,
                                              skipVoteCount:
                                                  (rs.skipVote['count']
                                                          as int?) ??
                                                      0,
                                              skipVoteRequired:
                                                  (rs.skipVote['required']
                                                          as int?) ??
                                                      1,
                                              onFocusChanged: _setChatFocused,
                                              pickEndsAt: rs.pickVoteEndsAt,
                                              pickWaiting: rs.pickWaiting,
                                              onViewOncePhoto:
                                                  _shareViewOncePhoto,
                                              onOpenViewOnce: _openRoomViewOnce,
                                              onViewOnceSeen: _showViewOnceSeen,
                                              likedUrls: _likedUrls,
                                              onToggleLike: _toggleLike,
                                            ),
                                          ),
                                        ),
                                        if (_playerCollapsed &&
                                            !hideChromeForChat)
                                          Positioned(
                                            top: 8,
                                            right: 12,
                                            child: GlassCircleButton(
                                              onTap: _scrollWatchHeaderToTop,
                                              child: const Icon(
                                                  Icons
                                                      .keyboard_arrow_down_rounded,
                                                  color: Colors.white,
                                                  size: 20),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ]),
                              )
                            else if (!isWatch)
                              // Chat now gets its own dedicated, un-obscured space
                              // below the stage — same "chat owns the rest of the
                              // screen" treatment Watch Party's ChatOverlay already
                              // gets — instead of floating on top of (and covering
                              // part of) the game board/voice stage in a Stack.
                              Expanded(
                                child: Column(
                                  children: [
                                    Flexible(
                                      flex: 4,
                                      child: SingleChildScrollView(
                                        child: Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                              12, 12, 12, 12),
                                          // Voice's speaker/listener grid fills the width like the
                                          // mockup — only the square/aspect-locked content (game board,
                                          // live video, fallback icon) gets centered.
                                          child: room['roomType'] == 'live' &&
                                                  _live != null
                                              ? Center(
                                                  child: LiveVideoView(
                                                      controller: _live!,
                                                      isHost: rs.isHost))
                                              : Center(
                                                  child: AspectRatio(
                                                    aspectRatio: 16 / 9,
                                                    child: GlassPanel(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              16),
                                                      child: const Center(
                                                        child: Text('🎙️',
                                                            style: TextStyle(
                                                                fontSize: 48)),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 6,
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                            12, 0, 12, 12),
                                        child: ChatOverlay(
                                          newestCard: privacyCard,
                                          compact: _peopleOpen,
                                          poll: rs.poll,
                                          onVotePoll: rs.votePoll,
                                          messages: rs.messages,
                                          typingUserIds: rs.typingUserIds,
                                          onTyping: rs.sendTyping,
                                          onReact: rs.reactToMessage,
                                          onSend: (text, mentionedUserIds,
                                                  {replyTo}) =>
                                              rs.sendMessage(text,
                                                  mentionedUserIds:
                                                      mentionedUserIds,
                                                  replyTo: replyTo),
                                          myUserId: myId,
                                          primaryColor: roomPrimary,
                                          textColor: roomText,
                                          roster: rs.roster,
                                          myMicOn: myMicOn,
                                          myMicRequested: myMicRequested,
                                          onMicTap: handleMicTap,
                                          onPoll: () {
                                            if (rs.isHost) {
                                              showPollCreatorBottomSheet(
                                                  context,
                                                  onCreate: rs.createPoll);
                                            } else if (rs.poll['active'] ==
                                                true) {
                                              showPollBottomSheet(context,
                                                  poll: rs.poll,
                                                  myUserId: myId ?? '',
                                                  isHost: rs.isHost,
                                                  roster: rs.roster,
                                                  onVote: rs.votePoll,
                                                  onReset: rs.resetPoll);
                                            }
                                          },
                                          onGift: () => showGiftBottomSheet(
                                              context,
                                              toUserId:
                                                  room['hostId'] as String? ??
                                                      '',
                                              roomId: widget.roomId,
                                              recipients: _giftRecipients()),
                                          onShare: _shareRoom,
                                          onInvite: _openInvite,
                                          onGiftFor: (taggedUserId) =>
                                              showGiftBottomSheet(context,
                                                  toUserId: taggedUserId ?? '',
                                                  roomId: widget.roomId,
                                                  recipients: _giftRecipients(),
                                                  requirePick: true),
                                          isHost: rs.isHost,
                                          onSkip:
                                              rs.isHost ? rs.queueSkip : null,
                                          onVoteSkip:
                                              rs.isHost ? null : rs.voteSkip,
                                          skipVoteCount:
                                              (rs.skipVote['count'] as int?) ??
                                                  0,
                                          skipVoteRequired:
                                              (rs.skipVote['required']
                                                      as int?) ??
                                                  1,
                                          onFocusChanged: _setChatFocused,
                                          pickEndsAt: rs.pickVoteEndsAt,
                                          pickWaiting: rs.pickWaiting,
                                          onViewOncePhoto: _shareViewOncePhoto,
                                          onOpenViewOnce: _openRoomViewOnce,
                                          onViewOnceSeen: _showViewOnceSeen,
                                          likedUrls: _likedUrls,
                                          onToggleLike: _toggleLike,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            // The player — ALWAYS at this same position in the tree whenever
                            // there's something to play, regardless of room type. Switching
                            // room types (watch -> voice -> game, via Room Settings) used to
                            // dispose and recreate this widget every time, because it used
                            // to live at a different nesting depth per room-type branch —
                            // that silently killed the live YoutubePlayerController/
                            // VideoPlayerController and restarted the video, which is what
                            // "song desyncs on room-type switch" actually was. Keeping it in
                            // one fixed spot, sized differently (big for watch, compact bar
                            // otherwise) instead of being conditionally nested, lets Flutter
                            // recognize it as the same widget across a type change instead
                            // of tearing it down.
                            if (isWatch)
                              // Video is pinned right under the app bar; scrolling
                              // the chat below it up scrolls the header under it
                              // (boosted banner + participants + poll) away — NestedScrollView links the two
                              // scrollables so the header only moves once chat's
                              // own message list is already at its own top/bottom
                              // edge, instead of fighting it for the drag. The
                              // down-arrow (see _playerCollapsed) and a fresh video
                              // starting (see _lastSeenPlayerVideoUrl above) both
                              // snap it back open.
                              Expanded(
                                child: Column(
                                  children: [
                                    // Pinned above the scrolling area, NOT inside the
                                    // collapsing header: opening the keyboard (or new
                                    // messages arriving) scrolled the header to keep
                                    // the chat field visible, which pushed the video
                                    // up off-screen mid-chat. Only the banner,
                                    // participants and poll below still collapse.
                                    // Slides up under the top bar when hidden (the
                                    // player stays playing behind the clip).
                                    ClipRect(
                                      child: AnimatedAlign(
                                        duration:
                                            const Duration(milliseconds: 300),
                                        curve: Curves.easeOutCubic,
                                        alignment: Alignment.bottomCenter,
                                        heightFactor: _videoHidden ? 0 : 1,
                                        child: Padding(
                                          key: _playerAreaKey,
                                          padding: EdgeInsets.zero,
                                          child: playerWithSuggestions(),
                                        ),
                                      ),
                                    ),
                                    // The half-circle ▾ hanging from the top bar.
                                    AnimatedSize(
                                      duration:
                                          const Duration(milliseconds: 240),
                                      curve: Curves.easeOutCubic,
                                      child: _videoHidden
                                          ? Center(
                                              child: Semantics(
                                                button: true,
                                                label: 'Show video',
                                                excludeSemantics: true,
                                                child: GestureDetector(
                                                  onTap: () => setState(() =>
                                                      _videoHidden = false),
                                                  child: Container(
                                                    width: 44,
                                                    height: 22,
                                                    decoration:
                                                        const BoxDecoration(
                                                      color: Colors.black,
                                                      borderRadius:
                                                          BorderRadius.vertical(
                                                              bottom: Radius
                                                                  .circular(
                                                                      22)),
                                                      border: Border(
                                                        left: BorderSide(
                                                            color: Color(
                                                                0x14FFFFFF)),
                                                        right: BorderSide(
                                                            color: Color(
                                                                0x14FFFFFF)),
                                                        bottom: BorderSide(
                                                            color: Color(
                                                                0x14FFFFFF)),
                                                      ),
                                                    ),
                                                    alignment:
                                                        Alignment.topCenter,
                                                    child: const InIcon(
                                                        InIcons.down,
                                                        size: 17,
                                                        color: Colors.white),
                                                  ),
                                                ),
                                              ),
                                            )
                                          : const SizedBox(
                                              width: double.infinity,
                                              height: 0),
                                    ),
                                    Expanded(
                                      child: Stack(
                                        children: [
                                          NestedScrollView(
                                            controller: _watchScrollController,
                                            headerSliverBuilder: (context, _) =>
                                                [
                                              SliverToBoxAdapter(
                                                child: Column(
                                                  children: [
                                                    if (isBoosted)
                                                      boostedBanner(),
                                                    if (rs.poll['active'] ==
                                                        true)
                                                      pollBanner(),
                                                  ],
                                                ),
                                              ),
                                            ],
                                            body: Padding(
                                              padding:
                                                  const EdgeInsets.fromLTRB(
                                                      12, 4, 12, 12),
                                              child: ChatOverlay(
                                                newestCard: privacyCard,
                                                compact: _peopleOpen,
                                                poll: rs.poll,
                                                onVotePoll: rs.votePoll,
                                                messages: rs.messages,
                                                typingUserIds: rs.typingUserIds,
                                                onTyping: rs.sendTyping,
                                                onReact: rs.reactToMessage,
                                                onSend: (text, mentionedUserIds,
                                                        {replyTo}) =>
                                                    rs.sendMessage(text,
                                                        mentionedUserIds:
                                                            mentionedUserIds,
                                                        replyTo: replyTo),
                                                myUserId: myId,
                                                primaryColor: roomPrimary,
                                                textColor: roomText,
                                                roster: rs.roster,
                                                myMicOn: myMicOn,
                                                myMicRequested: myMicRequested,
                                                onMicTap: handleMicTap,
                                                onPoll: () {
                                                  if (rs.isHost) {
                                                    showPollCreatorBottomSheet(
                                                        context,
                                                        onCreate:
                                                            rs.createPoll);
                                                  } else if (rs
                                                          .poll['active'] ==
                                                      true) {
                                                    showPollBottomSheet(context,
                                                        poll: rs.poll,
                                                        myUserId: myId ?? '',
                                                        isHost: rs.isHost,
                                                        roster: rs.roster,
                                                        onVote: rs.votePoll,
                                                        onReset: rs.resetPoll);
                                                  }
                                                },
                                                onGift: () =>
                                                    showGiftBottomSheet(context,
                                                        toUserId: room['hostId']
                                                                as String? ??
                                                            '',
                                                        roomId: widget.roomId,
                                                        recipients:
                                                            _giftRecipients()),
                                                onShare: _shareRoom,
                                                onInvite: _openInvite,
                                                onGiftFor: (taggedUserId) =>
                                                    showGiftBottomSheet(context,
                                                        toUserId:
                                                            taggedUserId ?? '',
                                                        roomId: widget.roomId,
                                                        recipients:
                                                            _giftRecipients(),
                                                        requirePick: true),
                                                isHost: rs.isHost,
                                                onSkip: rs.isHost
                                                    ? rs.queueSkip
                                                    : null,
                                                onVoteSkip: rs.isHost
                                                    ? null
                                                    : rs.voteSkip,
                                                skipVoteCount:
                                                    (rs.skipVote['count']
                                                            as int?) ??
                                                        0,
                                                skipVoteRequired:
                                                    (rs.skipVote['required']
                                                            as int?) ??
                                                        1,
                                                onFocusChanged: _setChatFocused,
                                                pickEndsAt: rs.pickVoteEndsAt,
                                                pickWaiting: rs.pickWaiting,
                                                onViewOncePhoto:
                                                    _shareViewOncePhoto,
                                                onOpenViewOnce:
                                                    _openRoomViewOnce,
                                                onViewOnceSeen:
                                                    _showViewOnceSeen,
                                                likedUrls: _likedUrls,
                                                onToggleLike: _toggleLike,
                                              ),
                                            ),
                                          ),
                                          if (_playerCollapsed)
                                            Positioned(
                                              top: 8,
                                              right: 12,
                                              child: GlassCircleButton(
                                                onTap: _scrollWatchHeaderToTop,
                                                child: const Icon(
                                                    Icons
                                                        .keyboard_arrow_down_rounded,
                                                    color: Colors.white,
                                                    size: 20),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            else if (currentItem != null && !isGame && !isVoice)
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(12, 12, 12, 0),
                                // Compact bar for every non-watch type (voice, game, live) —
                                // this used to only check isVoice, so a game room with a
                                // queued track rendered the full-size player stacked below
                                // the GameBoardView instead of a small audio bar.
                                child:
                                    player(mediaMode: 'audio', compact: true),
                              ),
                            // Skipped for isWatch — that case already renders these
                            // same widgets (via the shared boostedBanner/pollBanner
                            // closures above) inside the collapsing header instead.
                            if (isBoosted && !isWatch && !isGame)
                              boostedBanner(),
                            // Not in voice rooms either: the voice stage already shows
                            // every speaker and its LISTENING section everyone else, so
                            // this strip just repeated the same faces under the chat.
                            if (!isWatch && !isVoice && !isGame)
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(12, 12, 12, 8),
                                child: ParticipantAvatarRow(
                                    roster: rs.roster,
                                    onOpenRoster: _openRoster),
                              ),
                            if (rs.poll['active'] == true && !isWatch)
                              pollBanner(),
                            // Everything below this point renders strictly AFTER the player in
                            // the tree — restructuring it can't affect the player's identity
                            // across a room-type switch, since that's governed by what
                            // precedes it (see the big comment above the player block), which
                            // is untouched here.
                            // Only the suggestions-grid case still needs this —
                            // plain isWatch now has chat built into the collapsing
                            // header above instead (see the NestedScrollView).
                          ],
                        ),
                      ),
                    ),
                  ),
                ));
          },
        ));
  }

  @override
  void dispose() {
    _autoplayFeed?.dispose();
    _people.dispose();
    _dmSocket?.off('dm:message', _onRoomDm);
    WidgetsBinding.instance.removeObserver(this);
    RoomPrefs.instance.removeListener(_onPrefs);
    RoomPrefs.instance.talking.removeListener(_onPrefs);
    RoomPrefs.instance.talking.value = false;
    _extras?.removeListener(_onExtras);
    _extras?.dispose();
    VolumeKeys.setEnabled(false);
    _watchScrollController.dispose();
    _rs?.removeListener(_onRoomStateChanged);
    // Leaving this screen either way (minimize or real leave) — clear this
    // before ActiveRoomHolder.leave() below so persistent_room_audio.dart's
    // "should I take over" check never briefly reads stale-true state.
    ActiveRoomHolder.isRoomScreenVisible.value = false;
    // A plain pop (back button, gesture, switching tabs) is a minimize —
    // ActiveRoomHolder keeps the connection/controllers alive so the room
    // is still there (still playing, still in chat) if the user comes
    // back, same as any other music/video app. Only _leaveRoom() actually
    // tears this down; see its call to ActiveRoomHolder.leave().
    if (_didLeaveRoom) {
      ActiveRoomHolder.leave();
    }
    PipService.setAutoPipEnabled(false);
    super.dispose();
  }

  Future<void> _cancelPk(LiveExtrasController extras) async {
    final id = extras.pendingInvite?['id'];
    try {
      await ApiClient.post('/live/pk/$id/cancel');
    } catch (_) {
      // Lapses by itself after a minute anyway.
    }
    extras.pendingInvite = null;
    extras.load();
  }

  /// Guest: "Ask to speak?" with Raise hand / Not now; once asked, shows
  /// your place in line and lets you lower your hand.
  void _showRaiseHand(RoomSocketController rs, {int place = 0}) {
    final host = rs.roster.where((r) => r.userId == rs.hostId).firstOrNull;
    final hostName = host?.name.split(' ').first ?? 'The host';
    final asked = place > 0;
    String ordinal(int n) => n == 1
        ? '1st'
        : n == 2
            ? '2nd'
            : n == 3
                ? '3rd'
                : '${n}th';
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.black,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                  color: const Color(0xFF000000),
                  borderRadius: BorderRadius.circular(20)),
              child: const Center(
                  child: InIcon(InIcons.mic, size: 28, color: AppColors.lilac)),
            ),
            const SizedBox(height: 14),
            Text(asked ? 'Your hand is up' : 'Ask to speak?',
                style:
                    const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(
                asked
                    ? 'You’re ${ordinal(place)} in line. You’ll join a mic seat when $hostName allows it.'
                    : '$hostName will get your request. You’ll join a mic seat when they allow it.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textDim, fontSize: 14)),
            const SizedBox(height: 18),
            if (!asked)
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(sheet).pop();
                  rs.requestMic();
                },
                style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50)),
                icon: const Text('✋', style: TextStyle(fontSize: 18)),
                label: const Text('Raise hand'),
              )
            else
              OutlinedButton(
                onPressed: () {
                  Navigator.of(sheet).pop();
                  rs.cancelMicRequest();
                },
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(50)),
                child: const Text('Lower hand'),
              ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: () => Navigator.of(sheet).pop(),
              child: Text(asked ? 'Keep waiting' : 'Not now'),
            ),
          ]),
        ),
      ),
    );
  }

  /// Guest settings → Report this room (reported against the host).
  void _reportRoom(Map<String, dynamic> room) {
    final hostId = _rs?.hostId ?? room['hostId'] as String?;
    if (hostId == null) return;
    showReportReasonSheet(
      context,
      userName: 'this room',
      onSubmit: (reason) async {
        try {
          await ApiClient.post('/social/report/$hostId', body: {
            'reason': 'Room ${room['id']} (${room['title']}): $reason'
          });
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(insyncSnackBar(
                content: Text('Thanks — we’ll review this room')));
          }
        } on ApiException catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(insyncSnackBar(content: Text(e.message)));
          }
        }
      },
    );
  }

  /// A big gift plays over the whole room for a couple of seconds.
  void _showBigGift(Map<String, dynamic> g) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 2600),
          onEnd: () => entry.remove(),
          builder: (_, t, __) {
            final scale = t < 0.25 ? 0.4 + 2.4 * t : 1.0 + 0.08 * (t - 0.25);
            final opacity =
                t < 0.8 ? 1.0 : (1 - (t - 0.8) / 0.2).clamp(0.0, 1.0);
            return Opacity(
              opacity: opacity,
              child: Container(
                color: Colors.black.withValues(alpha: 0.35 * opacity),
                alignment: Alignment.center,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Transform.scale(
                    scale: scale,
                    child: Text('${g['emoji'] ?? '🎁'}',
                        style: const TextStyle(
                            fontSize: 120, decoration: TextDecoration.none)),
                  ),
                  const SizedBox(height: 16),
                  Text(
                      '${g['fromName'] ?? 'Someone'} sent ${g['name'] ?? 'a gift'}${((g['quantity'] as num?) ?? 1) > 1 ? ' ×${g['quantity']}' : ''}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          decoration: TextDecoration.none,
                          shadows: [Shadow(blurRadius: 12)])),
                ]),
              ),
            );
          },
        ),
      ),
    );
    overlay.insert(entry);
  }

  /// From Room settings: confirm, then close the room for everyone.
  Future<void> _confirmEndRoom() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('End room for everyone?'),
        content: const Text(
            'Everyone is taken out of the room and it closes. This can’t be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(d).pop(false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.of(d).pop(true),
              child: const Text('End room',
                  style: TextStyle(color: AppColors.pink))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _rs?.endRoom();
    _didLeaveRoom = true;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (mounted) Navigator.of(context).pop();
  }

  // --- People in the room: tap for the profile card, long press for the
  // host's options, Message opens the chat sheet over the room.

  RosterEntry? _inRoom(String userId) =>
      _rs?.roster.where((r) => r.userId == userId).firstOrNull;

  bool _isOnStage(String userId) =>
      (_rs?.call['activeMics'] as List? ?? []).contains(userId);

  void _openPerson(String userId) {
    final rs = _rs;
    final person = _inRoom(userId);
    if (rs == null) return;
    if (person == null) {
      openProfile(context, userId);
      return;
    }
    final isVoice = _room?['roomType'] == 'voice';
    showRoomPersonCard(
      context,
      person: person,
      isMe: userId == rs.myUserId,
      status: _isOnStage(userId)
          ? 'On mic'
          : (isVoice ? 'Listening' : 'In the room'),
      onMessage: () => _openDm(userId, person.name, person.avatarUrl),
    );
  }

  Future<void> _openPersonActions(String userId, Rect anchor) async {
    final rs = _rs;
    final person = _inRoom(userId);
    if (rs == null || person == null) return;
    final type = _room?['roomType'] as String?;
    final muted = (rs.call['mutedMics'] as List? ?? []).contains(userId);
    final players = ((rs.game?['players'] as List?) ?? []).cast<Map>();
    final actions = personActions(
      iAmHost: rs.isHost,
      iAmCoHost: rs.isCoHost,
      iOwnRoom: rs.myUserId != null && rs.myUserId == _room?['hostId'],
      isSelf: userId == rs.myUserId,
      targetIsHost: userId == rs.hostId,
      targetIsCoHost: userId == rs.coHostId,
      voice: type == 'voice',
      onStage: _isOnStage(userId),
      muted: muted,
      canInvitePlay: type == 'game' &&
          rs.isHost &&
          !players.any((p) => p['userId'] == userId),
    );
    if (actions.isEmpty) return;
    final action = await showPersonActionsPopup(context,
        person: person, anchor: anchor, actions: actions);
    if (action == null || !mounted) return;
    switch (action) {
      case PersonAction.inviteToSpeak:
        rs.inviteMic(userId);
      case PersonAction.invitePlay:
        rs.gameInvite(userId);
      case PersonAction.mute:
        rs.forceMuteMic(userId);
      case PersonAction.unmute:
        rs.forceUnmuteMic(userId);
      case PersonAction.makeCoHost:
        rs.setCoHost(userId);
      case PersonAction.removeCoHost:
        rs.setCoHost(null);
      case PersonAction.moveToListeners:
        rs.removeMic(userId);
      case PersonAction.remove:
        if (await confirmPersonAction(context, action, person.name)) {
          rs.kick(userId);
        }
      case PersonAction.ban:
        if (await confirmPersonAction(context, action, person.name)) {
          try {
            await ApiClient.post('/moderation/bans/$userId');
          } catch (_) {
            if (mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(insyncSnackBar(content: Text('Action failed')));
            }
          }
        }
    }
  }

  void _openListeners() {
    final rs = _rs;
    if (rs == null) return;
    List<String> mics() =>
        (rs.call['activeMics'] as List? ?? []).cast<String>();
    showListenersSheet(
      context,
      changes: rs,
      listeners: () {
        final seats = voiceSeatOrder(
                inRoom: rs.roster.map((r) => r.userId),
                hostId: rs.hostId,
                coHostId: rs.coHostId,
                activeMics: mics())
            .toSet();
        return rs.roster.where((r) => !seats.contains(r.userId)).toList();
      },
      pending: () => (rs.call['pendingRequests'] as List? ?? []).cast<String>(),
      canModerate: () => rs.canApproveMics,
      myUserId: rs.myUserId,
      onInvite: rs.inviteMic,
      onAllow: rs.approveMic,
    );
  }

  ({String userId, String name, String? avatarUrl, int count})? _dmBubble;
  String? _dmOpenFor;
  io.Socket? _dmSocket;

  Future<void> _openDm(String userId, String name, String? avatarUrl) async {
    _dmOpenFor = userId;
    await showRoomDmSheet(context,
        userId: userId,
        name: name,
        avatarUrl: avatarUrl,
        roomTitle: _room?['title'] as String? ?? 'the room');
    _dmOpenFor = null;
  }

  Future<void> _onRoomDm(dynamic data) async {
    if (!mounted || data is! Map) return;
    final from = data['senderId'] as String?;
    final me = context.read<AuthProvider>().user?.id;
    if (from == null || from == me || from == _dmOpenFor) return;
    final held = _dmBubble;
    if (held != null && held.userId == from) {
      setState(() => _dmBubble = (
            userId: from,
            name: held.name,
            avatarUrl: held.avatarUrl,
            count: held.count + 1
          ));
      return;
    }
    var name = _inRoom(from)?.name;
    var avatarUrl = _inRoom(from)?.avatarUrl;
    if (name == null) {
      try {
        final p = await ApiClient.get('/creators/$from/profile') as Map;
        name = p['name'] as String?;
        avatarUrl = p['avatarUrl'] as String?;
      } catch (_) {
        return;
      }
    }
    if (!mounted) return;
    setState(() => _dmBubble = (
          userId: from,
          name: name ?? 'Someone',
          avatarUrl: avatarUrl,
          count: 1
        ));
  }

  Future<void> _leaveRoom() async {
    final rs = _rs;
    final others = rs == null || !rs.isHost
        ? const <RosterEntry>[]
        : rs.roster.where((r) => r.userId != rs.myUserId).toList();
    final coHostName = others
        .where((r) => r.userId == rs?.coHostId)
        .map((r) => r.name.split(' ').first)
        .firstOrNull;
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setDialog) => Dialog(
          backgroundColor: const Color(0xFF000000),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
              side: const BorderSide(color: AppColors.border)),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 18),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                    color: const Color(0xFF2A1013),
                    borderRadius: BorderRadius.circular(20)),
                child: const Center(
                    child: InIcon(InIcons.logout,
                        size: 28, color: Color(0xFFFF5266))),
              ),
              const SizedBox(height: 14),
              const Text('Leave this room?',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(
                  others.isEmpty
                      ? 'Everyone else stays. Just switching screens doesn’t need this — the room keeps going in the background.'
                      : '${coHostName ?? 'Someone here'} keeps the room going until you’re back.',
                  textAlign: TextAlign.center,
                  style:
                      const TextStyle(color: AppColors.textDim, fontSize: 14)),
              const SizedBox(height: 18),
              if (others.isNotEmpty) ...[
                OutlinedButton(
                  onPressed: () => Navigator.of(dialog).pop('end'),
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      foregroundColor: const Color(0xFFFF5266),
                      side: const BorderSide(color: Color(0xFFB81427))),
                  child: const Text('End room for everyone'),
                ),
              ],
              if (others.isNotEmpty) const SizedBox(height: 8),
              FilledButton(
                onPressed: () => Navigator.of(dialog).pop('leave'),
                style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    backgroundColor:
                        others.isEmpty ? AppColors.danger : AppColors.surface2,
                    foregroundColor: others.isEmpty
                        ? Colors.white
                        : const Color(0xFFFF5266)),
                child: const Text('Leave room'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => Navigator.of(dialog).pop('stay'),
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(50)),
                child: const Text('Stay'),
              ),
            ]),
          ),
        ),
      ),
    );
    if (result == null || result == 'stay' || !mounted) return;
    if (result == 'end') {
      rs?.endRoom();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!mounted) return;
    }
    _didLeaveRoom = true;
    final endedLive = rs != null && rs.isHost && _room?['roomType'] == 'live';
    if (endedLive) {
      Navigator.of(context).pushReplacement(MaterialPageRoute(
          builder: (_) => LiveEndedScreen(
                title: _room?['title'] as String? ?? 'Live',
                duration: DateTime.now().difference(
                    DateTime.tryParse('${_room?['createdAt'] ?? ''}')
                            ?.toLocal() ??
                        _openedAt),
                viewers: _liveSeen.length,
                peak: _livePeak,
              )));
      return;
    }
    Navigator.of(context).pop();
  }
}

class _LiveHostChip extends StatelessWidget {
  final String name;
  final String? avatarUrl;
  final bool isMe;
  final VoidCallback? onTap;
  const _LiveHostChip(
      {required this.name, this.avatarUrl, required this.isMe, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: isMe ? 'You are live' : '$name is live',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
          decoration: BoxDecoration(
              color: Colors.black38, borderRadius: BorderRadius.circular(999)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Avatar(src: avatarUrl, name: name, size: AvatarSize.sm, ring: true),
            const SizedBox(width: 8),
            Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 120),
                    child: Text(isMe ? 'You' : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700)),
                  ),
                  const LiveTag(),
                ]),
          ]),
        ),
      ),
    );
  }
}

class _LiveViewers extends StatelessWidget {
  final List<RosterEntry> viewers;
  final VoidCallback onTap;

  /// Everyone watching; [viewers] is only who's on the list.
  final int count;
  const _LiveViewers(
      {required this.viewers, required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final shown = viewers.take(3).toList();
    return Semantics(
      button: true,
      label: '${formatNumber(count)} watching',
      child: GestureDetector(
        onTap: onTap,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < shown.length; i++)
            Transform.translate(
              offset: Offset(-8.0 * i, 0),
              child: Avatar(
                  src: shown[i].avatarUrl,
                  name: shown[i].name,
                  size: AvatarSize.sm),
            ),
          Transform.translate(
            offset: Offset(-8.0 * shown.length + 4, 0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                  color: Colors.black38,
                  borderRadius: BorderRadius.circular(999)),
              child: Text(formatNumber(count),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700)),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Landscape watch: the last few messages, fading up over the video.
class _ChatOverVideo extends StatelessWidget {
  final List<Map<String, dynamic>> messages;
  const _ChatOverVideo({required this.messages});

  @override
  Widget build(BuildContext context) {
    final shown = messages
        .where((m) => m['system'] != true && '${m['text'] ?? ''}'.isNotEmpty)
        .toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.bottomLeft,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: ColoredBox(
            color: Colors.black.withValues(alpha: 0.4),
            child: ListView.builder(
              reverse: true,
              shrinkWrap: true,
              padding: const EdgeInsets.all(10),
              itemCount: shown.length,
              itemBuilder: (_, i) {
                final m = shown[shown.length - 1 - i];
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(
                          text: '${m['name'] ?? 'Someone'}  ',
                          style: const TextStyle(
                              color: AppColors.lilac,
                              fontWeight: FontWeight.w700)),
                      TextSpan(text: '${m['text']}'),
                    ]),
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Hides the phone's status and navigation bars while the video is full
/// screen, and brings them back when it isn't.
class _ImmersiveWhileShown extends StatefulWidget {
  final Widget child;
  const _ImmersiveWhileShown({required this.child});

  @override
  State<_ImmersiveWhileShown> createState() => _ImmersiveWhileShownState();
}

class _ImmersiveWhileShownState extends State<_ImmersiveWhileShown> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
        overlays: SystemUiOverlay.values);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
