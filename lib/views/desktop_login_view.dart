import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;

import '../core/api_origin.dart';
import '../core/desktop_login_code.dart';
import '../core/ui.dart';
import '../services/dashboard_config_service.dart';
import '../services/discord_service.dart';

/// Halaman persetujuan login desktop.
///
/// Dipanggil Orca dengan `?code=<device-code>`. User melihat profil Discord
/// yang sedang login di web, lalu menyetujui sesi untuk desktop.
class DesktopLoginView extends StatefulWidget {
  const DesktopLoginView({super.key});

  @override
  State<DesktopLoginView> createState() => _DesktopLoginViewState();
}

class _DesktopLoginViewState extends State<DesktopLoginView> {
  final _discord = Get.find<DiscordService>();
  late final String _code;
  late final bool _approvedByCallback;
  Map<String, String> get _params {
    final u = Uri.base;
    if (u.queryParameters.isNotEmpty) return u.queryParameters;
    final parts = u.fragment.split('?');
    return parts.length < 2
        ? const <String, String>{}
        : Uri.splitQueryString(parts.sublist(1).join('?'));
  }
  bool _busy = false;
  bool _done = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _code = initialDesktopLoginCode.isNotEmpty
        ? initialDesktopLoginCode
        : (Uri.base.queryParameters['code'] ?? '');
    if (!_approvedByCallback &&
        _code.isNotEmpty &&
        _discord.sessionUser.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _approve());
    }
    _approvedByCallback = _params['approved'] == '1';
  }

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await _discord.beginLoginWithState('pbdesktop:$_code');
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) _error = 'Discord login belum siap. Coba muat ulang halaman.';
    });
  }

  Future<void> _approve() async {
    if (_done || _code.isEmpty || _discord.sessionToken.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await http.post(
        Uri.parse('${resolveApiOrigin()}/api/auth/desktop/approve'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'code': _code,
          'sessionToken': _discord.sessionToken,
        }),
      );
      if (!mounted) return;
      if (res.statusCode == 200) {
        setState(() => _done = true);
      } else {
        setState(() => _error = 'Gagal menyetujui: ${res.statusCode}');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Gagal menyetujui: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final user = _discord.sessionUser.value;
    final account = _discord.sessionAccount.value;
    final loggedIn = user != null;
    final tier = account?.tier ??
        (Get.isRegistered<DashboardConfigService>()
            ? Get.find<DashboardConfigService>().requestQuota.value?.tier
            : null) ??
        '';

    return Scaffold(
      backgroundColor: t.bg,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: AppCard(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(children: [
                    StatusDot(_done || _approvedByCallback
                        ? t.green
                        : (loggedIn ? t.green : t.orange),
                        size: 8),
                    const SizedBox(width: 8),
                    Text('Login desktop', style: t.small),
                  ]),
                  const SizedBox(height: 12),
                  Text(
                    _done || _approvedByCallback
                        ? 'Login berhasil'
                        : (loggedIn ? 'Setujui perangkat ini' : 'Login dulu'),
                    style: t.title.copyWith(fontSize: 20, letterSpacing: -0.4),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _done || _approvedByCallback
                        ? 'Kamu bisa kembali ke aplikasi desktop. Jendela ini '
                            'bisa ditutup.'
                        : (loggedIn
                            ? 'Akun di bawah ini akan dipakai oleh desktop.'
                            : 'Masuk dengan Discord untuk menyetujui aplikasi '
                                'desktop.'),
                    style: t.caption,
                  ),
                  if (loggedIn) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: t.fill,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: t.hairline, width: 0.5),
                      ),
                      child: Row(children: [
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: const Color(0xFF5865F2),
                          child: Text(
                            (user.username).isEmpty
                                ? '?'
                                : user.username.substring(0, 1).toUpperCase(),
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(user.username,
                                  style: t.body.copyWith(
                                      fontWeight: FontWeight.w600)),
                              Text(
                                [
                                  'ID ${user.id}',
                                  if (tier.isNotEmpty) 'Tier $tier',
                                ].join(' · '),
                                style: t.caption,
                              ),
                            ],
                          ),
                        ),
                      ]),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: PrimaryButton(
                        label: 'Setujui login desktop',
                        busy: _busy,
                        onPressed: _approve,
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: PrimaryButton(
                        label: 'Login dengan Discord',
                        busy: _busy,
                        onPressed: _login,
                      ),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: t.caption.copyWith(color: t.red)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
