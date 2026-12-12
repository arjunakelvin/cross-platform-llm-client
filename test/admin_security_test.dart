import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  String read(String path) => File(path).readAsStringSync();

  test('admin key tidak disimpan di sessionStorage/localStorage', () {
    final js = read('web/admin/admin.js');
    expect(js, isNot(contains("sessionStorage.getItem('pb_admin_key'")));
    expect(js, isNot(contains("sessionStorage.setItem('pb_admin_key'")));
    expect(js, isNot(contains("localStorage.getItem('pb_admin_key'")));
    expect(js, contains('let adminKey = \'\';'));
    // Secret dihapus dari DOM setelah login & saat logout.
    expect(js, contains("\$('adminKey').value = ''"));
  });

  test('config admin tidak mengirim nilai secret ke browser', () {
    final worker = read('proxy/cloudflare-worker.js');
    expect(worker, contains("botSecretKey: ''"));
    expect(worker, contains("localCloudKey: ''"));
    expect(worker, contains("managerSecretKey: ''"));
    expect(worker, contains('hasBotSecret: !!config.botSecretKey'));
    expect(worker, contains('hasLocalCloudKey:'));
    expect(worker, contains('hasManagerSecretKey:'));
  });

  test('secret bot tidak diterima dari query string', () {
    final worker = read('proxy/cloudflare-worker.js');
    expect(worker, isNot(contains("url.searchParams.get('key')")));
  });

  test('CORS tidak memakai wildcard / semua github.io', () {
    final worker = read('proxy/cloudflare-worker.js');
    expect(worker, isNot(contains(r'/^https:\/\/[a-z0-9_-]+\.github\.io$/i')));
    expect(worker, contains("origin === 'https://arjunakelvin.github.io'"));
    final proxy = read('web/api/index.js');
    expect(proxy, isNot(contains("res.setHeader('Access-Control-Allow-Origin', '*')")));
    final forwarder = read('web/api/worker.js');
    expect(forwarder, isNot(contains("res.setHeader('Access-Control-Allow-Origin', '*')")));
  });

  test('daftar server & model tidak membocorkan key', () {
    final worker = read('proxy/cloudflare-worker.js');
    expect(worker, contains('hasManagerKey = !!String(out.managerKey'));
    expect(worker, contains('delete out.managerKey'));
    expect(worker, contains("apiKey: ''"));
  });

  test('fmtProofCell meloloskan src lewat escapeAttr', () {
    final js = read('web/admin/admin.js');
    expect(js, isNot(contains("src=\"' + src + '\"")));
    expect(js, contains("src=\"' + escapeAttr(src) + '\""));
  });
}
