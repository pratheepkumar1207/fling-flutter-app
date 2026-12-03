import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api_client.dart';
import '../../theme/app_colors.dart';
import '../../theme/insync_icons.dart';
import '../../widgets/insync_snack.dart';
import '../../widgets/yt_lists.dart';

/// Your month on Popcorn (Dec 2026), Wrapped style: videos watched, time in
/// lobbies, your top 5 — as one card you can put on your story or share.
class PopcornRecapScreen extends StatefulWidget {
  const PopcornRecapScreen({super.key});

  @override
  State<PopcornRecapScreen> createState() => _PopcornRecapScreenState();
}

class _PopcornRecapScreenState extends State<PopcornRecapScreen> {
  final _cardKey = GlobalKey();
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  Map<String, dynamic>? _data;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final key = DateFormat('yyyy-MM').format(_month);
    try {
      final d = await ApiClient.get(
              '/song-history/recap?month=$key&tz=${DateTime.now().timeZoneOffset.inMinutes}')
          as Map<String, dynamic>;
      if (mounted) setState(() => _data = d);
    } catch (_) {
      if (mounted) setState(() => _data = null);
    }
    if (mounted) setState(() => _loading = false);
  }

  void _step(int by) {
    final next = DateTime(_month.year, _month.month + by);
    final now = DateTime.now();
    if (next.isAfter(DateTime(now.year, now.month))) return;
    setState(() => _month = next);
    _load();
  }

  Future<File?> _capture() async {
    final box =
        _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (box == null) return null;
    final image = await box.toImage(pixelRatio: 1080 / box.size.width);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (png == null) return null;
    final dir = await getTemporaryDirectory();
    final file = File(
        '${dir.path}/insync_recap_${DateTime.now().millisecondsSinceEpoch}.png');
    await file.writeAsBytes(png.buffer.asUint8List());
    return file;
  }

  Future<void> _toStory() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final file = await _capture();
      if (file == null) throw Exception('capture');
      final data =
          'data:image/png;base64,${base64Encode(await file.readAsBytes())}';
      await ApiClient.post('/feed', body: {
        'mediaType': 'image',
        'text': '',
        'isStory': true,
        'imageData': data,
      });
      messenger.showSnackBar(
          insyncSnackBar(content: const Text('Added to your story')));
    } catch (_) {
      messenger.showSnackBar(
          insyncSnackBar(content: const Text('Couldn’t post it. Try again.')));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      final file = await _capture();
      if (file != null) {
        await Share.shareXFiles([XFile(file.path)],
            text: 'My ${DateFormat.MMMM().format(_month)} on InSync');
      }
    } catch (_) {}
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isThisMonth = _month.year == now.year && _month.month == now.month;
    final d = _data;
    final empty = d == null ||
        ((d['videosWatched'] as num? ?? 0) == 0 &&
            (d['lobbyMinutes'] as num? ?? 0) == 0);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Your recap'),
      ),
      body: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(
              tooltip: 'Previous month',
              onPressed: () => _step(-1),
              icon: const InIcon(InIcons.back, color: Colors.white)),
          SizedBox(
            width: 150,
            child: Text(DateFormat.yMMMM().format(_month),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 15)),
          ),
          IconButton(
              tooltip: 'Next month',
              onPressed: isThisMonth ? null : () => _step(1),
              icon: Opacity(
                  opacity: isThisMonth ? 0.35 : 1,
                  child: Transform.flip(
                      flipX: true,
                      child: const InIcon(InIcons.back, color: Colors.white)))),
        ]),
        Expanded(
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(color: AppColors.primary))
              : empty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                            isThisMonth
                                ? 'Nothing yet this month — watch something in a lobby and your recap builds up here.'
                                : 'Nothing watched in ${DateFormat.MMMM().format(_month)}.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white)),
                      ),
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 380),
                          child: RepaintBoundary(
                            key: _cardKey,
                            child: RecapCard(data: d, month: _month),
                          ),
                        ),
                      ),
                    ),
        ),
        if (!_loading && !empty)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(46)),
                    onPressed: _busy ? null : _toStory,
                    icon: const InIcon(InIcons.plus,
                        size: 16, color: Colors.white),
                    label: const Text('Add to story'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white),
                        minimumSize: const Size.fromHeight(46)),
                    onPressed: _busy ? null : _share,
                    icon: const InIcon(InIcons.send,
                        size: 16, color: Colors.white),
                    label: const Text('Share'),
                  ),
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// The recap card itself (what goes on the story).
class RecapCard extends StatelessWidget {
  final Map<String, dynamic> data;
  final DateTime month;
  const RecapCard({super.key, required this.data, required this.month});

