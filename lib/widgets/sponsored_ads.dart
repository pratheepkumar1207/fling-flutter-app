import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../core/ads_service.dart';
import '../core/api_exception.dart';
import '../core/media_source.dart';
import '../screens/messages/message_thread_screen.dart';
import '../screens/wallet/vip_store_screen.dart';
import '../theme/app_colors.dart';
import '../theme/insync_icons.dart';
import 'app_image.dart';
import 'insync_snack.dart';
import 'instant_form_sheet.dart';

/// Ads from InSync Ads Manager inside the app: a post in Posts, a strip in
/// Popcorn, a row in Chats and a page between people's stories. Each one
/// says Sponsored, counts a view once it's really on screen, and has a ⋮
/// menu to hide it, see why it's shown, report it or go ad-free with VIP.

/// The link to open after a tap: the server's answer when it's safe,
/// otherwise the ad's own link or number. Null means nothing to open.
String? adTapUrl(InAd ad, AdClick click) {
  final u = click.url;
  if (u != null && (u.startsWith('https://') || u.startsWith('tel:'))) {
    return u;
  }
  if (ad.location == 'call' && ad.phone != null && ad.phone!.isNotEmpty) {
    return 'tel:${ad.phone!.replaceAll(RegExp(r'[^\d+]'), '')}';
  }
  final link = ad.linkUrl;
  if (link != null && link.startsWith('https://')) return link;
  return null;
}

/// What happens when someone taps the ad's button.
Future<void> openAd(BuildContext context, InAd ad, String placement) async {
  final formId = ad.formId;
  if (formId != null && formId.isNotEmpty) {
    AdsService.clicked(ad, placement);
    await showInstantForm(context, ad, placement);
    return;
  }
  final chat = ad.chatUserId;
  if (chat != null && chat.isNotEmpty) {
    AdsService.clicked(ad, placement);
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) =>
            MessageThreadScreen(userId: chat, name: ad.businessName)));
    return;
  }
  // Website, WhatsApp and call ads: the server answers with the link that
  // carries the click id (or WhatsApp ref code), so conversions match up.
  final click = await AdsService.clicked(ad, placement)
      .timeout(const Duration(seconds: 4), onTimeout: () => const AdClick());
  final url = adTapUrl(ad, click);
  if (url == null) {
    if (ad.whatsapp && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(insyncSnackBar(
          content: const Text('Couldn’t open WhatsApp. Try again.')));
    }
    return;
  }
  final uri = Uri.parse(url);
  final external = uri.scheme == 'tel' || uri.host == 'wa.me';
  await launchUrl(uri,
          mode: external
              ? LaunchMode.externalApplication
              : LaunchMode.inAppBrowserView)
      .catchError((_) => false);
}

/// Counts a view when at least half the ad has been on screen for a second.
class AdViewTracker extends StatefulWidget {
  final InAd ad;
  final String placement;
  final Widget child;
  const AdViewTracker(
      {super.key,
      required this.ad,
      required this.placement,
      required this.child});

  @override
  State<AdViewTracker> createState() => _AdViewTrackerState();
}

class _AdViewTrackerState extends State<AdViewTracker> {
  Timer? _timer;
  int _visibleTicks = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => _check());
  }

  void _check() {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return;
    final top = box.localToGlobal(Offset.zero).dy;
    final h = box.size.height;
    final screen = MediaQuery.sizeOf(context).height;
    final shown = (top + h).clamp(0.0, screen) - top.clamp(0.0, screen);
    final route = ModalRoute.of(context);
    final onTop = route == null || route.isCurrent;
    if (onTop && h > 0 && shown / h >= 0.5) {
      if (++_visibleTicks >= 2) {
        AdsService.viewed(widget.ad, widget.placement);
        _timer?.cancel();
      }
    } else {
      _visibleTicks = 0;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The business's logo, or its first letter.
class _AdLogo extends StatelessWidget {
  final InAd ad;
  final double size;
  const _AdLogo(this.ad, {this.size = 32});

  @override
  Widget build(BuildContext context) {
    final logo = ad.businessLogo;
    return Container(
      width: size,
      height: size,
      decoration:
          const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF1A1A1A)),
      clipBehavior: Clip.antiAlias,
      child: logo != null && logo.isNotEmpty
          ? AppImage(source: logo, fit: BoxFit.cover)
          : Center(
              child: Text(
                  ad.businessName.isEmpty
                      ? '?'
                      : ad.businessName[0].toUpperCase(),
                  style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: size * 0.42))),
    );
  }
}

