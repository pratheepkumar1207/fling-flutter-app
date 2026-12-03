import 'dart:convert';
import 'dart:io';

import '../theme/insync_icons.dart';
import 'package:video_player/video_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../core/api_client.dart';
import '../core/profile_nav.dart';
import '../models/post.dart';
import '../theme/app_colors.dart';
import 'avatar.dart';
import 'app_image.dart';
import 'report_user_sheet.dart';
import 'share_bottom_sheet.dart';
import 'post_composer_sheet.dart';
import 'insync_snack.dart';

// Transparent by default — a plain white outline icon sitting directly on
// the video with a soft shadow for legibility, no filled backdrop circle.
// Toggling "on" fills the icon and adds a glow instead of a background
// swap, so the button never looks like a flat colored chip.
class _ReelIconButton extends StatelessWidget {
  final InIconData icon;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;
  final String? label;
  final String semantics;

  const _ReelIconButton({
    required this.icon,
    this.active = false,
    this.activeColor = AppColors.primary,
    required this.onTap,
    this.label,
    required this.semantics,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semantics,
      child: GestureDetector(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              InIcon(
                icon,
                size: 28,
                strokeWidth: 2.1,
                filled: active,
                color: active ? activeColor : Colors.white,
                shadows: const [
                  Shadow(
                      color: Colors.black54,
                      blurRadius: 3,
                      offset: Offset(0, 1))
                ],
              ),
              if (label != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(label!,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          shadows: [
                            Shadow(color: Colors.black54, blurRadius: 3)
                          ])),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReelCard extends StatefulWidget {
  final Post post;
  final bool active;
  final ValueChanged<Post> onLike;
  final ValueChanged<Post> onOpenComments;
  final ValueChanged<Post> onSave;
  // Reels Blend: a tag over the reel, a pause from outside, and the
  // player once it's ready so the Blend can keep everyone in step.
  final Widget? badge;
  final bool paused;
  final ValueChanged<VideoPlayerController>? onPlayer;

  const _ReelCard(
      {super.key,
      required this.post,
      required this.active,
      required this.onLike,
      required this.onOpenComments,
      required this.onSave,
      this.badge,
      this.paused = false,
      this.onPlayer});

  @override
  State<_ReelCard> createState() => _ReelCardState();
}

class _ReelCardState extends State<_ReelCard>
    with SingleTickerProviderStateMixin {
  // Follow from the reel: the button says Following for a moment, then goes.
  bool _followTapped = false;
  bool _followGone = false;

  // Counts move as soon as you act: saved now vs. when the reel loaded,
  // and your own repost or share this session.
  late final bool _savedAtLoad = widget.post.savedByMe;
  int _repostBump = 0;
  int _shareBump = 0;

  void _share(Post post) {
    showShareBottomSheet(context,
        text: post.text, url: '${ApiClient.baseUrl}/p/${post.id}');
    if (_shareBump == 0) {
      setState(() => _shareBump = 1);
      ApiClient.post('/feed/${post.id}/share').catchError((_) => null);
    }
  }

  /// People followed from a reel this session: their other reels, and this
  /// one after scrolling away and back, don't offer Follow again.
  static final Set<String> _followedHere = {};
  bool _showFollow(Post post) =>
      !post.isOwn &&
      !post.followingAuthor &&
      !_followGone &&
      !_followedHere.contains(post.author.id);

  Widget _followButton(Post post) => Semantics(
        button: true,
        label: _followTapped ? 'Following' : 'Follow ${post.author.name}',
        child: GestureDetector(
          onTap: _followTapped
              ? null
              : () async {
                  setState(() => _followTapped = true);
                  try {
                    await ApiClient.post('/social/follow/${post.author.id}');
                    _followedHere.add(post.author.id);
                    Future.delayed(const Duration(milliseconds: 1500), () {
                      if (mounted) setState(() => _followGone = true);
                    });
                  } catch (_) {
                    if (mounted) setState(() => _followTapped = false);
                    _snack('Couldn\u2019t follow. Try again.');
                  }
                },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3),
            decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.white)),
            child: Text(_followTapped ? 'Following' : 'Follow',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700)),
          ),
        ),
      );

  // Nothing yet: just the icon, like Instagram.
  static String? _countOrNull(int n) => n <= 0 ? null : _count(n);

  static String _count(int n) => n >= 1000000
      ? '${(n / 1000000).toStringAsFixed(n < 10000000 ? 1 : 0)}M'
      : n >= 1000
          ? '${(n / 1000).toStringAsFixed(n < 10000 ? 1 : 0)}K'
          : '$n';

  void _snack(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(insyncSnackBar(content: Text(text)));

  // [done] can depend on the answer: some of these are on/off switches.
  Future<void> _act(Future<dynamic> Function() call, Object done) async {
    try {
      final r = await call();
      _snack(done is String Function(dynamic) ? done(r) : '$done');
    } catch (_) {
      _snack('Couldn\u2019t do that. Try again.');
    }
  }

  void _repost(Post post, {bool toStory = false}) =>
      showPostComposerSheet(context,
          onPosted: () {
            if (!toStory && mounted) setState(() => _repostBump = 1);
          },
          initialIsStory: toStory,
          repostOf: {
            'id': post.id,
            'text': post.text,
            'imageData': post.imageData,
            'author': {'id': post.author.id, 'name': post.author.name},
          });

  /// Holding a reel, or ⋯: quick actions on top, the rest as a list. The
  /// reel pauses while it's open.
  Future<void> _openMenu(Post post) async {
    final c = _controller;
    final wasPlaying = c?.value.isPlaying ?? false;
    c?.pause();
    Widget tile(InIconData icon, String label, VoidCallback onTap,
            {bool danger = false}) =>
        ListTile(
          leading: InIcon(icon,
              color: danger ? AppColors.danger : Colors.white, size: 21),
          title: Text(label,
              style: TextStyle(
                  color: danger ? AppColors.danger : Colors.white,
                  fontSize: 14.5)),
          onTap: () {
            Navigator.of(context).pop();
            onTap();
          },
        );
    Widget quick(InIconData icon, String label, VoidCallback onTap) =>
        Semantics(
          button: true,
          label: label,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              Navigator.of(context).pop();
              onTap();
            },
            child: SizedBox(
              width: 72,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white)),
                  alignment: Alignment.center,
                  child: InIcon(icon, color: Colors.white, size: 22),
                ),
                const SizedBox(height: 6),
                Text(label,
                    style: const TextStyle(color: Colors.white, fontSize: 12)),
              ]),
            ),
          ),
        );
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.black,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          side: BorderSide(color: Colors.white, width: 0.5),
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 6),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              quick(InIcons.bookmark, post.savedByMe ? 'Saved' : 'Save',
                  () => widget.onSave(post)),
              if (post.canShare) ...[
                quick(InIcons.repeat, 'Repost', () => _repost(post)),
                quick(
                    InIcons.plus, 'Story', () => _repost(post, toStory: true)),
              ],
              quick(InIcons.link, 'Link', () {
                Clipboard.setData(
                    ClipboardData(text: '${ApiClient.baseUrl}/p/${post.id}'));
                _snack('Link copied');
              }),
            ]),
            const SizedBox(height: 12),
            const Divider(height: 1, color: Colors.white24),
            if (post.isOwn) ...[
              tile(
                  InIcons.archive,
                  'Archive',
                  () => _act(
                      () => ApiClient.patch('/feed/${post.id}/options',
                          body: {'archived': true}),
                      'Archived')),
              tile(
                  InIcons.heart,
                  post.hideLikes ? 'Show like count' : 'Hide like count',
                  () => _act(
                      () => ApiClient.patch('/feed/${post.id}/options',
                          body: {'hideLikes': !post.hideLikes}),
                      post.hideLikes
                          ? 'Like count shown'
                          : 'Like count hidden')),
              tile(
                  InIcons.comment,
                  post.commentsDisabled
                      ? 'Turn on comments'
                      : 'Turn off comments',
                  () => _act(
                      () => ApiClient.patch('/feed/${post.id}/options',
                          body: {'commentsDisabled': !post.commentsDisabled}),
                      post.commentsDisabled ? 'Comments on' : 'Comments off')),
            ] else ...[
              tile(
                  InIcons.eyeoff,
                  'Not interested',
                  () => _act(
                      () => ApiClient.post('/feed/${post.id}/not-interested'),
                      (dynamic r) => r is Map && r['hidden'] == false
                          ? 'You\'ll see reels like this again'
                          : 'We\'ll show you fewer reels like this')),
              tile(
                  InIcons.mute,
                  'Mute ${post.author.name}',
                  () => _act(
                      () => ApiClient.post('/mute/${post.author.id}'),
                      (dynamic r) => r is Map && r['muted'] == false
                          ? 'Unmuted ${post.author.name}'
                          : 'Muted ${post.author.name}')),
              tile(InIcons.user, 'Go to ${post.author.name}',
                  () => openProfile(context, post.author.id)),
              tile(
                  InIcons.block,
                  'Report',
                  () => showReportContentSheet(context,
                      targetType: 'post',
                      targetId: post.id,
                      authorId: post.author.id,
                      authorName: post.author.name),
                  danger: true),
            ],
            const SizedBox(height: 6),
          ]),
        ),
      ),
    );
    if (mounted &&
        wasPlaying &&
        widget.active &&
        !widget.paused &&
        !_tapPaused) {
      _controller?.play();
    }
  }

  VideoPlayerController? _controller;
  // Sound stays as you left it from one reel to the next.
  static bool _soundOff = false;
  bool _tapPaused = false;

  // A Blend keeps everyone's players in step, so one person can't pause.
  bool get _canPause => widget.onPlayer == null;
  late final AnimationController _heart = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700));

  @override
  void initState() {
    super.initState();
    _load();
  }

  // Clips arrive as text; Android's player needs a real file.
  Future<void> _load() async {
    final data = widget.post.videoData;
    if (data == null) return;
    try {
      final VideoPlayerController c;
      if (data.startsWith('data:')) {
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/reel_${widget.post.id}.mp4');
        if (!await file.exists()) {
          await file.writeAsBytes(
              base64Decode(data.substring(data.indexOf(',') + 1)));
        }
        c = VideoPlayerController.file(file);
      } else {
        c = VideoPlayerController.networkUrl(Uri.parse(data));
      }
      await c.setLooping(true);
      await c.setVolume(_soundOff ? 0 : 1);
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _controller = c);
      if (widget.active) {
        if (!widget.paused) await c.play();
        widget.onPlayer?.call(c);
      }
    } catch (_) {
      // The cover or plain tile stays up; the next reel still works.
    }
  }

  // Only the reel on screen plays — swiping away pauses the one behind.
  @override
  void didUpdateWidget(covariant _ReelCard old) {
    super.didUpdateWidget(old);
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final play = widget.active && !widget.paused;
    if (play != (old.active && !old.paused)) play ? c.play() : c.pause();
    if (widget.active && !old.active) {
      _tapPaused = false;
      c.setVolume(_soundOff ? 0 : 1);
      widget.onPlayer?.call(c);
    }
  }

  void _togglePause() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    setState(() => _tapPaused = !_tapPaused);
    _tapPaused ? c.pause() : c.play();
  }

  String _clock(Duration d) =>
      '${d.inMinutes}:${d.inSeconds.remainder(60).toString().padLeft(2, '0')}';

  void _toggleMute() {
    setState(() {
      _soundOff = !_soundOff;
      _controller?.setVolume(_soundOff ? 0 : 1);
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    _heart.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final c = _controller;
    return Container(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Tap: pause. Hold: pause while held. Double-tap: like.
          GestureDetector(
            onTap: _canPause ? _togglePause : _toggleMute,
            onDoubleTap: () {
              if (!post.likedByMe) widget.onLike(post);
              _heart.forward(from: 0);
            },
            onLongPress: () => _openMenu(post),
            child: c != null && c.value.isInitialized
                ? FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                        width: c.value.size.width,
                        height: c.value.size.height,
                        child: VideoPlayer(c)),
                  )
                : widget.post.coverData != null
                    ? AppImage(source: widget.post.coverData, fit: BoxFit.cover)
                    : const Center(
                        child: InIcon(InIcons.film,
                            size: 48, color: Colors.white24)),
          ),
          Center(
            child: AnimatedBuilder(
              animation: _heart,
              builder: (context, _) {
                final t = _heart.value;
                if (t == 0 || t == 1) return const SizedBox.shrink();
                return Opacity(
                  opacity: t < 0.7 ? 1 : (1 - (t - 0.7) / 0.3).clamp(0, 1),
                  child: Transform.scale(
                    scale: t < 0.3 ? Curves.easeOutBack.transform(t / 0.3) : 1,
                    child: const InIcon(InIcons.heart,
                        filled: true, color: Colors.white, size: 100),
                  ),
                );
              },
            ),
          ),
          if (widget.badge != null)
            Positioned(top: 66, left: 12, child: widget.badge!),
          Positioned(
            top: 62,
            right: 6,
            child: IconButton(
              tooltip: _soundOff ? 'Turn sound on' : 'Turn sound off',
              onPressed: _toggleMute,
              icon: InIcon(_soundOff ? InIcons.mute : InIcons.speaker,
                  color: Colors.white, size: 20),
            ),
          ),
          // Right rail, Instagram order (Dec 2026): Like, Comment, Repost,
          // Share, Save, then ⋯ (the same menu as holding the reel).
          Positioned(
            right: 6,
            bottom: 74,
            child: SizedBox(
              width: 56,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ReelIconButton(
                    icon: InIcons.reelHeart,
                    active: post.likedByMe,
                    activeColor: const Color(0xFFFF3B55),
                    onTap: () => widget.onLike(post),
                    label: post.likesHidden ? null : _count(post.likesCount),
                    semantics: post.likedByMe ? 'Unlike' : 'Like',
                  ),
                  if (!post.commentsDisabled)
                    _ReelIconButton(
                      icon: InIcons.reelComment,
                      onTap: () => widget.onOpenComments(post),
                      label: _count(post.commentsCount),
                      semantics: 'Comments',
                    ),
                  if (post.canShare)
                    _ReelIconButton(
                      icon: InIcons.reelRepost,
                      onTap: () => _repost(post),
                      label: _countOrNull(post.repostsCount + _repostBump),
                      semantics: 'Repost',
                    ),
                  _ReelIconButton(
                    icon: InIcons.reelSend,
                    onTap: () => _share(post),
                    label: _countOrNull(post.sharesCount + _shareBump),
                    semantics: 'Share',
                  ),
                  _ReelIconButton(
                    icon: InIcons.reelSave,
                    active: post.savedByMe,
                    activeColor: Colors.white,
                    onTap: () => widget.onSave(post),
                    label: _countOrNull(post.savesCount -
                        (_savedAtLoad ? 1 : 0) +
                        (post.savedByMe ? 1 : 0)),
                    semantics: post.savedByMe ? 'Unsave' : 'Save',
                  ),
                  _ReelIconButton(
                    icon: InIcons.reelMore,
                    onTap: () => _openMenu(post),
                    semantics: 'More options',
                  ),
                ],
              ),
            ),
          ),
          // Author, caption, audio — bottom left.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              ignoring: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 40, 14, 10),
                decoration: const BoxDecoration(
                    gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Colors.black87])),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      onTap: () => openProfile(context, post.author.id),
                      child: Padding(
                        padding: const EdgeInsets.only(right: 60),
                        child: Row(children: [
                          Container(
                            padding: const EdgeInsets.all(1.5),
                            decoration: const BoxDecoration(
                                shape: BoxShape.circle, color: Colors.white),
                            child: Avatar(
                                src: post.author.avatarUrl,
                                name: post.author.name,
                                size: AvatarSize.sm),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(post.author.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.w700)),
                                        ),
                                        if (_showFollow(post)) ...[
                                          const SizedBox(width: 8),
                                          _followButton(post),
                                        ],
                                      ]),
                                  if (post.location != null)
                                    Text(post.location!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 11.5)),
                                ]),
                          ),
                        ]),
                      ),
                    ),
                    if (post.text != null && post.text!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8, right: 60),
                        child: Text(post.text!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white, height: 1.35)),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 7),
                      child: Row(children: [
                        const InIcon(InIcons.music,
                            color: Colors.white, size: 13),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text('${post.author.name} · Original audio',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 11.5)),
                        ),
                        const SizedBox(width: 10),
                        // Time played / length, at the end of the line.
                        if (c != null && c.value.isInitialized)
                          ValueListenableBuilder<VideoPlayerValue>(
                            valueListenable: c,
                            builder: (_, v, __) => Text(
                                '${_clock(v.position)} / ${_clock(v.duration)}',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: [
                                      FontFeature.tabularFigures()
                                    ])),
                          ),
                      ]),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_tapPaused)
            IgnorePointer(
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const InIcon(InIcons.play,
                      filled: true, color: Colors.white, size: 64),
                  if (c != null && c.value.isInitialized)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: ValueListenableBuilder<VideoPlayerValue>(
                        valueListenable: c,
                        builder: (_, v, __) => Text(
                            '${_clock(v.position)} / ${_clock(v.duration)}',
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600)),
                      ),
                    ),
                ]),
              ),
            ),
          // Thin progress line along the bottom edge.
          if (c != null && c.value.isInitialized)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: VideoProgressIndicator(
                c,
                allowScrubbing: _canPause,
                padding: EdgeInsets.zero,
                colors: const VideoProgressColors(
                    playedColor: AppColors.primary,
                    bufferedColor: Colors.white24,
                    backgroundColor: Colors.white12),
              ),
            ),
        ],
      ),
    );
  }
}

