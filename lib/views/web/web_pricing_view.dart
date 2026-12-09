import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/format.dart' show formatMoney;
import '../../core/ui.dart'
    show AppGroup, AppRow, AppTokens, IconBadge, showAppSheet, showToast, ToastTone;
import '../../core/web_style.dart';
import '../../services/discord_service.dart';
import '../../services/file_safety.dart' show isSafeMediaBytes;
import '../../services/plans_service.dart';
import '../../views/web/web_nav_intent.dart';
import '../../widgets/web/web_ui.dart';

// Tab **Pricing** — daftar paket + pesanan + alur beli.
// Alur: pilih paket → detail → metode (ShopeePay/GoPay) → pesanan pending
// → unggah bukti pembayaran → admin approve.
//
// Semua data dibaca dari `PlansService` (endpoint gateway) — tidak ada mock.

String _fmtIdrGrouped(int v) {
  final s = v.toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return 'Rp${buf.toString()}';
}

class WebPricingView extends StatefulWidget {
  const WebPricingView({super.key});

  @override
  State<WebPricingView> createState() => _WebPricingViewState();
}

class _WebPricingViewState extends State<WebPricingView> {
  late Future<List<PlanInfo>?> _plansFuture;
  late Future<List<PlanOrder>> _ordersFuture;
  StreamSubscription<int>? _changeSub;

  @override
  void initState() {
    super.initState();
    _reload();
    if (Get.isRegistered<PlansService>()) {
      _changeSub = Get.find<PlansService>().changeRevision.listen((_) {
        if (mounted) setState(_reload);
      });
    }
  }

  @override
  void dispose() {
    _changeSub?.cancel();
    super.dispose();
  }

