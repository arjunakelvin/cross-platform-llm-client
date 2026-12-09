import 'package:get/get.dart';

import '../../controllers/home_controller.dart';

/// Cross-page navigation intent for the web shell.
///
/// A locked model card can request "show me the PRO plan" before switching to
/// the pricing tab. The pricing page reads (and clears) this value so the
/// upgrade path is one click instead of a dead end.
class WebNavIntent {
  WebNavIntent._();

  static final RxString pricingTier = ''.obs;

  static void openPricing({String? tier}) {
    pricingTier.value = (tier ?? '').trim().toLowerCase();
    if (Get.isRegistered<HomeController>()) {
      Get.find<HomeController>().changeTab(HomeController.plansTab);
    }
  }
}
