// Layanan paket berbayar (credit pack & membership VIP/Pro).
//
// Alur: user memilih paket → worker memvalidasi dan membuat pesanan
// (status `pending`) → user mentransfer ke wallet ShopeePay/GoPay admin
// → user mengunggah bukti (base64) → admin approve di dashboard →
// kredit/token/tier otomatis ditambahkan ke akun oleh worker.

import 'dart:convert';

import 'package:get/get.dart';
import 'package:http/http.dart' as http;

import '../core/constants.dart';
import '../core/api_origin.dart';
import 'hive_service.dart';
import 'secure_key_store.dart';

class PlanInfo {
  const PlanInfo({
    required this.id,
    required this.name,
    required this.kind,
    required this.priceIdr,
    required this.credits,
    required this.tokenBonus,
    required this.tier,
    required this.dailyReqLimit,
    required this.durationDays,
    required this.description,
    this.rpm = 0,
    this.discountPercent = 0,
    this.saleType = '',
    this.saleEvent = '',
    this.saleUntil = 0,
    this.saleActive = false,
    this.finalPriceIdr = 0,
    this.saleStock = 0,
    this.saleStockSold = 0,
    this.saleStockLeft,
    this.reqQuota = 0,
  });

  final String id;
  final String name;
  final String kind; // 'credit' | 'membership' | 'discord'
  final int priceIdr; // harga asli dalam rupiah
  final double credits; // kredit ($) yang ditambahkan ke akun
  final int tokenBonus; // token yang ditambahkan ke saldo token
  final String tier; // 'none' | 'vip' | 'pro'
  final int dailyReqLimit; // legacy: 0 = tidak diubah (tidak dipakai menghitung RPM)
  final int durationDays; // masa aktif membership (hari); 0 = bukan membership
  final String description;
  final int rpm; // RPM untuk tier membership (dari konfigurasi dashboard); 0 = bukan membership
  // Diskon / limited sale event (dari gateway):
  final int discountPercent; // 0–99; 0 = tanpa diskon
  /// Tipe promo dari dashboard: `''` (tidak ada), `'limited'` (Limited Sale)
  /// atau `'special'` (Spesial Item).
  final String saleType;
  final String saleEvent; // nama event terbatas, mis. "Harbolnas 11.11"
  final int saleUntil; // epoch ms batas akhir event; 0 = berlaku terus
  final bool saleActive; // gateway menghitung aktif/tidaknya
  final int finalPriceIdr; // harga setelah diskon (0 = belum dihitung)
  // Stok Limited Sale (dari gateway):
  final int saleStock; // 0 = tak terbatas
  final int saleStockSold; // terjual pada sale aktif
  final int? saleStockLeft; // sisa stok; null = tak terbatas / sale tidak aktif
  final int reqQuota; // request bot Discord yang dibeli (per channel)

  bool get isMembership => kind == 'membership';
  bool get isDiscord => kind == 'discord';

  /// Harga yang benar-benar harus dibayar user.
  int get payablePriceIdr =>
      saleActive && finalPriceIdr > 0 ? finalPriceIdr : priceIdr;

  /// Sale terbatas dengan diskon % + batas waktu / nama event (kartu emas).
  bool get isLimitedSale =>
      saleActive &&
      saleType != 'special' &&
      discountPercent > 0 &&
      (saleEvent.isNotEmpty || saleUntil > 0);

  /// **Spesial Item**: harga yang tertera sudah harga promo — tanpa kolom
  /// diskon & tanpa durasi (kartu biru + kembang api).
  bool get isSpecialItem => saleActive && saleType == 'special';

  /// Minimal satu jenis promo tampil di kartu (dipakai badge nav).
  bool get hasSale => isLimitedSale || isSpecialItem;

  /// Sisa stok limited sale — hanya saat sale aktif & stok terbatas.
  int? get limitedStockLeft =>
      (saleActive && saleStock > 0) ? (saleStockLeft ?? 0) : null;

  /// `true` kalau stok limited sale sudah habis.
  bool get isLimitedStockSoldOut =>
      saleActive && saleStock > 0 && (saleStockLeft ?? 0) <= 0;

  factory PlanInfo.fromMap(Map<String, dynamic> map) => PlanInfo(
        id: (map['id'] ?? '').toString(),
        name: (map['name'] ?? '').toString(),
        kind: (map['kind'] ?? 'credit').toString().toLowerCase(),
        priceIdr: toInt(map['priceIdr']),
        credits: toDouble(map['credits']),
        tokenBonus: toInt(map['tokenBonus']),
        tier: (map['tier'] ?? 'none').toString().toLowerCase(),
        dailyReqLimit: toInt(map['dailyReqLimit']),
        durationDays: toInt(map['durationDays']),
        description: (map['description'] ?? '').toString(),
        rpm: toInt(map['rpm']),
        discountPercent: toInt(map['discountPercent']),
        saleType: (map['saleType'] ?? '').toString().toLowerCase(),
        saleEvent: (map['saleEvent'] ?? '').toString(),
        saleUntil: toInt(map['saleUntil']),
        saleActive: map['saleActive'] == true,
        finalPriceIdr: toInt(map['finalPriceIdr']),
        saleStock: toInt(map['saleStock']),
        saleStockSold: toInt(map['saleStockSold']),
        saleStockLeft:
            map['saleStockLeft'] is num ? toInt(map['saleStockLeft']) : null,
        reqQuota: toInt(map['reqQuota']),
      );

