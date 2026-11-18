import 'dart:convert';

/// Hasil diagnosa sintaks ringan untuk editor kode.
///
/// Untuk file JSON: parse asli (dengan posisi baris). Untuk bahasa lain:
/// deteksi kurung/tanda kutip yang tidak seimbang (string-aware & comment-aware
/// untuk komentar `//`). Sengaja tidak memerlukan compiler/SDK supaya bekerja
/// di semua bahasa.
class Diagnostic {
  const Diagnostic({required this.line, required this.message});

  /// Nomor baris (1-based) tempat masalah terdeteksi.
  final int line;
  final String message;
}

List<Diagnostic> diagnoseCode(String code, String language) {
  final lang = language.toLowerCase().trim();
  if (lang == 'json') {
    return _diagnoseJson(code);
  }
  return _diagnoseBrackets(code);
}

List<Diagnostic> _diagnoseJson(String code) {
  if (code.trim().isEmpty) return const [];
  try {
    jsonDecode(code);
    return const [];
  } on FormatException catch (e) {
    final offset = e.offset ?? 0;
    return [
      Diagnostic(
        line: _lineForOffset(code, offset),
        message: 'JSON tidak valid: ${e.message}',
      ),
    ];
  }
}

List<Diagnostic> _diagnoseBrackets(String code) {
  final diags = <Diagnostic>[];
  const opens = {'(': ')', '[': ']', '{': '}'};
  const closes = {')': '(', ']': '[', '}': '{'};
  final stack = <String>[];
  var inString = false;
  String? stringQuote;
  var line = 1;
  for (var i = 0; i < code.length; i++) {
    final ch = code[i];
    if (ch == '\n') {
      line++;
      if (inString && stringQuote != '`') {
        // String tanpa backtick tidak boleh melewati newline di sebagian besar
        // bahasa — tanda string tidak ditutup.
        diags.add(Diagnostic(
            line: line - 1,
            message: "String $stringQuote tidak ditutup di baris ini"));
        inString = false;
      }
      continue;
    }
    if (inString) {
      if (ch == '\\') {
        i++;
        continue;
      }
      if (ch == stringQuote) {
        inString = false;
        stringQuote = null;
      }
      continue;
    }
    if (ch == '"' || ch == "'" || ch == '`') {
      inString = true;
      stringQuote = ch;
      continue;
    }
    if (ch == '/' && i + 1 < code.length && code[i + 1] == '/') {
      while (i + 1 < code.length && code[i + 1] != '\n') {
        i++;
      }
      continue;
    }
    if (opens.containsKey(ch)) {
      stack.add(ch);
    } else if (closes.containsKey(ch)) {
      final need = closes[ch];
      if (stack.isEmpty) {
        diags.add(Diagnostic(line: line, message: "Kurung '$ch' tanpa pasangan"));
      } else if (stack.removeLast() != need) {
        diags.add(Diagnostic(
            line: line,
            message: "Kurung tidak cocok — pasangan '$need' diharapkan"));
      }
    }
  }
  if (stack.isNotEmpty) {
    diags.add(Diagnostic(
        line: line, message: '${stack.length} kurung tidak ditutup'));
  }
  return diags;
}

int _lineForOffset(String code, int offset) {
  var line = 1;
  for (var i = 0; i < offset && i < code.length; i++) {
    if (code.codeUnitAt(i) == 10) line++;
  }
  return line;
}
