import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../api/api.dart';
import '../api/models.dart';
import 'session.dart';

/// Blood requests: the public list, her own requests (with donor offers), and the
/// requests she offered to donate for.
class BloodController extends ChangeNotifier {
  BloodController(this.api, this.session);
  final Api api;
  final Session session;

  List<BloodRequest> feed = [];
  List<BloodRequest> mine = [];
  List<BloodRequest> offered = [];
  bool loaded = false, loading = false;
  String? error;
  Position? here;
  Timer? _timer;

  /// Offers waiting for her answer: shown as a badge on the Blood tab.
  int get pendingOffers => mine.where((r) => r.open).expand((r) => r.offerList).where((o) => o.status == 'pending').length;

  /// km from her, or null if either location is unknown.
  double? distanceKm(BloodRequest r) {
    final h = here;
    if (h == null || r.lat == null || r.lng == null) return null;
    return Geolocator.distanceBetween(h.latitude, h.longitude, r.lat!, r.lng!) / 1000;
  }

  /// Most urgent first; within the same urgency, nearest first.
  List<BloodRequest> sorted(List<BloodRequest> list) {
    const order = {'critical': 0, 'urgent': 1, 'normal': 2};
    return [...list]..sort((a, b) {
        final u = order[a.urgency]!.compareTo(order[b.urgency]!);
        if (u != 0) return u;
        final da = distanceKm(a), db = distanceKm(b);
        if (da != null && db != null) return da.compareTo(db);
        return b.createdAt.compareTo(a.createdAt);
      });
  }

  /// Refreshes every minute while the Blood tab is on screen.
  void setVisible(bool visible) {
    _timer?.cancel();
    _timer = null;
    if (!visible) return;
    load();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => load(quiet: true));
  }

  Future<void> load({bool quiet = false}) async {
    if (loading) return;
    loading = true;
    if (!quiet) {
      error = null;
      notifyListeners();
    }
    try {
      here ??= await Geolocator.getLastKnownPosition().catchError((_) => null);
      final res = await Future.wait([
        api.get('/blood/requests'),
        api.get('/blood/requests/mine'),
        api.get('/blood/offers/mine'),
      ]);
      feed = [for (final j in res[0] as List) BloodRequest.fromJson(j)];
      mine = [for (final j in res[1] as List) BloodRequest.fromJson(j)];
      offered = [for (final j in res[2] as List) BloodRequest.fromJson(j)];
      loaded = true;
      error = null;
    } on ApiException catch (e) {
      if (!quiet || !loaded) error = e.message;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<BloodRequest> create(Map<String, dynamic> body) async {
    final r = BloodRequest.fromJson(await api.post('/blood/requests', body));
    mine = [r, ...mine];
    feed = [r, ...feed];
    notifyListeners();
    return r;
  }

  void _replace(BloodRequest r) {
    List<BloodRequest> swap(List<BloodRequest> l) => [for (final x in l) x.id == r.id ? r : x];
    feed = swap(feed);
    if (r.mine) mine = swap(mine);
    if (r.myOffer != null) {
      offered = offered.any((x) => x.id == r.id) ? swap(offered) : [r, ...offered];
    }
    notifyListeners();
  }

  Future<void> offer(BloodRequest r) async => _replace(BloodRequest.fromJson(await api.post('/blood/requests/${r.id}/offer')));

  Future<void> withdraw(BloodRequest r) async =>
      _replace(BloodRequest.fromJson(await api.delete('/blood/requests/${r.id}/offer')));

  Future<void> accept(BloodOffer o) async => _replace(BloodRequest.fromJson(await api.post('/blood/offers/${o.id}/accept')));

  Future<void> decline(BloodOffer o) async =>
      _replace(BloodRequest.fromJson(await api.post('/blood/offers/${o.id}/decline')));

  Future<void> close(BloodRequest r, {required bool fulfilled}) async {
    final res = BloodRequest.fromJson(
        await api.post('/blood/requests/${r.id}/close', {'status': fulfilled ? 'fulfilled' : 'cancelled'}));
    feed = feed.where((x) => x.id != r.id).toList();
    _replace(res);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