/// Vertical swipeable reel feed — Dart port of ReelsFeed.jsx. Fills
/// whatever space it's given (ReelsScreen gives it the whole screen).
class ReelsFeed extends StatefulWidget {
  final List<Post> reels;
  final ValueChanged<Post> onLike;
  final ValueChanged<Post> onOpenComments;
  final ValueChanged<Post> onSave;
  // Used by Reels Blend to move, lock, tag and pause the feed.
  final PageController? controller;
  final ValueChanged<int>? onPageChanged;
  final ScrollPhysics? physics;
  final Widget? Function(Post post)? badgeFor;
  final bool paused;
  final void Function(Post post, VideoPlayerController player)? onPlayer;
  final String emptyText;
  // Pages that aren't reels (boosted rooms), by their place in the feed.
  final Map<int, Widget> extraPages;

  const ReelsFeed(
      {super.key,
      required this.reels,
      required this.onLike,
      required this.onOpenComments,
      required this.onSave,
      this.controller,
      this.onPageChanged,
      this.physics,
      this.badgeFor,
      this.paused = false,
      this.onPlayer,
      this.extraPages = const {},
      this.emptyText = 'No reels yet — be the first to post one.'});

  @override
  State<ReelsFeed> createState() => _ReelsFeedState();
}

class _ReelsFeedState extends State<ReelsFeed> {
  int _page = 0;
  // How long the reel on screen has been watched; sent when it leaves,
  // for the Reels ranking.
  final _watch = Stopwatch()..start();

