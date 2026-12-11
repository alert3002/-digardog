import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../core/format/money.dart';
import '../../core/geo/service_area.dart';
import '../../core/i18n/strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/dd_icons.dart';
import '../../state/app_state.dart';

/// Session geo, like `sessionStorage['dd_geo']` on the site.
LatLng? _savedGeo;

/// `pages/site/LocationPicker.jsx` → `components/PointsSection.jsx` (autoLocate).
class PointsScreen extends ConsumerStatefulWidget {
  const PointsScreen({super.key});

  @override
  ConsumerState<PointsScreen> createState() => _PointsScreenState();
}

class _PointsScreenState extends ConsumerState<PointsScreen> {
  List<Map<String, dynamic>> locations = [];
  bool loading = true;
  bool error = false;
  String geo = 'idle';
  LatLng? userPos = _savedGeo;
  Object? _loadedFor;

  /// Work points assigned to the courier (`user.location_ids`).
  Set<String> _courierIds(AuthState auth) {
    final raw = auth.user?['location_ids'];
    if (raw is! Iterable) return {};
    return raw.map((e) => '$e').toSet();
  }

  List<Map<String, dynamic>> _forCourier(List<Map<String, dynamic>> all, AuthState auth) {
    if (!auth.isCourier) return all;
    final ids = _courierIds(auth);
    return all.where((l) => ids.contains('${l['id']}')).toList();
  }

  @override
  void initState() {
    super.initState();
    if (_savedGeo == null) Future.microtask(_locate);
  }

  Future<void> _load() async {
    setState(() {
      error = false;
      loading = locations.isEmpty;
    });
    final params = <String, dynamic>{'lang': ref.read(localeProvider)};
    if (userPos != null) {
      params['lat'] = userPos!.latitude;
      params['lng'] = userPos!.longitude;
    }
    try {
      final all = await ref.read(apiProvider).locations(params);
      locations = _forCourier(all, ref.read(authProvider));
    } catch (_) {
      if (locations.isEmpty) error = true;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _locate() async {
    setState(() => geo = 'locating');
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (mounted) setState(() => geo = 'denied');
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)),
      );
      final ok = serviceAreaPoint(pos.latitude, pos.longitude);
      if (!mounted) return;
      if (ok == null) {
        // Emulator default = Mountain View, CA — not Хуҷанд.
        setState(() => geo = 'denied');
        return;
      }
      _savedGeo = ok;
      setState(() {
        userPos = _savedGeo;
        geo = 'ok';
      });
      _load();
    } catch (_) {
      if (mounted) setState(() => geo = 'denied');
    }
  }

  List<Map<String, dynamic>> get _sorted {
    final list = [...locations];
    list.sort((a, b) {
      final an = a['is_nearest'] == true, bn = b['is_nearest'] == true;
      if (an != bn) return an ? -1 : 1;
      if (a['distance_km'] != null && b['distance_km'] != null) {
        return asDouble(a['distance_km']).compareTo(asDouble(b['distance_km']));
      }
      return 0;
    });
    return list;
  }

  Future<void> _select(Map<String, dynamic> loc) async {
    final lang = ref.read(localeProvider);
    final cart = ref.read(cartProvider);
    if (cart.location != null && cart.location!['id'] != loc['id'] && cart.items.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(tr(lang, 'otherLocation')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr(lang, 'cancel'))),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr(lang, 'ok'))),
          ],
        ),
      );
      if (ok != true) return;
    }
    await ref.read(cartProvider.notifier).setLocation(loc);
    if (mounted) context.go('/menu/${loc['id']}');
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(localeProvider);
    final auth = ref.watch(authProvider);
    final courierKey = auth.isCourier ? _courierIds(auth).join(',') : '';
    final key = '$lang|${userPos?.latitude}|$courierKey|${auth.status}';
    if (_loadedFor != key) {
      _loadedFor = key;
      Future.microtask(_load);
    }
    final t = DD.of(context);
    final sorted = _sorted;

    return Scaffold(
      backgroundColor: t.white,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tr(lang, 'listTitle'),
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, height: 1.15, letterSpacing: -0.56, color: t.black),
                  ),
                  if (!loading) ...[
                    const SizedBox(width: 10),
                    Container(
                      height: 26,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(999)),
                      child: Text('${sorted.length}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.black)),
                    ),
                  ],
                ],
              ),
              Opacity(
                opacity: geo == 'locating' ? 0.5 : 1,
                child: Material(
                  color: t.surface,
                  shape: const StadiumBorder(),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: geo == 'locating' ? null : _locate,
                    child: SizedBox(
                      height: 36,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            DDIconView(DDIcon.target, size: 16, color: t.black),
                            const SizedBox(width: 6),
                            Text(
                              geo == 'locating' ? tr(lang, 'locating') : tr(lang, 'locate'),
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.black),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (geo == 'denied') ...[
            Transform.translate(
              offset: const Offset(0, -6),
              child: Text(tr(lang, 'geoDenied'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.muted)),
            ),
            const SizedBox(height: 8),
          ],
          if (loading)
            for (var i = 0; i < 3; i++)
              Container(
                height: 76,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: t.dark ? const Color(0xFF3A4458) : const Color(0xFF8B93A1),
                  borderRadius: BorderRadius.circular(16),
                ),
              )
          else if (error)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 60),
              child: Column(
                children: [
                  Text(tr(lang, 'error'), style: TextStyle(color: t.muted)),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _load,
                    style: FilledButton.styleFrom(
                      backgroundColor: t.inkStrong,
                      foregroundColor: t.dark ? brandDark : Colors.white,
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    child: Text(tr(lang, 'retry')),
                  ),
                ],
              ),
            )
          else if (sorted.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 60),
              child: Text(tr(lang, 'pointsEmpty'), textAlign: TextAlign.center, style: TextStyle(color: t.muted)),
            )
          else
            for (var i = 0; i < sorted.length; i++)
              Padding(
                padding: EdgeInsets.only(top: sorted[i]['is_nearest'] == true ? 11 : 0, bottom: 10),
                child: _EnterAnim(
                  index: i,
                  child: LocationCard(location: sorted[i], lang: lang, onTap: () => _select(sorted[i])),
                ),
              ),
          const SizedBox(height: 8),
          _MapBox(locations: sorted, userPos: userPos, onSelect: _select),
        ],
      ),
    );
  }
}

