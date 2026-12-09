import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;

import '../../controllers/settings_controller.dart';
import '../../core/web_style.dart';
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
          onPressed: s.isLoggedInForApiKey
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
                                      size: 16, color: WebTokens.of(context).green),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SelectableText(
                                        _showKey && s.userApiKey.value.isNotEmpty
                                            ? s.userApiKey.value
                                            : '${s.userApiKeyPrefix.value}••••••••••••',
                                        maxLines: 1,
                                        style: WebTokens.of(context).mono
                                            .copyWith(fontSize: 12.5),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Keep this secret. Rotate it if it leaks.',
                                        style: WebTokens.of(context).tiny,
                                      ),
                                    ],
                                  ),
                                ),
                                if (s.userApiKey.value.isNotEmpty)
                                  WebIconButton(
                                    icon: _showKey
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    tooltip:
                                        _showKey ? 'Hide key' : 'Show key',
                                    tiny: true,
                                    onPressed: () =>
                                        setState(() => _showKey = !_showKey),
                                  ),
                                const SizedBox(width: 6),
                                WebIconButton(
                                  icon: Icons.copy_rounded,
                                  tooltip: 'Copy key',
                                  tiny: true,
                                  onPressed: s.userApiKey.value.isEmpty
                                      ? null
                                      : () => webCopy(
                                          context,
                                          s.userApiKey.value,
                                          'API key'),
                                ),
                              ],
                            ),
                            const SizedBox(height: WebSpace.md),
                            Divider(height: 1, color: WebTokens.of(context).border),
                            const SizedBox(height: WebSpace.md),
                          ],
                          Wrap(
                            spacing: WebSpace.sm,
                            runSpacing: WebSpace.sm,
                            children: [
                              if (!s.hasUserApiKey)
                                WebButton(
                                  label: 'Create key',
                                  icon: Icons.add_rounded,
                                  busy: s.apiKeyBusy.value,
                                  onPressed:
                                      loggedIn ? () => _createKey(context) : null,
                                )
                              else ...[
                                WebButton(
                                  label: 'Test key',
                                  icon: Icons.science_outlined,
                                  kind: WebButtonKind.secondary,
                                  busy: s.apiKeyBusy.value,
                                  onPressed: loggedIn
                                      ? () => _testKey(context)
                                      : null,
                                ),
                                WebButton(
                                  label: 'Revoke',
                                  icon: Icons.delete_outline_rounded,
                                  kind: WebButtonKind.danger,
                                  onPressed: loggedIn
                                      ? () => _deleteKey(context)
                                      : null,
                                ),
                              ],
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
    final err = await s.createUserApiKey();
    if (!context.mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err), behavior: SnackBarBehavior.floating),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('API key created.')),
    );
  }

  Future<void> _testKey(BuildContext context) async {
    final msg = await Get.find<SettingsController>().testUserApiKey();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _deleteKey(BuildContext context) async {
    final s = Get.find<SettingsController>();
    final confirmed = await showWebModal<bool>(
      context: context,
      title: 'Revoke API key?',
      subtitle: 'Existing integrations will stop working immediately.',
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
    final err = await s.deleteUserApiKey();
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
