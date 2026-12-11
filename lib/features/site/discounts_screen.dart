import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format/money.dart';
import '../../core/i18n/strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/dd_icons.dart';
import '../../state/app_state.dart';
import 'site_menu.dart';

/// `frontend/src/pages/site/Discounts.jsx` (styles: points.css, menu.css, cart.css).
class DiscountsScreen extends ConsumerStatefulWidget {
  const DiscountsScreen({super.key});

  @override
  ConsumerState<DiscountsScreen> createState() => _DiscountsScreenState();
}

class _DiscountsScreenState extends ConsumerState<DiscountsScreen> {
  List<Map<String, dynamic>> discounts = [];
  List<Map<String, dynamic>> products = [];
  bool loading = true;
  bool _modalShown = false;
  Object? _loadedFor;

  int? get _locationId => (ref.read(cartProvider).location?['id'] as num?)?.toInt();

  Future<void> _load() async {
    setState(() => loading = true);
    final api = ref.read(apiProvider);
    final lang = ref.read(localeProvider);
    final locationId = _locationId;
    try {
      discounts = await api.discounts({'is_active': true}).catchError((_) => <Map<String, dynamic>>[]);
      if (locationId != null) {
        final prods = await api.products({'location': locationId, 'lang': lang, 'is_active': true});
        products = prods.where((p) => p['is_active'] != false).toList();
      } else {
        products = [];
      }
    } catch (_) {
      products = [];
    } finally {
      if (mounted) {
        setState(() => loading = false);
        if (_active.isEmpty && !_modalShown) {
          _modalShown = true;
          showDiscountsEmptyModal(context, lang);
        }
      }
    }
  }

  List<Map<String, dynamic>> get _active => filterActiveDiscounts(discounts, _locationId);

  List<Map<String, dynamic>> get _discounted => discountedProducts(products, _active);

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(localeProvider);
    final locationId = (ref.watch(cartProvider).location?['id'] as num?)?.toInt();
    final key = '$locationId|$lang';
    if (_loadedFor != key) {
      _loadedFor = key;
      Future.microtask(_load);
    }
    final t = DD.of(context);
    final active = _active;
    final discounted = _discounted;

    return Scaffold(
      backgroundColor: t.white,
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
            sliver: SliverList.list(
              children: [
                Row(
                  children: [
                    DDIconView(DDIcon.percent, size: 22, color: t.black),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tr(lang, 'discountsTitle'),
                        style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, height: 1.15, letterSpacing: -0.52, color: t.black),
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (locationId != null)
                      _SmallBtn(
                        label: tr(lang, 'openMenu'),
                        primary: false,
                        onTap: () => context.go('/menu/$locationId?tab=discounts'),
                      )
                    else
                      _SmallBtn(label: tr(lang, 'points'), primary: true, onTap: () => context.go('/points')),
                  ],
                ),
                const SizedBox(height: 16),
                if (locationId == null) ...[
                  Text(
                    tr(lang, 'discountsPickPoint'),
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.5, color: t.muted),
                  ),
                  const SizedBox(height: 16),
                ],
                if (loading) ...[
                  const SizedBox(height: 8),
                  for (var i = 0; i < 3; i++)
                    Container(
                      height: 72,
                      margin: const EdgeInsets.only(bottom: 6),
                      decoration: BoxDecoration(
                        color: t.dark ? const Color(0xFF3A4458) : const Color(0xFF8B93A1),
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                ] else if (active.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 60),
                    child: Column(
                      children: [
                        Text(
                          tr(lang, 'discountsEmptyTitle'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 1.5, color: t.muted),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          tr(lang, 'discountsEmptySoon'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w400, height: 1.5, color: t.muted),
                        ),
                      ],
                    ),
                  )
                else ...[
                  const SizedBox(height: 8),
                  for (final d in active)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: DiscountCard(discount: d, lang: lang),
                    ),
                ],
              ],
            ),
          ),
          if (!loading && locationId != null && discounted.isNotEmpty) ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 28, 16, 12),
              sliver: SliverToBoxAdapter(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      tr(lang, 'discountsTitle'),
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, height: 1.15, letterSpacing: -0.36, color: t.black),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(999)),
                      child: Text(
                        '${discounted.length}',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.muted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            ProductGridSliver(products: discounted, lang: lang),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ],
      ),
    );
  }
}

