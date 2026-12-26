import Flutter
import StoreKit
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var distributionChannel: FlutterMethodChannel?
  private var subscriptionChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Required by flutter_local_notifications so taps on a study reminder reach
    // the app.
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    GeneratedPluginRegistrant.register(with: self)
    let launched = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    registerDistributionChannel()
    registerSubscriptionChannel()
    return launched
  }

  /// Lets Dart tell a TestFlight install from an App Store install.
  /// The receipt name is `sandboxReceipt` for TestFlight and `receipt` for
  /// the public store. The channel is kept so the handler stays registered.
  private func registerDistributionChannel() {
    guard let controller = window?.rootViewController as? FlutterViewController else {
      return
    }
    let channel = FlutterMethodChannel(
      name: "fiveminutekanji/distribution",
      binaryMessenger: controller.binaryMessenger
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "receiptName":
        result(Bundle.main.appStoreReceiptURL?.lastPathComponent)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    distributionChannel = channel
  }

  /// Tells Dart whether an expired subscription has lapsed or its renewal
  /// payment is being retried. The billing plugin does not expose this.
  private func registerSubscriptionChannel() {
    guard let controller = window?.rootViewController as? FlutterViewController else {
      return
    }
    let channel = FlutterMethodChannel(
      name: "fiveminutekanji/subscription",
      binaryMessenger: controller.binaryMessenger
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "renewalState", let productId = call.arguments as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      Task { @MainActor in
        do {
          result(try await AppDelegate.renewalState(productId: productId))
        } catch {
          result(FlutterError(code: "storekit", message: nil, details: nil))
        }
      }
    }
    subscriptionChannel = channel
  }

  /// Names match `AppleRenewalState` in Dart. Nil when StoreKit has no status.
  private static func renewalState(productId: String) async throws -> String? {
    guard case .verified(let transaction)? = await Transaction.latest(for: productId),
      let groupId = transaction.subscriptionGroupID
    else {
      return nil
    }
    let states = try await Product.SubscriptionInfo.status(for: groupId).map { $0.state }
    // Family Sharing can report several. The one that grants the most wins.
    if states.contains(.subscribed) { return "subscribed" }
    if states.contains(.inGracePeriod) { return "inGracePeriod" }
    if states.contains(.inBillingRetryPeriod) { return "inBillingRetryPeriod" }
    if states.contains(.expired) { return "expired" }
    if states.contains(.revoked) { return "revoked" }
    return nil
  }
}