class _EnterAnim extends StatelessWidget {
  const _EnterAnim({required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 420 + 50 * index),
      curve: Curves.easeOutCubic,
      builder: (_, v, c) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 24 * (1 - v)), child: c)),
      child: child,
    );
  }
}

/// `components/LocationCard.jsx` + `.location-card` (mobile).
class LocationCard extends StatelessWidget {
  const LocationCard({required this.location, required this.lang, required this.onTap, super.key});
  final Map<String, dynamic> location;
  final String lang;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final nearest = location['is_nearest'] == true;
    final address = '${location['display_address'] ?? location['address'] ?? ''}';
    final phone = '${location['phone'] ?? ''}';
    final radius = BorderRadius.circular(24);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: nearest
                ? const [
                    BoxShadow(color: brand, spreadRadius: 2),
                    BoxShadow(color: Color(0x59F19114), blurRadius: 45, offset: Offset(0, 18)),
                  ]
                : null,
          ),
          child: Material(
            color: Colors.transparent,
            child: Ink(
              decoration: BoxDecoration(
                borderRadius: radius,
                color: nearest ? null : (t.dark ? t.elevated : Colors.white),
                gradient: nearest
                    ? LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [t.dark ? t.elevated : Colors.white, t.primarySoft],
                      )
                    : null,
                border: Border.all(color: nearest ? brand : t.border, width: 1.5),
              ),
              child: InkWell(
                borderRadius: radius,
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 76),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                    child: Row(
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: nearest ? brand : t.surface,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: DDIconView(DDIcon.pin, size: 20, color: nearest ? Colors.white : t.black),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${location['display_name'] ?? location['name']}',
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, height: 1.25, color: t.black),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                address.isEmpty ? tr(lang, 'addressSoon') : address,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, height: 1.35, color: t.muted),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 14,
                                runSpacing: 10,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (location['distance_km'] != null)
                                    Text(
                                      '${location['distance_km']} ${tr(lang, 'km')}',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: brandHover),
                                    ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      DDIconView(DDIcon.phone, size: 13, color: t.black),
                                      const SizedBox(width: 4),
                                      Text(
                                        phone.isEmpty ? tr(lang, 'phoneSoon') : phone,
                                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.black),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          width: 40,
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: t.black, shape: BoxShape.circle),
                          child: DDIconView(DDIcon.arrowRight, size: 18, color: t.white),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (nearest)
          Positioned(
            top: -11,
            left: 20,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 500),
              curve: Curves.elasticOut,
              builder: (_, v, c) => Transform.scale(scale: v, child: c),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: brand,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: const [BoxShadow(color: Color(0x59F19114), blurRadius: 16, offset: Offset(0, 6))],
                ),
                child: Text(
                  '★ ${tr(lang, 'nearest').toUpperCase()}',
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.66),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// `components/LocationsMap.jsx` inside `.points-map` (mobile: 300px, no plate).
class _MapBox extends StatelessWidget {
  const _MapBox({required this.locations, required this.userPos, required this.onSelect});
  final List<Map<String, dynamic>> locations;
  final LatLng? userPos;
  final void Function(Map<String, dynamic>) onSelect;

  static const _khujand = LatLng(40.2835, 69.6215);
  static const _maxFitKm = 35.0;