class _SmallBtn extends StatelessWidget {
  const _SmallBtn({required this.label, required this.primary, required this.onTap});
  final String label;
  final bool primary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    return Container(
      height: 36,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        boxShadow: primary ? const [BoxShadow(color: Color(0x59F19114), blurRadius: 24, offset: Offset(0, 10))] : null,
      ),
      child: Material(
        color: primary ? brand : t.surface,
        shape: const StadiumBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: primary ? Colors.white : t.black),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

List<Map<String, dynamic>> filterActiveDiscounts(List<Map<String, dynamic>> discounts, int? locationId) {
  final now = DateTime.now();
  return discounts.where((d) {
    if (d['is_active'] == false) return false;
    if (d['is_currently_active'] == false) return false;
    if (d['location'] != null && locationId != null && asDouble(d['location']).toInt() != locationId) return false;
    final starts = DateTime.tryParse('${d['starts_at'] ?? ''}');
    if (starts != null && starts.isAfter(now)) return false;
    final ends = DateTime.tryParse('${d['ends_at'] ?? ''}');
    if (ends != null && ends.isBefore(now)) return false;
    return true;
  }).toList();
}

List<Map<String, dynamic>> discountedProducts(List<Map<String, dynamic>> products, List<Map<String, dynamic>> active) {
  final ids = active.where((d) => d['product'] != null).map((d) => asDouble(d['product']).toInt()).toSet();
  return products.where((p) => p['active_discount'] != null || ids.contains(asDouble(p['id']).toInt())).toList();
}

String discountValueLabel(Map<String, dynamic> d, String lang) {
  final percent = asDouble(d['percent']);
  if (percent > 0) return '−${percent == percent.roundToDouble() ? percent.toInt() : percent}%';
  if (asDouble(d['amount']) > 0) return '−${formatMoney(d['amount'])}';
  return tr(lang, 'discountOff');
}

String _shortDate(String raw) {
  final d = DateTime.tryParse(raw)?.toLocal();
  if (d == null) return raw;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}.${two(d.month)}.${d.year}';
}

class DiscountCard extends StatelessWidget {
  const DiscountCard({required this.discount, required this.lang, super.key});
  final Map<String, dynamic> discount;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final title = '${discount['title'] ?? ''}';
    final value = discountValueLabel(discount, lang);
    final until = discount['ends_at'] != null ? '${tr(lang, 'discountUntil')} ${_shortDate('${discount['ends_at']}')}' : null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0x24F19114), Color(0x0DF19114)],
        ),
        border: Border.all(color: const Color(0x59F19114), width: 1.5),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: brand, borderRadius: BorderRadius.circular(9)),
            child: const DDIconView(DDIcon.percent, size: 18, color: Colors.white),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, height: 1.3, color: t.black)),
                const SizedBox(height: 2),
                Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, height: 1.5, color: Color(0xFFB86A00))),
                if (until != null) ...[
                  const SizedBox(height: 4),
                  Text(until, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.5, color: t.muted)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// `components/DiscountsEmptyModal.jsx` (.sms-modal + .discounts-empty-*).
Future<void> showDiscountsEmptyModal(BuildContext context, String lang) {
  return showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr(lang, 'close'),
    barrierColor: const Color(0x8C0A0A0A),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (ctx, _, _) => _DiscountsEmptyModal(lang: lang),
    transitionBuilder: (ctx, anim, _, child) {
      final curve = CurvedAnimation(parent: anim, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn);
      return FadeTransition(
        opacity: anim,
        child: AnimatedBuilder(
          animation: curve,
          builder: (_, c) => Transform.translate(
            offset: Offset(0, 24 * (1 - curve.value)),
            child: Transform.scale(scale: 0.96 + 0.04 * curve.value, child: c),
          ),
          child: child,
        ),
      );
    },
  );
}

class _DiscountsEmptyModal extends StatelessWidget {
  const _DiscountsEmptyModal({required this.lang});
  final String lang;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: t.elevated,
              borderRadius: BorderRadius.circular(28),
              boxShadow: const [BoxShadow(color: Color(0x47000000), blurRadius: 60, offset: Offset(0, 24))],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 28, 22, 22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: const Color(0x24F19114), borderRadius: BorderRadius.circular(20)),
                          child: const DDIconView(DDIcon.percent, size: 28, color: brand),
                        ),
                        const SizedBox(height: 16),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 28),
                          child: Text(
                            tr(lang, 'discountsEmptyTitle'),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, height: 1.15, letterSpacing: -0.72, color: t.black),
                          ),
                        ),
                        const SizedBox(height: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 280),
                          child: Text(
                            tr(lang, 'discountsEmptySoon'),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.45, color: t.muted),
                          ),
                        ),
                        const SizedBox(height: 22),
                        Container(
                          width: double.infinity,
                          height: 52,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            boxShadow: const [BoxShadow(color: Color(0x59F19114), blurRadius: 24, offset: Offset(0, 10))],
                          ),
                          child: Material(
                            color: brand,
                            shape: const StadiumBorder(),
                            child: InkWell(
                              customBorder: const StadiumBorder(),
                              onTap: () => Navigator.of(context).pop(),
                              child: Center(
                                child: Text(
                                  tr(lang, 'discountsEmptyOk'),
                                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    top: 14,
                    right: 14,
                    child: Material(
                      color: t.surface,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => Navigator.of(context).pop(),
                        child: SizedBox(
                          width: 36,
                          height: 36,
                          child: Center(child: DDIconView(DDIcon.close, size: 18, color: t.muted)),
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
