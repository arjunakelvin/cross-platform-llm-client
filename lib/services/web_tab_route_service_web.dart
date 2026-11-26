import 'dart:async';
import 'dart:html' as html;

/// URL hash untuk tab utama. Pakai prefix `tab/` supaya tidak bentrok dengan
/// route bernama (`#/log`, `#/portfolio`, dll.) yang dipakai GetX.
const _tabPaths = <String>[
  'tab/chat',
  'tab/models',
  'tab/plans',
  'tab/settings',
];

/// Sync tab aplikasi dengan address bar browser (web only).
class WebTabRouteService {
  static final WebTabRouteService instance = WebTabRouteService._();

  final StreamController<int> _changes = StreamController<int>.broadcast();

  WebTabRouteService._() {
    void changed() {
      final tab = tabFromHash();
      if (tab != null) _changes.add(tab);
    }

    html.window.onHashChange.listen((_) => changed());
    html.window.onPopState.listen((_) => changed());
  }

  Stream<int> get onTabHashChanged => _changes.stream;

  int? tabFromHash() {
    var hash = html.window.location.hash;
    if (hash.startsWith('#')) hash = hash.substring(1);
    while (hash.startsWith('/')) hash = hash.substring(1);
    final index = _tabPaths.indexOf(hash);
    if (index < 0) return null;
    // Web tidak punya tab Code; indeks tools sudah sesuai [_tabPaths].
    return index;
  }

  void setTabHash(int index, {bool replace = false}) {
    if (index < 0 || index >= _tabPaths.length) return;
    final url = '#${_tabPaths[index]}';
    if (replace) {
      html.window.history.replaceState(null, '', url);
    } else {
      html.window.history.pushState(null, '', url);
    }
  }
}