  static int toInt(dynamic v) =>
      v is num ? v.toInt() : int.tryParse(v?.toString() ?? '') ?? 0;
  static double toDouble(dynamic v) =>
      v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? 0;
}

class PlanWallet {
  const PlanWallet({
    required this.type,
    required this.label,
    required this.account,
    required this.note,
  });

  final String type;
  final String label;
  final String account;
  final String note;

  factory PlanWallet.fromMap(Map<String, dynamic> map) => PlanWallet(
        type: (map['type'] ?? '').toString(),
        label: (map['label'] ?? map['type'] ?? '').toString(),
        account: (map['account'] ?? '').toString(),
        note: (map['note'] ?? '').toString(),
      );
}

class PlanOrder {
  const PlanOrder({
    required this.id,
    required this.planId,
    required this.planName,
    required this.priceIdr,
    required this.method,
    required this.status,
    required this.hasProof,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String planId;
  final String planName;
  final int priceIdr;
  final String method;
  final String status; // 'pending' | 'paid' | 'rejected'
  final bool hasProof;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory PlanOrder.fromMap(Map<String, dynamic> map) => PlanOrder(
        id: (map['id'] ?? '').toString(),
        planId: (map['planId'] ?? '').toString(),
        planName: (map['planName'] ?? map['planId'] ?? '').toString(),
        priceIdr: PlanInfo.toInt(map['priceIdr']),
        method: (map['method'] ?? '').toString(),
        status: (map['status'] ?? 'pending').toString().toLowerCase(),
        hasProof: map['hasProof'] == true,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
            PlanInfo.toInt(map['createdAt'])),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
            PlanInfo.toInt(map['updatedAt'])),
      );
}

/// Respons `POST /api/gateway/plans/order`: hasil sukses, `result`, atau
/// pesan gagal, `error` (pesan dari server, Bahasa Indonesia).
class PlanOrderResponse {
  const PlanOrderResponse({this.result, this.error});

  final PlanOrderResult? result;
  final String? error;
}

class PlanOrderResult {
  const PlanOrderResult({
    required this.order,
    required this.wallets,
    this.message = '',
  });

  final PlanOrder order;
  final List<PlanWallet> wallets;
  final String message;
}

/// Server Discord yang didaftarkan admin — dipakai saat membeli req Discord.
class DiscordServerInfo {
  const DiscordServerInfo({required this.id, required this.name, this.icon = ''});

  final String id;
  final String name;
  final String icon;

  factory DiscordServerInfo.fromMap(Map<String, dynamic> m) =>
      DiscordServerInfo(
        id: (m['id'] ?? '').toString(),
        name: (m['name'] ?? '').toString(),
        icon: (m['icon'] ?? '').toString(),
      );
}

/// Mengambil & mengirim data paket berbayar lewat gateway.
///
/// Semua endpoint memerlukan sesi login (Authorization: Bearer <session>).
class PlansService extends GetxService {
  /// `true` kalau minimal ada satu paket yang sedang sale (Limited Sale atau
  /// Super Sale) di gateway — dipakai badge "SALE" di tombol nav Subscribe.
  /// Badge baru muncul kalau sale sedang aktif; kalau tidak, tetap bersih.
  final RxBool anySaleActive = false.obs;

  /// Naik setiap kali paket/pesanan berubah (order dibuat, bukti diunggah,
  /// admin approve). Dipakai semua tampilan Subscribe supaya tidak ada view
  /// yang menampilkan data lama.
  final RxInt changeRevision = 0.obs;

  void notifyChanged() => changeRevision.value++;

  /// Daftar paket yang tersedia (hanya yang aktif).
  Future<List<PlanInfo>?> fetchPlans() async {
    final data = await _getJson('/api/gateway/plans');
    final list = data?['data'];
    if (list is! List) {
      anySaleActive.value = false;
      return null;
    }
    final plans = list
        .whereType<Map>()
        .map((e) => PlanInfo.fromMap(Map<String, dynamic>.from(e)))
        .where((p) => p.id.isNotEmpty)
        .toList();
    anySaleActive.value = plans.any((p) => p.hasSale);
    return plans;
  }

