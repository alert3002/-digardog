import 'dart:async';
import 'dart:ui' show FontFeature, ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/config.dart';
import '../../core/format/money.dart';
import '../../core/i18n/strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/dd_icons.dart';
import '../../core/ui/dd_modal.dart';
import '../../state/app_state.dart';
import 'courier_route_map.dart';
import 'payment_receipt_modal.dart';

const _months = {
  'ru': ['янв.', 'февр.', 'мар.', 'апр.', 'мая', 'июн.', 'июл.', 'авг.', 'сент.', 'окт.', 'нояб.', 'дек.'],
  'tg': ['янв', 'фев', 'мар', 'апр', 'май', 'июн', 'июл', 'авг', 'сен', 'окт', 'ноя', 'дек'],
  'en': ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
  'uz': ['yan', 'fev', 'mar', 'apr', 'may', 'iyn', 'iyl', 'avg', 'sen', 'okt', 'noy', 'dek'],
};

String _formatWhen(dynamic iso, String lang) {
  final s = '${iso ?? ''}';
  if (s.isEmpty) return '';
  final d = DateTime.tryParse(s)?.toLocal();
  if (d == null) return s.length > 16 ? s.substring(0, 16) : s;
  String two(int v) => v.toString().padLeft(2, '0');
  final month = (_months[lang] ?? _months['ru']!)[d.month - 1];
  return '${two(d.day)} $month, ${two(d.hour)}:${two(d.minute)}';
}

String _pad2(int n) => n.clamp(0, 999).toString().padLeft(2, '0');

/// `pages/site/Courier.jsx` + `.courier-*` CSS (mobile).
class CourierScreen extends ConsumerStatefulWidget {
  const CourierScreen({super.key});

  @override
  ConsumerState<CourierScreen> createState() => _CourierScreenState();
}