  void _reload() {
    final service = Get.find<PlansService>();
    _plansFuture = service.fetchPlans();
    _ordersFuture = service.fetchOrders();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<PlanInfo>?>(
      future: _plansFuture,
      builder: (context, snapshot) {
        final plans = snapshot.hasData ? snapshot.data : null;
        return WebPage(
          eyebrow: 'Platform',
          title: 'Pricing',
          subtitle:
              'Plans, limited sale and your orders — all from the gateway.',
          actions: [
            WebIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Back to dashboard',
              onPressed: () => WebNavIntent.go(0),
            ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Obx(() {
                final tier = WebNavIntent.pricingTier.value;
                if (tier.isEmpty) return const SizedBox.shrink();
                final label = tier.toUpperCase();
                final t = WebTokens.of(context);
                return Container(
                  padding: const EdgeInsets.all(WebSpace.lg),
                  decoration: BoxDecoration(
                    color: t.accentSoft,
                    borderRadius: WebRadius.card,
                    border: Border.all(color: t.accent.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.lock_open_rounded, size: 18, color: t.accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'A model requires $label. Compare plans below to unlock it.',
                          style: t.body,
                        ),
                      ),
                      WebIconButton(
                        icon: Icons.close_rounded,
                        tooltip: 'Dismiss',
                        tiny: true,
                        onPressed: () => WebNavIntent.pricingTier.value = '',
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: WebSpace.md),
              if (plans == null)
                _PlansUnavailable(
                  onSignIn: () {
                    if (Get.isRegistered<DiscordService>()) {
                      Get.find<DiscordService>().beginLogin();
                    }
                  },
                  onRetry: () => setState(_reload),
                )
              else if (plans.isEmpty)
                WebEmpty(
                  icon: Icons.workspace_premium_outlined,
                  title: 'No plans available',
                  message:
                      'The admin has not published any plan yet. Plans will '
                      'appear here automatically.',
                  action: WebButton(
                    label: 'Refresh',
                    icon: Icons.refresh_rounded,
                    kind: WebButtonKind.secondary,
                    onPressed: () => setState(_reload),
                  ),
                )
              else ...[
                for (final plan in plans) ...[
                  if (plan.isLimitedSale || plan.isSpecialItem)
                    _SaleBanner(plan),
                  _PlanCard(
                    plan: plan,
                    onOpen: () => _showPlanDetail(context, plan),
                  ),
                ],
              ],
              const SizedBox(height: WebSpace.section),
              FutureBuilder<List<PlanOrder>>(
                future: _ordersFuture,
                builder: (context, ordersSnapshot) {
                  final orders = ordersSnapshot.hasData ? ordersSnapshot.data : null;
                  if (orders == null) {
                    return const SizedBox(
                      height: 120,
                      child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                    );
                  }
                  if (orders.isEmpty) {
                    return WebEmpty(
                      icon: Icons.receipt_long_outlined,
                      title: 'No orders yet',
                      message:
                          'Orders you create for credit packs, memberships or '
                          'Discord requests will appear here.',
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final o in orders) _OrderRow(order: o),
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

String _priceLabel(PlanInfo plan) {
  final price = plan.payablePriceIdr;
  return price > 0 ? _fmtIdrGrouped(price) : '—';
}

String _saleLabel(PlanInfo plan) {
  if (plan.isLimitedSale) return 'Limited sale';
  if (plan.isSpecialItem) return 'Special';
  return '';
}

/// Warna biru untuk paket Spesial Item; Limited Sale memakai emas/amber.
const Color _specialBlue = Color(0xFF3B82F6);

class _PlansUnavailable extends StatelessWidget {
  const _PlansUnavailable({
    required this.onSignIn,
    required this.onRetry,
  });

  final VoidCallback onSignIn;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ds = Get.isRegistered<DiscordService>() ? Get.find<DiscordService>() : null;
    final guest = ds == null || ds.sessionUser.value == null;
    return WebEmpty(
      icon: guest ? Icons.login_rounded : Icons.cloud_off_outlined,
      title: guest ? 'Sign in to view plans' : 'Plans could not be loaded',
      message: guest
          ? 'Limited sale and special offers are tied to your account. '
              'Sign in with Discord to see current prices and promotions.'
          : 'The gateway did not return plans. Check your connection or try again.',
      action: Wrap(
        spacing: WebSpace.sm,
        children: [
          if (guest)
            WebButton(label: 'Sign in', icon: Icons.login_rounded, onPressed: onSignIn),
          WebButton(
            label: 'Retry',
            icon: Icons.refresh_rounded,
            kind: WebButtonKind.secondary,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}

class _SaleBanner extends StatefulWidget {
  const _SaleBanner(this.plan);

  final PlanInfo plan;

  @override
  State<_SaleBanner> createState() => _SaleBannerState();
}

class _SaleBannerState extends State<_SaleBanner> {
  Timer? _timer;
  Duration _left = Duration.zero;

  @override
  void initState() {
    super.initState();
    _tick();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _tick() {
    final until = widget.plan.saleUntil;
    if (until <= 0) return;
    final end = DateTime.fromMillisecondsSinceEpoch(until);
    final diff = end.difference(DateTime.now());
    if (mounted) setState(() => _left = diff.isNegative ? Duration.zero : diff);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final plan = widget.plan;
    final countdown = _left == Duration.zero
        ? ''
        : ' ends in ${_left.inHours.toString().padLeft(2, '0')}:'
            '${(_left.inMinutes % 60).toString().padLeft(2, '0')}:'
            '${(_left.inSeconds % 60).toString().padLeft(2, '0')}';
    return Container(
      padding: const EdgeInsets.all(WebSpace.lg),
      decoration: BoxDecoration(
        color: plan.isLimitedSale ? t.amberSoft : t.accentSoft,
        borderRadius: WebRadius.card,
        border: Border.all(
          color: (plan.isLimitedSale ? t.amber : _specialBlue).withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          plan.isLimitedSale
              ? TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0.6, end: 1.0),
                  duration: const Duration(milliseconds: 1400),
                  builder: (context, value, _) => Icon(
                    Icons.card_giftcard_rounded,
                    size: 18,
                    color: t.amber.withValues(alpha: value),
                  ),
                )
              : Icon(Icons.card_giftcard_rounded, size: 18, color: _specialBlue),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  plan.saleEvent.isNotEmpty
                      ? '${plan.saleEvent} · ${plan.name}'
                      : plan.name,
                  style: t.title.copyWith(
                    color: plan.isLimitedSale ? t.amber : _specialBlue,
                  ),
                ),
                const SizedBox(height: 2),
                Text('${_saleLabel(plan)}$countdown', style: t.small),
              ],
            ),
          ),
          WebBadge(
            label: plan.discountPercent > 0
                ? 'Discount ${plan.discountPercent}%'
                : _fmtIdrGrouped(plan.payablePriceIdr),
            color: t.amber,
            dense: true,
          ),
        ],
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.onOpen,
  });

  final PlanInfo plan;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return WebCard(
      onTap: onOpen,
      padding: const EdgeInsets.all(WebSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: t.surfaceAlt,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  plan.isMembership
                      ? Icons.workspace_premium_outlined
                      : plan.isDiscord
                          ? Icons.chat_bubble_outline_rounded
                          : Icons.credit_card_outlined,
                  size: 18,
                  color: t.textMuted,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      plan.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.title.copyWith(fontSize: 14),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      plan.kind == 'membership'
                          ? 'Membership'
                          : plan.kind == 'discord'
                              ? 'Discord request bundle'
                              : 'Credit pack',
                      style: t.tiny,
                    ),
                  ],
                ),
              ),
              if (plan.hasSale)
                WebBadge(
                  label: plan.isSpecialItem ? 'SPECIAL' : 'SALE',
                  color: plan.isSpecialItem ? _specialBlue : t.amber,
                  dense: true,
                ),
            ],
          ),
          const SizedBox(height: WebSpace.md),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              WebBadge(label: _priceLabel(plan), color: t.accent, dense: true),
              if (plan.durationDays > 0)
                WebBadge(label: '${plan.durationDays} days', color: t.textMuted, dense: true),
              if (plan.rpm > 0)
                WebBadge(label: 'RPM ${plan.rpm}', color: t.textMuted, dense: true),
              if (plan.reqQuota > 0)
                WebBadge(label: '${plan.reqQuota} req', color: t.textMuted, dense: true),
              if (plan.limitedStockLeft != null && plan.limitedStockLeft! > 0)
                WebBadge(label: 'Stock ${plan.limitedStockLeft}', color: t.amber, dense: true),
              if (plan.isLimitedStockSoldOut)
                WebBadge(label: 'Sold out', color: t.red, dense: true),
            ],
          ),
          const SizedBox(height: WebSpace.lg),
          Divider(height: 1, color: t.border),
          const SizedBox(height: WebSpace.md),
          Row(
            children: [
              Icon(Icons.info_outline_rounded, size: 15, color: t.textMuted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  plan.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.small,
                ),
              ),
            ],
          ),
          const SizedBox(height: WebSpace.md),
          Align(
            alignment: Alignment.centerRight,
            child: WebButton(
              label: 'View plan',
              compact: true,
              onPressed: onOpen,
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({required this.order});

  final PlanOrder order;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final color = switch (order.status) {
      'paid' => t.green,
      'rejected' => t.red,
      _ => t.amber,
    };
    return WebCard(
      padding:
          const EdgeInsets.fromLTRB(WebSpace.lg, WebSpace.md, WebSpace.lg, WebSpace.md),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  order.planName,
                  style: t.title.copyWith(fontSize: 13),
                ),
                const SizedBox(height: 2),
                Text('Order ${order.id}', style: t.tiny),
                if (order.hasProof)
                  const SizedBox(height: 2),
                if (order.hasProof)
                  Text('Proof uploaded', style: t.tiny.copyWith(color: t.green)),
              ],
            ),
          ),
          WebBadge(label: order.status.toUpperCase(), color: color, dense: true),
        ],
      ),
    );
  }
}