class _NameLine extends StatelessWidget {
  final InAd ad;
  final double fontSize;
  const _NameLine(this.ad, {this.fontSize = 13});

  @override
  Widget build(BuildContext context) => Row(children: [
        Flexible(
          child: Text(ad.businessName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: fontSize)),
        ),
        if (ad.verified) ...[
          const SizedBox(width: 4),
          const InIcon(InIcons.verified, size: 13, color: AppColors.primary),
        ],
      ]);
}

/// Which video milestones a play position has reached: video_play once
/// started, quartiles by share watched, thruplay at 15 seconds or the end.
List<String> videoMilestones(Duration pos, Duration total) {
  if (total <= Duration.zero || pos <= Duration.zero) return const [];
  final f = pos.inMilliseconds / total.inMilliseconds;
  return [
    'video_play',
    if (f >= 0.25) 'video_25',
    if (f >= 0.5) 'video_50',
    if (f >= 0.75) 'video_75',
    // Looping videos rarely report the very last frame.
    if (f >= 0.97) 'video_100',
    if (f >= 0.97 || pos >= const Duration(seconds: 15)) 'thruplay',
  ];
}

/// Photo or muted video, filling its box. With a [placement], video plays
/// and quartiles are counted for the advertiser's report.
class AdMedia extends StatefulWidget {
  final InAd ad;
  final BoxFit fit;
  final bool showSoundButton;
  final String? placement;
  const AdMedia(
      {super.key,
      required this.ad,
      this.fit = BoxFit.cover,
      this.showSoundButton = true,
      this.placement});

  @override
  State<AdMedia> createState() => _AdMediaState();
}

class _AdMediaState extends State<AdMedia> {
  VideoPlayerController? _video;
  bool _muted = true;

  @override
  void initState() {
    super.initState();
    if (widget.ad.mediaType == 'video') _loadVideo();
  }

  Future<void> _loadVideo() async {
    final src = widget.ad.mediaUrl;
    if (src == null || src.isEmpty) return;
    try {
      final VideoPlayerController v;
      if (isRemoteMedia(src)) {
        v = VideoPlayerController.networkUrl(Uri.parse(src));
      } else {
        final file = await mediaToFile(src, 'ad_${widget.ad.id}.mp4');
        if (file == null) return;
        v = VideoPlayerController.file(file);
      }
      await v.initialize();
      await v.setLooping(true);
      await v.setVolume(0);
      if (!mounted) {
        v.dispose();
        return;
      }
      if (widget.placement != null) v.addListener(_track);
      v.play();
      setState(() => _video = v);
    } catch (_) {}
  }

  final Set<String> _sent = {};

  void _track() {
    final v = _video;
    final placement = widget.placement;
    if (v == null || placement == null || !v.value.isPlaying) return;
    for (final m in videoMilestones(v.value.position, v.value.duration)) {
      if (_sent.add(m)) AdsService.video(widget.ad, placement, m);
    }
  }

