import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/format/money.dart';
import '../../core/i18n/strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/dd_icons.dart';
import '../../core/ui/dd_modal.dart';
import '../../core/ui/food_image.dart';
import '../../core/ui/shimmer.dart';
import '../../state/app_state.dart';
import 'discounts_screen.dart';

const _other = 'other';
const _discountsTab = 'discounts';
/// Mobile `.menu-toolbar` ≈ 8+8 padding + 8+8 inner + 40 search + 6 gap + 36 tabs.
const _toolbarExtent = 120.0;
const _pad = 20.0;

/// `pages/site/Menu.jsx` (styles: menu.css + responsive.css ≤640px).
class SiteMenuPage extends ConsumerStatefulWidget {
  const SiteMenuPage({this.locationId, this.discountsOnly = false, super.key});
  final int? locationId;
  final bool discountsOnly;

  @override
  ConsumerState<SiteMenuPage> createState() => _SiteMenuPageState();
}

class _Section {
  _Section(this.id, this.name, this.items);
  final Object id;
  final String name;
  final List<Map<String, dynamic>> items;
}

class _SiteMenuPageState extends ConsumerState<SiteMenuPage> {
  Map<String, dynamic>? location;
  List<Map<String, dynamic>> categories = [];
  List<Map<String, dynamic>> products = [];
  List<Map<String, dynamic>> discounts = [];
  bool loading = true;
  bool error = false;
  String query = '';
  Object? activeCat;
  late bool showDiscounts = widget.discountsOnly;
  final _scroll = ScrollController();
  final _keys = <Object, GlobalKey>{};
  Object? _scrollingTo;
  Timer? _scrollingTimer;

