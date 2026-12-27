import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../repositories/progress_repository.dart';
import 'curriculum_analytics.dart';
import 'curriculum_billing.dart';
import 'curriculum_entitlement.dart';
import 'curriculum_products.dart';
import 'curriculum_repository.dart';
import 'learned_kanji_backfill.dart';

enum CurriculumActivity { idle, purchasing, pending, restoring }

enum CurriculumNotice {
  none,
  unlocked,
  pending,
  failed,
  nothingToRestore,
  cancelled,
  cancelSubscription,
}

enum StoreReachability { unknown, available, unavailable }

/// Whether a new learn was allowed, and whether this call added the kanji.
class StudyRecordResult {
  const StudyRecordResult({required this.allowed, required this.newlyRecorded});

  final bool allowed;
  final bool newlyRecorded;

  static const blocked = StudyRecordResult(
    allowed: false,
    newlyRecorded: false,
  );
}

/// Full-version entitlement and the 40-kanji trial.
///
/// Learning checks and purchase updates go through this object so widgets do
/// not talk to the store themselves. A purchase button does not set
/// [unlocked]; only a verified store update does.
class CurriculumAccess extends ChangeNotifier {
  CurriculumAccess({
    required this.progressRepository,
    required this.repository,
    required this.billing,
    CurriculumAnalytics? analytics,
    DateTime Function()? clock,
  }) : analytics = analytics ?? CurriculumAnalytics(),
       clock = clock ?? DateTime.now;

  final ProgressRepository progressRepository;
  final CurriculumRepository repository;
  final CurriculumBilling billing;
  final CurriculumAnalytics analytics;
  final DateTime Function() clock;

  final _AsyncLock _lock = _AsyncLock();
  Future<void>? _loading;
  StreamSubscription<List<CurriculumPurchaseUpdate>>? _updates;
  CurriculumRecord _record = const CurriculumRecord();
  CurriculumCatalog _catalog = const CurriculumCatalog();
  bool _useLifetimeB = false;
  CurriculumActivity _activity = CurriculumActivity.idle;
  CurriculumNotice _notice = CurriculumNotice.none;
  String? _purchaseMessage;
  StoreReachability _store = StoreReachability.unknown;
  bool _productsFailed = false;
  bool _loaded = false;
  bool _disposed = false;
  bool _listening = false;
  int _entitlementEpoch = 0;
  String? _checkoutProductId;

  /// The paywall that opened the checkout in [_checkoutProductId].
  String? _checkoutPlacement;

  bool get isLoaded => _loaded;

  /// Kanji this install can learn for free.
  int get freeLimit => _record.freeLimit ?? freeKanjiLimit;

  /// Lifetime purchase. This stays true after a monthly subscription ends.
  bool get lifetimeOwned => _record.unlocked;

  CurriculumEntitlement get entitlement => CurriculumEntitlement(
    lifetime: _record.unlocked,
    subscription: _record.subscription,
    subscriptionExpiresAt: _record.subscriptionExpiresAt,
  );

  /// Lifetime, or a monthly subscription that is still active, in grace, or
  /// in billing retry. An expired or refunded subscription does not count.
  bool get unlocked => entitlement.hasFullAccess(clock());

  bool get subscriptionActive => entitlement.subscriptionGrantsAccess(clock());

  /// Lifetime was bought while the monthly subscription still grants access.
  bool get promptCancelSubscription => lifetimeOwned && subscriptionActive;

  bool get storeUnavailable => _store == StoreReachability.unavailable;

  bool get productsFailedToLoad => _productsFailed;

  int get studiedCount => _record.studiedIds.length;

  Set<String> get studiedIds => Set.unmodifiable(_record.studiedIds);

  bool get canLearnNewKanji =>
      _loaded && (unlocked || studiedCount < freeLimit);

  /// New kanji that can still be learned, or null when there is no limit.
  int? get newKanjiLeft =>
      unlocked ? null : math.max(0, freeLimit - studiedCount);

  bool get trialLimitReached =>
      _loaded && !unlocked && studiedCount >= freeLimit;

  /// The free kanji are used up and the one-time offer has not been shown.
  bool get limitOfferDue => trialLimitReached && !_record.limitOfferShown;

  bool canIntroduce(String cardId) {
    if (!_loaded || cardId.isEmpty) return false;
    if (unlocked || _record.studiedIds.contains(cardId)) return true;
    return studiedCount < freeLimit;
  }