  static String _time(int minutes) {
    if (minutes < 60) return '${minutes}m';
    final h = minutes ~/ 60, m = minutes % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  @override
  Widget build(BuildContext context) {
    final top = ((data['topVideos'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    Widget stat(String value, String label) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              FittedBox(
                child: Text(value,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontWeight: FontWeight.w900)),
              ),
              const SizedBox(height: 2),
              Text(label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 11.5)),
            ]),
          ),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFE50914), Color(0xFF7A0B1C), Color(0xFF1A0206)]),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Image.asset('assets/icon/popcorn-tab.png', width: 30, height: 30),
          const SizedBox(width: 8),
          const Text('insync',
              style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                  letterSpacing: -0.3)),
        ]),
        const SizedBox(height: 14),
        Text('My ${DateFormat.MMMM().format(month)}\non Popcorn',
            style: const TextStyle(
                color: Colors.white,
                fontSize: 30,
                height: 1.05,
                fontWeight: FontWeight.w900)),
        const SizedBox(height: 16),
        Row(children: [
          stat('${data['videosWatched'] ?? 0}', 'videos\nwatched'),
          const SizedBox(width: 8),
          stat(_time((data['lobbyMinutes'] as num? ?? 0).toInt()),
              'in\nlobbies'),
          const SizedBox(width: 8),
          stat('${data['activeDays'] ?? 0}', 'days\non InSync'),
        ]),
        if (top.isNotEmpty) ...[
          const SizedBox(height: 18),
          const Text('MOST PLAYED',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          for (var i = 0; i < top.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                SizedBox(
                  width: 22,
                  child: Text('${i + 1}',
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 16)),
                ),
                ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: YtThumb(
                        src: top[i]['thumbnail'] as String?, width: 72)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${top[i]['title'] ?? 'Untitled'}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 13)),
                        Text(
                            '${top[i]['plays']} play${top[i]['plays'] == 1 ? '' : 's'}',
                            style: const TextStyle(
                                color: Colors.white, fontSize: 11.5)),
                      ]),
                ),
              ]),
            ),
        ],
        const SizedBox(height: 6),
        Text(
            '${data['lobbies'] ?? 0} lobb${data['lobbies'] == 1 ? 'y' : 'ies'} · ${data['differentVideos'] ?? 0} different videos',
            style: const TextStyle(color: Colors.white, fontSize: 12)),
      ]),
    );
  }
}

/// The banner at the top of the Popcorn tab that opens the recap.
class RecapBanner extends StatelessWidget {
  const RecapBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final month = DateFormat.MMMM().format(DateTime.now());
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: const BoxDecoration(
              gradient: LinearGradient(
                  colors: [Color(0xFFE50914), Color(0xFF5A0716)])),
          child: InkWell(
            onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const PopcornRecapScreen())),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                Image.asset('assets/icon/popcorn-tab.png',
                    width: 30, height: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Your $month recap',
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 15)),
                        const Text('Top videos and lobby time — share it',
                            style:
                                TextStyle(color: Colors.white, fontSize: 12)),
                      ]),
                ),
                Transform.flip(
                    flipX: true,
                    child: const InIcon(InIcons.back,
                        size: 18, color: Colors.white)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