  @override
  void dispose() {
    _video?.removeListener(_track);
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.ad.mediaType != 'video') {
      return AppImage(source: widget.ad.mediaUrl, fit: widget.fit);
    }
    final v = _video;
    if (v == null) {
      return const ColoredBox(
          color: Color(0xFF111111),
          child: Center(
              child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white))));
    }
    return Stack(fit: StackFit.expand, children: [
      FittedBox(
        fit: widget.fit,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
            width: v.value.size.width,
            height: v.value.size.height,
            child: VideoPlayer(v)),
      ),
      if (widget.showSoundButton)
        Positioned(
          right: 10,
          bottom: 10,
          child: Semantics(
            button: true,
            label: _muted ? 'Turn sound on' : 'Turn sound off',
            child: GestureDetector(
              onTap: () {
                setState(() => _muted = !_muted);
                v.setVolume(_muted ? 0 : 1);
              },
              child: Container(
                padding: const EdgeInsets.all(7),
                decoration: const BoxDecoration(
                    color: Color(0xAA000000), shape: BoxShape.circle),
                child: InIcon(_muted ? InIcons.mute : InIcons.speaker,
                    size: 16, color: Colors.white),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// The red button under an ad.
class _CtaButton extends StatelessWidget {
  final InAd ad;
  final String placement;
  final bool compact;
  const _CtaButton(this.ad, this.placement, {this.compact = false});

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => openAd(context, ad, placement),
          child: Padding(
            padding: EdgeInsets.symmetric(
                horizontal: compact ? 12 : 14, vertical: compact ? 7 : 9),
            child: Text(ad.ctaLabel,
                style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: compact ? 12 : 13)),
          ),
        ),
      );
}

class _MoreButton extends StatelessWidget {
  final VoidCallback onTap;
  const _MoreButton(this.onTap);

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Ad options',
        visualDensity: VisualDensity.compact,
        onPressed: onTap,
        icon: const InIcon(InIcons.more, size: 18, color: Colors.white),
      );
}

const _hideReasons = [
  'Not relevant to me',
  'I see it too often',
  'It’s offensive',
  'It’s misleading',
];
const _reportReasons = [
  'Scam or fraud',
  'Adult content',
  'Misleading claim',
  'Hateful or violent',
  'Illegal product',
  'Something else',
];

Widget _sheetTitle(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Text(text,
          style: const TextStyle(
              color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
    );

Widget _sheetRow(String label, VoidCallback onTap,
        {InIconData? icon, String? sub}) =>
    ListTile(
      onTap: onTap,
      leading:
          icon == null ? null : InIcon(icon, size: 20, color: Colors.white),
      title: Text(label,
          style: const TextStyle(color: Colors.white, fontSize: 14.5)),
      subtitle: sub == null
          ? null
          : Text(sub,
              style: const TextStyle(color: Colors.white70, fontSize: 12)),
    );

Future<T?> _sheet<T>(BuildContext context, List<Widget> children) =>
    showModalBottomSheet<T>(
      context: context,
      backgroundColor: Colors.black,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          side: BorderSide(color: AppColors.primary, width: 1)),
      builder: (_) => SafeArea(
          child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(height: 8),
        Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
                color: Colors.white38, borderRadius: BorderRadius.circular(2))),
        ...children,
        const SizedBox(height: 8),
      ]))),
    );

/// The ⋮ menu. [onHidden] removes the ad from the screen.
Future<void> showAdMenu(BuildContext context, InAd ad, String placement,
    {required VoidCallback onHidden}) async {
  final pick = await _sheet<String>(context, [
    _sheetRow('Hide ad', () => Navigator.pop(context, 'hide'),
        icon: InIcons.eyeoff, sub: 'See fewer ads like this'),
    _sheetRow('Why am I seeing this ad?', () => Navigator.pop(context, 'why'),
        icon: InIcons.info),
    _sheetRow('Report ad', () => Navigator.pop(context, 'report'),
        icon: InIcons.shield),
    _sheetRow('Go ad-free with VIP', () => Navigator.pop(context, 'vip'),
        icon: InIcons.crown),
  ]);
  if (!context.mounted || pick == null) return;
  switch (pick) {
    case 'hide':
      final reason = await _sheet<String>(context, [
        _sheetTitle('Why hide this ad?'),
        for (final r in _hideReasons)
          _sheetRow(r, () => Navigator.pop(context, r)),
      ]);
      if (reason == null || !context.mounted) return;
      _hideWithUndo(context, ad, placement, reason, onHidden);
    case 'why':
      await _showWhy(context, ad);
    case 'report':
      final reason = await _sheet<String>(context, [
        _sheetTitle('What’s wrong with this ad?'),
        for (final r in _reportReasons)
          _sheetRow(r, () => Navigator.pop(context, r)),
      ]);
      if (reason == null || !context.mounted) return;
      AdsService.report(ad, placement, reason);
      onHidden();
      ScaffoldMessenger.of(context).showSnackBar(insyncSnackBar(
          content: const Text(
              'Thanks. We’ll check this ad, and you won’t see it again.')));
    case 'vip':
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const VipStoreScreen()));
  }
}