  String get trialProgressLabel =>
      '$studiedCount / $freeLimit free kanji learned';

  String? get localizedPrice => priceOf(CurriculumPlan.lifetime);

  /// Whether the store sells a second lifetime price to test.
  bool get hasLifetimePriceTest =>
      _catalog.lifetime != null && _catalog.lifetimeB != null;

  /// Which lifetime product this install is offered. Does not notify: the
  /// paywall sets it before it first builds.
  void offerLifetimeB(bool value) => _useLifetimeB = value;

  String productIdFor(CurriculumPlan plan) {
    if (plan == CurriculumPlan.lifetime &&
        _useLifetimeB &&
        _catalog.lifetimeB != null) {
      return fullCurriculumUnlockB;
    }
    return plan.productId;
  }

  /// The store's price for [plan], or null until the store sends one.
  String? priceOf(CurriculumPlan plan) {
    final price = _cachedProduct(productIdFor(plan))?.price.trim();
    if (price == null || price.isEmpty) return null;
    return price;
  }

  /// At least one plan can be bought.
  bool get priceLoaded =>
      CurriculumPlan.values.any((plan) => priceOf(plan) != null);

  /// How much less a year costs on the yearly plan than on the monthly one,
  /// as a whole percentage. Null when the store has not sent both prices, or
  /// when there is no saving to claim.
  int? get yearlySavingsPercent {
    final yearly = _catalog.yearly;
    final monthly = _catalog.monthly;
    final yearCost = yearly?.amount;
    final monthCost = monthly?.amount;
    if (yearCost == null || monthCost == null || monthCost <= 0) return null;
    if (yearly?.currency != monthly?.currency) return null;
    final saved = ((1 - yearCost / (monthCost * 12)) * 100).floor();
    return saved > 0 ? saved : null;
  }

  /// Dialog action. Includes the store price when the product has loaded.
  String get purchaseButtonLabel {
    final price = localizedPrice;
    if (price == null) return 'Unlock full version';
    return 'Unlock full version · $price';
  }

  /// What the store charges and when, for the subscriptions on screen.
  String subscriptionDisclosure(Iterable<CurriculumPlan> plans) {
    final costs = [
      for (final plan in plans)
        if (priceOf(plan) case final price?)
          if (plan == CurriculumPlan.yearly)
            '$price per year'
          else if (plan == CurriculumPlan.monthly)
            '$price per month',
    ];
    final cost = costs.isEmpty
        ? 'The subscription price will appear when the store responds.'
        : '${costs.join(' or ')}.';
    final store = defaultTargetPlatform == TargetPlatform.android
        ? 'Google Play'
        : 'App Store';
    return '$cost Renews automatically until you cancel. '
        'Cancel anytime in your $store account settings.';
  }

  CurriculumActivity get activity => _activity;

  CurriculumNotice get notice => _notice;

  String? get purchaseMessage => _purchaseMessage;

  bool get purchaseInProgress =>
      _activity == CurriculumActivity.purchasing ||
      _activity == CurriculumActivity.pending ||
      _activity == CurriculumActivity.restoring;

  Future<void> load() => ensureLoaded();

  /// Re-reads the cached expiry, then asks the store when it is reachable.
  ///
  /// Called on launch, when the app returns to the foreground, and after a
  /// purchase or restore.
  Future<void> refresh() async {
    await ensureLoaded();
    if (_disposed) return;
    _notify();
    await _refreshStore();
  }