class _CourierScreenState extends ConsumerState<CourierScreen> {
  String tab = 'active';
  List<Map<String, dynamic>> orders = [];
  bool loading = true;
  int? updatingId;
  int? openId;
  String doneFilter = 'all';
  final doneQuery = TextEditingController();
  Timer? _poll;
  Timer? _tick;
  DateTime now = DateTime.now();
  LatLng? livePos;
  StreamSubscription<Position>? _geoSub;
  List<int> _deliveringIds = [];
  bool _geoStarting = false;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => now = DateTime.now());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = ref.read(authProvider);
      if (auth.status == 'ready' && !auth.isCourier) {
        context.go(auth.user == null ? '/profile' : '/');
        return;
      }
      _load();
      _poll = Timer.periodic(const Duration(seconds: 20), (_) => _load(silent: true));
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tick?.cancel();
    _geoSub?.cancel();
    doneQuery.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => loading = true);
    try {
      final list = await ref.read(apiProvider).courierOrders(tab == 'done' ? 'done' : 'active');
      if (!mounted) return;
      setState(() => orders = list);
      _syncGeoWatch();
    } catch (e) {
      if (!silent && mounted) showSiteToast(context, errorMessage(e), error: true);
    } finally {
      if (mounted && !silent) setState(() => loading = false);
    }
  }

  void _setTab(String next) {
    if (tab == next) return;
    setState(() {
      tab = next;
      openId = null;
      doneFilter = 'all';
      doneQuery.clear();
    });
    _load();
  }

  List<int> _onTheWayIds() {
    return orders
        .where((o) => o['status'] == 'on_the_way')
        .map((o) => (o['id'] as num?)?.toInt())
        .whereType<int>()
        .toList();
  }

  void _pushLocation(double lat, double lng) {
    for (final id in _deliveringIds) {
      ref.read(apiProvider).courierLocation(id, lat, lng).catchError((_) {});
    }
  }

  Future<void> _syncGeoWatch() async {
    _deliveringIds = tab == 'active' ? _onTheWayIds() : [];
    if (_deliveringIds.isEmpty) {
      await _geoSub?.cancel();
      _geoSub = null;
      return;
    }
    if (_geoSub != null || _geoStarting) return;

    _geoStarting = true;
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (!mounted || _deliveringIds.isEmpty) return;
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;

      // Immediate fix so the map is not empty until the first stream tick.
      try {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
        );
        if (mounted && !(pos.latitude.abs() < 0.5 && pos.longitude.abs() < 0.5)) {
          setState(() => livePos = LatLng(pos.latitude, pos.longitude));
          _pushLocation(pos.latitude, pos.longitude);
        }
      } catch (_) {}

      if (!mounted || _deliveringIds.isEmpty || _geoSub != null) return;
      _geoSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 8),
      ).listen((pos) {
        if (!mounted || _deliveringIds.isEmpty) return;
        if (pos.latitude.abs() < 0.5 && pos.longitude.abs() < 0.5) return;
        setState(() => livePos = LatLng(pos.latitude, pos.longitude));
        _pushLocation(pos.latitude, pos.longitude);
      }, onError: (_) {});
    } finally {
      _geoStarting = false;
    }
  }

  Future<({double? lat, double? lng})> _currentGeo() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        return (lat: null, lng: null);
      }
      final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high));
      if (pos.latitude.abs() < 0.5 && pos.longitude.abs() < 0.5) return (lat: null, lng: null);
      livePos = LatLng(pos.latitude, pos.longitude);
      return (lat: pos.latitude, lng: pos.longitude);
    } catch (_) {
      return (lat: null, lng: null);
    }
  }

  Future<void> _setStatus(Map<String, dynamic> order, String next, {String? photoPath}) async {
    final id = (order['id'] as num).toInt();
    setState(() => updatingId = id);
    final lang = ref.read(localeProvider);
    try {
      double? lat;
      double? lng;
      if (next == 'on_the_way') {
        final g = await _currentGeo();
        lat = g.lat;
        lng = g.lng;
      }
      final updated = await ref.read(apiProvider).courierSetStatus(id, next, photoPath: photoPath, lat: lat, lng: lng);
      if (!mounted) return;
      setState(() {
        if (tab == 'active' && next == 'completed') {
          orders = orders.where((o) => o['id'] != order['id']).toList();
          openId = null;
        } else {
          orders = [for (final o in orders) o['id'] == order['id'] ? updated : o];
        }
      });
      if (next == 'on_the_way') showSiteToast(context, tr(lang, 'courier_taken'));
      if (next == 'completed') showSiteToast(context, tr(lang, 'courier_deliveredOk'));
      _syncGeoWatch();
    } catch (e) {
      if (mounted) showSiteToast(context, errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => updatingId = null);
    }
  }

  Future<void> _photoComplete(Map<String, dynamic> order) async {
    final file = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 85);
    if (file == null) return;
    await _setStatus(order, 'completed', photoPath: file.path);
  }

  List<Map<String, dynamic>> get _sorted {
    if (tab == 'done') {
      var list = [...orders];
      if (doneFilter != 'all') list = list.where((o) => '${o['location']}' == doneFilter).toList();
      final q = doneQuery.text.trim().toLowerCase();
      if (q.isNotEmpty) {
        list = list.where((o) {
          return [
            '${o['id']}',
            o['customer_name'],
            o['customer_phone'],
            o['delivery_address'],
            o['location_name'],
          ].any((v) => '$v'.toLowerCase().contains(q));
        }).toList();
      }
      list.sort((a, b) {
        final da = DateTime.tryParse('${a['updated_at'] ?? a['delivered_at'] ?? ''}') ?? DateTime(1970);
        final db = DateTime.tryParse('${b['updated_at'] ?? b['delivered_at'] ?? ''}') ?? DateTime(1970);
        return db.compareTo(da);
      });
      return list;
    }
    const rank = {'cooking': 0, 'confirmed': 1, 'ready': 2, 'on_the_way': 3};
    final list = [...orders];
    list.sort((a, b) => (rank['${a['status']}'] ?? 9).compareTo(rank['${b['status']}'] ?? 9));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final lang = ref.watch(localeProvider);
    final auth = ref.watch(authProvider);

    if (auth.status == 'loading') {
      return const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator(color: brand)));
    }
    if (!auth.isCourier) {
      return const SizedBox.shrink();
    }

    final user = auth.user!;
    final name = [user['first_name'], user['last_name']].where((e) => e != null && '$e'.isNotEmpty).join(' ');
    final helloName = name.isEmpty ? tr(lang, 'profile_roles_courier') : name;
    final ready = orders.where((o) => o['status'] == 'ready').length;
    final way = orders.where((o) => o['status'] == 'on_the_way').length;
    final soon = orders.where((o) => o['status'] == 'confirmed' || o['status'] == 'cooking').length;
    final sorted = _sorted;

    final locOptions = <String, String>{};
    for (final o in orders) {
      if (o['location'] != null) locOptions['${o['location']}'] = '${o['location_name'] ?? '#${o['location']}'}';
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(lang, 'courier_eyebrow').toUpperCase(),
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.66, color: brand),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tr(lang, 'courier_title'),
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.84, height: 1.1, color: t.black),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr(lang, 'courier_hello').replaceAll('{{name}}', helloName),
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.muted),
                  ),
                  const SizedBox(height: 4),
                  Text(tr(lang, 'courier_onlyYourPoint'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.muted)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Material(
              color: t.elevated,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: t.border),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: loading ? null : () => _load(),
                child: SizedBox(
                  width: 42,
                  height: 42,
                  child: Center(child: DDIconView(DDIcon.refresh, size: 18, color: brand)),
                ),
              ),
            ),
          ],
        ),
        if (tab == 'active') ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _Stat(label: tr(lang, 'courier_soonBadge'), value: soon, tone: _StatTone.soon)),
              const SizedBox(width: 8),
              Expanded(child: _Stat(label: tr(lang, 'courier_ready'), value: ready, tone: _StatTone.ready)),
              const SizedBox(width: 8),
              Expanded(child: _Stat(label: tr(lang, 'courier_onTheWay'), value: way, tone: _StatTone.way)),
            ],
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _TabBtn(
                label: tr(lang, 'courier_tabActive'),
                icon: DDIcon.truck,
                active: tab == 'active',
                onTap: () => _setTab('active'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _TabBtn(
                label: tr(lang, 'courier_tabDone'),
                active: tab == 'done',
                onTap: () => _setTab('done'),
              ),
            ),
          ],
        ),
        if (tab == 'done') ...[
          const SizedBox(height: 14),
          DDInput(
            controller: doneQuery,
            hint: tr(lang, 'courier_doneSearch'),
            minHeight: 44,
            radius: 12,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: t.dark ? t.elevated : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: t.border, width: 1.5),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: doneFilter,
                isExpanded: true,
                borderRadius: BorderRadius.circular(12),
                items: [
                  DropdownMenuItem(value: 'all', child: Text(tr(lang, 'courier_doneAllPoints'))),
                  for (final e in locOptions.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => doneFilter = v ?? 'all'),
              ),
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (loading)
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator(color: brand)),
          )
        else if (sorted.isEmpty)
          _Empty(tab: tab, lang: lang)
        else
          for (final (i, order) in sorted.indexed) ...[
            if (i > 0) const SizedBox(height: 10),
            _OrderCard(
              order: order,
              lang: lang,
              tab: tab,
              open: openId == (order['id'] as num?)?.toInt(),
              busy: updatingId == (order['id'] as num?)?.toInt(),
              now: now,
              livePos: livePos,
              onToggle: () {
                final soonCard = order['status'] == 'confirmed' || order['status'] == 'cooking';
                if (soonCard) return;
                final id = (order['id'] as num?)?.toInt();
                setState(() => openId = openId == id ? null : id);
              },
              onTake: () => _setStatus(order, 'on_the_way'),
              onPhoto: () => _photoComplete(order),
              onComplete: () => _setStatus(order, 'completed'),
            ),
          ],
      ],
    );
  }
}