  // Reels with the extra pages slotted in.
  List<Object> _items = const [];
  List<Object> _build() {
    final out = <Object>[];
    var r = 0;
    while (r < widget.reels.length) {
      final extra = widget.extraPages[out.length];
      if (extra != null) {
        out.add(extra);
      } else {
        out.add(widget.reels[r++]);
      }
    }
    return out;
  }

  void _reportView(int index) {
    if (index >= _items.length || _items[index] is! Post) {
      _watch.reset();
      return;
    }
    final watchedMs = _watch.elapsedMilliseconds;
    _watch.reset();
    if (watchedMs < 300) return;
    ApiClient.post('/feed/${(_items[index] as Post).id}/view',
        body: {'watchedMs': watchedMs}).catchError((_) => null);
  }

  @override
  void dispose() {
    _reportView(_page);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.reels.isEmpty) {
      return Center(
          child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(widget.emptyText,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textFaint)),
      ));
    }
    _items = _build();
    return PageView.builder(
      controller: widget.controller,
      physics: widget.physics,
      scrollDirection: Axis.vertical,
      itemCount: _items.length,
      onPageChanged: (i) {
        _reportView(_page);
        setState(() => _page = i);
        widget.onPageChanged?.call(i);
      },
      itemBuilder: (context, i) {
        final item = _items[i];
        if (item is! Post) return item as Widget;
        final post = item;
        return _ReelCard(
            key: ValueKey(post.id),
            post: post,
            active: i == _page,
            onLike: widget.onLike,
            onOpenComments: widget.onOpenComments,
            onSave: widget.onSave,
            badge: widget.badgeFor?.call(post),
            paused: widget.paused,
            onPlayer: widget.onPlayer == null
                ? null
                : (c) => widget.onPlayer!(post, c));
      },
    );
  }
}

