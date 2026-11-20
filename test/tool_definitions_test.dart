import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/services/tool_definitions.dart';

void main() {
  group('Coding agent tool definitions', () {
    test('terdaftar tepat 13 tool (11 utama + update_plan + fetch_url)', () {
      expect(codingAgentTools, hasLength(13));
      expect(codingAgentToolNames, hasLength(13));
    });

    test('semua tool punya format OpenAI function calling yang valid', () {
      for (final tool in codingAgentTools) {
        expect(tool.toJson()['type'], 'function');
        final fn = tool.toJson()['function'] as Map<String, dynamic>;
        expect(fn['name'], tool.name);
        expect((fn['description'] ?? '').toString(), isNotEmpty);
        final schema = fn['parameters'] as Map<String, dynamic>;
        expect(schema['type'], 'object');
        expect(schema['properties'], isA<Map<String, dynamic>>());
        expect(schema['additionalProperties'], isFalse);
      }
    });

    test('codingAgentToolPayloads menghasilkan array tools OpenAI', () {
      final payloads = codingAgentToolPayloads();
      expect(payloads, hasLength(13));
      for (final payload in payloads) {
        expect(payload['type'], 'function');
        expect((payload['function'] as Map<String, dynamic>)['name'],
            isA<String>());
      }
    });

    test('codingAgentToolByName mencari tool yang ada dan tidak ada yang salah',
        () {
      expect(codingAgentToolByName('list_dir')?.name, 'list_dir');
      expect(codingAgentToolByName('GET_DIAGNOSTICS')?.name, 'get_diagnostics');
      expect(codingAgentToolByName('unknown_tool'), isNull);
      expect(codingAgentToolByName(''), isNull);
    });

    test('tool names mencakup seluruh tool dari rencana agent', () {
      expect(codingAgentToolNames, containsAll(<String>[
        'list_dir',
        'find_by_name',
        'grep_search',
        'read_file',
        'view_file_outline',
        'create_file',
        'edit_file',
        'multi_edit_file',
        'delete_file',
        'run_shell',
        'get_diagnostics',
        'update_plan',
        'fetch_url',
      ]));
    });
  });
}
