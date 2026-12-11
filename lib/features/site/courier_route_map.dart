import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../core/i18n/strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/dd_icons.dart';
import '../../state/app_state.dart';

LatLng? _point(dynamic lat, dynamic lng) {
  final a = lat is num ? lat.toDouble() : double.tryParse('$lat');
  final b = lng is num ? lng.toDouble() : double.tryParse('$lng');
  if (a == null || b == null) return null;
  if (!a.isFinite || !b.isFinite) return null;
  if (a.abs() < 0.5 && b.abs() < 0.5) return null;
  return LatLng(a, b);
}

bool _near(LatLng? a, LatLng? b, [double eps = 0.00025]) {
  if (a == null || b == null) return false;
  return (a.latitude - b.latitude).abs() < eps && (a.longitude - b.longitude).abs() < eps;
}

double _haversineKm(LatLng a, LatLng b) {
  const r = 6371.0;
  final dLat = (b.latitude - a.latitude) * math.pi / 180;
  final dLng = (b.longitude - a.longitude) * math.pi / 180;
  final lat1 = a.latitude * math.pi / 180;
  final lat2 = b.latitude * math.pi / 180;
  final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1) * math.cos(lat2) * math.sin(dLng / 2) * math.sin(dLng / 2);
  return r * 2 * math.atan2(math.sqrt(h), math.sqrt(1 - h));
}

