import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;

import '../../controllers/settings_controller.dart';
import '../../core/web_style.dart';
import '../../models/api_key_info.dart';
import '../../services/dashboard_config_service.dart';
import '../../views/web/web_nav_intent.dart';
import '../../widgets/web/web_ui.dart';

/// Web API page: real gateway base URL, API key management and docs for the
/// endpoints the worker actually exposes.
class WebApiView extends StatefulWidget {
  const WebApiView({super.key});

  @override
  State<WebApiView> createState() => _WebApiViewState();
}

class _WebApiViewState extends State<WebApiView> {
  bool _showKey = false;
  String? _connectionStatus;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Get.find<SettingsController>().ensureApiKeyStatusLoaded();
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = Get.find<SettingsController>();
    return WebPage(
      eyebrow: 'Platform',
      title: 'API',
      subtitle:
          'OpenAI-compatible access to the same models that power the app.',
      actions: [
        Obx(() => WebButton(
          label: s.hasUserApiKey ? 'Create another key' : 'Create API key',
          icon: Icons.vpn_key_outlined,
          busy: s.apiKeyBusy.value,
          onPressed: s.isLoggedInForApiKey &&
                  s.apiKeyCount.value < s.apiKeyLimit.value
              ? () => _createKey(context)
              : null,
        )),
      ],
      child: Obx(() {
        final loggedIn = s.isLoggedInForApiKey;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!loggedIn)
              WebEmpty(
                icon: Icons.login_rounded,
                title: 'Sign in to use the API',
                message:
                    'API keys are tied to your Discord account so usage, '
                    'RPM and credit are billed to the right place.',
                compact: true,
                action: WebButton(
                  label: 'Manage account',
                  kind: WebButtonKind.secondary,
                  onPressed: () => WebNavIntent.go(6),
                ),
              ),
            const SizedBox(height: WebSpace.xxl),
            _TwoColumn(
              left: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  WebSection(
                    title: 'Base URL',
                    subtitle: 'Use this origin for every request.',
                    child: WebCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.link_rounded,
                                  size: 15, color: WebTokens.of(context).textMuted),
                              const SizedBox(width: 8),
                              Expanded(
                                child: SelectableText(
                                  s.gatewayBaseUrl,
                                  maxLines: 1,
                                  style: WebTokens.of(context).mono.copyWith(
                                      fontSize: 12, color: WebTokens.of(context).textMuted),
                                ),
                              ),
                              WebIconButton(
                                icon: Icons.copy_rounded,
                                tooltip: 'Copy base URL',
                                tiny: true,
                                onPressed: () =>
                                    webCopy(context, s.gatewayBaseUrl, 'Base URL'),
                              ),
                            ],
                          ),
                          const SizedBox(height: WebSpace.md),
                          Row(
                            children: [
                              Icon(
                                _connectionStatus == null
                                    ? Icons.help_outline_rounded
                                    : ((_connectionStatus!.contains('Connected') ||
                                            _connectionStatus!.contains('Reachable'))
                                        ? Icons.check_circle_outline_rounded
                                        : Icons.error_outline_rounded),
                                size: 15,
                                color: _connectionStatus == null
                                    ? WebTokens.of(context).textMuted
                                    : ((_connectionStatus!.contains('Connected') ||
                                            _connectionStatus!.contains('Reachable'))
                                        ? WebTokens.of(context).green
                                        : WebTokens.of(context).red),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _connectionStatus ?? 'Gateway status not checked yet.',
                                  style: WebTokens.of(context).small,
                                ),
                              ),
                              WebButton(
                                label: 'Check',
                                compact: true,
                                kind: WebButtonKind.secondary,
                                busy: _checking,
                                onPressed: () => _checkConnection(s.gatewayBaseUrl),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: WebSpace.section),
                  WebSection(
                    title: 'API keys',
                    subtitle:
                        '${s.apiKeyCount.value} of ${s.apiKeyLimit.value} active keys',
                    child: WebCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!s.hasUserApiKey)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: Text(
                                'No active key yet. Create one to '
                                'authenticate requests with the Authorization header.',
                                style: WebTokens.of(context).bodyMuted,
                              ),
                            )
                          else ...[
                            if (s.userApiKey.value.isNotEmpty) ...[
                              Row(
                                children: [
                                  Container(
                                    width: 32,
                                    height: 32,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: WebTokens.of(context).greenSoft,
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    child: Icon(Icons.key_rounded,
                                        size: 16,
                                        color: WebTokens.of(context).green),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        SelectableText(
                                          _showKey
                                              ? s.userApiKey.value
                                              : '${s.userApiKeyPrefix.value}••••••••••••',
                                          maxLines: 1,
                                          style: WebTokens.of(context).mono
                                              .copyWith(fontSize: 12.5),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Key baru — salin sekarang, tidak ditampilkan lagi.',
                                          style: WebTokens.of(context).tiny,
                                        ),
                                      ],
                                    ),
                                  ),
                                  WebIconButton(
                                    icon: _showKey
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    tooltip: _showKey ? 'Hide key' : 'Show key',
                                    tiny: true,
                                    onPressed: () =>
                                        setState(() => _showKey = !_showKey),
                                  ),
                                  const SizedBox(width: 6),
                                  WebIconButton(
                                    icon: Icons.copy_rounded,
                                    tooltip: 'Copy key',
                                    tiny: true,
                                    onPressed: () => webCopy(
                                        context, s.userApiKey.value, 'API key'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: WebSpace.md),
                              Divider(
                                  height: 1,
                                  color: WebTokens.of(context).border),
                              const SizedBox(height: WebSpace.md),
                            ],
                            for (final k in s.apiKeys)
                              _KeyRow(
                                info: k,
                                busy: s.apiKeyBusy.value,
                                onRevoke: loggedIn
                                    ? () => _deleteKey(context, k)
                                    : null,
                              ),
                          ],
                          Wrap(
                            spacing: WebSpace.sm,
                            runSpacing: WebSpace.sm,
                            children: [
                              WebButton(
                                label: s.hasUserApiKey
                                    ? 'Create another key'
                                    : 'Create key',
                                icon: Icons.add_rounded,
                                busy: s.apiKeyBusy.value,
                                onPressed: loggedIn &&
                                        s.apiKeyCount.value < s.apiKeyLimit.value
                                    ? () => _createKey(context)
                                    : null,
                              ),
                              if (s.hasUserApiKey)
                                WebButton(
                                  label: 'Test key',
                                  icon: Icons.science_outlined,
                                  kind: WebButtonKind.secondary,
                                  busy: s.apiKeyBusy.value,
                                  onPressed: loggedIn
                                      ? () => _testKey(context)
                                      : null,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              right: WebSection(
                title: 'Documentation',
                subtitle: 'Endpoints implemented by this gateway.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _DocBlock(
                      method: 'POST',
                      path: '/chat/completions',
                      title: 'Chat completions',
                      body:
                          'OpenAI-compatible body: model, messages, stream, '
                          'temperature, top_p and max_completion_tokens. '
                          'Streaming uses server-sent events.',
                    ),
                    const SizedBox(height: WebSpace.md),
                    _DocBlock(
                      method: 'GET',
                      path: '/models',
                      title: 'List models',
                      body:
                          'Returns the models your account can access, '
                          'including context size and input/output pricing.',
                    ),
                    const SizedBox(height: WebSpace.md),
                    _DocBlock(
                      method: 'AUTH',
                      path: 'Bearer <api-key>',
                      title: 'Authentication',
                      body:
                          'Send your key in the Authorization header. Keys '
                          'are per account; requests count toward the same '
                          'RPM, token quota and AI credit as the app.',
                    ),
                    const SizedBox(height: WebSpace.md),
                    _DocBlock(
                      method: 'ERR',
                      path: 'HTTP status',
                      title: 'Errors & limits',
                      body:
                          '401 invalid key, 404 unknown model, 429 RPM or '
                          'credit exhausted, 5xx upstream model failure. '
                          'The response body is JSON with an error message.',
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      }),
    );
  }

  /// Cek nyata ke gateway. 401/403 berarti server hidup (butuh key/akses),
  /// sedangkan 503 berarti gateway/upstream bermasalah.
  Future<void> _checkConnection(String base) async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _connectionStatus = 'Checking…';
    });
    try {
      final key = Get.isRegistered<SettingsController>()
          ? Get.find<SettingsController>().userApiKey.value.trim()
          : '';
      final res = await http
          .get(
            Uri.parse('$base/models'),
            headers: key.isEmpty ? {} : {'Authorization': 'Bearer $key'},
          )
          .timeout(const Duration(seconds: 15));
      if (!mounted) return;
      final code = res.statusCode;
      String serverError = '';
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) serverError = (decoded['error'] ?? '').toString();
      } catch (_) {}
      String status;
      if (code == 403 && serverError.toLowerCase().contains('pending deletion')) {
        status = 'API key sedang dalam masa penghapusan. Buat API key baru.';
      } else if (code == 401) {
        status = key.isEmpty
            ? 'Reachable (HTTP 401 — auth required for data)'
            : 'API key tidak valid (HTTP 401).';
      } else if (code == 503 || code == 502 || code == 504) {
        status = 'Gateway error (HTTP $code). Upstream sedang bermasalah.';
      } else if (code == 200) {
        status = 'Connected (HTTP 200). API key berhasil dipakai.';
      } else {
        status = 'Reachable (HTTP $code)${serverError.isNotEmpty ? ' — $serverError' : ''}';
      }
      setState(() => _connectionStatus = status);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _connectionStatus = 'Cannot reach gateway: $e';
      });
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _createKey(BuildContext context) async {
    final s = Get.find<SettingsController>();
    final models = Get.isRegistered<DashboardConfigService>()
        ? Get.find<DashboardConfigService>().models
        : const <AdminModelInfo>[];
    final options = await showWebModal<_KeyOptions>(
      context: context,
      title: 'Create API key',
      subtitle:
          'Beri nama, atur masa berlaku, dan pilih model yang boleh dipakai.',
      maxWidth: 560,
      builder: (ctx) => _CreateKeyDialog(models: models),
    );
    if (options == null || !context.mounted) return;
    final err = await s.createUserApiKey(
      name: options.name,
      expiresAt: options.expiresAt,
      allowedModels: options.allowedModels,
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(err ?? 'API key "${options.name}" created.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _testKey(BuildContext context) async {
    final msg = await Get.find<SettingsController>().testUserApiKey();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _deleteKey(BuildContext context, ApiKeyInfo info) async {
    final s = Get.find<SettingsController>();
    final confirmed = await showWebModal<bool>(
      context: context,
      title: 'Revoke API key?',
      subtitle:
          '"${info.name.isEmpty ? info.prefix : info.name}" (${info.prefix}) '
          'akan dihapus dalam 3 hari.',
      maxWidth: 460,
      builder: (ctx) => Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          WebButton(
            label: 'Cancel',
            kind: WebButtonKind.secondary,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          const SizedBox(width: WebSpace.sm),
          WebButton(
            label: 'Revoke key',
            kind: WebButtonKind.danger,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final err = await s.deleteUserApiKey(id: info.id);
    if (!context.mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err), behavior: SnackBarBehavior.floating),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('API key revoked.')),
      );
    }
  }
}

class _TwoColumn extends StatelessWidget {
  const _TwoColumn({required this.left, required this.right});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 900) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [left, const SizedBox(height: WebSpace.section), right],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 5, child: left),
          const SizedBox(width: WebSpace.xxl),
          Expanded(flex: 4, child: right),
        ],
      );
    });
  }
}