enum _StatTone { soon, ready, way }

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.tone});
  final String label;
  final int value;
  final _StatTone tone;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final (bg, border) = switch (tone) {
      _StatTone.soon => (const Color(0x1FF19114), t.border),
      _StatTone.ready => (const Color(0x1AF19114), const Color(0x59F19114)),
      _StatTone.way => (const Color(0x1A6366F1), const Color(0x4D6366F1)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: t.muted)),
          const SizedBox(height: 4),
          Text('$value', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.66, color: t.black)),
        ],
      ),
    );
  }
}

class _TabBtn extends StatelessWidget {
  const _TabBtn({required this.label, required this.active, required this.onTap, this.icon});
  final String label;
  final bool active;
  final VoidCallback onTap;
  final DDIcon? icon;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    return Material(
      color: active ? brand : Colors.transparent,
      shape: StadiumBorder(side: BorderSide(color: active ? brand : t.border)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: SizedBox(
          height: 42,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                DDIconView(icon!, size: 16, color: active ? Colors.white : t.muted),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: active ? Colors.white : t.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.tab, required this.lang});
  final String tab;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 36),
      decoration: BoxDecoration(
        color: t.elevated,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: t.border, style: BorderStyle.solid),
      ),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: const Color(0x24F19114), borderRadius: BorderRadius.circular(18)),
            child: const Center(child: DDIconView(DDIcon.truck, size: 28, color: brand)),
          ),
          const SizedBox(height: 12),
          Text(
            tab == 'done' ? tr(lang, 'courier_emptyDone') : tr(lang, 'courier_emptyActive'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: t.black),
          ),
          const SizedBox(height: 8),
          Text(
            tab == 'done' ? tr(lang, 'courier_emptyDoneHint') : tr(lang, 'courier_emptyHint'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.muted),
          ),
        ],
      ),
    );
  }
}