  Future<void> ensureLoaded() {
    final current = _loading;
    if (current != null) return current;
    final run = _load();
    _loading = run;
    return run.catchError((Object error, StackTrace stack) {
      if (identical(_loading, run)) _loading = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  /// Records [cardId] when it may be learned. Safe to call twice: the second
  /// call does not consume another trial credit. Concurrent calls share one
  /// lock, so two introductions cannot both pass the 40-kanji cap.
  Future<StudyRecordResult> tryRecordStudy(String cardId) async {
    if (cardId.isEmpty) return StudyRecordResult.blocked;
    await ensureLoaded();
    return _lock.run(() async {
      if (_record.studiedIds.contains(cardId)) {
        return const StudyRecordResult(allowed: true, newlyRecorded: false);
      }
      if (!unlocked && _record.studiedIds.length >= freeLimit) {
        return StudyRecordResult.blocked;
      }
      final next = _record.copyWith(
        studiedIds: {..._record.studiedIds, cardId},
      );
      await repository.write(next);
      _record = next;
      if (!unlocked && studiedCount == freeLimit) {
        analytics.freeLimitReached();
      }
      _notify();
      return const StudyRecordResult(allowed: true, newlyRecorded: true);
    });
  }

  /// Drops a credit that was recorded but whose schedule never saved.
  Future<void> forgetStudy(String cardId) async {
    if (cardId.isEmpty) return;
    await ensureLoaded();
    await _lock.run(() async {
      if (!_record.studiedIds.contains(cardId)) return;
      final next = _record.copyWith(
        studiedIds: {..._record.studiedIds}..remove(cardId),
      );
      await repository.write(next);
      _record = next;
      _notify();
    });
  }

  /// Settles how many free kanji a new install gets. Asked once, as
  /// onboarding starts: whoever has a number, or has started learning, keeps
  /// what they were given.
  Future<void> adoptFreeLimit(int limit) async {
    await ensureLoaded();
    await _lock.run(() async {
      if (_record.freeLimit != null || _record.studiedIds.isNotEmpty) return;
      final next = _record.copyWith(freeLimit: limit);
      await repository.write(next);
      _record = next;
      _notify();
    });
  }

  /// Remembers that the offer behind [limitOfferDue] was shown.
  Future<void> markLimitOfferShown() async {
    await ensureLoaded();
    await _lock.run(() async {
      if (_record.limitOfferShown) return;
      final next = _record.copyWith(limitOfferShown: true);
      await repository.write(next);
      _record = next;
    });
  }

  /// Opens the native purchase sheet. [unlocked] stays false until the store
  /// reports a verified purchase. [placement] names the paywall for analytics.
  Future<void> buy({
    CurriculumPlan plan = CurriculumPlan.lifetime,
    String? placement,
  }) => _buy(productIdFor(plan), placement);

  Future<void> _buy(String productId, String? placement) async {
    if (_disposed || purchaseInProgress) return;
    if (lifetimeProductIds.contains(productId) && lifetimeOwned) return;
    if (subscriptionProductIds.contains(productId) &&
        (lifetimeOwned || subscriptionActive)) {
      return;
    }
    await ensureLoaded();
    _checkoutProductId = productId;
    _checkoutPlacement = placement;
    _activity = CurriculumActivity.purchasing;
    _notice = CurriculumNotice.none;
    _purchaseMessage = null;
    _notify();
    try {
      final product = await _productOrLoad(productId);
      // Reported once the price is known, before anything can fail.
      analytics.purchaseStarted(
        productId,
        product: product,
        placement: placement,
      );
      if (product == null) {
        _fail(
          _store == StoreReachability.unavailable
              ? 'The store is unavailable right now.'
              : 'The store products could not be loaded.',
          productId: productId,
          errorCategory: _store == StoreReachability.unavailable
              ? 'store_unavailable'
              : 'product_unavailable',
        );
        return;
      }
      final started = await billing.startPurchase(product);
      if (!started) {
        _fail(
          'The store could not start the purchase.',
          productId: productId,
          errorCategory: 'checkout_failed',
        );
        return;
      }
      // The store sheet owns the next step. Leave the app usable if that
      // result has not arrived yet; the purchase stream still grants,
      // cancels, or fails the entitlement.
      if (_activity == CurriculumActivity.purchasing) {
        _activity = CurriculumActivity.idle;
        _notify();
      }
    } catch (_) {
      _fail(
        'The store could not start the purchase.',
        productId: productId,
        errorCategory: 'checkout_failed',
      );
    }
  }

  Future<void> restore() async {
    if (_disposed || purchaseInProgress) return;
    await ensureLoaded();
    analytics.restoreTapped();
    _activity = CurriculumActivity.restoring;
    _notice = CurriculumNotice.none;
    _purchaseMessage = null;
    _notify();
    final epoch = _entitlementEpoch;
    try {
      await billing.restorePurchases();
      await _applyEntitlementQuery();
    } catch (_) {
      if (_disposed) return;
      _activity = CurriculumActivity.idle;
      _notice = CurriculumNotice.failed;
      _purchaseMessage = 'Could not restore purchases.';
      _notify();
      return;
    }
    if (_disposed) return;
    if (_activity == CurriculumActivity.restoring) {
      _activity = CurriculumActivity.idle;
    }
    if (!unlocked && epoch == _entitlementEpoch) {
      _notice = CurriculumNotice.nothingToRestore;
      _purchaseMessage = 'No purchases to restore.';
    }
    _notify();
  }

  Future<void> _load() async {
    _listen();
    await _lock.run(() async {
      var record = await repository.read();
      if (!record.backfillCompleted) {
        final schedules = await progressRepository.getSchedules();
        record = record.copyWith(
          studiedIds: LearnedKanjiBackfill.idsFrom(schedules.values),
          backfillCompleted: true,
        );
        await repository.write(record);
      }
      _record = record;
      _loaded = true;
    });
    _notify();
    unawaited(_refreshStore());
  }

  void _listen() {
    if (_listening) return;
    _listening = true;
    _updates = billing.purchaseUpdates.listen(
      _onPurchaseUpdates,
      onError: (_) {
        if (_activity == CurriculumActivity.purchasing ||
            _activity == CurriculumActivity.restoring) {
          _fail(
            'The store could not finish the purchase.',
            productId: _checkoutProductId,
            errorCategory: 'store_error',
          );
        }
      },
    );
  }

  Future<void> _refreshStore() async {
    if (_disposed) return;
    try {
      final available = await billing.isAvailable();
      if (_disposed) return;
      if (!available) {
        _store = StoreReachability.unavailable;
        _notify();
        return;
      }
      _store = StoreReachability.available;
      final catalog = await billing.loadCatalog();
      if (_disposed) return;
      _catalog = catalog;
      _productsFailed = catalog.isEmpty;
      _notify();
      await _applyEntitlementQuery();
    } catch (_) {
      // Keep the cached entitlement and leave study usable.
      if (_disposed) return;
      _store = StoreReachability.unavailable;
      _notify();
    }
  }

  Future<void> _applyEntitlementQuery() async {
    final epoch = _entitlementEpoch;
    final snapshot = await billing.queryStoreEntitlement();
    if (_disposed || epoch != _entitlementEpoch) return;
    var next = _record;
    var changed = false;
    switch (snapshot.lifetime) {
      case EntitlementQueryResult.owned:
        if (!next.unlocked) {
          next = next.copyWith(unlocked: true);
          changed = true;
        }
      case EntitlementQueryResult.notOwned:
        if (next.unlocked) {
          next = next.copyWith(unlocked: false);
          changed = true;
        }
      case EntitlementQueryResult.unavailable:
        break;
    }
    if (snapshot.subscriptionKnown) {
      final sameExpiry = _sameInstant(
        next.subscriptionExpiresAt,
        snapshot.subscriptionExpiresAt,
      );
      if (next.subscription != snapshot.subscription || !sameExpiry) {
        next = next.copyWith(
          subscription: snapshot.subscription,
          subscriptionExpiresAt: snapshot.subscriptionExpiresAt,
          clearSubscriptionExpiry: snapshot.subscriptionExpiresAt == null,
        );
        changed = true;
      }
    }
    if (!changed) {
      _notify();
      return;
    }
    await _persistEntitlement(
      epoch: epoch,
      lifetime: next.unlocked,
      subscription: snapshot.subscriptionKnown ? next.subscription : null,
      subscriptionExpiresAt: snapshot.subscriptionKnown
          ? next.subscriptionExpiresAt
          : null,
      clearSubscriptionExpiry:
          snapshot.subscriptionKnown && next.subscriptionExpiresAt == null,
      touchSubscription: snapshot.subscriptionKnown,
    );
  }

  Future<void> _onPurchaseUpdates(
    List<CurriculumPurchaseUpdate> updates,
  ) async {
    for (final reported in updates) {
      final update = _named(reported);
      if (!update.isFullCurriculum && !update.isSubscription) continue;
      if (update.grantsEntitlement) {
        await _grantLifetime(update);
        continue;
      }
      if (update.isSubscription && _isSubscriptionLapse(update)) {
        await _applySubscriptionUpdate(update, grants: false);
        continue;
      }
      if (update.grantsSubscription) {
        await _applySubscriptionUpdate(update, grants: true);
        continue;
      }
      if (update.status == CurriculumPurchaseStatus.pending) {
        _activity = CurriculumActivity.pending;
        _notice = CurriculumNotice.pending;
        _purchaseMessage = 'Purchase pending approval.';
        _notify();
        continue;
      }
      if (update.isCancellation) {
        analytics.purchaseCancelled(
          update.productId,
          placement: _placementFor(update.productId),
        );
        _checkoutProductId = null;
        _activity = CurriculumActivity.idle;
        _notice = CurriculumNotice.cancelled;
        _purchaseMessage = 'Purchase cancelled.';
        _notify();
        await _completeQuietly(update);
        continue;
      }
      if (update.status == CurriculumPurchaseStatus.error) {
        _fail(
          _failureMessage(update),
          productId: update.productId,
          errorCategory: purchaseErrorCategory(update.errorCode),
        );
        await _completeQuietly(update);
        continue;
      }
      if (update.status == CurriculumPurchaseStatus.purchased ||
          update.status == CurriculumPurchaseStatus.restored) {
        _fail(
          'Purchase could not be verified.',
          productId: update.productId,
          errorCategory: 'verification_failed',
        );
      }
    }
  }

  /// Google Play leaves the product out when a checkout is cancelled or fails.
  /// It can only be the checkout this app has open.
  CurriculumPurchaseUpdate _named(CurriculumPurchaseUpdate update) {
    final checkout = _checkoutProductId;
    final unfinished =
        update.status == CurriculumPurchaseStatus.canceled ||
        update.status == CurriculumPurchaseStatus.error;
    if (update.productId.isNotEmpty || checkout == null || !unfinished) {
      return update;
    }
    return CurriculumPurchaseUpdate(
      productId: checkout,
      status: update.status,
      purchaseId: update.purchaseId,
      pendingComplete: update.pendingComplete,
      errorCode: update.errorCode,
      errorMessage: update.errorMessage,
      raw: update.raw,
    );
  }

  String? _placementFor(String productId) =>
      productId == _checkoutProductId ? _checkoutPlacement : null;

  bool _isSubscriptionLapse(CurriculumPurchaseUpdate update) {
    if (update.status != CurriculumPurchaseStatus.purchased &&
        update.status != CurriculumPurchaseStatus.restored) {
      return false;
    }
    final state = update.subscriptionState;
    return state == MonthlySubscriptionState.expired ||
        state == MonthlySubscriptionState.refunded;
  }

  Future<void> _grantLifetime(CurriculumPurchaseUpdate update) async {
    final epoch = ++_entitlementEpoch;
    final newlyOwned = !lifetimeOwned;
    await _persistEntitlement(epoch: epoch, lifetime: true);
    if (_disposed) return;
    if (newlyOwned) _reportVerified(update);
    _activity = CurriculumActivity.idle;
    if (entitlement.subscriptionGrantsAccess(clock())) {
      _notice = CurriculumNotice.cancelSubscription;
      _purchaseMessage =
          'Lifetime is unlocked. Cancel the subscription in your '
          'store account settings so you are not billed again. It can\'t be '
          'cancelled from inside the app.';
    } else {
      _notice = CurriculumNotice.unlocked;
      _purchaseMessage = null;
    }
    _notify();
    try {
      await billing.complete(update);
    } catch (_) {}
  }

  Future<void> _applySubscriptionUpdate(
    CurriculumPurchaseUpdate update, {
    required bool grants,
  }) async {
    final epoch = ++_entitlementEpoch;
    final beforeState = _record.subscription;
    final beforeExpiry = _record.subscriptionExpiresAt;
    final state =
        update.subscriptionState ??
        (grants
            ? MonthlySubscriptionState.active
            : MonthlySubscriptionState.expired);
    await _persistEntitlement(
      epoch: epoch,
      subscription: state,
      subscriptionExpiresAt: update.subscriptionExpiresAt,
      clearSubscriptionExpiry: update.subscriptionExpiresAt == null,
      touchSubscription: true,
    );
    if (_disposed) return;
    _activity = CurriculumActivity.idle;
    final changed =
        beforeState != _record.subscription ||
        !_sameInstant(beforeExpiry, _record.subscriptionExpiresAt);
    if (grants && changed && entitlement.subscriptionGrantsAccess(clock())) {
      _reportVerified(update);
      _notice = CurriculumNotice.unlocked;
      _purchaseMessage = null;
    } else {
      _notice = CurriculumNotice.none;
      _purchaseMessage = null;
    }
    _notify();
    try {
      await billing.complete(update);
    } catch (_) {}
  }

  /// Writes entitlement fields onto the current record so a study recorded
  /// while the store query was in flight is not lost.
  Future<void> _persistEntitlement({
    required int epoch,
    bool? lifetime,
    MonthlySubscriptionState? subscription,
    DateTime? subscriptionExpiresAt,
    bool clearSubscriptionExpiry = false,
    bool touchSubscription = false,
  }) async {
    await _lock.run(() async {
      if (epoch != _entitlementEpoch) return;
      final next = _record.copyWith(
        unlocked: lifetime,
        subscription: subscription,
        subscriptionExpiresAt: subscriptionExpiresAt,
        clearSubscriptionExpiry: clearSubscriptionExpiry,
      );
      final sameLifetime = _record.unlocked == next.unlocked;
      final sameSubscription =
          !touchSubscription ||
          (_record.subscription == next.subscription &&
              _sameInstant(
                _record.subscriptionExpiresAt,
                next.subscriptionExpiresAt,
              ));
      if (sameLifetime && sameSubscription) return;
      await repository.write(next);
      _record = next;
    });
    _notify();
  }

  CurriculumProduct? _cachedProduct(String productId) {
    return switch (productId) {
      fullCurriculumMonthly => _catalog.monthly,
      fullCurriculumYearly => _catalog.yearly,
      fullCurriculumUnlockB => _catalog.lifetimeB,
      _ => _catalog.lifetime,
    };
  }

  Future<CurriculumProduct?> _productOrLoad(String productId) async {
    final existing = _cachedProduct(productId);
    if (existing != null) return existing;
    try {
      final catalog = await billing.loadCatalog();
      _catalog = CurriculumCatalog(
        lifetime: catalog.lifetime ?? _catalog.lifetime,
        lifetimeB: catalog.lifetimeB ?? _catalog.lifetimeB,
        monthly: catalog.monthly ?? _catalog.monthly,
        yearly: catalog.yearly ?? _catalog.yearly,
      );
      _productsFailed = catalog.isEmpty;
      _notify();
      return _cachedProduct(productId);
    } catch (_) {
      _store = StoreReachability.unavailable;
      return null;
    }
  }

  void _reportVerified(CurriculumPurchaseUpdate update) {
    final placement = _placementFor(update.productId);
    _checkoutProductId = null;
    final key = purchaseTransactionKey(
      productId: update.productId,
      purchaseId: update.purchaseId,
      expiresAt: update.subscriptionExpiresAt,
    );
    if (update.status == CurriculumPurchaseStatus.restored) {
      analytics.purchaseRestored(update.productId, transactionKey: key);
      return;
    }
    analytics.purchaseSucceeded(
      update.productId,
      transactionKey: key,
      storeTransactionId: update.purchaseId,
      product: _cachedProduct(update.productId),
      placement: placement,
    );
  }

  void _fail(
    String message, {
    String? productId,
    String errorCategory = 'store_error',
  }) {
    if (_disposed) return;
    final id = productId ?? _checkoutProductId;
    _checkoutProductId = null;
    if (id != null && id.isNotEmpty) {
      analytics.purchaseFailed(id, errorCategory: errorCategory);
    }
    _activity = CurriculumActivity.idle;
    _notice = CurriculumNotice.failed;
    _purchaseMessage = message;
    _notify();
  }

  String _failureMessage(CurriculumPurchaseUpdate update) {
    final message = update.errorMessage?.trim();
    if (message == null || message.isEmpty) {
      return 'The purchase could not be completed.';
    }
    return message;
  }

  Future<void> _completeQuietly(CurriculumPurchaseUpdate update) async {
    if (!update.pendingComplete) return;
    try {
      await billing.complete(update);
    } catch (_) {}
  }

  bool _sameInstant(DateTime? left, DateTime? right) {
    if (left == null || right == null) return left == right;
    return left.toUtc() == right.toUtc();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_updates?.cancel());
    super.dispose();
  }
}

class _AsyncLock {
  Future<void> _tail = Future<void>.value();

  Future<T> run<T>(Future<T> Function() action) {
    final gate = _tail;
    final done = Completer<void>();
    _tail = done.future;
    return gate.then((_) => action()).whenComplete(done.complete);
  }
}