  /// Server Discord yang terdaftar di dashboard admin.
  Future<List<DiscordServerInfo>> fetchDiscordServers() async {
    final data = await _getJson('/api/gateway/discord-servers');
    final list = data?['data'];
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((e) =>
            DiscordServerInfo.fromMap(Map<String, dynamic>.from(e)))
        .where((s) => s.id.isNotEmpty)
        .toList();
  }

  /// Buat pesanan pembelian paket. [method] harus `shopeepay` atau `gopay`.
  /// Untuk paket Discord cukup kirim [discordGuildId] (+ nama dari daftar
  /// admin). User/channel tidak dipakai lagi.
  Future<PlanOrderResponse> createOrder(
    String planId,
    String method, {
    String? discordGuildId,
    String? discordServerName,
  }) async {
    try {
      final token = _authToken;
      final res = await http
          .post(
            Uri.parse('$_origin/api/gateway/plans/order'),
            headers: {
              'Content-Type': 'application/json',
              if (token.isNotEmpty) 'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'planId': planId,
              'method': method,
              if (discordGuildId != null) 'discordGuildId': discordGuildId,
              if (discordServerName != null)
                'discordServerName': discordServerName,
            }),
          )
          .timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(res.body);
      if (res.statusCode == 200 || res.statusCode == 201) {
        if (decoded is Map) {
          final rawOrder = decoded['order'];
          final rawWallets = decoded['wallets'];
          if (rawOrder is Map) {
            notifyChanged();
            return PlanOrderResponse(
              result: PlanOrderResult(
                order: PlanOrder.fromMap(Map<String, dynamic>.from(rawOrder)),
                wallets: rawWallets is List
                    ? rawWallets
                        .whereType<Map>()
                        .map((e) =>
                            PlanWallet.fromMap(Map<String, dynamic>.from(e)))
                        .toList()
                    : const [],
                message: (decoded['message'] ?? '').toString(),
              ),
            );
          }
        }
        return const PlanOrderResponse(error: 'Gagal membuat pesanan.');
      }
      // Tampilkan alasan dari server (mis. sudah memiliki paket aktif).
      final error = decoded is Map ? (decoded['error'] ?? '').toString() : '';
      return PlanOrderResponse(
        error: error.isNotEmpty
            ? error
            : 'Gagal membuat pesanan (kode ${res.statusCode}).',
      );
    } catch (_) {
      return const PlanOrderResponse(
        error: 'Koneksi gagal. Periksa internet lalu coba lagi.',
      );
    }
  }

  /// Unggah bukti pembayaran (data URL `data:image/...;base64,...`).
  Future<bool> uploadProof(String orderId, String dataUrl) async {
    final res = await _post('/api/gateway/plans/order/proof', {
      'orderId': orderId,
      'dataUrl': dataUrl,
    });
    final ok = res != null && res['ok'] == true;
    if (ok) notifyChanged();
    return ok;
  }

  /// Riwayat pesanan milik user ini.
  Future<List<PlanOrder>> fetchOrders() async {
    final data = await _getJson('/api/gateway/plans/orders');
    final list = data?['orders'];
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((e) => PlanOrder.fromMap(Map<String, dynamic>.from(e)))
        .toList();
  }

  // ─── helper HTTP ───────────────────────────────────────────────

  String get _origin {
    final override = AppConstants.apiOriginOverride.trim();
    if (override.isNotEmpty) return override.replaceAll(RegExp(r'/+$'), '');
    return resolveApiOrigin();
  }

  String get _sessionToken => (Get.find<HiveService>()
              .getSetting<String>(AppConstants.keyDiscordSessionToken) ??
          '')
      .trim();

  /// Sesi Discord lebih diutamakan. Kalau tidak ada (mis. sesi kedaluwarsa),
  /// AI API key milik akun juga diterima worker untuk endpoint `/api/gateway/*`.
  String get _authToken {
    final session = _sessionToken;
    if (session.isNotEmpty) return session;
    if (Get.isRegistered<SecureKeyStore>()) {
      return Get.find<SecureKeyStore>()
          .read(AppConstants.keyUserApiKey)
          .trim();
    }
    return '';
  }

  Future<Map<String, dynamic>?> _getJson(String path) async {
    try {
      final token = _authToken;
      final res = await http
          .get(
            Uri.parse('$_origin$path'),
            headers: token.isEmpty ? {} : {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> _post(
      String path, Map<String, dynamic> body) async {
    try {
      final token = _authToken;
      final res = await http
          .post(
            Uri.parse('$_origin$path'),
            headers: {
              'Content-Type': 'application/json',
              if (token.isNotEmpty) 'Authorization': 'Bearer $token',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(res.body);
      if (decoded is! Map) return null;
      if (res.statusCode != 200 && res.statusCode != 201) return null;
      return Map<String, dynamic>.from(decoded);
    } catch (_) {
      return null;
    }
  }
}