/// Hides now; the server only hears about it if Undo isn't tapped.
void _hideWithUndo(BuildContext context, InAd ad, String placement,
    String reason, VoidCallback onHidden) {
  var undone = false;
  AdsService.hiddenCampaigns.add(ad.campaignId);
  onHidden();
  final messenger = ScaffoldMessenger.of(context);
  messenger
      .showSnackBar(insyncSnackBar(
        content: const Text('Ad hidden. You’ll see fewer ads like this.'),
        action: SnackBarAction(
            label: 'Undo',
            textColor: Colors.white,
            onPressed: () {
              undone = true;
              AdsService.hiddenCampaigns.remove(ad.campaignId);
            }),
      ))
      .closed
      .then((_) {
    if (!undone) AdsService.hide(ad, placement, reason: reason);
  });
}

Future<void> _showWhy(BuildContext context, InAd ad) async {
  final why = await AdsService.why(ad);
  if (!context.mounted) return;
  final reasons = (why?['reasons'] as List?)?.cast<String>() ??
      const ['They want to reach adults on InSync'];
  await _sheet<void>(context, [
    _sheetTitle('Why you’re seeing this ad'),
    Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Text(
          '${why?['business'] ?? ad.businessName} wants to reach people like you:',
          style: const TextStyle(color: Colors.white70, fontSize: 13)),
    ),
    for (final r in reasons)
      ListTile(
        dense: true,
        leading:
            const InIcon(InIcons.check, size: 18, color: AppColors.primary),
        title: Text(r, style: const TextStyle(color: Colors.white)),
      ),
    Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Text(
          why?['note'] as String? ??
              'Businesses never see your name, chats, or profile.',
          style: const TextStyle(color: Colors.white60, fontSize: 12)),
    ),
  ]);
}

/// Fetches one ad for [placement] and builds it, or nothing.
class _OneAd extends StatefulWidget {
  final String placement;
  final Widget Function(BuildContext context, InAd ad, VoidCallback hide)
      builder;
  const _OneAd({required this.placement, required this.builder});

  @override
  State<_OneAd> createState() => _OneAdState();
}

class _OneAdState extends State<_OneAd> {
  InAd? _ad;
  bool _hidden = false;

