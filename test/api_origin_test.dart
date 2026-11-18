// Regression test: startup desktop tidak boleh mati karena `Uri.base.origin`.
//
// Bug yang pernah terjadi: di Windows `Uri.base` berbentuk `file:///...` dan
// `Uri.origin` melempar `Bad state: Origin is only applicable schemes http and
// https`. Error itu terjadi sebelum `runApp` sehingga window tidak pernah
// tampil. Semua origin backend sekarang lewat `resolveApiOrigin()`.

import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/core/api_origin.dart';
import 'package:privatelm/core/constants.dart';

void main() {
  test('resolveApiOrigin tidak melempar saat Uri.base berupa file://', () {
    expect(Uri.base.scheme, isNot(anyOf('http', 'https')));
    expect(resolveApiOrigin(), AppConstants.webOrigin);
  });

  test('resolveApiOrigin selalu mengembalikan origin tanpa garis miring akhir',
      () {
    final origin = resolveApiOrigin();
    expect(origin, isNotEmpty);
    expect(origin.endsWith('/'), isFalse);
    expect(Uri.parse(origin).scheme, 'https');
  });
}