/// Detail modal for a plan: what's included, sale info, and the buy action.
Future<void> _showPlanDetail(
  BuildContext context,
  PlanInfo plan,
) async {
  await showWebModal<void>(
    context: context,
    title: plan.name,
    subtitle: _priceLabel(plan),
    maxWidth: 560,
    builder: (ctx) {
      final t = WebTokens.of(ctx);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(plan.description, style: t.body),
          const SizedBox(height: WebSpace.xl),
          Text("What's included", style: t.h2.copyWith(fontSize: 15)),
          const SizedBox(height: WebSpace.sm),
          _KeyValueRow(label: 'Type', value: plan.kind == 'membership'
              ? 'Membership'
              : plan.kind == 'discord'
                  ? 'Discord request bundle'
                  : 'Credit pack'),
          if (plan.credits > 0)
            _KeyValueRow(label: 'Credits', value: formatMoney(plan.credits)),
          if (plan.tokenBonus > 0)
            _KeyValueRow(label: 'Token bonus', value: '${plan.tokenBonus} token(s)'),
          if (plan.durationDays > 0)
            _KeyValueRow(label: 'Duration', value: '${plan.durationDays} day(s)'),
          if (plan.rpm > 0)
            _KeyValueRow(label: 'RPM', value: '${plan.rpm} req/s'),
          if (plan.reqQuota > 0)
            _KeyValueRow(label: 'Req quota', value: '${plan.reqQuota} req'),
          if (plan.discountPercent > 0)
            _KeyValueRow(label: 'Discount', value: '-${plan.discountPercent}%'),
          if (plan.saleEvent.isNotEmpty)
            _KeyValueRow(label: 'Sale event', value: plan.saleEvent),
          if (plan.limitedStockLeft != null)
            _KeyValueRow(label: 'Stock left', value: '${plan.limitedStockLeft}'),
          const SizedBox(height: WebSpace.xl),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Review the plan details before paying.',
                  style: t.small,
                ),
              ),
              WebButton(
                label: 'Buy now',
                icon: Icons.shopping_cart_outlined,
                onPressed: () {
                  Navigator.pop(ctx);
                  _startBuy(context, plan);
                },
              ),
            ],
          ),
        ],
      );
    },
  );
}

