
import '../theme/insync_icons.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:provider/provider.dart';
import '../core/api_client.dart';
import '../core/api_exception.dart';
import '../core/auth_provider.dart';
import '../core/format.dart';
import '../core/media_source.dart';
import '../screens/create/create_flow.dart';
import '../theme/app_colors.dart';
import 'app_image.dart';
import 'avatar.dart';
import 'story_bar.dart';
import 'report_user_sheet.dart';
import 'story_stickers.dart';
import 'insync_snack.dart';
import 'sponsored_ads.dart';
import '../core/ads_service.dart';

/// Full-screen tap-through story viewer — Dart port of StoryViewer.jsx.
/// Auto-advances through the current user's items on a timer, tap left/
/// right thirds of the screen to go back/forward, swipe left/right (via
/// PageView) to move between people.
class StoryViewerScreen extends StatefulWidget {
  final List<StoryEntry> groups;
  final int startGroupIndex;

  /// Called with each story as it comes on screen.
  final ValueChanged<StoryItem>? onItemShown;

  const StoryViewerScreen(
      {super.key,
      required this.groups,
      required this.startGroupIndex,
      this.onItemShown});

  @override
  State<StoryViewerScreen> createState() => _StoryViewerScreenState();
}

class _StoryViewerScreenState extends State<StoryViewerScreen>
    with SingleTickerProviderStateMixin {
  late int _groupIndex;
  int _itemIndex = 0;
  late AnimationController _controller;
  final _replyController = TextEditingController();
  final _replyFocus = FocusNode();
  bool _replying = false;
  bool _sending = false;

  // Ads between people's stories: one after every [_adEvery] people.
  List<InAd> _ads = [];
  int _adEvery = 4;
  int _peopleSeen = 0;
  InAd? _adShowing;

  static const _defaultDuration = Duration(seconds: 5);
  static const _mediaDuration = Duration(seconds: 8);

  StoryEntry get _group => widget.groups[_groupIndex];
  StoryItem get _item => _group.items[_itemIndex];

  @override
  void initState() {
    super.initState();
    _groupIndex = widget.startGroupIndex;
    _controller = AnimationController(vsync: this);
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) _goNext();
    });
    _replyFocus.addListener(() {
      if (!_replyFocus.hasFocus && _replying) _stopReplying();
    });
    _startTimer();
    AdsService.fetch('stories', count: 3).then((b) {
      if (!mounted) return;
      _ads = [...b.ads];
      _adEvery = b.storiesEvery;
    });
  }

  void _startTimer() {
    if (_adShowing != null) {
      _controller
        ..duration = const Duration(seconds: 6)
        ..forward(from: 0);
      return;
    }
    widget.onItemShown?.call(_item);
    final duration = (_item.mediaType == 'voice' || _item.mediaType == 'reel')
        ? _mediaDuration
        : _defaultDuration;
    _controller
      ..duration = duration
      ..forward(from: 0);
  }

  void _goNext() {
    if (_adShowing != null) {
      setState(() => _adShowing = null);
      _startTimer();
      return;
    }
    if (_itemIndex < _group.items.length - 1) {
      setState(() => _itemIndex++);
      _startTimer();
    } else if (_groupIndex < widget.groups.length - 1) {
      _peopleSeen++;
      _ads.removeWhere(
          (a) => AdsService.hiddenCampaigns.contains(a.campaignId));
      setState(() {
        _groupIndex++;
        _itemIndex = 0;
        if (_ads.isNotEmpty && _adEvery > 0 && _peopleSeen % _adEvery == 0) {
          _adShowing = _ads.removeAt(0);
        }
      });
      _startTimer();
    } else {
      Navigator.of(context).pop();
    }
  }

  void _goPrev() {
    if (_adShowing != null) setState(() => _adShowing = null);
    if (_itemIndex > 0) {
      setState(() => _itemIndex--);
      _startTimer();
    } else if (_groupIndex > 0) {
      setState(() {
        _groupIndex--;
        _itemIndex = widget.groups[_groupIndex].items.length - 1;
      });
      _startTimer();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _replyController.dispose();
    _replyFocus.dispose();
    super.dispose();
  }

  void _startReplying() {
    _controller.stop();
    setState(() => _replying = true);
    _replyFocus.requestFocus();
  }

  void _stopReplying() {
    setState(() => _replying = false);
    _replyFocus.unfocus();
    _controller.forward();
  }

  // Replies and emoji reactions land in the author's Messages as "Replied
  // to your story: …" (POST /feed/:id/story-reply — same DM rules apply).
  Future<void> _sendReply(String text) async {
    if (text.trim().isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await ApiClient.post('/feed/${_item.id}/story-reply',
          body: {'text': text.trim()});
      if (!mounted) return;
      _replyController.clear();
      ScaffoldMessenger.of(context).showSnackBar(insyncSnackBar(
          content: Text(
              text.trim().runes.length <= 2 ? 'Reaction sent' : 'Reply sent')));
      if (_replying) _stopReplying();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(insyncSnackBar(
            content:
                Text(e is ApiException ? e.message : 'Failed to send reply')));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ad = _adShowing;
    if (ad != null) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: GestureDetector(
            onTapUp: (details) {
              final width = MediaQuery.of(context).size.width;
              if (details.localPosition.dx < width * 0.3) {
                _goPrev();
              } else {
                _goNext();
              }
            },
            child: StoryAdPage(
              key: ValueKey('story-ad-${ad.id}'),
              ad: ad,
              progress: _controller,
              onClose: () => Navigator.of(context).pop(),
              onPause: _controller.stop,
              onResume: () {
                if (mounted && _adShowing != null) _controller.forward();
              },
              onHidden: _goNext,
            ),
          ),
        ),
      );
    }
    final group = _group;
    final item = _item;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: GestureDetector(
          onTapUp: (details) {
            if (_replying) return;
            final width = MediaQuery.of(context).size.width;
            if (details.localPosition.dx < width * 0.3) {
              _goPrev();
            } else {
              _goNext();
            }
          },
          child: Stack(
            children: [
              Positioned.fill(
                child: item.mediaType == 'image' || item.mediaType == 'reel'
                    ? StoryFrame(
                        child: Stack(fit: StackFit.expand, children: [
                          _buildMedia(item),
                          if (item.stickers.isNotEmpty) _stickers(item, group),
                        ]),
                      )
                    : _buildMedia(item),
              ),
              Positioned(
                top: 8,
                left: 8,
                right: 8,
                child: Row(
                  children: List.generate(group.items.length, (i) {
                    return Expanded(
                      child: Container(
                        height: 2,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                            color: Colors.black,
                            borderRadius: BorderRadius.circular(2)),
                        child: AnimatedBuilder(
                          animation: _controller,
                          builder: (context, _) {
                            final fraction = i < _itemIndex
                                ? 1.0
                                : (i == _itemIndex ? _controller.value : 0.0);
                            return FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: fraction,
                              child: Container(
                                  decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(2))),
                            );
                          },
                        ),
                      ),
                    );
                  }),
                ),
              ),
              Positioned(
                top: 20,
                left: 12,
                right: 12,
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: item.closeFriends
                            ? Border.all(color: AppColors.success, width: 2)
                            : null,
                      ),
                      child: Avatar(
                          src: group.avatarUrl,
                          name: group.name,
                          size: AvatarSize.sm),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(group.name ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13)),
                          Row(children: [
                            Text(formatRelativeTime(item.createdAt),
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 11)),
                            if (item.closeFriends) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                    color: AppColors.success,
                                    borderRadius: BorderRadius.circular(999)),
                                child: const Text('Close friends',
                                    style: TextStyle(
                                        color: Color(0xFF06210F),
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700)),
                              ),
                            ],
                          ]),
                        ],
                      ),
                    ),
                    if (group.userId != context.watch<AuthProvider>().user?.id)
                      IconButton(
                          tooltip: 'Report this story',
                          onPressed: () {
                            _controller.stop();
                            showReportContentSheet(context,
                                targetType: 'post',
                                targetId: item.id,
                                authorId: group.userId,
                                authorName: group.name ?? 'this person');
                          },
                          icon:
                              const InIcon(InIcons.more, color: Colors.white)),
                    IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const InIcon(InIcons.close, color: Colors.white)),
                  ],
                ),
              ),
              if (group.userId != context.watch<AuthProvider>().user?.id)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 22 + MediaQuery.of(context).viewInsets.bottom,
                  child: _replyBar(),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stickers(StoryItem item, StoryEntry group) => StoryStickerLayer(
        key: ValueKey(item.id),
        storyId: item.id,
        stickers: item.stickers,
        isAuthor: group.userId == context.read<AuthProvider>().user?.id,
        onPause: () => _controller.stop(),
        onResume: () => _controller.forward(),
        onAddYours: (prompt, chainId) {
          _controller.stop();
          openCreateFlow(context,
                  mode: CreateMode.story,
                  addYoursPrompt: prompt,
                  addYoursChainId: chainId)
              .then((_) {
            if (mounted) _controller.forward();
          });
        },
      );

  static const _reactions = ['😂', '😮', '😍', '🔥', '👏', '😢'];

  Widget _replyBar() {
    final bar = Row(
      children: [
        Expanded(
          child: Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                  color: Colors.white, width: 1.5),
            ),
            alignment: Alignment.centerLeft,
            child: TextField(
              controller: _replyController,
              focusNode: _replyFocus,
              onTap: _startReplying,
              onSubmitted: _sendReply,
              textInputAction: TextInputAction.send,
              style: const TextStyle(color: Colors.white, fontSize: 12.5),
              decoration: InputDecoration(
                border: InputBorder.none,
                isDense: true,
                hintText: 'Reply to ${_group.name ?? 'them'}…',
                hintStyle:
                    const TextStyle(color: Colors.white, fontSize: 12.5),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        GestureDetector(
          onTap: () => _sendReply('❤️'),
          child: const InIcon(InIcons.heart, color: Colors.white, size: 24),
        ),
        const SizedBox(width: 10),
        GestureDetector(
          onTap: () => _sendReply(_replyController.text),
          child: _sending
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white))
              : const InIcon(InIcons.send, color: Colors.white, size: 22),
        ),
      ],
    );
    // Quick emoji reactions above the reply box — one tap sends.
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (final e in _reactions)
                Semantics(
                  button: true,
                  label: 'React $e',
                  child: GestureDetector(
                    onTap: () => _sendReply(e),
                    child: Text(e, style: const TextStyle(fontSize: 26)),
                  ),
                ),
            ],
          ),
        ),
        bar,
      ],
    );
  }

  Widget _buildMedia(StoryItem item) {
    if (item.mediaType == 'image' && item.imageData != null) {
      return AppImage(source: item.imageData, fit: BoxFit.cover);
    }
    if (item.mediaType == 'reel' && item.videoData != null) {
      return _StoryVideo(
        key: ValueKey(item.id),
        id: item.id,
        data: item.videoData!,
        // The bar runs for as long as the clip does.
        onReady: (length) {
          if (!mounted || length <= Duration.zero) return;
          _controller
            ..duration = length
            ..forward(from: 0);
        },
      );
    }
    if (item.mediaType == 'voice') {
      return Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('🎵', style: TextStyle(fontSize: 64)),
            if (item.text != null) ...[
              const SizedBox(height: 16),
              Text(item.text!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w600)),
            ],
          ],
        ),
      );
    }
    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 32),
      decoration: const BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: AppGradients.brand)),
      child: Text(item.text ?? '',
          textAlign: TextAlign.center,
          style: const TextStyle(
              color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
    );
  }
}