  @override
  void initState() {
    super.initState();
    AdsService.fetch(widget.placement).then((b) {
      if (mounted && b.ads.isNotEmpty) setState(() => _ad = b.ads.first);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (ad == null || _hidden) return const SizedBox.shrink();
    return AdViewTracker(
      ad: ad,
      placement: widget.placement,
      child: widget.builder(context, ad, () => setState(() => _hidden = true)),
    );
  }
}

/// A sponsored post in the Posts feed.
class SponsoredPostCard extends StatefulWidget {
  final InAd ad;
  const SponsoredPostCard({super.key, required this.ad});

  @override
  State<SponsoredPostCard> createState() => _SponsoredPostCardState();
}

class _SponsoredPostCardState extends State<SponsoredPostCard> {
  bool _hidden = false;

  @override
  Widget build(BuildContext context) {
    if (_hidden) return const SizedBox.shrink();
    final ad = widget.ad;
    return AdViewTracker(
      ad: ad,
      placement: 'posts',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
        child: Container(
          decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white24)),
          clipBehavior: Clip.antiAlias,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 2, 8),
              child: Row(children: [
                _AdLogo(ad),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _NameLine(ad),
                        const Text('Sponsored',
                            style:
                                TextStyle(color: Colors.white70, fontSize: 11)),
                      ]),
                ),
                _MoreButton(() => showAdMenu(context, ad, 'posts',
                    onHidden: () => setState(() => _hidden = true))),
              ]),
            ),
            if (ad.primaryText.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: Text(ad.primaryText,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 14, height: 1.35)),
              ),
            GestureDetector(
              onTap: ad.hasAction ? () => openAd(context, ad, 'posts') : null,
              child: AspectRatio(
                  aspectRatio: 1, child: AdMedia(ad: ad, placement: 'posts')),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Row(children: [
                Expanded(
                  child: Text(ad.headline ?? ad.businessName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 14)),
                ),
                if (ad.hasAction) ...[
                  const SizedBox(width: 10),
                  _CtaButton(ad, 'posts'),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Loads ads for the Posts feed. [every] says how many posts go between
/// two ads.
class FeedAds {
  List<InAd> ads = const [];
  int every = 6;
  bool _loading = false;

  Future<void> load(VoidCallback onReady) async {
    if (_loading) return;
    _loading = true;
    final b = await AdsService.fetch('posts', count: 3);
    ads = b.ads;
    every = b.postsEvery;
    _loading = false;
    onReady();
  }

  /// The ad to show after post number [n] (1-based), if any.
  InAd? after(int n) {
    if (ads.isEmpty || every < 1 || n % every != 0) return null;
    final ad = ads[(n ~/ every - 1) % ads.length];
    return AdsService.hiddenCampaigns.contains(ad.campaignId) ? null : ad;
  }
}

/// A slim sponsored strip in Popcorn.
class SponsoredStrip extends StatelessWidget {
  const SponsoredStrip({super.key});

  @override
  Widget build(BuildContext context) => _OneAd(
        placement: 'popcorn',
        builder: (context, ad, hide) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Material(
            color: Colors.black,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: Colors.white24)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: ad.hasAction ? () => openAd(context, ad, 'popcorn') : null,
              child: Row(children: [
                SizedBox(
                    width: 92,
                    height: 92,
                    child: AdMedia(
                        ad: ad, showSoundButton: false, placement: 'popcorn')),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Expanded(child: _NameLine(ad, fontSize: 12.5)),
                            const Text(' · Sponsored',
                                style: TextStyle(
                                    color: Colors.white60, fontSize: 11)),
                          ]),
                          const SizedBox(height: 3),
                          Text(ad.headline ?? ad.primaryText,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5)),
                          if (ad.hasAction) ...[
                            const SizedBox(height: 6),
                            _CtaButton(ad, 'popcorn', compact: true),
                          ],
                        ]),
                  ),
                ),
                _MoreButton(
                    () => showAdMenu(context, ad, 'popcorn', onHidden: hide)),
              ]),
            ),
          ),
        ),
      );
}

/// One sponsored row in the Chats list.
class SponsoredChatRow extends StatelessWidget {
  const SponsoredChatRow({super.key});

  @override
  Widget build(BuildContext context) => _OneAd(
        placement: 'chats',
        builder: (context, ad, hide) => InkWell(
          onTap: ad.hasAction ? () => openAd(context, ad, 'chats') : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 9, 4, 9),
            child: Row(children: [
              ClipOval(
                  child: SizedBox(
                      width: 52,
                      height: 52,
                      child:
                          ad.businessLogo != null && ad.businessLogo!.isNotEmpty
                              ? AppImage(source: ad.businessLogo)
                              : AdMedia(
                                  ad: ad,
                                  showSoundButton: false,
                                  placement: 'chats'))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Flexible(child: _NameLine(ad, fontSize: 15)),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                              border: Border.all(color: Colors.white54),
                              borderRadius: BorderRadius.circular(4)),
                          child: const Text('Sponsored',
                              style: TextStyle(
                                  color: Colors.white70, fontSize: 9.5)),
                        ),
                      ]),
                      const SizedBox(height: 4),
                      Text(ad.headline ?? ad.primaryText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 13.5)),
                    ]),
              ),
              if (ad.hasAction) ...[
                const SizedBox(width: 6),
                _CtaButton(ad, 'chats', compact: true),
              ],
              _MoreButton(
                  () => showAdMenu(context, ad, 'chats', onHidden: hide)),
            ]),
          ),
        ),
      );
}