  int get _locationId => widget.locationId ?? (ref.read(cartProvider).location?['id'] as num?)?.toInt() ?? 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_spy);
    _load();
  }

  @override
  void didUpdateWidget(covariant SiteMenuPage old) {
    super.didUpdateWidget(old);
    if (old.locationId != widget.locationId) {
      _load();
    } else if (old.discountsOnly != widget.discountsOnly) {
      _syncTab();
    }
  }

  @override
  void dispose() {
    _scrollingTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _asMaps(dynamic data) =>
      asList(data).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();

  void _applyData({
    required Map<String, dynamic> loc,
    required List<Map<String, dynamic>> cats,
    required List<Map<String, dynamic>> prods,
    required List<Map<String, dynamic>> discs,
  }) {
    location = loc;
    categories = cats.where((c) => c['is_active'] != false).toList();
    products = prods.where((p) => p['is_active'] != false).toList();
    discounts = discs;
  }

  Future<void> _syncCartLocation() async {
    final loc = location;
    if (loc == null) return;
    final cart = ref.read(cartProvider);
    if ((cart.location?['id'] as num?)?.toInt() == (loc['id'] as num?)?.toInt() || cart.items.isEmpty) {
      await ref.read(cartProvider.notifier).setLocation(loc);
    }
  }

  Future<void> _load() async {
    final lang = ref.read(localeProvider);
    final api = ref.read(apiProvider);
    final id = _locationId;
    if (id <= 0) {
      if (mounted) context.go('/points');
      return;
    }
    final params = {'location': id, 'lang': lang, 'is_active': true};
    final locParams = {'lang': lang};
    final discParams = {'is_active': true};

    // Instant paint from cache (Menu.jsx peekCache) — no skeleton flash on revisit.
    final cachedLoc = api.peekCache('/locations/$id/', locParams);
    final cachedCats = api.peekCache('/categories/', params);
    final cachedProds = api.peekCache('/products/', params);
    final cachedDiscs = api.peekCache('/discounts/', discParams);
    final hasCache = cachedLoc is Map && cachedCats != null && cachedProds != null;
    if (hasCache) {
      _applyData(
        loc: Map<String, dynamic>.from(cachedLoc),
        cats: _asMaps(cachedCats),
        prods: _asMaps(cachedProds),
        discs: _asMaps(cachedDiscs),
      );
      if (mounted) {
        setState(() {
          error = false;
          loading = false;
        });
        await _syncCartLocation();
        if (!mounted) return;
        final s = _sections(lang);
        activeCat = showDiscounts ? _discountsTab : (s.isEmpty ? null : s.first.id);
        _syncTab();
      }
    } else if (mounted) {
      setState(() {
        error = false;
        loading = true;
      });
    }

    try {
      final results = await Future.wait([
        api.location(id, locParams),
        api.categories(params),
        api.products(params),
        api.discounts(discParams).catchError((_) => <Map<String, dynamic>>[]),
      ]);
      if (!mounted) return;
      _applyData(
        loc: results[0] as Map<String, dynamic>,
        cats: (results[1] as List).cast<Map<String, dynamic>>(),
        prods: (results[2] as List).cast<Map<String, dynamic>>(),
        discs: (results[3] as List).cast<Map<String, dynamic>>(),
      );
      await _syncCartLocation();
    } catch (e) {
      if (e is DioException && e.response?.statusCode == 404) {
        if (mounted) context.go('/points');
        return;
      }
      if (!hasCache) error = true;
    }
    if (!mounted) return;
    setState(() => loading = false);
    final s = _sections(lang);
    activeCat = showDiscounts ? _discountsTab : (s.isEmpty ? null : s.first.id);
    _syncTab();
  }

  List<Map<String, dynamic>> get _activeDiscounts {
    final list = filterActiveDiscounts(discounts, _locationId);
    final ids = list.map((d) => d['id']).toSet();
    for (final p in products) {
      final d = p['active_discount'];
      if (d is Map && d['id'] != null && !ids.contains(d['id'])) {
        ids.add(d['id']);
        list.add({...Map<String, dynamic>.from(d), 'is_currently_active': true});
      }
    }
    return list;
  }

  bool _matches(Map<String, dynamic> p) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final name = '${p['display_name'] ?? p['name'] ?? ''}'.toLowerCase();
    final desc = '${p['display_description'] ?? p['description'] ?? ''}'.toLowerCase();
    return name.contains(q) || desc.contains(q);
  }

  List<Map<String, dynamic>> get _discountedProducts =>
      discountedProducts(products, _activeDiscounts).where(_matches).toList();

  List<_Section> _sections(String lang) {
    final by = <Object, List<Map<String, dynamic>>>{};
    for (final p in products.where(_matches)) {
      by.putIfAbsent(p['category'] ?? _other, () => []).add(p);
    }
    final known = categories.map((c) => c['id']).toSet();
    final out = <_Section>[
      for (final c in categories)
        if (by[c['id']] != null)
          _Section(c['id'], '${c['display_name'] ?? c['name_override'] ?? c['name']}', by[c['id']]!),
    ];
    final leftover = <Map<String, dynamic>>[];
    by.forEach((key, items) {
      if (!known.contains(key)) leftover.addAll(items);
    });
    if (leftover.isNotEmpty) out.add(_Section(_other, tr(lang, 'menu_other'), leftover));
    return out;
  }

  void _syncTab() {
    if (loading) return;
    final lang = ref.read(localeProvider);
    if (widget.discountsOnly) {
      if (_activeDiscounts.isEmpty) {
        setState(() => showDiscounts = false);
        context.go('/menu/$_locationId');
        showDiscountsEmptyModal(context, lang);
        return;
      }
      setState(() {
        showDiscounts = true;
        activeCat = _discountsTab;
      });
      return;
    }
    setState(() {
      showDiscounts = false;
      if (activeCat == _discountsTab || activeCat == null) {
        final s = _sections(lang);
        activeCat = s.isEmpty ? null : s.first.id;
      }
    });
  }

  double? _offsetOf(Object id) {
    final ro = _keys[id]?.currentContext?.findRenderObject();
    if (ro == null || !ro.attached) return null;
    final viewport = RenderAbstractViewport.maybeOf(ro);
    if (viewport == null) return null;
    return viewport.getOffsetToReveal(ro, 0).offset - _toolbarExtent;
  }

  void _spy() {
    if (_scrollingTo != null || showDiscounts || loading) return;
    final sections = _sections(ref.read(localeProvider));
    if (sections.isEmpty) return;
    Object next = sections.first.id;
    for (final s in sections) {
      final o = _offsetOf(s.id);
      if (o != null && o <= _scroll.offset + 30) next = s.id;
    }
    if (next != activeCat) setState(() => activeCat = next);
  }

  void _scrollToCat(Object id) {
    if (showDiscounts || widget.discountsOnly) {
      setState(() {
        showDiscounts = false;
        activeCat = id;
      });
      context.go('/menu/$_locationId');
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToCat(id));
      return;
    }
    setState(() => activeCat = id);
    final o = _offsetOf(id);
    if (o == null || !_scroll.hasClients) return;
    _scrollingTo = id;
    _scrollingTimer?.cancel();
    _scrollingTimer = Timer(const Duration(milliseconds: 800), () => _scrollingTo = null);
    _scroll.animateTo(
      o.clamp(0.0, _scroll.position.maxScrollExtent),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeInOutCubic,
    );
  }

  void _openDiscounts() {
    if (!loading && _activeDiscounts.isEmpty) {
      showDiscountsEmptyModal(context, ref.read(localeProvider));
      return;
    }
    setState(() {
      showDiscounts = true;
      activeCat = _discountsTab;
    });
    context.go('/menu/$_locationId?tab=discounts');
    if (_scroll.hasClients) {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 380), curve: Curves.easeInOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String>(localeProvider, (prev, next) {
      if (prev != null && prev != next) _load();
    });
    final t = DD.of(context);
    final lang = ref.watch(localeProvider);
    final sections = loading ? <_Section>[] : _sections(lang);
    final activeDiscounts = loading ? <Map<String, dynamic>>[] : _activeDiscounts;
    final discounted = loading ? <Map<String, dynamic>>[] : _discountedProducts;

    final slivers = <Widget>[
      SliverToBoxAdapter(child: _hero(t, lang, activeDiscounts)),
      if (!loading)
        SliverPersistentHeader(
          pinned: true,
          delegate: _ToolbarDelegate(
            child: _Toolbar(
              lang: lang,
              onQuery: (v) => setState(() => query = v),
              tabs: [
                _CatTab(
                  label: tr(lang, 'menu_discounts'),
                  count: activeDiscounts.length,
                  discount: true,
                  active: activeCat == _discountsTab || showDiscounts,
                  onTap: _openDiscounts,
                ),
                for (final s in sections)
                  _CatTab(label: s.name, active: activeCat == s.id && !showDiscounts, onTap: () => _scrollToCat(s.id)),
              ],
            ),
          ),
        ),
      const SliverToBoxAdapter(child: SizedBox(height: 14)),
    ];

    if (loading) {
      slivers.add(const SliverToBoxAdapter(child: _MenuSkeleton()));
    } else if (error) {
      slivers.add(SliverToBoxAdapter(
        child: _Empty(
          text: tr(lang, 'common_error'),
          action: DDButton(
            label: tr(lang, 'common_retry'),
            variant: DDButtonVariant.dark,
            height: 36,
            padding: 14,
            fontSize: 13,
            onTap: _load,
          ),
        ),
      ));
    } else if (showDiscounts) {
      slivers.add(SliverToBoxAdapter(child: _SectionTitle(name: tr(lang, 'menu_discounts'), count: discounted.length)));
      slivers.add(discounted.isEmpty
          ? SliverToBoxAdapter(child: _Empty(text: tr(lang, 'menu_discountsEmpty')))
          : ProductGridSliver(products: discounted, lang: lang));
    } else if (sections.isEmpty) {
      slivers.add(SliverToBoxAdapter(child: _Empty(text: tr(lang, 'menu_empty'))));
    } else {
      for (final (i, s) in sections.indexed) {
        slivers.add(SliverToBoxAdapter(
          child: Container(
            key: _keys.putIfAbsent(s.id, GlobalKey.new),
            margin: EdgeInsets.only(top: i == 0 ? 0 : 38),
            padding: EdgeInsets.only(top: i == 0 ? 0 : 20),
            decoration: i == 0 ? null : BoxDecoration(border: Border(top: BorderSide(color: t.border))),
            child: _SectionTitle(name: s.name, count: s.items.length),
          ),
        ));
        slivers.add(ProductGridSliver(products: s.items, lang: lang));
      }
    }
    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 130)));

    return ColoredBox(
      color: t.white,
      child: Stack(
        children: [
          CustomScrollView(controller: _scroll, slivers: slivers),
          const Positioned(left: 0, right: 0, bottom: 4, child: StickyCartBar()),
        ],
      ),
    );
  }

  Widget _hero(DD t, String lang, List<Map<String, dynamic>> activeDiscounts) {
    final loc = location;
    final address = '${loc?['display_address'] ?? loc?['address'] ?? ''}';
    final phone = '${loc?['phone'] ?? ''}';
    final meta = TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.muted);
    final width = MediaQuery.sizeOf(context).width;
    return Container(
      padding: const EdgeInsets.fromLTRB(_pad, 12, _pad, 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: t.dark ? const [Color(0x1FF19114), Color(0x00F19114)] : const [Color(0xFFFFF3E3), Color(0x00FFF3E3)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => context.go('/points'),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DDIconView(DDIcon.arrowLeft, size: 16, color: t.muted),
                  const SizedBox(width: 6),
                  Text(tr(lang, 'nav_changePoint'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.muted)),
                ],
              ),
            ),
          ),
          if (loc == null)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Shimmer(width: 280, height: 44, radius: BorderRadius.all(Radius.circular(16))),
            )
          else ...[
            Text(
              '${loc['display_name'] ?? loc['name'] ?? ''}',
              style: TextStyle(
                fontSize: (width * 0.07).clamp(24.0, 32.0),
                fontWeight: FontWeight.w900,
                height: 1.15,
                letterSpacing: -0.6,
                color: t.black,
              ),
            ),
            if (address.isNotEmpty || phone.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    if (address.isNotEmpty)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          DDIconView(DDIcon.pin, size: 15, color: t.muted),
                          const SizedBox(width: 6),
                          Flexible(child: Text(address, style: meta)),
                        ],
                      ),
                    if (phone.isNotEmpty)
                      GestureDetector(
                        onTap: () => launchUrl(Uri.parse('tel:$phone')),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            DDIconView(DDIcon.phone, size: 15, color: t.muted),
                            const SizedBox(width: 6),
                            Text(phone, style: meta),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween(begin: const Offset(0, -0.04), end: Offset.zero).animate(anim),
                  child: child,
                ),
              ),
              child: showDiscounts && activeDiscounts.isNotEmpty
                  ? Padding(
                      key: const ValueKey('d'),
                      padding: const EdgeInsets.only(top: 8),
                      child: Column(
                        children: [
                          for (final (i, d) in activeDiscounts.indexed) ...[
                            if (i > 0) const SizedBox(height: 6),
                            DiscountCard(discount: d, lang: lang),
                          ],
                        ],
                      ),
                    )
                  : const SizedBox(key: ValueKey('n'), width: double.infinity),
            ),
          ],
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.text, this.action});
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 60),
      child: Column(
        children: [
          Text(text, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: DD.of(context).muted)),
          if (action != null) ...[const SizedBox(height: 12), action!],
        ],
      ),
    );
  }
}

