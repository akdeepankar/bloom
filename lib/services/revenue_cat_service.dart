import 'package:purchases_flutter/purchases_flutter.dart';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Singleton service for managing RevenueCat subscriptions
class RevenueCatService {
  static final RevenueCatService _instance = RevenueCatService._internal();
  factory RevenueCatService() => _instance;
  RevenueCatService._internal();

  static const String _iosApiKey = 'test_kktGJrKmCBOOPjfjvfmmgYnYRSq';
  static const String _androidApiKey = 'goog_BLiRftIScyETjYITtgCzxEvekMq';
  static const String proEntitlementId = 'bloom_pro';

  bool _isInitialized = false;
  CustomerInfo? _cachedCustomerInfo;
  Function(CustomerInfo)? _updateListener;

  /// Initialize RevenueCat SDK
  Future<void> initialize() async {
    if (_isInitialized) return;

    try {
      String apiKey;
      if (Platform.isIOS) {
        apiKey = _iosApiKey;
      } else if (Platform.isAndroid) {
        apiKey = _androidApiKey;
      } else {
        throw UnsupportedError('Platform not supported for RevenueCat');
      }

      await Purchases.configure(
        PurchasesConfiguration(apiKey)
          ..appUserID = null, // Let RevenueCat generate anonymous ID
      );

      // Enable debug logs in debug mode
      if (kDebugMode) {
        await Purchases.setLogLevel(LogLevel.debug);
      }

      _isInitialized = true;
      debugPrint('✅ RevenueCat initialized successfully');

      // Add customer info update listener
      Purchases.addCustomerInfoUpdateListener((customerInfo) {
        debugPrint('🔄 RevenueCat: CustomerInfo updated');
        _cachedCustomerInfo = customerInfo;
        _updateListener?.call(customerInfo);
      });

      // Fetch initial customer info
      await refreshCustomerInfo();
    } catch (e) {
      debugPrint('❌ RevenueCat initialization failed: $e');
      rethrow;
    }
  }

  /// Get current customer info (cached or fresh)
  Future<CustomerInfo> getCustomerInfo({bool forceRefresh = false}) async {
    if (!_isInitialized) {
      throw StateError('RevenueCat not initialized. Call initialize() first.');
    }

    if (!forceRefresh && _cachedCustomerInfo != null) {
      return _cachedCustomerInfo!;
    }

    return await refreshCustomerInfo();
  }

  /// Refresh customer info from server
  Future<CustomerInfo> refreshCustomerInfo() async {
    try {
      _cachedCustomerInfo = await Purchases.getCustomerInfo();
      return _cachedCustomerInfo!;
    } catch (e) {
      debugPrint('❌ Failed to get customer info: $e');
      rethrow;
    }
  }

  /// Get active subscription status
  Future<SubscriptionStatus> getSubscriptionStatus() async {
    try {
      final customerInfo = await getCustomerInfo();
      final hasAccess = customerInfo.entitlements.active.containsKey(proEntitlementId);
      
      if (!hasAccess) {
        return SubscriptionStatus.none;
      }

      final entitlement = customerInfo.entitlements.active[proEntitlementId]!;
      final productId = entitlement.productIdentifier;

      if (productId.contains('monthly')) {
        return SubscriptionStatus.monthly;
      } else if (productId.contains('annual')) {
        return SubscriptionStatus.yearly;
      }

      return SubscriptionStatus.other;
    } catch (e) {
      debugPrint('❌ Failed to get subscription status: $e');
      return SubscriptionStatus.none;
    }
  }

  /// Check if user has active pro subscription
  Future<bool> hasProAccess({bool forceRefresh = false}) async {
    try {
      final customerInfo = await getCustomerInfo(forceRefresh: forceRefresh);
      
      // Verification: The identity in RevenueCat should follow our Supabase UID sync
      final currentAppUserId = await Purchases.appUserID;
      final isIdentityMatched = customerInfo.originalAppUserId == currentAppUserId;
      
      // Strictly check the entitlement
      final proEntitlement = customerInfo.entitlements.all[proEntitlementId];
      final isProActive = proEntitlement?.isActive ?? false;

      debugPrint('🛡️ RevenueCat Strict Check:');
      debugPrint('   - Identifiers Match: $isIdentityMatched ($currentAppUserId)');
      debugPrint('   - Pro Entitlement Active: $isProActive');

      // Only grant access if BOTH identity matches and entitlement is active
      return isProActive && isIdentityMatched;
    } catch (e) {
      debugPrint('❌ Failed to check pro access: $e');
      return false;
    }
  }