  @override
  Widget build(BuildContext context) {
    final withCoords = locations.where((l) => l['latitude'] != null && l['longitude'] != null).toList();
    final coords = withCoords.map((l) => LatLng(asDouble(l['latitude']), asDouble(l['longitude']))).toList();
    final nearestIdx = math.max(0, withCoords.indexWhere((l) => l['is_nearest'] == true));
    final hub = coords.isEmpty ? null : coords[nearestIdx];

    final network = _network(coords);
    final hubLines = [
      if (hub != null)
        for (var i = 0; i < coords.length; i++)
          if (i != nearestIdx) [hub, coords[i]],
    ];

    final fit = [...coords];
    final nearestKm = withCoords.isEmpty
        ? double.infinity
        : withCoords.map((l) => l['distance_km'] == null ? double.infinity : asDouble(l['distance_km'])).reduce(math.min);
    if (userPos != null && nearestKm.isFinite && nearestKm <= _maxFitKm) fit.add(userPos!);

    final MapOptions options;
    if (fit.length >= 2) {
      options = MapOptions(
        initialCenter: _khujand,
        initialZoom: 12,
        initialCameraFit: CameraFit.coordinates(
          coordinates: fit,
          padding: const EdgeInsets.fromLTRB(36, 36, 36, 48),
          maxZoom: 13,
        ),
        interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.scrollWheelZoom & ~InteractiveFlag.rotate),
      );
    } else {
      options = MapOptions(
        initialCenter: fit.isEmpty ? _khujand : fit.first,
        initialZoom: fit.isEmpty ? 12 : 14,
        interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.scrollWheelZoom & ~InteractiveFlag.rotate),
      );
    }

    return Container(
      height: 300,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0x8CFFFFFF)),
        color: const Color(0xFFE8ECF1),
        boxShadow: const [
          BoxShadow(color: Color(0x2E0A0A0A), blurRadius: 44, offset: Offset(0, 22)),
          BoxShadow(color: Color(0x24F19114), blurRadius: 20, offset: Offset(0, 8)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          FlutterMap(
            key: ValueKey('m-${withCoords.map((l) => l['id']).join('-')}-${userPos?.latitude}'),
            options: options,
            children: [
              ColorFiltered(
                colorFilter: const ColorFilter.matrix(_tileMatrix),
                child: TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'tj.digardog.digardog',
                ),
              ),
              PolylineLayer(
                polylines: [
                  for (final line in network)
                    Polyline(
                      points: line,
                      color: const Color(0x470A0A0A),
                      strokeWidth: 2,
                      pattern: const StrokePattern.dotted(spacingFactor: 5),
                    ),
                  for (final line in hubLines)
                    Polyline(points: line, color: const Color(0x8CF19114), strokeWidth: 2.5),
                  if (userPos != null && hub != null)
                    Polyline(
                      points: [userPos!, hub],
                      color: const Color(0xD9F19114),
                      strokeWidth: 3.5,
                      pattern: StrokePattern.dashed(segments: const [6, 8]),
                    ),
                ],
              ),
              MarkerLayer(
                markers: [
                  for (var i = 0; i < withCoords.length; i++)
                    _marker(coords[i], withCoords[i], i == nearestIdx && withCoords[i]['is_nearest'] == true),
                  if (userPos != null)
                    Marker(
                      point: userPos!,
                      width: 32,
                      height: 32,
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF2F80ED),
                          border: Border.all(color: const Color(0x47F19114), width: 8),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          IgnorePointer(
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0x24FFFFFF), Color(0x05FFFFFF), Color(0x00FFFFFF)],
                  stops: [0, 0.28, 0.52],
                ),
              ),
            ),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              color: const Color(0xB8FFFFFF),
              child: const Text('© OpenStreetMap', style: TextStyle(fontSize: 10, color: Color(0xFF333333))),
            ),
          ),
        ],
      ),
    );
  }

  Marker _marker(LatLng p, Map<String, dynamic> loc, bool highlighted) {
    final r = highlighted ? 14.0 : 9.0;
    final border = highlighted ? 4.0 : 3.0;
    final size = (r + border / 2) * 2;
    return Marker(
      point: p,
      width: size,
      height: size,
      child: GestureDetector(
        onTap: () => onSelect(loc),
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: highlighted ? brand : ink,
            border: Border.all(color: Colors.white, width: border),
            boxShadow: const [BoxShadow(color: Color(0x470A0A0A), blurRadius: 8, offset: Offset(0, 6))],
          ),
        ),
      ),
    );
  }

  static List<List<LatLng>> _network(List<LatLng> coords) {
    if (coords.length < 2) return [];
    final edges = <List<LatLng>>[];
    final seen = <String>{};
    double d2(LatLng a, LatLng b) => math.pow(a.latitude - b.latitude, 2) + math.pow(a.longitude - b.longitude, 2).toDouble();
    final n = math.min(3, coords.length - 1);
    for (var i = 0; i < coords.length; i++) {
      final ranked = [for (var j = 0; j < coords.length; j++) if (j != i) (j: j, d: d2(coords[i], coords[j]))]
        ..sort((a, b) => a.d.compareTo(b.d));
      for (var k = 0; k < n && k < ranked.length; k++) {
        final j = ranked[k].j;
        final key = i < j ? '$i-$j' : '$j-$i';
        if (seen.add(key)) edges.add([coords[i], coords[j]]);
      }
    }
    return edges;
  }
}

/// grayscale(0.35) saturate(0.95) contrast(1.04) brightness(1.03)
const List<double> _tileMatrix = [
  0.79, 0.15, 0.02, 0, 3,
  0.05, 0.89, 0.02, 0, 3,
  0.05, 0.15, 0.76, 0, 3,
  0, 0, 0, 1, 0,
];