/// `.menu-section-title` + count pill.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.name, required this.count});
  final String name;
  final int count;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(_pad, 0, _pad, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              name,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, height: 1.15, letterSpacing: -0.36, color: t.black),
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(999)),
            child: Text('$count', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, height: 1.3, color: t.muted)),
          ),
        ],
      ),
    );
  }
}

/// `.menu-toolbar`: search + category tabs, frosted, pinned under the header.
class _Toolbar extends StatefulWidget {
  const _Toolbar({required this.lang, required this.onQuery, required this.tabs});
  final String lang;
  final ValueChanged<String> onQuery;
  final List<Widget> tabs;

  @override
  State<_Toolbar> createState() => _ToolbarState();
}

class _ToolbarState extends State<_Toolbar> {
  final _focus = FocusNode();
  final _ctrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final focused = _focus.hasFocus;
    // Mobile: toolbar padding 8 + inner 8 each side, search 40, gap 6, tabs 36.
    return Material(
      color: t.dark ? const Color(0xF51A1F2E) : const Color(0xE6FFFFFF),
      child: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: DecoratedBox(
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.border))),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(_pad, 16, _pad, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 40,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: focused ? t.elevated : t.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: focused ? (t.dark ? const Color(0xFFFFB045) : brandHover) : brand),
                        boxShadow: [
                          BoxShadow(color: Color(focused ? 0x47F19114 : 0x38F19114), offset: const Offset(0, 1)),
                          BoxShadow(
                            color: Color(focused ? 0x38F19114 : 0x24F19114),
                            blurRadius: focused ? 18 : 14,
                            offset: Offset(0, focused ? 8 : 6),
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          children: [
                            DDIconView(DDIcon.search, size: 18, color: t.muted),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _ctrl,
                                focusNode: _focus,
                                onChanged: widget.onQuery,
                                cursorColor: brand,
                                textInputAction: TextInputAction.search,
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.black),
                                decoration: InputDecoration(
                                  isCollapsed: true,
                                  filled: false,
                                  border: InputBorder.none,
                                  hintText: tr(widget.lang, 'menu_search'),
                                  hintStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.muted),
                                ),
                              ),
                            ),
                            if (_ctrl.text.isNotEmpty)
                              GestureDetector(
                                onTap: () {
                                  _ctrl.clear();
                                  widget.onQuery('');
                                  setState(() {});
                                },
                                child: DDIconView(DDIcon.close, size: 16, color: t.muted),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.zero,
                        itemCount: widget.tabs.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 6),
                        itemBuilder: (_, i) => Align(alignment: Alignment.center, child: widget.tabs[i]),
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