  /// Restore purchases
  Future<CustomerInfo> restorePurchases() async {
    try {
      final customerInfo = await Purchases.restorePurchases();
      _cachedCustomerInfo = customerInfo;
      debugPrint('✅ Purchases restored successfully');
      return customerInfo;
    } catch (e) {
      debugPrint('❌ Failed to restore purchases: $e');
      rethrow;
    }
  }

  /// Get available offerings
  Future<Offerings?> getOfferings() async {
    try {
      return await Purchases.getOfferings();
    } catch (e) {
      debugPrint('❌ Failed to get offerings: $e');
      return null;
    }
  }

  /// Purchase a package
  Future<CustomerInfo> purchasePackage(Package package) async {
    try {
      final purchaserInfo = await Purchases.purchasePackage(package);
      _cachedCustomerInfo = purchaserInfo.customerInfo;
      debugPrint('✅ Purchase successful');
      return purchaserInfo.customerInfo;
    } on PlatformException catch (e) {
      final errorCode = PurchasesErrorHelper.getErrorCode(e);
      if (errorCode == PurchasesErrorCode.purchaseCancelledError) {
        debugPrint('ℹ️ Purchase cancelled by user');
      } else {
        debugPrint('❌ Purchase failed: ${e.message}');
      }
      rethrow;
    }
  }

  /// Set user email for RevenueCat
  Future<void> setEmail(String email) async {
    try {
      await Purchases.setEmail(email);
      debugPrint('✅ Set RevenueCat email: $email');
    } catch (e) {
      debugPrint('❌ Failed to set RevenueCat email: $e');
    }
  }

  /// Log in a user with a custom App User ID (e.g. Supabase UID)
  Future<void> logIn(String userId) async {
    if (!_isInitialized) return;
    try {
      final result = await Purchases.logIn(userId);
      _cachedCustomerInfo = result.customerInfo;
      debugPrint('✅ RevenueCat: Logged in as $userId');
      _updateListener?.call(result.customerInfo);
    } catch (e) {
      debugPrint('❌ RevenueCat: Log in failed: $e');
    }
  }

  /// Log out the current user and return to an anonymous ID
  Future<void> logOut() async {
    if (!_isInitialized) return;
    try {
      _cachedCustomerInfo = await Purchases.logOut();
      debugPrint('✅ RevenueCat: Logged out');
      _updateListener?.call(_cachedCustomerInfo!);
    } catch (e) {
      debugPrint('❌ RevenueCat: Log out failed: $e');
    }
  }

  /// Set listener for customer info updates
  void setUpdateListener(Function(CustomerInfo) callback) {
    _updateListener = callback;
  }

  /// Manage subscriptions by opening the appropriate store URL
  Future<void> manageSubscriptions() async {
    try {
      final customerInfo = await getCustomerInfo();
      String? url = customerInfo.managementURL;
      
      if (url == null) {
        if (Platform.isIOS) {
          url = 'https://apps.apple.com/account/subscriptions';
        } else if (Platform.isAndroid) {
          url = 'https://play.google.com/store/account/subscriptions';
        }
      }

      if (url != null) {
        final uri = Uri.parse(url);
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        } else {
          debugPrint('❌ Could not launch subscription management URL: $url');
        }
      }
    } catch (e) {
      debugPrint('❌ Error managing subscriptions: $e');
    }
  }

  /// Clear cached customer info (useful for testing)
  void clearCache() {
    _cachedCustomerInfo = null;
  }
}

enum SubscriptionStatus {
  none,
  monthly,
  yearly,
  other,
}
