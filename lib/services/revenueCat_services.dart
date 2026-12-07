import 'dart:io';
import 'package:chatter_bee/config/app_url.dart';
import 'package:chatter_bee/services/api_client.dart';
import 'package:chatter_bee/services/storage/secure_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

class RevenueCatService {
  static const String _entitlementId = 'ChaterBee_Pro';

  RevenueCatService._();
  static final RevenueCatService instance = RevenueCatService._();

  bool _configured = false;
  bool get isConfigured => _configured;

  Future<void> init() async {
    final androidKey = dotenv.env['RC_ANDROID_PUBLIC_KEY'] ?? '';
    final iosKey = dotenv.env['RC_IOS_PUBLIC_KEY'] ?? '';
    final apiKey = Platform.isAndroid ? androidKey : iosKey;

    if (apiKey.isEmpty) {
      debugPrint('[RC] API key is empty in .env. Purchases will stay off.');
      return;
    }
    await Purchases.setLogLevel(
      kDebugMode ? LogLevel.debug : LogLevel.error,
    );

    // Already logged-in users (app restart) start identified, not anonymous.
    final storedUserId = await SecureStorageService().getUserId();
    final config = PurchasesConfiguration(apiKey);
    if (storedUserId != null && storedUserId.isNotEmpty) {
      config.appUserID = storedUserId;
    }
    await Purchases.configure(config);
    _configured = true;
  }

  /// Identify the backend user in RevenueCat (call after login / account switch).
  Future<void> logIn(String userId) async {
    if (!_configured || userId.isEmpty) return;
    try {
      final result = await Purchases.logIn(userId);
      debugPrint('[RC] logIn → $userId (created: ${result.created})');
    } catch (e) {
      debugPrint('[RC] logIn error: $e');
    }
  }

  /// Reset RevenueCat to an anonymous user (call on logout).
  Future<void> logOut() async {
    if (!_configured) return;
    try {
      // logOut throws if the current user is already anonymous.
      if (await Purchases.isAnonymous) return;
      await Purchases.logOut();
      debugPrint('[RC] logOut done');
    } catch (e) {
      debugPrint('[RC] logOut error: $e');
    }
  }

  Future<List<Package>> getOfferings() async {
    if (!_configured) return [];
    try {
      final offerings = await Purchases.getOfferings();
      return offerings.current?.availablePackages ?? [];
    } catch (e) {
      debugPrint('[RC] getOfferings error: $e');
      return [];
    }
  }

  
  Future<bool> purchase(Package package) async {
    if (!_configured) return false;
    try {
      final result = await Purchases.purchasePackage(package);
      await _syncWithBackend(result.customerInfo);
      return _isPro(result.customerInfo);
    } on PurchasesErrorCode catch (e) {
      if (e == PurchasesErrorCode.purchaseCancelledError) return false;
      debugPrint('[RC] Purchase error: $e');
      return false;
    } catch (e) {
      debugPrint('[RC] Unexpected: $e');
      return false;
    }
  }

  
  Future<bool> restorePurchases() async {
    if (!_configured) return false;
    try {
      final info = await Purchases.restorePurchases();
      await _syncWithBackend(info);
      return _isPro(info);
    } catch (e) {
      debugPrint('[RC] Restore error: $e');
      return false;
    }
  }

  
  Future<bool> isProUser() async {
    if (!_configured) return false;
    try {
      final info = await Purchases.getCustomerInfo();
      return _isPro(info);
    } catch (e) {
      debugPrint('[RC] isProUser error: $e');
      return false;
    }
  }

  bool _isPro(CustomerInfo info) =>
      info.entitlements.active.containsKey(_entitlementId);

  /// Sends RevenueCat customer info to backend. Never throws.
  Future<void> _syncWithBackend(CustomerInfo info) async {
    try {
      final active = info.entitlements.active;
      final pro = active[_entitlementId];
      final productId = pro?.productIdentifier ??
          (info.activeSubscriptions.isNotEmpty
              ? info.activeSubscriptions.first
              : null);
      final res = await ApiClient().post<Map<String, dynamic>>(
        AppUrl.revenueCatLinkUser,
        data: {
          'revenuecat_user_id': info.originalAppUserId,
          'has_active_subscription': pro != null,
          'product_id': productId,
          'active_entitlements': active.keys.toList(),
        },
      );
      debugPrint('[RC] backend sync → ${res.statusCode}');
    } catch (e) {
      debugPrint('[RC] backend sync error: $e');
    }
  }
}
