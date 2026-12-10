import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/models/chat_message.dart';
import 'package:privatelm/utils/assistant_text_cleanup.dart';

void main() {
  group('Pembersih artefak jawaban AI', () {
    test('membuang directive websearch berkutip di tengah teks', () {
      const text = 'Ringkasan.\n[[websearch: "volume air danau"]]\nSelesai.';
      expect(stripWebSearchDirectives(text), 'Ringkasan.\n\nSelesai.');
    });

    test('mengambil query websearch dan membuang tanda kutip', () {
      const text = '</parameter></think>[[websearch: "volume air danau"]]';
      expect(extractWebSearchQuery(text), 'volume air danau');
      expect(extractWebSearchQuery('jawaban biasa'), isNull);
    });

    test('membersihkan sisa tag tool-call dan </think> yatim', () {
      const text = '<tool_call>{"name":"x"}</tool_call>'
          '</parameter></think>Jawaban akhir.';
      final cleaned = cleanAssistantText(text);
      expect(cleaned, 'Jawaban akhir.');
      expect(cleaned, isNot(contains('parameter')));
      expect(cleaned, isNot(contains('tool_call')));
    });

    test('tidak membuang </think> ketika blok <think> ada (dipisah parser)', () {
      const text = '<think>berpikir</think>Jawaban.';
      expect(cleanAssistantText(text), contains('<think>berpikir</think>'));
    });

    test('membuang directive websearch yang terpotong', () {
      expect(
        cleanAssistantText('Jawaban. [[websearch: volume air'),
        'Jawaban.',
      );
      expect(cleanAssistantText('Jawaban. [[web'), 'Jawaban.');
      expect(cleanAssistantText('Jawaban. [[websearch'), 'Jawaban.');
    });

    test('mengambil semua directive (permintaan pertama & lanjutan)', () {
      const text = '[[websearch: "CVE-2026-119618"]] '
          '[[websearch: patch github]]';
      expect(extractWebSearchQueries(text),
        ['CVE-2026-119618', 'patch github']);
      expect(extractWebSearchQueries('jawaban biasa'), isEmpty);
    });

    test('kueri directive terpotong tetap diambil', () {
      expect(extractWebSearchQuery('[[websearch: "volume air danau'),
        'volume air danau');
      expect(extractWebSearchQuery('[[websearch: cuaca hari ini'),
        'cuaca hari ini');
    });

    test('membuang artefak literal "Bold:" dari jawaban', () {
      final cleaned = cleanAssistantText('**Bold: Ringkasan** penting.');
      expect(cleaned, '**Ringkasan** penting.');
      expect(cleanAssistantText('Bold: Penjelasan'), 'Penjelasan');
    });

    test('membuang objek JSON skema tool yang bocor', () {
      const text = 'Berikut hasilnya.\n'
          '{"schemas":[{"title":"read_file","parameters":{"path":"string"}}]}\n'
          'Semoga membantu.';
      final cleaned = cleanAssistantText(text);
      expect(cleaned, contains('Berikut hasilnya.'));
      expect(cleaned, contains('Semoga membantu.'));
      expect(cleaned, isNot(contains('schemas')));
      expect(cleaned, isNot(contains('parameters')));
    });

    test('membuang tool-call JSON inline (name + arguments)', () {
      const text = 'Saya cek dulu. '
          '{"name":"read_file","arguments":{"path":"a.dart"}} '
          'Selesai.';
      final cleaned = cleanAssistantText(text);
      expect(cleaned, contains('Saya cek dulu.'));
      expect(cleaned, contains('Selesai.'));
      expect(cleaned, isNot(contains('read_file')));
    });

    test('membuang blok ```json berisi tool call', () {
      const text = 'Analisis selesai.\n```json\n'
          '{"tool_calls":[{"function":"search","arguments":{}}]}\n'
          '```\nTerima kasih.';
      final cleaned = cleanAssistantText(text);
      expect(cleaned, contains('Analisis selesai.'));
      expect(cleaned, contains('Terima kasih.'));
      expect(cleaned, isNot(contains('tool_calls')));
    });

    test('tidak membuang contoh kode JSON biasa yang valid', () {
      const text = 'Contoh data:\n```json\n{"nama":"Budi","umur":30}\n```\n';
      final cleaned = cleanAssistantText(text);
      expect(cleaned, contains('Budi'));
      expect(cleaned, contains('umur'));
    });

    test('potongan JSON setengah jadi saat streaming tidak tampil', () {
      const text = 'Hasil. {"schemas":[{"title":"x"';
      final cleaned = cleanAssistantText(text);
      expect(cleaned, isNot(contains('schemas')));
      expect(cleaned, contains('Hasil.'));
    });

    test('jawaban yang hanya berisi kutipan/link terdeteksi', () {
      expect(isLinkOnlyAnswer('[1](https://a.test/x) [2](https://b.test/y)'),
        isTrue);
      expect(isLinkOnlyAnswer('[1] [2]'), isTrue);
      expect(
        isLinkOnlyAnswer('Danau Toba memiliki luas sekitar 1.530 km² [1].'),
        isFalse,
      );
    });

    test('kutipan [1] diubah jadi tautan markdown', () {
      final out = attachCitationLinks(
        'Volume danau menurut data [1] dan [2].',
        <String>['https://a.com/x', 'https://b.test/y'],
      );
      expect(out, contains('[a.com](https://a.com/x)'));
      expect(out, contains('[b.test](https://b.test/y)'));
      expect(out, isNot(contains('[1](https')));
    });

    test('kutipan yang sudah jadi tautan tidak diubah ulang', () {
      const text = 'Lihat [1](https://a.com/x).';
      expect(
        attachCitationLinks(text, const <String>['https://a.com/x']),
        text,
      );
    });

    test('nomor kutipan di luar daftar sumber dibiarkan', () {
      const text = 'Sumber [9] tidak ada.';
      expect(
        attachCitationLinks(text, const <String>['https://a.com']),
        text,
      );
    });

    test('domain sumber dibersihkan dari www.', () {
      expect(sourceDomain('https://www.example.com/a'), 'example.com');
    });
  });

  group('WebCitation di ChatMessage', () {
    test('roundtrip toMap/fromMap menyimpan sumber web', () {
      final message = ChatMessage(
        id: '1',
        chatId: 'c',
        role: 'assistant',
        content: 'Jawaban [1].',
        webSources: const <WebCitation>[
          WebCitation(title: 'Contoh', url: 'https://example.com', snippet: 's'),
        ],
      );
      final restored = ChatMessage.fromMap(message.toMap());
      expect(restored.webSources, hasLength(1));
      expect(restored.webSources!.single.url, 'https://example.com');
      expect(restored.webSources!.single.title, 'Contoh');
    });

    test('pesan lama tanpa sumber tetap null', () {
      final message = ChatMessage(
        id: '2',
        chatId: 'c',
        role: 'assistant',
        content: 'Halo',
      );
      expect(ChatMessage.fromMap(message.toMap()).webSources, isNull);
    });
  });
}