class _Countdown extends StatelessWidget {
  const _Countdown({required this.targetIso, required this.label, required this.now});
  final dynamic targetIso;
  final String label;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final target = DateTime.tryParse('$targetIso')?.toLocal();
    if (target == null) return const SizedBox.shrink();
    final diff = target.difference(now);
    final overdue = diff.isNegative;
    final abs = diff.abs();
    final totalSec = abs.inSeconds;
    final display = '${_pad2(totalSec ~/ 60)}:${_pad2(totalSec % 60)}';
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0x1FF19114),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x47F19114)),
      ),
      child: Row(
        children: [
          Expanded(child: Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.muted))),
          Text(
            overdue ? '+$display' : display,
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.8,
              height: 1,
              color: overdue ? const Color(0xFFDC2626) : brand,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({
    required this.order,
    required this.lang,
    required this.tab,
    required this.open,
    required this.busy,
    required this.now,
    required this.livePos,
    required this.onToggle,
    required this.onTake,
    required this.onPhoto,
    required this.onComplete,
  });

  final Map<String, dynamic> order;
  final String lang;
  final String tab;
  final bool open;
  final bool busy;
  final DateTime now;
  final LatLng? livePos;
  final VoidCallback onToggle;
  final VoidCallback onTake;
  final VoidCallback onPhoto;
  final VoidCallback onComplete;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final status = '${order['status'] ?? ''}';
    final isSoon = status == 'confirmed' || status == 'cooking';
    final statusKey = 'profile_orderStatus_$status';
    final statusLabel = tr(lang, statusKey) == statusKey ? status : tr(lang, statusKey);
    final address = '${order['delivery_address'] ?? ''}';
    final phone = '${order['customer_phone'] ?? ''}'.replaceAll(RegExp(r'\D'), '');

    return Container(
      decoration: BoxDecoration(
        color: isSoon
            ? null
            : (t.dark ? t.elevated : Colors.white),
        gradient: isSoon
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0x24F19114),
                  t.dark ? t.elevated : Colors.white,
                ],
                stops: const [0, 0.55],
              )
            : null,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isSoon
              ? const Color(0x8CF19114)
              : status == 'ready'
                  ? const Color(0x73F19114)
                  : status == 'on_the_way'
                      ? const Color(0x666366F1)
                      : t.border,
        ),
        boxShadow: isSoon ? const [BoxShadow(color: Color(0x1FF19114), blurRadius: 28, offset: Offset(0, 10))] : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: isSoon
          ? Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('#${order['id']}', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: t.black)),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(color: brand, borderRadius: BorderRadius.circular(999)),
                        child: Text(tr(lang, 'courier_soonReady'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white)),
                      ),
                    ],
                  ),
                  if (order['promised_at'] != null) _Countdown(targetIso: order['promised_at'], label: tr(lang, 'courier_soonTimer'), now: now),
                  const SizedBox(height: 10),
                  ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
                    child: Opacity(
                      opacity: 0.42,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 12,
                            runSpacing: 6,
                            children: [
                              Text(_formatWhen(order['created_at'], lang), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.muted)),
                              if ('${order['location_name'] ?? ''}'.isNotEmpty)
                                Text('${order['location_name']}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.muted)),
                              Text(formatMoney(order['total']), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.muted)),
                            ],
                          ),
                          if ('${order['customer_name'] ?? ''}'.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text('${order['customer_name']}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: t.black)),
                          ],
                          if (address.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                DDIconView(DDIcon.pin, size: 14, color: t.black),
                                const SizedBox(width: 6),
                                Expanded(child: Text(address, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, height: 1.35, color: t.black))),
                              ],
                            ),
                          ],
                          const SizedBox(height: 8),
                          Text(tr(lang, 'courier_soonHint'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.35, color: t.muted)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: onToggle,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text('#${order['id']}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: t.black)),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: status == 'on_the_way' ? const Color(0x296366F1) : const Color(0x24F19114),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                statusLabel,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: status == 'on_the_way' ? const Color(0xFF4F46E5) : const Color(0xFFB86A00),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          children: [
                            Text(_formatWhen(order['created_at'], lang), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.muted)),
                            if ('${order['location_name'] ?? ''}'.isNotEmpty)
                              Text('${order['location_name']}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.muted)),
                            Text(formatMoney(order['total']), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.muted)),
                          ],
                        ),
                        if (order['promised_at'] != null && tab == 'active')
                          _Countdown(targetIso: order['promised_at'], label: tr(lang, 'courier_soonTimer'), now: now),
                        if (address.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              DDIconView(DDIcon.pin, size: 14, color: t.black),
                              const SizedBox(width: 6),
                              Expanded(child: Text(address, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, height: 1.35, color: t.black))),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (tab == 'active' && status == 'ready')
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                    child: Column(
                      children: [
                        DDButton(
                          label: busy ? tr(lang, 'common_loading') : tr(lang, 'courier_take'),
                          icon: DDIcon.truck,
                          expand: true,
                          onTap: busy ? null : onTake,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          tr(lang, 'courier_takeHint'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.35, color: t.muted),
                        ),
                      ],
                    ),
                  ),
                if (tab == 'active' && status == 'on_the_way') ...[
                  CourierRouteMap(order: order, livePos: livePos),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                    child: Column(
                      children: [
                        DDButton(
                          label: busy ? tr(lang, 'common_loading') : tr(lang, 'courier_photoComplete'),
                          icon: DDIcon.camera,
                          expand: true,
                          onTap: busy ? null : onPhoto,
                        ),
                        const SizedBox(height: 8),
                        DDButton(
                          label: tr(lang, 'courier_completeNoPhoto'),
                          variant: DDButtonVariant.ghost,
                          expand: true,
                          onTap: busy ? null : onComplete,
                        ),
                      ],
                    ),
                  ),
                ],
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  alignment: Alignment.topCenter,
                  child: !open
                      ? const SizedBox(width: double.infinity)
                      : Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                          decoration: BoxDecoration(border: Border(top: BorderSide(color: t.border))),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(tr(lang, 'checkout_name').toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.44, color: t.muted)),
                                        const SizedBox(height: 2),
                                        Text(
                                          () {
                                            final n = '${order['customer_name'] ?? ''}'.trim();
                                            return n.isEmpty ? '—' : n;
                                          }(),
                                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: t.black),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(tr(lang, 'checkout_phone').toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.44, color: t.muted)),
                                        const SizedBox(height: 2),
                                        Text(
                                          () {
                                            final p = '${order['customer_phone'] ?? ''}'.trim();
                                            return p.isEmpty ? '—' : p;
                                          }(),
                                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: t.black),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (phone.isNotEmpty)
                                    DDButton(
                                      label: tr(lang, 'courier_call'),
                                      icon: DDIcon.phone,
                                      iconSize: 15,
                                      variant: DDButtonVariant.dark,
                                      height: 36,
                                      padding: 14,
                                      fontSize: 13,
                                      onTap: () => launchUrl(Uri.parse('tel:+$phone')),
                                    ),
                                  DDButton(
                                    label: tr(lang, 'courier_map'),
                                    icon: DDIcon.pin,
                                    iconSize: 15,
                                    variant: DDButtonVariant.ghost,
                                    height: 36,
                                    padding: 14,
                                    fontSize: 13,
                                    onTap: () => showCourierOrderMap(
                                      context,
                                      order: order,
                                      livePos: livePos,
                                      lang: lang,
                                    ),
                                  ),
                                ],
                              ),
                              if ('${order['comment'] ?? ''}'.trim().isNotEmpty) ...[
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(12)),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(tr(lang, 'checkout_comment').toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.44, color: t.muted)),
                                      const SizedBox(height: 4),
                                      Text('${order['comment']}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.black)),
                                    ],
                                  ),
                                ),
                              ],
                              if ('${order['payment_method'] ?? ''}'.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(12)),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(tr(lang, 'checkout_payment').toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.44, color: t.muted)),
                                      const SizedBox(height: 4),
                                      Text(
                                        () {
                                          final method = '${order['payment_method']}';
                                          if (method == 'online') {
                                            final bank = '${order['payment_bank'] ?? ''}';
                                            final bankLabel = switch (bank) {
                                              'eskhata' => tr(lang, 'checkout_bankEskhata'),
                                              'dc' => tr(lang, 'checkout_bankDc'),
                                              'alif' => tr(lang, 'checkout_bankAlif'),
                                              _ => bank,
                                            };
                                            return bankLabel.isEmpty
                                                ? tr(lang, 'checkout_payOnline')
                                                : '${tr(lang, 'checkout_payOnline')} · $bankLabel';
                                          }
                                          return tr(lang, 'checkout_payOnDelivery');
                                        }(),
                                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.black),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              if (mediaUrl('${order['payment_receipt'] ?? ''}').isNotEmpty) ...[
                                const SizedBox(height: 12),
                                Material(
                                  color: t.surface,
                                  borderRadius: BorderRadius.circular(14),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () => showPaymentReceiptModal(context, order: order, lang: lang),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 40,
                                            height: 40,
                                            decoration: BoxDecoration(
                                              color: brand.withValues(alpha: 0.15),
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                            child: const Center(child: DDIconView(DDIcon.check, size: 18, color: brand)),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  tr(lang, 'checkout_viewReceipt'),
                                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: t.black),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  paymentBankLabel(lang, order),
                                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.muted),
                                                ),
                                              ],
                                            ),
                                          ),
                                          DDIconView(DDIcon.arrowRight, size: 18, color: t.muted),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                              if (mediaUrl('${order['delivery_photo'] ?? ''}').isNotEmpty) ...[
                                const SizedBox(height: 12),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(14),
                                  child: Container(
                                    decoration: BoxDecoration(border: Border.all(color: t.border)),
                                    child: Image.network(
                                      mediaUrl('${order['delivery_photo']}'),
                                      height: 220,
                                      width: double.infinity,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                              for (final raw in (order['items'] as List?) ?? const [])
                                if (raw is Map)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${raw['product_name'] ?? ''}'
                                            '${'${raw['variant_name'] ?? ''}'.isNotEmpty ? ' · ${raw['variant_name']}' : ''}'
                                            '${(raw['quantity'] as num? ?? 1) > 1 ? ' ×${raw['quantity']}' : ''}',
                                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.black),
                                          ),
                                        ),
                                        Text(formatMoney(raw['line_total']), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.black)),
                                      ],
                                    ),
                                  ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
    );
  }
}
