import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Finds text the eye can't read: drawn in nearly the same colour as what's
/// directly behind it (white on white, black on black). Walks the render
/// tree after a screen is pumped.
///
/// The background is the nearest opaque fill above the text: a decorated
/// box, a coloured box, or Material. Images and gradients count as unknown
/// and are skipped (no false alarms over photos).
List<String> invisibleTexts(WidgetTester tester, {double minContrast = 1.6}) =>
    invisibleTextsIn(tester.binding, minContrast: minContrast);

List<String> invisibleTextsIn(Object binding, {double minContrast = 1.6}) {
  final found = <String>[];
  final root = WidgetsBinding.instance.rootElement?.renderObject;
  if (root == null) return found;

  void visit(RenderObject node) {
    if (node is RenderParagraph) {
      final raw = node.text.toPlainText().trim();
      // Icons are font glyphs: name them by code point and font.
      final text = raw.runes.length == 1 && raw.runes.first > 0xE000
          ? 'icon U+${raw.runes.first.toRadixString(16)} ${node.text.style?.fontFamily ?? ''}'
          : raw;
      final color = node.text.style?.color;
      if (text.isNotEmpty && color != null && color.a > 0.5) {
        final bg = _backgroundOf(node);
        if (bg != null && _contrast(color, bg) < minContrast) {
          found.add('"${text.length > 40 ? '${text.substring(0, 40)}…' : text}"'
              ' ${_hex(color)} on ${_hex(bg)}');
        }
      }
    }
    node.visitChildren(visit);
  }

  visit(root);
  return found;
}

Color? _backgroundOf(RenderObject node) {
  RenderObject? p = node.parent;
  while (p != null) {
    if (p is RenderDecoratedBox) {
      final d = p.decoration;
      if (d is BoxDecoration) {
        if (d.image != null || d.gradient != null) return null;
        final c = d.color;
        if (c != null && c.a > 0.9) return c;
      } else if (d is ShapeDecoration) {
        if (d.image != null || d.gradient != null) return null;
        final c = d.color;
        if (c != null && c.a > 0.9) return c;
      }
    } else if (p is RenderPhysicalModel) {
      if (p.color.a > 0.9) return p.color;
    } else if (p is RenderPhysicalShape) {
      if (p.color.a > 0.9) return p.color;
    } else if (p is RenderImage) {
      return null;
    }
    // ColoredBox's private render object: read through debug description.
    final type = p.runtimeType.toString();
    if (type == '_RenderColoredBox') {
      final c = (p as dynamic).color as Color?;
      if (c != null && c.a > 0.9) return c;
    }
    p = p.parent;
  }
  return null;
}

double _lum(Color c) {
  double ch(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

double _contrast(Color a, Color b) {
  final la = _lum(a), lb = _lum(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

String _hex(Color c) =>
    '#${c.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