class _DocBlock extends StatelessWidget {
  const _DocBlock({
    required this.method,
    required this.path,
    required this.title,
    required this.body,
  });

  final String method;
  final String path;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final color = switch (method) {
      'POST' => t.green,
      'GET' => t.accent,
      'AUTH' => t.violet,
      _ => t.amber,
    };
    return WebCard(
      padding: const EdgeInsets.all(WebSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              WebBadge(label: method, color: color, dense: true),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  path,
                  style: t.mono.copyWith(fontSize: 12, color: t.textMuted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(title, style: t.title),
          const SizedBox(height: 4),
          Text(body, style: t.small),
        ],
      ),
    );
  }
}

const List<String> _monthNames = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _formatDate(DateTime d) =>
    '${d.day} ${_monthNames[d.month - 1]} ${d.year}';

/// Opsi yang dipilih di dialog pembuatan API key.
class _KeyOptions {
  const _KeyOptions({
    required this.name,
    required this.expiresAt,
    required this.allowedModels,
  });

  final String name;
  final int expiresAt;
  final List<String> allowedModels;
}

/// Satu baris daftar API key aktif: nama, prefix, masa berlaku, model.
class _KeyRow extends StatelessWidget {
  const _KeyRow({
    required this.info,
    required this.busy,
    this.onRevoke,
  });

