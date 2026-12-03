import 'package:flutter_test/flutter_test.dart';
import 'package:insync/widgets/app_image.dart';

/// A photo stored as a data URI is decoded once and reused, so redrawing a
/// screen keeps the same image (no blink when switching Chat tabs).
void main() {
  test('Same data URI gives the same image every time', () {
    const png =
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
    final a = AppImage.providerFor(png);
    final b = AppImage.providerFor(png);
    expect(a, isNotNull);
    expect(a, equals(b));
  });
}
