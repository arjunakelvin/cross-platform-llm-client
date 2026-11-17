import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/services/svg_extract.dart';

void main() {
  group('extractSvg', () {
    test('SVG dari code block svg', () {
      const answer = '''Berikut ilustrasinya:

```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><circle cx="5" cy="5" r="4"/></svg>
```

Semoga bagus.''';
      final svg = extractSvg(answer);
      expect(svg, isNotNull);
      expect(svg, contains('<svg'));
      expect(svg, contains('</svg>'));
    });

    test('SVG dari code block xml', () {
      const answer = '```xml\n<svg viewBox="0 0 4 4"><rect width="4" height="4"/></svg>\n```';
      expect(extractSvg(answer), contains('<rect'));
    });

    test('SVG mentah langsung di teks', () {
      const answer = 'Gambar: <svg viewBox="0 0 8 8"><path d="M0 0h8v8H0z"/></svg> selesai';
      expect(extractSvg(answer), contains('<path'));
    });

    test('SVG tidak valid tidak dianggap SVG', () {
      expect(extractSvg('```svg\n<svg><broken\n```'), isNull);
    });

    test('jawaban tanpa SVG', () {
      expect(extractSvg('hanya teks biasa'), isNull);
      expect(extractSvg('print("svg adalah tag")'), isNull); // tidak ada <svg
      expect(extractSvg('```xml\n<html><notsvg/></html>\n```'), isNull);
    });
  });
}