class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(width: 128, child: Text(label, style: t.small)),
          const SizedBox(width: WebSpace.md),
          Expanded(child: Text(value, style: t.body)),
        ],
      ),
    );
  }
}

// ── Buy flow ────────────────────────────────────────────────────────────

Future<void> _startBuy(BuildContext context, PlanInfo plan) async {
  // 1. Method selection (ShopeePay / GoPay).
  final method = await showAppSheet<String>(
    context,
    title: 'Metode pembayaran',
    subtitle: '${plan.name} · ${_priceLabel(plan)}',
    builder: (ctx) => AppGroup(
      dividerIndent: 60,
      children: [
        AppRow(
          icon: Icons.account_balance_wallet_rounded,
          title: 'ShopeePay',
          subtitle: 'Transfer manual ke ACC ShopeePay admin',
          chevron: true,
          onTap: () => Navigator.pop(ctx, 'shopeepay'),
        ),
        AppRow(
          icon: Icons.account_balance_wallet_rounded,
          title: 'GoPay',
          subtitle: 'Transfer manual ke ACC GoPay admin',
          chevron: true,
          onTap: () => Navigator.pop(ctx, 'gopay'),
        ),
      ],
    ),
  );
  if (method == null || !context.mounted) return;

  // 2. Create the order (status pending).
  final response = await Get.find<PlansService>().createOrder(plan.id, method);
  if (!context.mounted) return;
  final result = response.result;
  if (result == null) {
    showToast(
      'Gagal membuat pesanan',
      response.error ?? 'Periksa koneksi lalu coba lagi.',
      tone: ToastTone.error,
    );
    return;
  }
  // 3. Payment sheet: wallets + upload proof.
  await _showPaymentSheet(context, plan, result);
}

