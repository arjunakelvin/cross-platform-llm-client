import 'dart:convert';
import 'package:crypto/crypto.dart';

/// Cek hash SHA-256 token admin yang dipakai dashboard.
///
/// Token admin TIDAK boleh ditaruh di source — masukkan lewat environment:
///   ADMIN_KEY=<token> dart run tool/hash_check.dart
void main() {
  const expected =
      '571831742422fe866cb965f4a560a692cbb05a53bf10c93b890fa718ce14779c';
  const token = String.fromEnvironment('ADMIN_KEY');
  if (token.isEmpty) {
    print('Set ADMIN_KEY dulu: ADMIN_KEY=<token> dart run tool/hash_check.dart');
    return;
  }
  final hash = sha256.convert(utf8.encode(token)).toString();
  print('computed: $hash');
  print('expected: $expected');
  print('match: ${hash == expected}');
}
