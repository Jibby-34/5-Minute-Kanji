import 'package:flutter/services.dart';

import 'curriculum_entitlement.dart';

const _subscriptionChannel = MethodChannel('fiveminutekanji/subscription');

/// StoreKit's renewal state for the subscription group of [productId].
///
/// The billing plugin does not expose it, and the transaction history cannot
/// tell a lapsed subscription from one whose renewal payment is being retried.
/// Null when StoreKit could not answer.
Future<AppleRenewalState?> readAppleRenewalState(String productId) async {
  try {
    final name = await _subscriptionChannel.invokeMethod<String>(
      'renewalState',
      productId,
    );
    return AppleRenewalState.values.asNameMap()[name];
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}
