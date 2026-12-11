import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config.dart';
import '../../core/format/money.dart';
import '../../core/i18n/strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/dd_icons.dart';
import '../../state/app_state.dart';

/// Success page after checkout — mirrors `OrderSuccess.jsx`.
class OrderSuccessScreen extends ConsumerWidget {
  const OrderSuccessScreen({required this.orderId, this.order, super.key});

  final int orderId;
  final Map<String, dynamic>? order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = DD.of(context);
    final lang = ref.watch(localeProvider);
    final cart = ref.watch(cartProvider);
    final menuId = order?['location'] ?? cart.location?['id'];
    final receipt = mediaUrl('${order?['payment_receipt'] ?? ''}');
    final bank = '${order?['payment_bank'] ?? ''}';
    final bankLabel = switch (bank) {
      'eskhata' => tr(lang, 'checkout_bankEskhata'),
      'dc' => tr(lang, 'checkout_bankDc'),
      'alif' => tr(lang, 'checkout_bankAlif'),
      _ => bank,
    };

    return Scaffold(
      backgroundColor: t.white,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 48, 20, 32),
          children: [
            Center(
              child: Container(
                width: 112,
                height: 112,
                decoration: BoxDecoration(
                  color: brand,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: brand.withValues(alpha: 0.35), blurRadius: 28, offset: const Offset(0, 12))],
                ),
                child: const Center(child: DDIconView(DDIcon.check, size: 48, color: Colors.white)),
              ),
            ),
            const SizedBox(height: 28),
            Text(
              tr(lang, 'success_title'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: t.black, height: 1.15),
            ),
            const SizedBox(height: 10),
            Text(
              tr(lang, 'success_subtitle'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: t.muted, height: 1.4),
            ),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: t.dark ? t.elevated : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: t.border),
              ),
              child: Column(
                children: [
                  _row(t, tr(lang, 'success_number'), '#$orderId'),
                  if (order != null) ...[
                    const SizedBox(height: 10),
                    _row(
                      t,
                      tr(lang, 'orderType_label'),
                      tr(lang, 'orderType_${order!['service_type']}') == 'orderType_${order!['service_type']}'
                          ? '${order!['service_type']}'
                          : tr(lang, 'orderType_${order!['service_type']}'),
                    ),
                    if ('${order!['payment_method']}' == 'online') ...[
                      const SizedBox(height: 10),
                      _row(
                        t,
                        tr(lang, 'checkout_payment'),
                        bankLabel.isEmpty ? tr(lang, 'checkout_payOnline') : '${tr(lang, 'checkout_payOnline')} · $bankLabel',
                      ),
                    ],
                    const SizedBox(height: 10),
                    _row(t, tr(lang, 'cart_total'), formatMoney(order!['total']), bold: true),
                    if (receipt.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Image.network(
                              receipt,
                              height: 180,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const SizedBox.shrink(),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              color: t.surface,
                              child: Text(
                                tr(lang, 'checkout_paymentReceipt'),
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.muted),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => context.go('/profile'),
              style: FilledButton.styleFrom(
                backgroundColor: brand,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: Text(tr(lang, 'success_toOrders'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () => context.go(menuId != null ? '/menu/$menuId' : '/'),
              style: OutlinedButton.styleFrom(
                foregroundColor: t.black,
                side: BorderSide(color: t.border),
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: Text(tr(lang, 'success_again'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(DD t, String label, String value, {bool bold = false}) {
    return Row(
      children: [
        Expanded(child: Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.muted))),
        Text(
          value,
          style: TextStyle(fontSize: 15, fontWeight: bold ? FontWeight.w900 : FontWeight.w800, color: t.black),
        ),
      ],
    );
  }
}
