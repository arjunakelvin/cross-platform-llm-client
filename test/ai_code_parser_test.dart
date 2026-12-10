import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/utils/ai_code_parser.dart';

void main() {
  group('AiCodeParser.parse', () {
    test('memisahkan tiga blok html/css/js', () {
      const answer = '''
Berikut halamannya.

```html
<div class="card">Halo</div>
```

```css
.card { color: red; }
```

```js
console.log('siap');
```
''';
      final result = AiCodeParser.parse(answer);
      expect(result.hasAny, isTrue);
      expect(result.html, contains('<div class="card">'));
      expect(result.css, contains('color: red'));
      expect(result.js, contains("console.log('siap')"));
      expect(result.languages, ['html', 'css', 'js']);
      expect(result.incomplete, isFalse);
    });

    test('streaming tanpa fence penutup tidak dianggap valid', () {
      const streaming = '```html\n<div>masih menulis';
      final result = AiCodeParser.parse(streaming);
      expect(result.hasAny, isFalse);
      expect(result.incomplete, isTrue);
    });

    test('blok html selesai + css belum selesai', () {
      const streaming = '```html\n<p>ok</p>\n```\n```css\n.a { color:';
      final result = AiCodeParser.parse(streaming);
      expect(result.html, '<p>ok</p>');
      expect(result.css, isEmpty);
      expect(result.incomplete, isTrue);
      expect(result.languages, ['html']);
    });

    test('alias javascript dan htm dipetakan dengan benar', () {
      const answer = '```htm\n<b>x</b>\n```\n```javascript\nlet a = 1;\n```';
      final result = AiCodeParser.parse(answer);
      expect(result.html, '<b>x</b>');
      expect(result.js, 'let a = 1;');
    });

    test('fence bahasa lain diabaikan tanpa menghapus blok berikutnya', () {
      const answer = '```python\nprint(1)\n```\n```css\nbody{}\n```';
      final result = AiCodeParser.parse(answer);
      expect(result.css, 'body{}');
      expect(result.languages, ['css']);
    });

    test('dua blok bahasa sama digabung', () {
      const answer = '```js\nlet a = 1;\n```\n```js\nlet b = 2;\n```';
      final result = AiCodeParser.parse(answer);
      expect(result.js, contains('let a = 1;'));
      expect(result.js, contains('let b = 2;'));
    });

    test('looksLikeCodedAnswer hanya true untuk fence yang dikenal', () {
      expect(AiCodeParser.looksLikeCodedAnswer('```bash\nls\n```'), isFalse);
      expect(AiCodeParser.looksLikeCodedAnswer('```js\n1\n```'), isTrue);
      expect(AiCodeParser.looksLikeCodedAnswer('tanpa kode'), isFalse);
    });
  });

  group('AiCodeParser.composeDocument', () {
    test('membungkus fragmen HTML menjadi dokumen lengkap', () {
      final doc = AiCodeParser.composeDocument(
        html: '<h1>Halo</h1>',
        css: 'h1 { color: blue; }',
        js: 'console.log(1);',
        headScript: '',
      );
      expect(doc.startsWith('<!DOCTYPE html>'), isTrue);
      expect(doc, contains('<style>'));
      expect(doc, contains('h1 { color: blue; }'));
      expect(doc, contains('<script>'));
      expect(doc, contains('<h1>Halo</h1>'));
    });

    test('menyisipkan CSS/JS ke dokumen HTML lengkap', () {
      const html = '<!DOCTYPE html><html><head><title>x</title></head>'
          '<body><p>hi</p></body></html>';
      final doc = AiCodeParser.composeDocument(
        html: html,
        css: 'p{color:red}',
        js: 'window.x=1;',
      );
      expect(doc.indexOf('<style>') < doc.indexOf('</head>'), isTrue);
      expect(doc.indexOf('<script>') < doc.indexOf('</body>'), isTrue);
      expect(doc.indexOf('<style>') > doc.indexOf('<title>'), isTrue);
    });

    test('jembatan console dibungkus tag script di head', () {
      final doc = AiCodeParser.composeDocument(
        html: '<p>x</p>',
        css: '',
        js: '',
        headScript: 'console.log(1);',
      );
      final headEnd = doc.indexOf('</head>');
      final bridgeAt = doc.indexOf('console.log(1);');
      expect(bridgeAt, greaterThan(-1));
      expect(bridgeAt, lessThan(headEnd));
      expect(doc.substring(0, bridgeAt), contains('<script>'));
    });

    test('dokumen kosong tetap menghasilkan halaman yang bisa dirender', () {
      final doc = AiCodeParser.composeDocument(html: '', css: '', js: '');
      expect(doc, contains('<html>'));
      expect(doc, contains('<body>'));
    });
  });
}