/// Plays a story's clip. It arrives as text, so it's written to a file first.
class _StoryVideo extends StatefulWidget {
  final String id;
  final String data;
  final ValueChanged<Duration> onReady;
  const _StoryVideo(
      {super.key, required this.id, required this.data, required this.onReady});

  @override
  State<_StoryVideo> createState() => _StoryVideoState();
}

class _StoryVideoState extends State<_StoryVideo> {
  VideoPlayerController? _video;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final VideoPlayerController v;
      if (isRemoteMedia(widget.data)) {
        v = VideoPlayerController.networkUrl(Uri.parse(widget.data));
      } else {
        final file = await mediaToFile(widget.data, 'story_${widget.id}.mp4');
        if (file == null) return;
        v = VideoPlayerController.file(file);
      }
      await v.initialize();
      if (!mounted) {
        await v.dispose();
        return;
      }
      await v.play();
      if (!mounted) {
        await v.dispose();
        return;
      }
      setState(() => _video = v);
      widget.onReady(v.value.duration);
    } catch (_) {
      // The story's bar keeps running and moves on to the next one.
    }
  }

  @override
  void dispose() {
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = _video;
    if (v == null) {
      return const Center(
          child: CircularProgressIndicator(color: Colors.white));
    }
    return FittedBox(
      fit: BoxFit.cover,
      child: SizedBox(
        width: v.value.size.width,
        height: v.value.size.height,
        child: VideoPlayer(v),
      ),
    );
  }
}
