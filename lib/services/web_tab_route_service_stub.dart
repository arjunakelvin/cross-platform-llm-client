/// Stub native — tidak ada URL/hash di desktop/mobile.
class WebTabRouteService {
  static final WebTabRouteService instance = WebTabRouteService._();
  WebTabRouteService._();

  int? tabFromHash() => null;
  void setTabHash(int index, {bool replace = false}) {}
  Stream<int> get onTabHashChanged => const Stream<int>.empty();
}
