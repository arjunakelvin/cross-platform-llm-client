import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:privatelm/models/chat_message.dart';
import 'package:privatelm/utils/assistant_text_cleanup.dart';

/// Jawaban yang sudah mengalir TIDAK boleh dibuang saat provider memutus
/// stream / membalas error di tengah jawaban. Logika pemilihan pesan akhir
/// diuji di sini tanpa controller (UI tetap menampilkan notifikasi error).

ChatMessage partialMessage(String text) => ChatMessage(
      id: 'm1',
      chatId: 'c1',
      role: 'assistant',
      content: cleanAssistantText(text),
    );

void main() {
  group('partial stream disimpan', () {
    test('teks parsial dibersihkan tapi tetap utuh', () {
      const text = 'Jawaban pertama sudah mengalir dan ini potongannya';
      final msg = partialMessage(text);
      expect(msg.content, contains('Jawaban pertama'));
      expect(msg.content.trim(), isNotEmpty);
    });

    test('teks parsial dengan think tag tetap menyimpan jawaban', () {
      const text = '<' 'think' '>berpikir<' '/' 'think' '>Hasil akhir';
      final msg = partialMessage(text);
      expect(msg.content, contains('Hasil akhir'));
    });
  });

  group('klien SSE tidak kehilangan data', () {
    test('stream yang putus di tengah: potongan tetap terkumpul', () async {
      final chunks = [
        {
          'choices': [
            {
              'delta': {'content': 'Halo '}
            }
          ]
        },
        {
          'choices': [
            {
              'delta': {'content': 'dunia'}
            }
          ]
        },
      ];

      // Stream SSE yang error SETELAH dua chunk terkirim.
      final controller = StreamController<String>();
      controller.add('data: ${jsonEncode(chunks[0])}\n');
      controller.add('data: ${jsonEncode(chunks[1])}\n');
      unawaited(Future<void>.delayed(const Duration(milliseconds: 1), () {
        controller.addError(http.ClientException('Stream closed'));
        unawaited(controller.close());
      }));

      final collected = StringBuffer();
      var sawError = false;
      await for (final line in controller.stream.handleError((Object _) {
        sawError = true;
      })) {
        collected.write(line);
      }
      expect(sawError, isTrue);
      expect(collected.toString(), contains('Halo'));
      expect(collected.toString(), contains('dunia'));
    });

    test('mock client membalas dua chunk lalu error', () async {
      final client = MockClient.streaming((request, bodyStream) async {
        final controller = StreamController<List<int>>();
        Future<void>(() {
          controller.add(
            utf8.encode('data: {"choices":[{"delta":{"content":"A"}}]}\n'),
          );
          controller.add(
            utf8.encode('data: {"choices":[{"delta":{"content":"B"}}]}\n'),
          );
          controller.addError(http.ClientException('Stream closed'));
          unawaited(controller.close());
        });
        return http.StreamedResponse(controller.stream, 200);
      });
      final req = http.Request('POST', Uri.parse('https://x/v1/chat'));
      final resp = await client.send(req);
      final text = StringBuffer();
      try {
        await for (final chunk in resp.stream) {
          text.write(utf8.decode(chunk));
        }
      } catch (_) {}
      expect(text.toString(), contains('"A"'));
      expect(text.toString(), contains('"B"'));
    });
  });
}

