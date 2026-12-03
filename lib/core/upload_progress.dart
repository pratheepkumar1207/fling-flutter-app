import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api_client.dart';
import 'api_exception.dart';

enum UploadStatus { uploading, done, failed }

/// One post on its way up, for the bar at the top of the app.
class UploadState {
  final String label; // "Posting your reel"
  final String? thumbPath; // a local photo or the video's cover
  final bool isVideo;
  final double progress; // 0..1
  final UploadStatus status;
  final String? error;
  const UploadState(
      {required this.label,
      this.thumbPath,
      this.isVideo = false,
      this.progress = 0,
      this.status = UploadStatus.uploading,
      this.error});

  UploadState copyWith(
          {double? progress, UploadStatus? status, String? error}) =>
      UploadState(
          label: label,
          thumbPath: thumbPath,
          isVideo: isVideo,
          progress: progress ?? this.progress,
          status: status ?? this.status,
          error: error);
}

/// Posting like Instagram (Dec 2026): Share returns you to the app straight
/// away and the upload carries on in the background, its progress shown at
/// the top of the app. One upload at a time.
class UploadProgress {
  UploadProgress._();
  static final current = ValueNotifier<UploadState?>(null);
  static Future<void> Function()? _retry;
  static Timer? _hide;

  static bool get busy => current.value?.status == UploadStatus.uploading;

  /// Sends [body] to [path] with the bar showing; [onDone] runs after the
  /// server accepts it.
  static Future<void> start({
    required String path,
    required Map<String, dynamic> body,
    required String label,
    String? thumbPath,
    bool isVideo = false,
    VoidCallback? onDone,
  }) async {
    Future<void> run() async {
      _hide?.cancel();
      current.value = UploadState(
          label: label, thumbPath: thumbPath, isVideo: isVideo, progress: 0);
      try {
        await postWithProgress(path, body, (p) {
          final s = current.value;
          if (s != null && s.status == UploadStatus.uploading) {
            current.value = s.copyWith(progress: p);
          }
        });
        current.value =
            current.value?.copyWith(progress: 1, status: UploadStatus.done);
        onDone?.call();
        _hide = Timer(const Duration(seconds: 3), dismiss);
      } catch (e) {
        current.value = current.value?.copyWith(
            status: UploadStatus.failed,
            error: e is ApiException ? e.message : 'Couldn’t post');
      }
    }

    _retry = run;
    await run();
  }

  static Future<void> retry() async => _retry?.call();

  static void dismiss() {
    _hide?.cancel();
    current.value = null;
  }

  /// Tests send through package:http (so a MockClient can answer); the
  /// app writes to the socket itself so the number follows the real upload.
  @visibleForTesting
  static bool useHttpPackage = false;

  /// POST with JSON, reporting how much of the body has gone (0..0.97);
  /// the last bit is the server saving it.
  static Future<dynamic> postWithProgress(String path,
      Map<String, dynamic> body, void Function(double) onProgress) async {
    final bytes = utf8.encode(jsonEncode(body));
    final uri = Uri.parse('${ApiClient.baseUrl}$path');
    final token = ApiClient.tokenGetter?.call();
    const chunk = 32 * 1024;
    int status;
    String text;
    try {
      if (useHttpPackage) {
        final req = http.Request('POST', uri)
          ..headers['Content-Type'] = 'application/json'
          ..bodyBytes = bytes;
        if (token != null && token.isNotEmpty) {
          req.headers['Authorization'] = 'Bearer $token';
        }
        onProgress(0.5);
        final res = await http.Client().send(req);
        status = res.statusCode;
        text = await res.stream.bytesToString();
      } else {
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 20);
        try {
          final req = await client.postUrl(uri);
          req.headers
            ..contentType = ContentType.json
            ..set('X-Device-Name', ApiClient.deviceName);
          if (token != null && token.isNotEmpty) {
            req.headers.set('Authorization', 'Bearer $token');
          }
          req.contentLength = bytes.length;
          // flush() waits until the socket has taken the chunk, so the
          // number is what has really left the phone.
          for (var i = 0; i < bytes.length; i += chunk) {
            final end = i + chunk < bytes.length ? i + chunk : bytes.length;
            req.add(bytes.sublist(i, end));
            await req.flush();
            onProgress(0.97 * end / bytes.length);
          }
          final res = await req.close().timeout(ApiClient.sendTimeout);
          status = res.statusCode;
          text = await res.transform(utf8.decoder).join();
        } finally {
          client.close();
        }
      }
    } on TimeoutException {
      throw ApiException(
          'This is taking too long. Check your connection and try again.',
          status: 0);
    } on SocketException {
      throw ApiException('No internet connection.', status: 0);
    } on HttpException {
      throw ApiException('No internet connection.', status: 0);
    } on http.ClientException {
      throw ApiException('No internet connection.', status: 0);
    }
    dynamic data;
    try {
      data = text.isEmpty ? null : jsonDecode(text);
    } catch (_) {}
    if (status == 401) ApiClient.onUnauthorized?.call();
    if (status < 200 || status >= 300) {
      throw ApiException(
          data is Map ? (data['error'] ?? 'Couldn’t post') : 'Couldn’t post',
          status: status);
    }
    return data;
  }
}
