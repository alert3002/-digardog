import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../core/i18n/strings.dart';
import '../../core/secure_screen.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/dd_modal.dart';

String paymentBankLabel(String lang, Map<String, dynamic> order) {
  final method = '${order['payment_method'] ?? ''}';
  if (method != 'online') return tr(lang, 'checkout_payOnDelivery');
  final bank = '${order['payment_bank'] ?? ''}';
  final bankLabel = switch (bank) {
    'eskhata' => tr(lang, 'checkout_bankEskhata'),
    'dc' => tr(lang, 'checkout_bankDc'),
    'alif' => tr(lang, 'checkout_bankAlif'),
    _ => bank,
  };
  if (bankLabel.isEmpty) return tr(lang, 'checkout_payOnline');
  return '${tr(lang, 'checkout_payOnline')} · $bankLabel';
}

Future<void> showPaymentReceiptModal(
  BuildContext context, {
  required Map<String, dynamic> order,
  required String lang,
}) async {
  final url = mediaUrl('${order['payment_receipt'] ?? ''}');
  if (url.isEmpty) return;

  await SecureScreen.enter();
  try {
    if (!context.mounted) return;
    await showDDModal<void>(
      context,
      label: tr(lang, 'checkout_paymentReceipt'),
      builder: (ctx) {
        final t = DD.of(ctx);
        return DDModalCard(
          onClose: () => Navigator.of(ctx).pop(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tr(lang, 'checkout_paymentReceipt'),
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: t.black),
              ),
              const SizedBox(height: 8),
              Text(
                paymentBankLabel(lang, order),
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: t.muted),
              ),
              const SizedBox(height: 6),
              Text(
                tr(lang, 'checkout_receiptNoSave'),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.muted, height: 1.35),
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Stack(
                  children: [
                    Image.network(
                      url,
                      width: double.infinity,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => Container(
                        height: 180,
                        alignment: Alignment.center,
                        color: t.surface,
                        child: Text('—', style: TextStyle(color: t.muted)),
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(painter: _ReceiptWatermarkPainter(tr(lang, 'checkout_paymentReceipt'))),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  } finally {
    await SecureScreen.leave();
  }
}

class _ReceiptWatermarkPainter extends CustomPainter {
  _ReceiptWatermarkPainter(this.text);
  final String text;

  @override
  void paint(Canvas canvas, Size size) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.18),
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    canvas.save();
    canvas.translate(size.width * 0.08, size.height * 0.55);
    canvas.rotate(-0.45);
    for (var i = -1; i < 4; i++) {
      tp.paint(canvas, Offset(i * (tp.width + 28), i * 36.0));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ReceiptWatermarkPainter oldDelegate) => oldDelegate.text != text;
}