/// A full-screen ad between people's stories. The story viewer runs the
/// timer and passes its [progress]; tapping right or waiting moves on.
class StoryAdPage extends StatelessWidget {
  final InAd ad;
  final Animation<double> progress;
  final VoidCallback onClose;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onHidden;
  const StoryAdPage(
      {super.key,
      required this.ad,
      required this.progress,
      required this.onClose,
      required this.onPause,
      required this.onResume,
      required this.onHidden});

  @override
  Widget build(BuildContext context) {
    return AdViewTracker(
      ad: ad,
      placement: 'stories',
      child: Stack(fit: StackFit.expand, children: [
        AdMedia(ad: ad, fit: BoxFit.cover, placement: 'stories'),
        const DecoratedBox(
            decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
              Color(0x99000000),
              Color(0x00000000),
              Color(0x00000000),
              Color(0xCC000000)
            ],
                    stops: [
              0,
              0.2,
              0.6,
              1
            ]))),
        Positioned(
          top: 8,
          left: 10,
          right: 10,
          child: AnimatedBuilder(
            animation: progress,
            builder: (_, __) => ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                  value: progress.value,
                  minHeight: 2,
                  backgroundColor: Colors.white30,
                  color: Colors.white),
            ),
          ),
        ),
        Positioned(
          top: 18,
          left: 12,
          right: 4,
          child: Row(children: [
            _AdLogo(ad, size: 34),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _NameLine(ad, fontSize: 14),
                    const Text('Sponsored',
                        style: TextStyle(color: Colors.white70, fontSize: 11)),
                  ]),
            ),
            _MoreButton(() async {
              onPause();
              await showAdMenu(context, ad, 'stories', onHidden: onHidden);
              onResume();
            }),
            IconButton(
              tooltip: 'Close',
              onPressed: onClose,
              icon: const InIcon(InIcons.close, size: 20, color: Colors.white),
            ),
          ]),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 24,
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (ad.primaryText.isNotEmpty)
                  Text(ad.primaryText,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white, fontSize: 15, height: 1.35)),
                if (ad.hasAction) ...[
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 46,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12))),
                      onPressed: () {
                        onPause();
                        openAd(context, ad, 'stories');
                      },
                      child: Text(ad.ctaLabel,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 15)),
                    ),
                  ),
                ],
              ]),
        ),
      ]),
    );
  }
}

/// A business asked to answer its ad chats from your profile.
Future<void> showAdsLinkDialog(BuildContext context,
    {required String accountId, required String business}) async {
  final accept = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Colors.black,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppColors.primary)),
      title: Text('Answer $business’s ad chats?',
          style: const TextStyle(color: Colors.white, fontSize: 17)),
      content: const Text(
          'People who tap “Send message” on their ads will chat with you here. '
          'Only accept if you work for this business. You can stop any time from InSync Ads Manager.',
          style: TextStyle(color: Colors.white70, height: 1.4)),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child:
                const Text('Decline', style: TextStyle(color: Colors.white))),
        FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Accept')),
      ],
    ),
  );
  if (accept == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final r = await AdsService.answerLink(accountId, accept);
    messenger.showSnackBar(insyncSnackBar(
        content: Text(r['linked'] == true
            ? 'Done. $business’s ad chats will come to you.'
            : 'Declined.')));
  } catch (e) {
    messenger.showSnackBar(insyncSnackBar(
        content: Text(
            e is ApiException ? e.message : 'Couldn’t answer. Try again.')));
  }
}
