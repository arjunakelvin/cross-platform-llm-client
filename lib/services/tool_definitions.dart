/// Definisi tool OpenAI-Compatible untuk coding agent (Agent Tools).
///
/// Sistem ini memberi LLM kemampuan mandiri untuk bekerja di dalam workspace.
library;

/// Tool entry di format OpenAI Function Calling.
class OpenAiToolDefinition {
  const OpenAiToolDefinition({
    required this.name,
    required this.description,
    required this.parameters,
  });

  final String name;
  final String description;
  final Map<String, dynamic> parameters;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'type': 'function',
        'function': <String, dynamic>{
          'name': name,
          'description': description,
          'parameters': parameters,
        },
      };
}

OpenAiToolDefinition _tool({
  required String name,
  required String description,
  Map<String, dynamic> properties = const <String, dynamic>{},
  List<String> requiredArgs = const <String>[],
}) {
  return OpenAiToolDefinition(
    name: name,
    description: description,
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': properties,
      'required': requiredArgs,
      'additionalProperties': false,
    },
  );
}

final OpenAiToolDefinition _listDirTool = _tool(
  name: 'list_dir',
  description: 'List files and folders in a directory of the project workspace.',
  properties: <String, dynamic>{
    'path': <String, dynamic>{
      'type': 'string',
      'description': 'Relative directory path from the workspace root.',
      'default': '.',
    },
  },
);

final OpenAiToolDefinition _findByNameTool = _tool(
  name: 'find_by_name',
  description: 'Find files by name or glob pattern inside a directory.',
  properties: <String, dynamic>{
    'pattern': <String, dynamic>{
      'type': 'string',
      'description': 'File name or glob pattern to match.',
    },
    'directory': <String, dynamic>{
      'type': 'string',
      'description': 'Relative directory to search in. Defaults to the workspace root.',
    },
  },
  requiredArgs: <String>['pattern'],
);

final OpenAiToolDefinition _grepSearchTool = _tool(
  name: 'grep_search',
  description: 'Search file contents for a text pattern or regex.',
  properties: <String, dynamic>{
    'query': <String, dynamic>{
      'type': 'string',
      'description': 'Text or regex to search for.',
    },
    'is_regex': <String, dynamic>{
      'type': 'boolean',
      'description': 'Whether the query is a regex. Defaults to false.',
    },
    'include_pattern': <String, dynamic>{
      'type': 'string',
      'description': 'Optional glob pattern used to filter files.',
    },
  },
  requiredArgs: <String>['query'],
);

final OpenAiToolDefinition _readFileTool = _tool(
  name: 'read_file',
  description: 'Read the content of a file with line numbers.',
  properties: <String, dynamic>{
    'path': <String, dynamic>{
      'type': 'string',
      'description': 'Relative file path from the workspace root.',
    },
    'start_line': <String, dynamic>{
      'type': 'integer',
      'description': 'Optional 1-based line to start reading from.',
    },
    'end_line': <String, dynamic>{
      'type': 'integer',
      'description': 'Optional 1-based line to stop reading at (inclusive).',
    },
  },
  requiredArgs: <String>['path'],
);

final OpenAiToolDefinition _viewFileOutlineTool = _tool(
  name: 'view_file_outline',
  description: 'View the outline of a file.',
  properties: <String, dynamic>{
    'path': <String, dynamic>{
      'type': 'string',
      'description': 'Relative file path from the workspace root.',
    },
  },
  requiredArgs: <String>['path'],
);

final OpenAiToolDefinition _createFileTool = _tool(
  name: 'create_file',
  description: 'Create a new file with the given content.',
  properties: <String, dynamic>{
    'path': <String, dynamic>{
      'type': 'string',
      'description': 'Relative file path from the workspace root.',
    },
    'content': <String, dynamic>{
      'type': 'string',
      'description': 'Full content of the new file.',
    },
  },
  requiredArgs: <String>['path', 'content'],
);

final OpenAiToolDefinition _editFileTool = _tool(
  name: 'edit_file',
  description: 'Edit a file by replacing an exact target block.',
  properties: <String, dynamic>{
    'path': <String, dynamic>{
      'type': 'string',
      'description': 'Relative file path from the workspace root.',
    },
    'target_content': <String, dynamic>{
      'type': 'string',
      'description': 'Exact text inside the file that should be replaced.',
    },
    'replacement_content': <String, dynamic>{
      'type': 'string',
      'description': 'New text replacing the target. Empty string means delete.',
    },
  },
  requiredArgs: <String>['path', 'target_content', 'replacement_content'],
);

final OpenAiToolDefinition _multiEditFileTool = _tool(
  name: 'multi_edit_file',
  description: 'Apply multiple sequential edits on one file.',
  properties: <String, dynamic>{
    'path': <String, dynamic>{
      'type': 'string',
      'description': 'Relative file path from the workspace root.',
    },
    'edits': <String, dynamic>{
      'type': 'array',
      'description': 'Edits applied sequentially on the file.',
      'items': <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'target_content': <String, dynamic>{
            'type': 'string',
            'description': 'Exact text inside the file that should be replaced.',
          },
          'replacement_content': <String, dynamic>{
            'type': 'string',
            'description': 'New text replacing the target. Empty means delete.',
          },
        },
        'required': <String>['target_content', 'replacement_content'],
        'additionalProperties': false,
      },
    },
  },
  requiredArgs: <String>['path', 'edits'],
);

final OpenAiToolDefinition _deleteFileTool = _tool(
  name: 'delete_file',
  description: 'Delete a file from the project workspace.',
  properties: <String, dynamic>{
    'path': <String, dynamic>{
      'type': 'string',
      'description': 'Relative file path from the workspace root.',
    },
  },
  requiredArgs: <String>['path'],
);

final OpenAiToolDefinition _runShellTool = _tool(
  name: 'run_shell',
  description: 'Run a shell command inside the project workspace.',
  properties: <String, dynamic>{
    'command': <String, dynamic>{
      'type': 'string',
      'description': 'Shell command to run.',
    },
    'working_dir': <String, dynamic>{
      'type': 'string',
      'description': 'Working directory relative to the workspace root.',
    },
    'timeout_seconds': <String, dynamic>{
      'type': 'integer',
      'description': 'Timeout in seconds. Defaults to 30.',
    },
  },
  requiredArgs: <String>['command'],
);

final OpenAiToolDefinition _getDiagnosticsTool = _tool(
  name: 'get_diagnostics',
  description: 'Run the static analyzer and return errors and warnings.',
  properties: <String, dynamic>{},
);

final List<OpenAiToolDefinition> codingAgentTools = <OpenAiToolDefinition>[
  _listDirTool,
  _findByNameTool,
  _grepSearchTool,
  _readFileTool,
  _viewFileOutlineTool,
  _createFileTool,
  _editFileTool,
  _multiEditFileTool,
  _deleteFileTool,
  _runShellTool,
  _getDiagnosticsTool,
];

const Set<String> codingAgentToolNames = <String>{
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
};

OpenAiToolDefinition? codingAgentToolByName(String name) {
  final key = name.trim().toLowerCase();
  if (key.isEmpty) {
    return null;
  }
  for (final tool in codingAgentTools) {
    if (tool.name == key) {
      return tool;
    }
  }
  return null;
}

List<Map<String, dynamic>> codingAgentToolPayloads() => <Map<String, dynamic>>[
      for (final tool in codingAgentTools) tool.toJson(),
    ];
