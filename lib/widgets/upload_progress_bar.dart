import 'dart:io';

import 'package:flutter/material.dart';

import '../core/upload_progress.dart';
import '../theme/app_colors.dart';
import '../theme/insync_icons.dart';

/// The bar at the top of the app while a post uploads, like Instagram's:
/// its picture, "Posting… 45%", a red line filling up; then "Posted", or
/// "Couldn't post" with Retry.
class UploadProgressBar extends StatelessWidget {
  /// On tabs without the app's top bar: start below the status bar.
  final bool padTop;
  const UploadProgressBar({super.key, this.padTop = false});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<UploadState?>(
      valueListenable: UploadProgress.current,
      builder: (context, s, _) => AnimatedSize(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        child: s == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: EdgeInsets.only(
                    top: padTop ? MediaQuery.paddingOf(context).top : 0),
                child: ColoredBox(color: Colors.black, child: _bar(s))),
      ),
    );
  }

  Widget _bar(UploadState s) {
    final pct = (s.progress * 100).clamp(0, 100).round();
    final failed = s.status == UploadStatus.failed;
    final done = s.status == UploadStatus.done;
    final title = failed
        ? 'Couldn’t post'
        : done
            ? 'Posted'
            : '${s.label}… $pct%';
    return Semantics(
      liveRegion: true,
      label: title,
      child: Container(
        color: Colors.black,
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 0),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox.square(
                dimension: 38,
                child: s.thumbPath != null && !s.isVideo
                    ? Image.file(File(s.thumbPath!), fit: BoxFit.cover)
                    : Container(
                        color: const Color(0xFF3A0A12),
                        alignment: Alignment.center,
                        child: InIcon(s.isVideo ? InIcons.reel : InIcons.image,
                            size: 18, color: Colors.white),
                      ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700)),
                    if (failed && s.error != null)
                      Text(s.error!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 11.5)),
                  ]),
            ),
            if (done)
              const Padding(
                padding: EdgeInsets.only(right: 8),
                child:
                    InIcon(InIcons.check, size: 20, color: AppColors.primary),
              ),
            if (failed) ...[
              TextButton(
                onPressed: UploadProgress.retry,
                child: const Text('Retry',
                    style: TextStyle(
                        color: AppColors.primary, fontWeight: FontWeight.w700)),
              ),
              IconButton(
                tooltip: 'Dismiss',
                onPressed: UploadProgress.dismiss,
                icon:
                    const InIcon(InIcons.close, size: 16, color: Colors.white),
              ),
            ],
          ]),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: failed ? s.progress : s.progress),
              duration: const Duration(milliseconds: 250),
              builder: (context, v, _) => LinearProgressIndicator(
                value: v,
                minHeight: 3,
                backgroundColor: Colors.white24,
                valueColor: AlwaysStoppedAnimation(
                    failed ? Colors.white : AppColors.primary),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
