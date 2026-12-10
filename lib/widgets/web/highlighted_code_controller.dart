import 'package:flutter/material.dart';

/// Controller teks dengan syntax highlighting ringan.
///
/// Hanya mewarnai token umum (komentar, string, tag/keyword, angka) saat
/// dirender, tanpa parser penuh — cukup untuk editor HTML/CSS/JS kecil dan
/// tetap aman untuk dokumen besar (di atas ambang di-render polos).
class HighlightedCodeController extends TextEditingController {
  HighlightedCodeController({super.text, required this.language});

  /// `html`, `css`, atau `js`.
  final String language;

  static const int _maxHighlightLength = 60000;

  static final RegExp _htmlPattern = RegExp(
    r''''(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|<!--[\s\S]*?-->|</?[A-Za-z][\w:-]*''',
  );

  static final RegExp _cssPattern = RegExp(
    r''''(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|/\*[\s\S]*?\*/|#[0-9a-fA-F]{3,8}\b|[-A-Za-z]+(?=\s*:)''',
  );

  static final RegExp _jsPattern = RegExp(
    r'''//[^\n]*|/\*[\s\S]*?\*/|"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|`(?:[^`\\]|\\.)*`|\b(?:await|async|break|case|catch|class|const|continue|default|delete|do|else|export|extends|false|finally|for|from|function|get|if|import|in|instanceof|let|new|null|of|return|set|static|super|switch|this|throw|true|try|typeof|undefined|var|void|while|yield)\b|\b\d+(?:\.\d+)?\b''',
  );

  static const Set<String> _jsKeywords = <String>{
    'await',
    'async',
    'break',
    'case',
    'catch',
    'class',
    'const',
    'continue',
    'default',
    'delete',
    'do',
    'else',
    'export',
    'extends',
    'false',
    'finally',
    'for',
    'from',
    'function',
    'get',
    'if',
    'import',
    'in',
    'instanceof',
    'let',
    'new',
    'null',
    'of',
    'return',
    'set',
    'static',
    'super',
    'switch',
    'this',
    'throw',
    'true',
    'try',
    'typeof',
    'undefined',
    'var',
    'void',
    'while',
    'yield',
  };

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final base = style ?? const TextStyle();
    // Komposisi IME butuh span asli supaya kandidat input tampil benar.
    if (withComposing && value.composing.isValid) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final source = text;
    if (source.isEmpty || source.length > _maxHighlightLength) {
      return TextSpan(style: base, text: source);
    }
    final palette = _Palette.of(context);
    final pattern = switch (language) {
      'html' => _htmlPattern,
      'css' => _cssPattern,
      'js' => _jsPattern,
      _ => null,
    };
    if (pattern == null) return TextSpan(style: base, text: source);

    final spans = <TextSpan>[];
    var cursor = 0;
    for (final match in pattern.allMatches(source)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: source.substring(cursor, match.start)));
      }
      final token = match.group(0) ?? '';
      spans.add(TextSpan(
        text: token,
        style: TextStyle(color: _colorFor(token, palette)),
      ));
      cursor = match.end;
    }
    if (cursor < source.length) {
      spans.add(TextSpan(text: source.substring(cursor)));
    }
    return TextSpan(style: base, children: spans);
  }

  Color _colorFor(String token, _Palette palette) {
    if (token.startsWith('<!--') ||
        token.startsWith('/*') ||
        token.startsWith('//')) {
      return palette.comment;
    }
    if (token.startsWith('"') ||
        token.startsWith("'") ||
        token.startsWith('`')) {
      return palette.string;
    }
    if (token.startsWith('<')) return palette.tag;
    if (token.startsWith('#')) return palette.number;
    if (language == 'js' && _jsKeywords.contains(token)) {
      return palette.keyword;
    }
    if (RegExp(r'^\d').hasMatch(token)) return palette.number;
    if (language == 'css') return palette.tag;
    return palette.keyword;
  }
}

class _Palette {
  const _Palette({
    required this.comment,
    required this.string,
    required this.tag,
    required this.keyword,
    required this.number,
  });

  final Color comment;
  final Color string;
  final Color tag;
  final Color keyword;
  final Color number;

  static _Palette of(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (dark) {
      return const _Palette(
        comment: Color(0xFF6B7C93),
        string: Color(0xFF9ECE6A),
        tag: Color(0xFF7AA2F7),
        keyword: Color(0xFFBB9AF7),
        number: Color(0xFFFF9E64),
      );
    }
    return const _Palette(
      comment: Color(0xFF8B9AAE),
      string: Color(0xFF0F766E),
      tag: Color(0xFF1D4ED8),
      keyword: Color(0xFF7C3AED),
      number: Color(0xFFB45309),
    );
  }
}