Future<void> _showPaymentSheet(
  BuildContext context,
  PlanInfo plan,
  PlanOrderResult result,
) async {
  return showAppSheet<void>(
    context,
    title: 'Pembayaran',
    subtitle: '${plan.name} · ${_priceLabel(plan)}',
    builder: (ctx) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          result.message.isNotEmpty
              ? result.message
              : 'Transfer sebelum pesanan ditutup. Setelah itu unggah '
                  'bukti pembayaran di bawah.',
          style: AppTokens.of(ctx).caption,
        ),
        const SizedBox(height: 12),
        for (final w in result.wallets) ...[
          const SizedBox(height: 6),
          _WalletRow(ctx: ctx, w: w),
        ],
        const SizedBox(height: 14),
        SizedBox(
          height: 44,
          child: FilledButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              await _pickAndUploadProof(context, result.order.id);
            },
            icon: const Icon(Icons.upload_file_outlined),
            label: const Text('Unggah bukti pembayaran'),
          ),
        ),
      ],
    ),
  );
}

class _WalletRow extends StatelessWidget {
  const _WalletRow({required this.ctx, required this.w});

  final BuildContext ctx;
  final PlanWallet w;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Container(
      decoration: BoxDecoration(color: t.fill, borderRadius: BorderRadius.circular(14)),
      padding: const EdgeInsets.all(12),
      child: Row(children: [
        IconBadge(
          w.type == 'shopeepay' ? Icons.storefront_outlined : Icons.phone_android_outlined,
          size: 20,
          color: t.muted,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(w.label, style: t.caption.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              SelectableText(
                w.account,
                style: GoogleFonts.inter(
                    fontSize: 15, fontWeight: FontWeight.w700, color: t.text),
              ),
              if (w.note.isNotEmpty)
                Text('A/N ${w.note}', style: t.caption),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Salin nomor',
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: w.account));
            showToast('Tersimpan', '${w.label} ${w.account} tersalin.', tone: ToastTone.success);
          },
          icon: const Icon(Icons.copy_all_outlined, size: 20),
        ),
      ]),
    );
  }
}

Future<void> _pickAndUploadProof(BuildContext context, String orderId) async {
  final mode = await showAppSheet<String>(
    context,
    title: 'Unggah bukti',
    subtitle: 'Pilih foto atau video bukti pembayaran',
    builder: (ctx) => AppGroup(
      dividerIndent: 60,
      children: [
        AppRow(
          icon: Icons.photo_camera_outlined,
          title: 'Foto',
          subtitle: 'JPEG/PNG/WebP — maksimal ~320 KB',
          chevron: true,
          onTap: () => Navigator.pop(ctx, 'image'),
        ),
        AppRow(
          icon: Icons.videocam_outlined,
          title: 'Video',
          subtitle: 'MP4/WebM/MOV — maksimal ~1.5 MB',
          chevron: true,
          onTap: () => Navigator.pop(ctx, 'video'),
        ),
      ],
    ),
  );
  if (mode == null || !context.mounted) return;

  try {
    final picker = ImagePicker();
    XFile? file;
    if (mode == 'image') {
      file = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 60,
      );
    } else {
      file = await picker.pickVideo(
        source: ImageSource.gallery,
        maxDuration: const Duration(seconds: 30),
      );
    }
    if (file == null) return;
    final safetyBytes = await file.readAsBytes();
    if (!isSafeMediaBytes(safetyBytes, video: mode == 'video')) {
      if (context.mounted) {
        showToast('Berkas ditolak',
            'Isi berkas bukan gambar/video yang valid (JPG/PNG/WebP/MP4) atau mengandung konten berbahaya.',
            tone: ToastTone.error);
      }
      return;
    }
    final mime = file.name.toLowerCase().endsWith('.png')
        ? 'image/png'
        : mode == 'video'
            ? 'video/mp4'
            : 'image/jpeg';
    final dataUrl = 'data:$mime;base64,${base64Encode(safetyBytes)}';
    final ok = await Get.find<PlansService>().uploadProof(orderId, dataUrl);
    if (!context.mounted) return;
    showToast(
      ok ? 'Bukti terkirim' : 'Gagal mengunggah bukti',
      ok
          ? 'Pesanan menunggu persetujuan admin.'
          : 'Periksa koneksi lalu coba lagi.',
      tone: ok ? ToastTone.success : ToastTone.error,
    );
  } catch (_) {
    if (context.mounted) {
      showToast('Gagal unggah', 'Tidak bisa membaca file.', tone: ToastTone.error);
    }
  }
}