/// Reels, full screen — "Reels" top left, + to post one top right, swipe
/// up for the next. Likes/saves are handled by the caller (FeedScreen) so
/// the feed and reels stay in step.
class ReelsScreen extends StatefulWidget {
  final List<Post> reels;
  final Future<Post?> Function(Post post) onLike;
  final Future<Post?> Function(Post post) onSave;
  final ValueChanged<Post> onOpenComments;
  final VoidCallback onCreate;
  // The next page of the ranked Reels tab, or empty when there's no more.
  final Future<List<Post>> Function(int page)? loadPage;
  // False in the Reels tab, where there's nothing to go back to.
  final bool showBack;
  final Map<int, Widget> extraPages;

  const ReelsScreen(
      {super.key,
      required this.reels,
      required this.onLike,
      required this.onSave,
      required this.onOpenComments,
      required this.onCreate,
      this.loadPage,
      this.showBack = true,
      this.extraPages = const {}});

  @override
  State<ReelsScreen> createState() => _ReelsScreenState();
}

class _ReelsScreenState extends State<ReelsScreen> {
  late final List<Post> _reels = [...widget.reels];
  int _nextPage = 1;
  bool _loading = false;
  bool _done = false;

  Future<void> _maybeLoadMore(int index) async {
    final load = widget.loadPage;
    if (load == null || _loading || _done || index < _reels.length - 3) return;
    _loading = true;
    try {
      final more = await load(_nextPage);
      if (!mounted) return;
      final have = _reels.map((p) => p.id).toSet();
      setState(() {
        _nextPage++;
        _reels.addAll(more.where((p) => !have.contains(p.id)));
        _done = more.isEmpty;
      });
    } catch (_) {
      // Try again on the next swipe.
    } finally {
      _loading = false;
    }
  }

  Future<void> _replace(Future<Post?> Function(Post) action, Post post) async {
    final next = await action(post);
    if (next == null || !mounted) return;
    setState(() {
      final i = _reels.indexWhere((p) => p.id == post.id);
      if (i != -1) _reels[i] = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          ReelsFeed(
            reels: _reels,
            extraPages: widget.extraPages,
            onPageChanged: _maybeLoadMore,
            onLike: (p) => _replace(widget.onLike, p),
            onSave: (p) => _replace(widget.onSave, p),
            onOpenComments: widget.onOpenComments,
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  if (widget.showBack)
                    IconButton(
                      tooltip: 'Back',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const InIcon(InIcons.back, color: Colors.white),
                    )
                  else
                    const SizedBox(width: 12),
                  const Spacer(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
