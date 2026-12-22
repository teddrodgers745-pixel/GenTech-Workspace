import 'dart:async';
import 'package:flutter/foundation.dart';
import '../storage.dart';
import 'billing.dart';
import 'billing_factory.dart';

final workspaceAccess = WorkspaceAccess(storage, billing: createBilling());

enum AccessStage { ready, trial, expired, subscribed, invalid }

class WorkspaceAccess extends ChangeNotifier {
  WorkspaceAccess(this._storage, {Billing? billing, DateTime Function()? clock})
      : _billing = billing,
        _clock = clock ?? DateTime.now;

  final Storage _storage;
  final Billing? _billing;
  final DateTime Function() _clock;
  static const trial = Duration(days: 7);
  bool get preview => _billing == null;
  String get _key => preview ? 'preview_first_success' : 'first_success';
  DateTime get _now => _clock().toUtc();
  DateTime? _first;
  bool _corrupt = false;
  bool _initialized = false;
  Entitlement? _paid;
  bool busy = false;
  bool unavailable = false;
  bool verified = false;
  Map<Plan, String> prices = const {};
  DateTime? get trialEnd => _first?.add(trial);
  Entitlement? get subscription =>
      _paid?.until.isAfter(_now) == true ? _paid : null;

  AccessStage get stage {
    if (subscription != null) return AccessStage.subscribed;
    if (_corrupt || _first?.isAfter(_now) == true) return AccessStage.invalid;
    if (_first == null) return AccessStage.ready;
    return _now.isBefore(trialEnd!) ? AccessStage.trial : AccessStage.expired;
  }

  bool get canGenerate =>
      preview ||
      (_initialized &&
          (stage == AccessStage.ready ||
              stage == AccessStage.trial ||
              stage == AccessStage.subscribed));

  bool get canBuy =>
      !preview && verified && !busy && stage == AccessStage.expired;

  Future<void> initialize() async {
    final raw = await _storage.getString(_key);
    _first = raw == null ? null : DateTime.tryParse(raw)?.toUtc();
    _corrupt = raw != null && _first == null;
    _initialized = true;
    unawaited(refresh());
  }

  /// Set the timestamp before awaiting I/O so concurrent jobs can't reset it.
  Future<void> noteSuccess() async {
    if (!_initialized || _first != null || _corrupt) return;
    _first = _now;
    notifyListeners();
    await _storage.setString(_key, _first!.toIso8601String());
  }

  Future<void> refresh() => _sync(null);

  Future<void> buy(Plan plan) async {
    if (!canBuy || !prices.containsKey(plan)) return;
    await _sync(plan);
  }

  Future<void> _sync(Plan? order) async {
    final billing = _billing;
    if (billing == null || busy) return;
    busy = true;
    verified = false;
    unavailable = false;
    notifyListeners();
    try {
      if (order != null) {
        try {
          await billing.checkout(order);
        } catch (_) {
          // A cancelled or interrupted checkout still requires a fresh query.
        }
      }
      _paid = await billing.current().timeout(const Duration(seconds: 15));
      verified = true;
      if (subscription == null) {
        prices = await billing.prices().timeout(const Duration(seconds: 15));
        unavailable = prices.isEmpty;
      }
    } catch (_) {
      prices = const {};
      unavailable = true;
    } finally {
      busy = false;
      notifyListeners();
    }
  }
}
