import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../core/format/money.dart';
import '../../core/geo/service_area.dart';
import '../../core/i18n/strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/dd_icons.dart';
import '../../core/ui/dd_modal.dart';
import '../../state/app_state.dart';

typedef PickedAddress = ({String address, double lat, double lng});

/// Fallback when GPS is missing or outside TJ (emulator often = Mountain View, USA).
const _defaultPos = khujandCenter;

/// `components/AddressMapPicker.jsx`
Future<PickedAddress?> showAddressMapPicker(BuildContext context, {LatLng? initial}) {
  return showGeneralDialog<PickedAddress>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'map',
    barrierColor: const Color(0x73000000),
    transitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (_, _, _) => _AddressMapPicker(initial: initial),
    transitionBuilder: (_, anim, _, child) => FadeTransition(
      opacity: anim,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.08), end: Offset.zero)
            .animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
  );
}

class _AddressMapPicker extends ConsumerStatefulWidget {
  const _AddressMapPicker({this.initial});
  final LatLng? initial;

  @override
  ConsumerState<_AddressMapPicker> createState() => _AddressMapPickerState();
}

class _AddressMapPickerState extends ConsumerState<_AddressMapPicker> {
  final _map = MapController();
  final _query = TextEditingController();
  late LatLng pos = widget.initial ?? _defaultPos;
  bool loading = false;
  bool searching = false;
  bool locating = false;
  String searchError = '';
  List<Map<String, dynamic>> suggestions = [];
  Timer? _debounce;
  int _reqId = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initial == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _locateMe());
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  Future<void> _locateMe({bool select = false}) async {
    setState(() => locating = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (mounted) showSiteToast(context, tr(ref.read(localeProvider), 'geoDenied'), error: true);
        return;
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
      if (!mounted) return;
      // Emulator/laptop USA GPS → fall back to Хуҷанд so locate still selects a point.
      final ok = serviceAreaPoint(p.latitude, p.longitude) ?? _defaultPos;
      _setPos(ok, recenter: true);
      if (select) {
        setState(() => locating = false);
        await _confirm();
        return;
      }
    } catch (_) {
      if (mounted) showSiteToast(context, tr(ref.read(localeProvider), 'geoDenied'), error: true);
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  void _onQuery(String value) {
    final q = value.trim();
    _debounce?.cancel();
    final reqId = ++_reqId;
    if (q.length < 2) {
      setState(() {
        suggestions = [];
        searching = false;
        searchError = '';
      });
      return;
    }
    setState(() => searchError = '');
    _debounce = Timer(const Duration(milliseconds: 320), () async {
      setState(() => searching = true);
      final lang = ref.read(localeProvider);
      try {
        final list = await ref.read(apiProvider).geocodeSearch(q, lang);
        if (!mounted || reqId != _reqId) return;
        setState(() {
          suggestions = list;
          searchError = '';
        });
      } catch (_) {
        if (!mounted || reqId != _reqId) return;
        setState(() {
          suggestions = [];
          searchError = tr(lang, 'checkout_addressSearchEmpty');
        });
      } finally {
        if (mounted && reqId == _reqId) setState(() => searching = false);
      }
    });
  }

  void _setPos(LatLng p, {bool recenter = false}) {
    setState(() => pos = p);
    if (recenter) _map.move(p, math.max(_map.camera.zoom, 15));
  }

  void _pickSuggestion(Map<String, dynamic> item) {
    final p = LatLng(asDouble(item['lat']), asDouble(item['lng']));
    _query.text = '${item['label'] ?? ''}';
    _reqId++;
    setState(() {
      suggestions = [];
      searchError = '';
      searching = false;
    });
    FocusScope.of(context).unfocus();
    _setPos(p, recenter: true);
  }

  Future<void> _confirm() async {
    setState(() => loading = true);
    final fallback = '${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}';
    String address = fallback;
    try {
      final res = await ref.read(apiProvider).geocodeReverse(pos.latitude, pos.longitude, ref.read(localeProvider));
      final a = '${res['address'] ?? ''}'.trim();
      if (a.isNotEmpty) address = a;
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context).pop<PickedAddress>((address: address, lat: pos.latitude, lng: pos.longitude));
  }

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final lang = ref.watch(localeProvider);
    final size = MediaQuery.sizeOf(context);
    final showEmpty = !searching && _query.text.trim().length >= 2 && suggestions.isEmpty;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: t.white,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(22), bottom: Radius.circular(18)),
              boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 50, offset: Offset(0, 20))],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            tr(lang, 'checkout_pickOnMap'),
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: t.black),
                          ),
                        ),
                        Material(
                          color: t.surface,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => Navigator.of(context).pop(),
                            child: SizedBox(
                              width: 42,
                              height: 42,
                              child: Center(child: DDIconView(DDIcon.close, size: 20, color: t.black)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
                    child: Text(
                      tr(lang, 'checkout_pickOnMapHint'),
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.muted),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        DDInput(
                          controller: _query,
                          hint: tr(lang, 'checkout_addressSearchPh'),
                          minHeight: 44,
                          keyboardType: TextInputType.streetAddress,
                          onChanged: _onQuery,
                          contentPadding: EdgeInsets.zero,
                          prefix: Padding(
                            padding: const EdgeInsets.only(left: 14, right: 10),
                            child: DDIconView(DDIcon.search, size: 16, color: t.muted),
                          ),
                          suffix: searching
                              ? const Padding(
                                  padding: EdgeInsets.only(right: 14),
                                  child: SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: brand),
                                  ),
                                )
                              : const SizedBox(width: 14),
                        ),
                        if (searching) ...[
                          const SizedBox(height: 8),
                          _SuggestBox(child: Text(tr(lang, 'checkout_addressSearching'))),
                        ],
                        if (!searching && suggestions.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Container(
                            constraints: BoxConstraints(maxHeight: math.min(size.height * 0.36, 220)),
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: t.elevated,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: t.border),
                              boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 20, offset: Offset(0, 8))],
                            ),
                            child: ListView(
                              shrinkWrap: true,
                              padding: EdgeInsets.zero,
                              children: [
                                for (final item in suggestions)
                                  InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    hoverColor: t.surface,
                                    onTap: () => _pickSuggestion(item),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                      child: Text(
                                        '${item['label'] ?? ''}',
                                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.black),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                        if (showEmpty) ...[
                          const SizedBox(height: 8),
                          _SuggestBox(
                            child: Text(searchError.isNotEmpty ? searchError : tr(lang, 'checkout_addressSearchEmpty')),
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(
                    height: math.min(size.height * 0.48, 340),
                    child: ColoredBox(
                      color: const Color(0xFFE8E3DA),
                      child: Stack(
                        children: [
                          FlutterMap(
                            mapController: _map,
                            options: MapOptions(
                              initialCenter: pos,
                              initialZoom: 15,
                              onTap: (_, p) => _setPos(p),
                            ),
                            children: [
                              TileLayer(
                                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                userAgentPackageName: 'tj.digardog.digardog',
                              ),
                              MarkerLayer(
                                markers: [
                                  Marker(
                                    point: pos,
                                    width: 22,
                                    height: 22,
                                    alignment: Alignment.topCenter,
                                    child: const _Pin(),
                                  ),
                                ],
                              ),
                              Align(
                                alignment: Alignment.bottomRight,
                                child: Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: const Color(0xCCFFFFFF),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Padding(
                                      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      child: Text('© OSM', style: TextStyle(fontSize: 9, color: Color(0xFF555555))),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Positioned(
                            right: 12,
                            bottom: 12,
                            child: Material(
                              color: t.elevated,
                              elevation: 4,
                              shadowColor: const Color(0x44000000),
                              borderRadius: BorderRadius.circular(14),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: locating || loading ? null : () => _locateMe(select: true),
                                child: SizedBox(
                                  width: 44,
                                  height: 44,
                                  child: Center(
                                    child: locating
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(strokeWidth: 2, color: brand),
                                          )
                                        : const DDIconView(DDIcon.target, size: 20, color: brand),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(14, 12, 14, 12 + MediaQuery.paddingOf(context).bottom),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: DDButton(
                          label: loading ? tr(lang, 'checkout_sending') : tr(lang, 'checkout_usePoint'),
                          onTap: loading ? null : _confirm,
                          expand: true,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SuggestBox extends StatelessWidget {
  const _SuggestBox({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: t.elevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.muted),
        child: child,
      ),
    );
  }
}

/// `.address-map-marker span`: teardrop rotated −45°.
class _Pin extends StatelessWidget {
  const _Pin();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Transform.rotate(
        angle: -math.pi / 4,
        child: Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            color: brand,
            border: Border.all(color: Colors.white, width: 2),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(8),
              topRight: Radius.circular(8),
              bottomRight: Radius.circular(8),
            ),
            boxShadow: const [BoxShadow(color: Color(0x4D000000), blurRadius: 8, offset: Offset(0, 2))],
          ),
        ),
      ),
    );
  }
}