  final ApiKeyInfo info;
  final bool busy;
  final VoidCallback? onRevoke;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final expiry = info.neverExpires
        ? 'Never expires'
        : '${info.isExpired ? 'Expired' : 'Expires'} '
            '${_formatDate(info.expiresDate!)}';
    final models = info.allowedModels.isEmpty
        ? 'All models'
        : '${info.allowedModels.length} models';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(Icons.vpn_key_outlined, size: 15, color: t.textMuted),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        info.name.isEmpty ? 'API key' : info.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.body.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      info.prefix,
                      style:
                          t.mono.copyWith(fontSize: 11.5, color: t.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text('$expiry · $models', style: t.tiny),
              ],
            ),
          ),
          WebIconButton(
            icon: Icons.delete_outline_rounded,
            tooltip: 'Revoke key',
            tiny: true,
            onPressed: busy ? null : onRevoke,
          ),
        ],
      ),
    );
  }
}

/// Form pembuatan API key: nama, masa berlaku (never/custom), model.
class _CreateKeyDialog extends StatefulWidget {
  const _CreateKeyDialog({required this.models});

  final List<AdminModelInfo> models;

  @override
  State<_CreateKeyDialog> createState() => _CreateKeyDialogState();
}

class _CreateKeyDialogState extends State<_CreateKeyDialog> {
  final _name = TextEditingController();
  final _selected = <String>{};
  String _expiry = 'never';
  DateTime? _customDate;
  String _error = '';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  int get _expiresAt {
    final now = DateTime.now();
    switch (_expiry) {
      case '7':
        return now.add(const Duration(days: 7)).millisecondsSinceEpoch;
      case '30':
        return now.add(const Duration(days: 30)).millisecondsSinceEpoch;
      case '90':
        return now.add(const Duration(days: 90)).millisecondsSinceEpoch;
      case 'custom':
        final d = _customDate;
        if (d == null) return 0;
        return DateTime(d.year, d.month, d.day, 23, 59, 59)
            .millisecondsSinceEpoch;
      default:
        return 0;
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _customDate ?? now.add(const Duration(days: 30)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 3650)),
    );
    if (picked != null) setState(() => _customDate = picked);
  }

  void _toggleModel(String id, bool selected) {
    setState(() {
      if (selected) {
        _selected.add(id);
      } else {
        _selected.remove(id);
      }
    });
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Nama key wajib diisi.');
      return;
    }
    if (_expiry == 'custom' && _customDate == null) {
      setState(() => _error = 'Pilih tanggal kedaluwarsa dulu.');
      return;
    }
    final models = _selected.toList()..sort();
    Navigator.pop(context,
        _KeyOptions(name: name, expiresAt: _expiresAt, allowedModels: models));
  }

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final allSelected = widget.models.isNotEmpty &&
        _selected.length == widget.models.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Key name', style: t.label),
        const SizedBox(height: 6),
        WebField(
          controller: _name,
          hint: 'e.g. CLI laptop',
          icon: Icons.badge_outlined,
        ),
        const SizedBox(height: 16),
        Text('Expiry', style: t.label),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final opt in const [
              ('never', 'Never'),
              ('7', '7 days'),
              ('30', '30 days'),
              ('90', '90 days'),
              ('custom', 'Custom'),
            ])
              WebFilterChip(
                label: opt.$2,
                selected: _expiry == opt.$1,
                onTap: () => setState(() => _expiry = opt.$1),
              ),
          ],
        ),
        if (_expiry == 'custom') ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.event_rounded, size: 15, color: t.textMuted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _customDate == null
                      ? 'Belum ada tanggal dipilih'
                      : _formatDate(_customDate!),
                  style: t.small,
                ),
              ),
              WebButton(
                label: 'Pick date',
                compact: true,
                kind: WebButtonKind.secondary,
                onPressed: _pickDate,
              ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(child: Text('Allowed models', style: t.label)),
            TextButton(
              onPressed: () => setState(() {
                if (allSelected) {
                  _selected.clear();
                } else {
                  _selected
                    ..clear()
                    ..addAll(widget.models.map((m) => m.modelId));
                }
              }),
              child: Text(allSelected ? 'Clear all' : 'Select all',
                  style: t.small),
            ),
          ],
        ),
        Text(
          _selected.isEmpty
              ? 'Semua model diizinkan.'
              : '${_selected.length} model dipilih.',
          style: t.tiny,
        ),
        const SizedBox(height: 6),
        Container(
          constraints: const BoxConstraints(maxHeight: 220),
          decoration: BoxDecoration(
            border: Border.all(color: t.border),
            borderRadius: WebRadius.control,
          ),
          child: widget.models.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text('Belum ada daftar model.', style: t.small),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: widget.models.length,
                  itemBuilder: (ctx, i) {
                    final m = widget.models[i];
                    final checked = _selected.contains(m.modelId);
                    return InkWell(
                      onTap: () => _toggleModel(m.modelId, !checked),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        child: Row(
                          children: [
                            Checkbox(
                              value: checked,
                              onChanged: (v) =>
                                  _toggleModel(m.modelId, v == true),
                            ),
                            Expanded(
                              child: Text(
                                m.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.small,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                m.modelId,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.mono.copyWith(
                                    fontSize: 10.5, color: t.textFaint),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        if (_error.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(_error, style: t.small.copyWith(color: t.red)),
        ],
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            WebButton(
              label: 'Cancel',
              kind: WebButtonKind.secondary,
              onPressed: () => Navigator.pop(context),
            ),
            const SizedBox(width: WebSpace.sm),
            WebButton(
              label: 'Create key',
              icon: Icons.key_rounded,
              onPressed: _submit,
            ),
          ],
        ),
      ],
    );
  }
}