class _ToolbarDelegate extends SliverPersistentHeaderDelegate {
  _ToolbarDelegate({required this.child});
  final Widget child;

  @override
  double get minExtent => _toolbarExtent;
  @override
  double get maxExtent => _toolbarExtent;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => SizedBox.expand(child: child);

  @override
  bool shouldRebuild(covariant _ToolbarDelegate oldDelegate) => true;
}

/// `.cat-tab` (+ `.is-discount`, `.cat-tab-count`).
class _CatTab extends StatelessWidget {
  const _CatTab({required this.label, required this.active, required this.onTap, this.discount = false, this.count = 0});
  final String label;
  final bool active;
  final bool discount;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final discountIdle = discount && !active;
    final discountFg = t.dark ? const Color(0xFFFFB045) : const Color(0xFFB86A00);
    final fg = active ? Colors.white : (discountIdle ? discountFg : t.black);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? brand : (discountIdle ? Color(t.dark ? 0x24F19114 : 0x1AF19114) : Colors.transparent),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? brand : (discountIdle ? const Color(0x73F19114) : Colors.transparent),
            width: 1.5,
          ),
          boxShadow: active ? const [BoxShadow(color: Color(0x59F19114), blurRadius: 20, offset: Offset(0, 8))] : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg)),
            if (count > 0) ...[
              const SizedBox(width: 6),
              Container(
                constraints: const BoxConstraints(minWidth: 18),
                height: 18,
                padding: const EdgeInsets.symmetric(horizontal: 5),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: active ? const Color(0x47FFFFFF) : const Color(0x33F19114),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text('$count', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, height: 1, color: fg)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// `components/MenuSkeleton.jsx` + mobile overrides from `responsive.css`.
class _MenuSkeleton extends StatelessWidget {
  const _MenuSkeleton();

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final line = BorderRadius.circular(999);
    return Padding(
      padding: const EdgeInsets.fromLTRB(_pad, 0, _pad, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Shimmer(height: 42, radius: line),
          const SizedBox(height: 10),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 6,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => Shimmer(width: 56.0 + (i % 3) * 28, height: 36, radius: line),
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (_, box) {
              final w = (box.maxWidth - 14) / 2;
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  for (var i = 0; i < 6; i++)
                    SizedBox(
                      width: w,
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: t.dark ? t.elevated : Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: t.dark ? t.border : const Color(0xFFECE7DF), width: 1.5),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AspectRatio(
                              aspectRatio: 1,
                              child: Shimmer(radius: BorderRadius.circular(12)),
                            ),
                            const SizedBox(height: 8),
                            FractionallySizedBox(widthFactor: 0.78, child: Shimmer(height: 14, radius: line)),
                            const SizedBox(height: 8),
                            FractionallySizedBox(widthFactor: 0.42, child: Shimmer(height: 12, radius: line)),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// `.product-grid` (2 columns, gap 14) of [ProductCard]s.
class ProductGridSliver extends ConsumerWidget {
  const ProductGridSliver({required this.products, required this.lang, super.key});
  final List<Map<String, dynamic>> products;
  final String lang;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: _pad),
      sliver: SliverLayoutBuilder(
        builder: (context, c) {
          final cell = (c.crossAxisExtent - 14) / 2;
          // Square media (cell−16) + body (title + price row + paddings) ≈ cell + 96.
          return SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              mainAxisExtent: cell + 96,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, i) => ProductCard(
                product: products[i],
                onOpen: () => openProductModal(context, ref, products[i], lang),
                onQuickAdd: () => quickAddProduct(context, ref, products[i], lang),
              ),
              childCount: products.length,
            ),
          );
        },
      ),
    );
  }
}

