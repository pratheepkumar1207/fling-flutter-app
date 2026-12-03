import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

/// The backend stores photos as base64 data URIs (no cloud storage
/// provider configured — see Photo/User model comments), not plain URLs, so
/// every image render needs to branch on that instead of just using a
/// network image widget.
class AppImage extends StatelessWidget {
  final String? source;
  final BoxFit fit;
  final Widget Function(BuildContext context)? placeholder;

  const AppImage(
      {super.key,
      required this.source,
      this.fit = BoxFit.cover,
      this.placeholder});

  /// The image itself, for reading its size (see PostMediaBox).
  static ImageProvider? providerFor(String? src) {
    if (src == null || src.isEmpty) return null;
    if (src.startsWith('data:image')) {
      final bytes = _decodeDataUri(src);
      return bytes == null ? null : MemoryImage(bytes);
    }
    return CachedNetworkImageProvider(src);
  }

  // Decoded data-URI pictures, reused (Dec 2026): decoding again on every
  // rebuild made a new image each time, so photos blinked whenever a screen
  // redrew (e.g. your photo in Chat when switching tabs). Same bytes ->
  // same MemoryImage -> Flutter's image cache hits, no blink.
  static final _decoded = <String, Uint8List>{};
  static int _decodedBytes = 0;
  // Up to ~40 MB of decoded photos; the oldest go first.
  static const _maxDecodedBytes = 40 * 1024 * 1024;

  static Uint8List? _decodeDataUri(String uri) {
    final hit = _decoded.remove(uri);
    if (hit != null) return _decoded[uri] = hit; // most recent last
    final bytes = _decodeFresh(uri);
    // One huge picture isn't kept at all.
    if (bytes != null && bytes.length <= _maxDecodedBytes ~/ 4) {
      _decoded[uri] = bytes;
      _decodedBytes += bytes.length;
      while (_decodedBytes > _maxDecodedBytes && _decoded.isNotEmpty) {
        final oldest = _decoded.keys.first;
        _decodedBytes -= _decoded.remove(oldest)!.length;
      }
    }
    return bytes;
  }

  static Uint8List? _decodeFresh(String uri) {
    final commaIndex = uri.indexOf(',');
    if (commaIndex == -1) return null;
    try {
      return base64Decode(uri.substring(commaIndex + 1));
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final src = source;
    if (src == null || src.isEmpty) {
      return placeholder?.call(context) ?? const SizedBox.shrink();
    }
    if (src.startsWith('data:image')) {
      final bytes = _decodeDataUri(src);
      if (bytes == null) {
        return placeholder?.call(context) ?? const SizedBox.shrink();
      }
      return Image.memory(bytes, fit: fit, gaplessPlayback: true);
    }
    return CachedNetworkImage(
      imageUrl: src,
      fit: fit,
      placeholder:
          placeholder != null ? (context, _) => placeholder!(context) : null,
      errorWidget: (context, _, __) =>
          placeholder?.call(context) ?? const SizedBox.shrink(),
    );
  }
}