/// In-app map for «Карта» — never opens Google Maps externally.
Future<void> showCourierOrderMap(
  BuildContext context, {
  required Map<String, dynamic> order,
  LatLng? livePos,
  required String lang,
}) {
  final origin = _point(order['origin_lat'], order['origin_lng']);
  final dest = _point(order['delivery_lat'], order['delivery_lng']);
  if (origin == null && dest == null) {
    final msg = tr(lang, 'courier_mapNoCoords');
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: ink,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 90),
      content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.white)),
    ));
    return Future.value();
  }

  final address = '${order['delivery_address'] ?? ''}'.trim();
  final title = '#${order['id']}${address.isEmpty ? '' : ' · $address'}';

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final t = DD.of(ctx);
      final h = MediaQuery.sizeOf(ctx).height * 0.78;
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewPaddingOf(ctx).bottom),
        child: Container(
          height: h,
          decoration: BoxDecoration(
            color: t.elevated,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            border: Border.all(color: t.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: t.border, borderRadius: BorderRadius.circular(999)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: t.black),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: DDIconView(DDIcon.close, size: 18, color: t.black),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: CourierRouteMap(
                  order: order,
                  livePos: livePos,
                  fill: true,
                  margin: EdgeInsets.zero,
                  height: double.infinity,
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// `components/CourierRouteMap.jsx` + `MapRoute` (courier mode).
class CourierRouteMap extends ConsumerStatefulWidget {
  const CourierRouteMap({
    required this.order,
    this.livePos,
    this.fill = false,
    this.margin = const EdgeInsets.fromLTRB(14, 0, 14, 12),
    this.height = 240,
    super.key,
  });
  final Map<String, dynamic> order;
  final LatLng? livePos;
  final bool fill;
  final EdgeInsets margin;
  final double height;

  @override
  ConsumerState<CourierRouteMap> createState() => _CourierRouteMapState();
}

class _CourierRouteMapState extends ConsumerState<CourierRouteMap> {
  final _map = MapController();
  List<LatLng> road = [];
  double? distanceKm;
  int? durationMin;
  String? focus;
  Object? _routeKey;

  LatLng? get origin => _point(widget.order['origin_lat'], widget.order['origin_lng']);
  LatLng? get dest => _point(widget.order['delivery_lat'], widget.order['delivery_lng']);
  LatLng? get serverPos => _point(widget.order['courier_lat'], widget.order['courier_lng']);

  LatLng? get courier {
    final live = widget.livePos;
    if (live != null) return live;
    return serverPos ?? origin;
  }

  @override
  void didUpdateWidget(covariant CourierRouteMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    _maybeFetchRoute();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeFetchRoute());
  }

  Future<void> _maybeFetchRoute() async {
    final from = courier;
    final to = dest;
    final key = '${from?.latitude},${from?.longitude}->${to?.latitude},${to?.longitude}';
    if (key == _routeKey) return;
    _routeKey = key;
    if (from == null || to == null) {
      if (mounted) {
        setState(() {
          road = [];
          distanceKm = null;
          durationMin = null;
        });
      }
      return;
    }
    final data = await ref.read(apiProvider).roadRoute(
          fromLat: double.parse(from.latitude.toStringAsFixed(4)),
          fromLng: double.parse(from.longitude.toStringAsFixed(4)),
          toLat: double.parse(to.latitude.toStringAsFixed(4)),
          toLng: double.parse(to.longitude.toStringAsFixed(4)),
        );
    if (!mounted) return;
    final positions = <LatLng>[];
    final raw = data?['positions'];
    if (raw is List) {
      for (final p in raw) {
        if (p is List && p.length >= 2) {
          final lat = (p[0] as num?)?.toDouble();
          final lng = (p[1] as num?)?.toDouble();
          if (lat != null && lng != null) positions.add(LatLng(lat, lng));
        } else if (p is Map) {
          final lat = (p['lat'] as num?)?.toDouble();
          final lng = (p['lng'] as num?)?.toDouble();
          if (lat != null && lng != null) positions.add(LatLng(lat, lng));
        }
      }
    }
    if (positions.length < 2) {
      positions
        ..clear()
        ..add(from)
        ..add(to);
    }
    final km = (data?['distance_km'] as num?)?.toDouble() ??
        (data?['distanceKm'] as num?)?.toDouble() ??
        _haversineKm(from, to);
    final mins = (data?['duration_min'] as num?)?.toInt() ??
        (data?['durationMin'] as num?)?.toInt() ??
        math.max(1, (km * 3).round());
    setState(() {
      road = positions;
      distanceKm = km;
      durationMin = mins;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || road.length < 2) return;
      try {
        _map.fitCamera(CameraFit.coordinates(coordinates: road, padding: const EdgeInsets.all(48), maxZoom: 16));
      } catch (_) {}
    });
  }

  void _go(String key, LatLng? target) {
    if (target == null) return;
    setState(() => focus = key);
    _map.move(target, 16);
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(localeProvider);
    final t = DD.of(context);
    final o = origin;
    final d = dest;
    final c = courier;
    final showOrigin = o != null && !_near(o, c) && !_near(o, d);

    if (o == null && d == null) {
      return Container(
        margin: widget.margin,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        decoration: BoxDecoration(
          color: t.elevated,
          borderRadius: widget.fill ? BorderRadius.zero : BorderRadius.circular(16),
          border: widget.fill ? null : Border.all(color: t.border),
        ),
        child: Text(
          tr(lang, 'courier_mapNoCoords'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.muted),
        ),
      );
    }

    final center = c ?? d ?? o!;
    final line = road.length >= 2
        ? road
        : [
            ?c,
            ?d,
          ];
    final remaining = distanceKm != null && durationMin != null
        ? tr(lang, 'courier_remainingKmMin')
            .replaceAll('{{km}}', distanceKm!.toStringAsFixed(distanceKm! >= 10 ? 0 : 1))
            .replaceAll('{{min}}', '$durationMin')
        : null;

    final mapBody = Stack(
      children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: center,
            initialZoom: 14,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'tj.digardog.digardog',
            ),
            if (line.length >= 2)
              PolylineLayer(
                polylines: [
                  Polyline(points: line, color: brand, strokeWidth: 6, borderStrokeWidth: 0),
                ],
              ),
            MarkerLayer(
              markers: [
                if (showOrigin)
                  Marker(
                    point: o,
                    width: 36,
                    height: 36,
                    child: _Dot(color: const Color(0xFF64748B), icon: DDIcon.pin),
                  ),
                if (d != null)
                  Marker(
                    point: d,
                    width: 36,
                    height: 36,
                    child: _Dot(color: const Color(0xFF2563EB), icon: DDIcon.home),
                  ),
                if (c != null)
                  Marker(
                    point: c,
                    width: 40,
                    height: 40,
                    child: _Dot(color: brand, icon: DDIcon.truck, size: 40),
                  ),
              ],
            ),
          ],
        ),
        if (remaining != null)
          Positioned(
            left: 12,
            bottom: 16,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xD10A0A0A),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: const [BoxShadow(color: Color(0x47000000), blurRadius: 14, offset: Offset(0, 4))],
                ),
                child: Text(
                  remaining,
                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800, height: 1.3),
                ),
              ),
            ),
          ),
        Positioned(
          right: 12,
          bottom: 16,
          child: Column(
            children: [
              if (c != null) ...[
                _Fab(
                  color: brand,
                  active: focus == 'me',
                  icon: DDIcon.truck,
                  tip: tr(lang, 'courier_mapMe'),
                  onTap: () => _go('me', c),
                ),
                const SizedBox(height: 10),
              ],
              if (d != null) ...[
                _Fab(
                  color: const Color(0xFF2563EB),
                  active: focus == 'client',
                  icon: DDIcon.home,
                  tip: tr(lang, 'courier_mapClient'),
                  onTap: () => _go('client', d),
                ),
                if (showOrigin) const SizedBox(height: 10),
              ],
              if (showOrigin)
                _Fab(
                  color: const Color(0xFF64748B),
                  active: focus == 'point',
                  icon: DDIcon.pin,
                  tip: tr(lang, 'courier_mapPoint'),
                  onTap: () => _go('point', o),
                ),
            ],
          ),
        ),
      ],
    );

    return Container(
      margin: widget.margin,
      decoration: BoxDecoration(
        color: t.elevated,
        borderRadius: widget.fill ? BorderRadius.zero : BorderRadius.circular(16),
        border: widget.fill ? null : Border.all(color: t.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: widget.fill ? mapBody : SizedBox(height: widget.height, child: mapBody),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color, required this.icon, this.size = 36});
  final Color color;
  final DDIcon icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 8, offset: Offset(0, 3))],
      ),
      child: Center(child: DDIconView(icon, size: size * 0.42, color: Colors.white)),
    );
  }
}

class _Fab extends StatelessWidget {
  const _Fab({required this.color, required this.active, required this.icon, required this.tip, required this.onTap});
  final Color color;
  final bool active;
  final DDIcon icon;
  final String tip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tip,
      child: Material(
        color: color,
        shape: CircleBorder(
          side: active ? const BorderSide(color: Colors.white, width: 3) : BorderSide.none,
        ),
        elevation: 6,
        shadowColor: const Color(0x47000000),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 46,
            height: 46,
            child: Center(child: DDIconView(icon, size: 18, color: Colors.white)),
          ),
        ),
      ),
    );
  }
}