/// `components/ProductCard.jsx` (mobile sizes).
class ProductCard extends ConsumerWidget {
  const ProductCard({required this.product, required this.onOpen, required this.onQuickAdd, super.key});
  final Map<String, dynamic> product;
  final VoidCallback onOpen;
  final VoidCallback onQuickAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = DD.of(context);
    final lang = ref.watch(localeProvider);
    final hint = minPrice(product);
    final discount = product['active_discount'];
    final name = '${product['display_name'] ?? product['name'] ?? ''}';
    final percent = discount is Map ? asDouble(discount['percent']) : 0.0;
    return GestureDetector(
      onTap: onOpen,
      child: Container(
        decoration: BoxDecoration(
          color: t.dark ? const Color(0xFF222938) : Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: brand),
          boxShadow: const [
            BoxShadow(color: Color(0x33F19114), offset: Offset(0, 1)),
            BoxShadow(color: Color(0x1FF19114), blurRadius: 20, offset: Offset(0, 8)),
            BoxShadow(color: Color(0x0A0A0A0A), blurRadius: 6, offset: Offset(0, 2)),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: FoodImage(src: productImage(product), radius: 14),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _MarqueeTitle(
                          text: name,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.14,
                            height: 1.3,
                            color: t.black,
                          ),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.only(top: 12),
                          decoration: BoxDecoration(
                            border: Border(top: BorderSide(color: t.dark ? t.border : const Color(0xFFF0EBE3))),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (hint.from)
                                      Padding(
                                        padding: const EdgeInsets.only(bottom: 1),
                                        child: Text(
                                          tr(lang, 'menu_from').toLowerCase(),
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.44,
                                            height: 1.15,
                                            color: brand,
                                          ),
                                        ),
                                      ),
                                    Text(
                                      formatMoney(hint.price),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, height: 1.15, color: t.black),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              GestureDetector(
                                onTap: onQuickAdd,
                                child: Container(
                                  width: 36,
                                  height: 36,
                                  decoration: const BoxDecoration(
                                    color: brand,
                                    shape: BoxShape.circle,
                                    boxShadow: [BoxShadow(color: Color(0x59F19114), blurRadius: 20, offset: Offset(0, 10))],
                                  ),
                                  child: Center(child: DDIconView(DDIcon.plus, size: 20, color: t.white)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (discount is Map)
              Positioned(
                top: 12,
                left: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: t.black, borderRadius: BorderRadius.circular(999)),
                  child: Text(
                    percent > 0 ? '−${percent % 1 == 0 ? percent.toInt() : percent}%' : '${discount['title'] ?? ''}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.white),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// `.product-card-title.is-marquee`: scrolls only when the name overflows.
class _MarqueeTitle extends StatefulWidget {
  const _MarqueeTitle({required this.text, required this.style});
  final String text;
  final TextStyle style;

  @override
  State<_MarqueeTitle> createState() => _MarqueeTitleState();
}

class _MarqueeTitleState extends State<_MarqueeTitle> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 9));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: (widget.style.fontSize ?? 14) * (widget.style.height ?? 1.3),
      child: LayoutBuilder(
        builder: (context, box) {
          final painter = TextPainter(
            text: TextSpan(text: widget.text, style: widget.style),
            textDirection: TextDirection.ltr,
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          final overflow = painter.width > box.maxWidth + 2;
          if (!overflow) {
            if (_c.isAnimating) _c.stop();
            return Text(widget.text, maxLines: 1, softWrap: false, overflow: TextOverflow.clip, style: widget.style);
          }
          if (!_c.isAnimating) _c.repeat();
          final gap = (widget.style.fontSize ?? 14) * 2;
          final run = painter.width + gap;
          return ClipRect(
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, _) => OverflowBox(
                alignment: Alignment.centerLeft,
                maxWidth: double.infinity,
                child: Transform.translate(
                  offset: Offset(-run * _c.value, 0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(padding: EdgeInsets.only(right: gap), child: Text(widget.text, style: widget.style)),
                      Padding(padding: EdgeInsets.only(right: gap), child: Text(widget.text, style: widget.style)),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// `components/StickyCartBar.jsx`: orange pill above the tab bar while the cart has items.
class StickyCartBar extends ConsumerWidget {
  const StickyCartBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    final lang = ref.watch(localeProvider);
    final count = cart.count;
    final visible = count > 0;
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        offset: visible ? Offset.zero : const Offset(0, 2),
        duration: const Duration(milliseconds: 420),
        curve: visible ? Curves.easeOutBack : Curves.easeIn,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 260),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: _PressScale(
                  onTap: () => context.go('/cart'),
                  child: Container(
                    height: 64,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: brand,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: const [
                        BoxShadow(color: Color(0x59F19114), blurRadius: 40, offset: Offset(0, 18)),
                        BoxShadow(color: Color(0x1F000000), blurRadius: 12, offset: Offset(0, 4)),
                      ],
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 46,
                          height: 46,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Container(
                                decoration: const BoxDecoration(color: Color(0x47000000), shape: BoxShape.circle),
                                child: const Center(child: DDIconView(DDIcon.bag, size: 20, color: Colors.white)),
                              ),
                              Positioned(
                                top: -4,
                                right: -4,
                                child: TweenAnimationBuilder<double>(
                                  key: ValueKey(count),
                                  tween: Tween(begin: 1.6, end: 1),
                                  duration: const Duration(milliseconds: 500),
                                  curve: Curves.elasticOut,
                                  builder: (_, s, child) => Transform.scale(scale: s, child: child),
                                  child: Container(
                                    constraints: const BoxConstraints(minWidth: 20),
                                    height: 20,
                                    padding: const EdgeInsets.symmetric(horizontal: 5),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
                                    child: Text(
                                      '$count',
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, height: 1, color: ink),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            '$count ${tr(lang, 'cart_pcs')}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Container(
                          height: 46,
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          decoration: BoxDecoration(color: const Color(0x2EFFFFFF), borderRadius: BorderRadius.circular(999)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                formatMoney(cart.total),
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white),
                              ),
                              const SizedBox(width: 8),
                              const DDIconView(DDIcon.arrowRight, size: 18, color: Colors.white),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PressScale extends StatefulWidget {
  const _PressScale({required this.child, required this.onTap, this.scale = 0.97});
  final Widget child;
  final VoidCallback onTap;
  final double scale;

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

void addProductToCart(
  BuildContext context,
  WidgetRef ref,
  Map<String, dynamic> product,
  Map<String, dynamic>? variant,
  int quantity,
  String lang,
) {
  final name = '${product['display_name'] ?? product['name'] ?? ''}';
  ref.read(cartProvider.notifier).add(CartItem(
        productId: (product['id'] as num).toInt(),
        variantId: (variant?['id'] as num?)?.toInt(),
        name: name,
        variantName: variant != null && activeVariants(product).length > 1 ? '${variant['name'] ?? ''}' : '',
        image: productImage(product),
        unitPrice: unitPrice(product, variant),
        quantity: quantity,
      ));
  showSiteToast(context, '$name — ${tr(lang, 'product_added').toLowerCase()}');
}

void quickAddProduct(BuildContext context, WidgetRef ref, Map<String, dynamic> product, String lang) {
  if (activeVariants(product).length > 1) {
    openProductModal(context, ref, product, lang);
    return;
  }
  addProductToCart(context, ref, product, defaultVariant(product), 1, lang);
}

/// `components/ProductModal.jsx` as the mobile bottom sheet.
Future<void> openProductModal(BuildContext context, WidgetRef ref, Map<String, dynamic> product, String lang) {
  return showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr(lang, 'close'),
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 380),
    pageBuilder: (ctx, _, _) => _ProductModal(
      product: product,
      onAdd: (variant, qty) {
        Navigator.of(ctx).pop();
        if (context.mounted) addProductToCart(context, ref, product, variant, qty, lang);
      },
    ),
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
      return Stack(
        fit: StackFit.expand,
        children: [
          // Barrier only — keep blur off the sheet (Flutter web paints grey through siblings).
          Positioned.fill(
            child: GestureDetector(
              onTap: () => Navigator.of(ctx).maybePop(),
              child: FadeTransition(
                opacity: anim,
                child: ClipRect(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                    child: const ColoredBox(color: Color(0x800A0A0A)),
                  ),
                ),
              ),
            ),
          ),
          AnimatedBuilder(
            animation: curved,
            builder: (_, c) => Opacity(
              opacity: curved.value.clamp(0.0, 1.0),
              child: Transform.translate(
                offset: Offset(0, 60 * (1 - curved.value)),
                child: Transform.scale(scale: 0.97 + 0.03 * curved.value, alignment: Alignment.bottomCenter, child: c),
              ),
            ),
            child: child,
          ),
        ],
      );
    },
  );
}

class _ProductModal extends ConsumerStatefulWidget {
  const _ProductModal({required this.product, required this.onAdd});
  final Map<String, dynamic> product;
  final void Function(Map<String, dynamic>? variant, int qty) onAdd;

  @override
  ConsumerState<_ProductModal> createState() => _ProductModalState();
}

class _ProductModalState extends ConsumerState<_ProductModal> {
  late final variants = activeVariants(widget.product);
  late final gallery = productGallery(widget.product);
  late Object? variantId = defaultVariant(widget.product)?['id'];
  int qty = 1;
  int slide = 0;
  int direction = 1;

  void _go(int i) {
    if (i < 0 || i >= gallery.length || i == slide) return;
    setState(() {
      direction = i > slide ? 1 : -1;
      slide = i;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final lang = ref.watch(localeProvider);
    final size = MediaQuery.sizeOf(context);
    final product = widget.product;
    final variant = variants.firstWhere((v) => v['id'] == variantId, orElse: () => defaultVariant(product) ?? {});
    final chosen = variant.isEmpty ? null : variant;
    final price = unitPrice(product, chosen);
    final discount = product['active_discount'];
    final name = '${product['display_name'] ?? product['name'] ?? ''}';
    final desc = '${product['display_description'] ?? ''}'.trim();
    final percent = discount is Map ? asDouble(discount['percent']) : 0.0;

    // Opaque sheet (RepaintBoundary + solid fill) so web BackdropFilter cannot wash the body grey.
    final sheetBg = t.elevated;
    return Align(
      alignment: Alignment.bottomCenter,
      child: RepaintBoundary(
        child: Container(
          constraints: BoxConstraints(maxHeight: size.height * 0.92, maxWidth: 920),
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            boxShadow: const [BoxShadow(color: Color(0x4D000000), blurRadius: 100, offset: Offset(0, 40))],
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: Stack(
              children: [
                ColoredBox(
                  color: sheetBg,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ColoredBox(
                          color: t.surface,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _stage(size),
                                if (gallery.length > 1) ...[
                                  const SizedBox(height: 12),
                                  SizedBox(
                                    height: 64,
                                    child: ListView.separated(
                                      scrollDirection: Axis.horizontal,
                                      itemCount: gallery.length,
                                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                                      itemBuilder: (_, i) => GestureDetector(
                                        onTap: () => _go(i),
                                        child: AnimatedOpacity(
                                          duration: const Duration(milliseconds: 200),
                                          opacity: i == slide ? 1 : 0.6,
                                          child: AnimatedContainer(
                                            duration: const Duration(milliseconds: 200),
                                            width: 64,
                                            height: 64,
                                            decoration: BoxDecoration(
                                              color: Shimmer.base(context),
                                              borderRadius: BorderRadius.circular(14),
                                              border: Border.all(color: i == slide ? brand : Colors.transparent, width: 2),
                                            ),
                                            clipBehavior: Clip.antiAlias,
                                            child: FoodImage(src: gallery[i], radius: 12, progress: false),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        ColoredBox(
                          color: sheetBg,
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(20, 22, 20, 24 + MediaQuery.paddingOf(context).bottom),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (discount is Map) ...[
                                  Container(
                                    height: 26,
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(color: t.primarySoft, borderRadius: BorderRadius.circular(999)),
                                    child: Text(
                                      '${discount['title'] ?? ''}${percent > 0 ? ' · −${percent % 1 == 0 ? percent.toInt() : percent}%' : ''}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: t.dark ? const Color(0xFFFFB045) : brandHover,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                ],
                                Padding(
                                  padding: const EdgeInsets.only(right: 40),
                                  child: Text(
                                    name,
                                    style: TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w900,
                                      height: 1.15,
                                      letterSpacing: -0.48,
                                      color: t.black,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  desc.isEmpty ? tr(lang, 'product_noDescription') : desc,
                                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, height: 1.5, color: t.muted),
                                ),
                                if (variants.length > 1) ...[
                                  const SizedBox(height: 20),
                                  Text(
                                    tr(lang, 'product_variants').toUpperCase(),
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.72, color: t.muted),
                                  ),
                                  const SizedBox(height: 10),
                                  _Segmented(
                                    variants: variants,
                                    selected: variantId,
                                    weightUnit: tr(lang, 'product_weight'),
                                    onChanged: (id) => setState(() => variantId = id),
                                  ),
                                ],
                                const SizedBox(height: 32),
                                _buyRow(lang, price),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 16,
                  right: 16,
                  child: Material(
                    color: const Color(0xEBFFFFFF),
                    shape: const CircleBorder(),
                    shadowColor: const Color(0x14000000),
                    elevation: 6,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => Navigator.of(context).maybePop(),
                      child: const SizedBox(
                        width: 42,
                        height: 42,
                        child: Center(child: DDIconView(DDIcon.close, size: 20, color: ink)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _stage(Size size) {
    return LayoutBuilder(
      builder: (context, box) {
        final h = math.min(box.maxWidth * 3 / 4, size.height * 0.42);
        return GestureDetector(
          onHorizontalDragEnd: gallery.length > 1
              ? (d) {
                  final v = d.primaryVelocity ?? 0;
                  if (v < -200) _go(slide + 1);
                  if (v > 200) _go(slide - 1);
                }
              : null,
          child: Container(
            height: h,
            decoration: BoxDecoration(color: Shimmer.base(context), borderRadius: BorderRadius.circular(24)),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: FractionallySizedBox(
                    widthFactor: 0.7,
                    heightFactor: 0.7,
                    child: ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
                      child: const DecoratedBox(
                        decoration: BoxDecoration(color: Color(0x59F19114), shape: BoxShape.circle),
                      ),
                    ),
                  ),
                ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 420),
                  switchInCurve: Curves.easeOutBack,
                  switchOutCurve: Curves.easeIn,
                  layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
                  transitionBuilder: (child, anim) {
                    final incoming = child.key == ValueKey(slide);
                    final sign = incoming ? direction : -direction;
                    return AnimatedBuilder(
                      animation: anim,
                      builder: (_, c) {
                        final v = 1 - anim.value;
                        return Opacity(
                          opacity: anim.value.clamp(0.0, 1.0),
                          child: Transform.translate(
                            offset: Offset(sign * 80 * v, 0),
                            child: Transform.rotate(angle: sign * 6 * v * math.pi / 180, child: c),
                          ),
                        );
                      },
                      child: child,
                    );
                  },
                  child: KeyedSubtree(
                    key: ValueKey(slide),
                    child: FoodImage(src: gallery.isEmpty ? '' : gallery[slide]),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buyRow(String lang, double price) {
    final stepper = _QtyStepper(value: qty, onChanged: (v) => setState(() => qty = v));
    final cta = _PressScale(
      scale: 0.96,
      onTap: () => widget.onAdd(variants.isEmpty ? null : variants.firstWhere((v) => v['id'] == variantId, orElse: () => variants.first), qty),
      child: Container(
        height: 58,
        padding: const EdgeInsets.only(left: 22, right: 8),
        decoration: BoxDecoration(
          color: brand,
          borderRadius: BorderRadius.circular(999),
          boxShadow: const [BoxShadow(color: Color(0x59F19114), blurRadius: 24, offset: Offset(0, 10))],
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                tr(lang, 'product_add'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white),
              ),
            ),
            const SizedBox(width: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                color: const Color(0x38FFFFFF),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween(begin: const Offset(0, -0.6), end: Offset.zero).animate(anim),
                      child: child,
                    ),
                  ),
                  child: Text(
                    formatMoney(price * qty),
                    key: ValueKey(price * qty),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return LayoutBuilder(
      builder: (_, box) {
        if (box.maxWidth >= 122 + 12 + 270) {
          return Row(children: [stepper, const SizedBox(width: 12), Expanded(child: cta)]);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [stepper, const SizedBox(height: 12), cta],
        );
      },
    );
  }
}

/// `.segmented` with the sliding white pill.
class _Segmented extends StatelessWidget {
  const _Segmented({required this.variants, required this.selected, required this.weightUnit, required this.onChanged});
  final List<Map<String, dynamic>> variants;
  final Object? selected;
  final String weightUnit;
  final ValueChanged<Object?> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(18)),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final v in variants)
            Builder(builder: (context) {
              final active = v['id'] == selected;
              final weight = asDouble(v['weight']);
              return GestureDetector(
                onTap: () => onChanged(v['id']),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  constraints: const BoxConstraints(minHeight: 42),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: active ? (t.dark ? t.elevated : Colors.white) : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: active ? const [BoxShadow(color: Color(0x1A000000), blurRadius: 14, offset: Offset(0, 4))] : null,
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: Text.rich(
                      TextSpan(
                        text: '${v['name'] ?? '—'}',
                        children: [
                          if (weight > 0)
                            TextSpan(
                              text: ' · ${weight % 1 == 0 ? weight.toInt() : weight} $weightUnit',
                              style: TextStyle(fontWeight: FontWeight.w600, color: t.muted),
                            ),
                        ],
                      ),
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: active ? t.black : t.muted),
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}

/// `QuantityStepper` (md): 42px round buttons, animated value.
class _QtyStepper extends StatelessWidget {
  const _QtyStepper({required this.value, required this.onChanged});
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    Widget btn(DDIcon icon, VoidCallback onTap) => Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            hoverColor: t.white,
            onTap: onTap,
            child: SizedBox(width: 42, height: 42, child: Center(child: DDIconView(icon, size: 18, color: t.black))),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          btn(DDIcon.minus, () => onChanged(math.max(1, value - 1))),
          const SizedBox(width: 2),
          SizedBox(
            width: 26,
            child: ClipRect(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween(begin: const Offset(0, -0.6), end: Offset.zero).animate(anim),
                    child: child,
                  ),
                ),
                child: Text(
                  '$value',
                  key: ValueKey(value),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: t.black),
                ),
              ),
            ),
          ),
          const SizedBox(width: 2),
          btn(DDIcon.plus, () => onChanged(value + 1)),
        ],
      ),
    );
  }
}
