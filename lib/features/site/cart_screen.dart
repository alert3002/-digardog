import 'dart:convert';
import 'dart:ui' show PathMetric;


import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../../core/api/api_client.dart';
import '../../core/format/money.dart';
import '../../core/i18n/strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/dd_icons.dart';
import '../../core/ui/dd_modal.dart';
import '../../core/ui/food_image.dart';
import '../../core/ui/sms_code_modal.dart';
import '../../state/app_state.dart';
import 'address_map_picker.dart';

const _customerKey = 'dd_customer';
const _success = Color(0xFF2FA86B);

/// `pages/site/Checkout.jsx` (`/cart`).
class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key});

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  final phone = TextEditingController();
  final name = TextEditingController();
  final address = TextEditingController();
  final comment = TextEditingController();
  final promo = TextEditingController();
  LatLng? mapPos;
  Map<String, String> errors = {};
  String promoError = '';
  bool promoLoading = false;
  bool submitting = false;
  bool _verifying = false;
  String paymentMethod = 'on_delivery';
  String paymentBank = '';
  String? receiptPath;
  String pointPhone = '';

  @override
  void initState() {
    super.initState();
    final saved = _readCustomer();
    final user = ref.read(authProvider).user;
    final raw = '${user?['phone'] ?? saved['customer_phone'] ?? ''}'.replaceAll(RegExp(r'\D'), '');
    if (raw.startsWith('992') && raw.length == 12) {
      phone.text = raw.substring(3);
    } else if (raw.length == 9) {
      phone.text = raw;
    }
    name.text = '${saved['customer_name'] ?? user?['first_name'] ?? ''}';
    address.text = '${saved['delivery_address'] ?? ''}';
    promo.text = '${ref.read(cartProvider).promo?['code'] ?? ''}';
    pointPhone = '${ref.read(cartProvider).location?['phone'] ?? ''}';
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensurePointPhone());
  }

  Future<void> _ensurePointPhone() async {
    final loc = ref.read(cartProvider).location;
    if (loc == null) return;
    final existing = '${loc['phone'] ?? pointPhone}'.trim();
    if (existing.isNotEmpty) {
      if (mounted && pointPhone != existing) setState(() => pointPhone = existing);
      return;
    }
    final id = (loc['id'] as num?)?.toInt();
    if (id == null) return;
    try {
      final full = await ref.read(apiProvider).location(id, {'lang': ref.read(localeProvider)});
      final phone = '${full['phone'] ?? ''}'.trim();
      if (phone.isEmpty || !mounted) return;
      setState(() => pointPhone = phone);
      await ref.read(cartProvider.notifier).setLocation({...loc, ...full, 'phone': phone});
    } catch (_) {}
  }

  Map<String, dynamic> _readCustomer() {
    try {
      final raw = ref.read(prefsProvider).getString(_customerKey);
      if (raw == null) return {};
      final v = jsonDecode(raw);
      return v is Map ? Map<String, dynamic>.from(v) : {};
    } catch (_) {
      return {};
    }
  }

  @override
  void dispose() {
    phone.dispose();
    name.dispose();
    address.dispose();
    comment.dispose();
    promo.dispose();
    super.dispose();
  }

  String get _lang => ref.read(localeProvider);
  bool get _loggedIn {
    final a = ref.read(authProvider);
    return a.status == 'ready' && a.user != null;
  }

  void _toast(String m, {bool error = false}) => showSiteToast(context, m, error: error);

  Future<void> _applyPromo() async {
    final code = promo.text.trim();
    final location = ref.read(cartProvider).location;
    if (code.isEmpty || location == null) return;
    setState(() {
      promoLoading = true;
      promoError = '';
    });
    try {
      final res = await ref.read(apiProvider).validatePromo({'code': code, 'location_id': location['id']});
      final p = res['promo'];
      await ref.read(cartProvider.notifier).setPromo(p is Map ? Map<String, dynamic>.from(p) : null);
      _toast(tr(_lang, 'checkout_promoApplied'));
    } catch (e) {
      await ref.read(cartProvider.notifier).setPromo(null);
      final data = e is DioException ? e.response?.data : null;
      setState(() => promoError = data is Map && data['detail'] != null ? '${data['detail']}' : errorMessage(e));
    } finally {
      if (mounted) setState(() => promoLoading = false);
    }
  }

  Future<void> _removePromo() async {
    await ref.read(cartProvider.notifier).setPromo(null);
    promo.clear();
    setState(() => promoError = '');
  }

  bool _validate() {
    final cart = ref.read(cartProvider);
    final er = <String, String>{};
    if (phone.text.length != 9) er['customer_phone'] = tr(_lang, 'checkout_phoneInvalid');
    if (cart.orderType == 'delivery' && address.text.trim().isEmpty) {
      er['delivery_address'] = tr(_lang, 'checkout_required');
    }
    if (cart.orderType == 'delivery' && paymentMethod == 'online') {
      if (paymentBank.isEmpty) er['payment_bank'] = tr(_lang, 'checkout_bankRequired');
      if (receiptPath == null || receiptPath!.isEmpty) {
        er['payment_receipt'] = tr(_lang, 'checkout_receiptRequired');
      }
    }
    setState(() => errors = er);
    return er.isEmpty;
  }

  Future<void> _pickReceipt() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
    if (file == null) return;
    setState(() {
      receiptPath = file.path;
      errors.remove('payment_receipt');
    });
  }

  void _handleOrderError(Object e) {
    final data = e is DioException ? e.response?.data : null;
    if (data is Map && data['detail'] == null) {
      final fieldErrors = <String, String>{};
      data.forEach((k, v) => fieldErrors['$k'] = v is List && v.isNotEmpty ? '${v.first}' : '$v');
      setState(() {
        errors = fieldErrors;
        if (fieldErrors['promo_code'] != null) promoError = fieldErrors['promo_code']!;
      });
    }
    _toast(errorMessage(e), error: true);
  }

  Future<void> _placeOrder() async {
    final cart = ref.read(cartProvider);
    if (cart.location == null) return;
    final full = '992${phone.text}';
    final delivery = cart.orderType == 'delivery';
    final payload = <String, dynamic>{
      'location_id': cart.location!['id'],
      'service_type': cart.orderType,
      'customer_name': name.text.trim(),
      'customer_phone': full,
      'delivery_address': delivery ? address.text.trim() : '',
      'delivery_lat': delivery && mapPos != null ? (mapPos!.latitude * 1e6).round() / 1e6 : null,
      'delivery_lng': delivery && mapPos != null ? (mapPos!.longitude * 1e6).round() / 1e6 : null,
      'comment': comment.text.trim(),
      'promo_code': cart.promo?['code'] ?? '',
      'items': cart.items
          .map((i) => {'product_id': i.productId, 'variant_id': i.variantId, 'quantity': i.quantity})
          .toList(),
    };
    if (delivery) {
      payload['payment_method'] = paymentMethod;
      if (paymentMethod == 'online') payload['payment_bank'] = paymentBank;
    }
    final res = await ref.read(apiProvider).createOrder(
          payload,
          receiptPath: delivery && paymentMethod == 'online' ? receiptPath : null,
        );
    await ref.read(prefsProvider).setString(
          _customerKey,
          jsonEncode({'customer_name': payload['customer_name'], 'customer_phone': full, 'delivery_address': address.text}),
        );
    await ref.read(cartProvider.notifier).clear();
    final orderRaw = res['order'];
    final order = orderRaw is Map ? Map<String, dynamic>.from(orderRaw) : null;
    final orderId = order?['id'] ?? res['id'];
    if (mounted) {
      context.go('/order/$orderId', extra: order);
    }
  }

  Future<bool> _sendSms() async {
    setState(() => submitting = true);
    try {
      await ref.read(apiProvider).smsRequest('992${phone.text}');
      _toast(tr(_lang, 'profile_codeSent'));
      return true;
    } catch (e) {
      _toast(errorMessage(e, tr(_lang, 'profile_sendFailed')), error: true);
      return false;
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  Future<bool> _verifyAndOrder(String code) async {
    if (code.length != 4 || _verifying) return false;
    _verifying = true;
    setState(() => submitting = true);
    try {
      await ref.read(authProvider.notifier).loginSms('992${phone.text}', code);
      _toast(tr(_lang, 'profile_loggedIn'));
      try {
        await _placeOrder();
      } catch (e) {
        _handleOrderError(e);
        if (mounted) setState(() => submitting = false);
      }
      return true;
    } catch (e) {
      _toast(errorMessage(e, tr(_lang, 'profile_verifyFailed')), error: true);
      if (mounted) setState(() => submitting = false);
      return false;
    } finally {
      _verifying = false;
    }
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!_validate() || submitting) return;
    if (!_loggedIn) {
      if (!await _sendSms() || !mounted) return;
      await showSmsCodeModal(
        context,
        lang: _lang,
        phoneLabel: '+992 ${phone.text}',
        onSubmit: _verifyAndOrder,
        onResend: () async => _sendSms(),
      );
      return;
    }
    setState(() => submitting = true);
    try {
      await _placeOrder();
    } catch (e) {
      _handleOrderError(e);
      if (mounted) setState(() => submitting = false);
    }
  }

  Future<void> _openMap() async {
    final picked = await showAddressMapPicker(context, initial: mapPos);
    if (picked == null || !mounted) return;
    setState(() {
      address.text = picked.address;
      mapPos = LatLng(picked.lat, picked.lng);
      errors.remove('delivery_address');
    });
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(localeProvider);
    final cart = ref.watch(cartProvider);
    final t = DD.of(context);
    final location = cart.location;

    if (location == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go('/points');
      });
      return const SizedBox.shrink();
    }
    final menuPath = '/menu/${location['id']}';

    final head = Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => context.go(menuPath),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DDIconView(DDIcon.arrowLeft, size: 16, color: t.muted),
                  const SizedBox(width: 6),
                  Text(tr(lang, 'nav_menu'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.muted)),
                ],
              ),
            ),
          ),
          const Spacer(),
          if (cart.items.isNotEmpty)
            DDButton(
              label: tr(lang, 'cart_clear'),
              icon: DDIcon.trash,
              iconSize: 14,
              variant: DDButtonVariant.ghost,
              height: 36,
              padding: 14,
              fontSize: 13,
              onTap: () => ref.read(cartProvider.notifier).clear(),
            ),
        ],
      ),
    );
    final title = Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Text(
        tr(lang, 'cart_title'),
        style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, height: 1.15, letterSpacing: -0.52, color: t.black),
      ),
    );

    if (cart.items.isEmpty && !submitting) {
      return _page(
        children: [
          head,
          title,
          CartCard(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
            child: Column(
              children: [
                Text(
                  tr(lang, 'cart_empty'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.muted),
                ),
                const SizedBox(height: 16),
                DDButton(label: tr(lang, 'nav_menu'), expand: true, onTap: () => context.go(menuPath)),
              ],
            ),
          ),
        ],
      );
    }

    final delivery = cart.orderType == 'delivery';
    return Stack(
      children: [
        _page(
          children: [
            head,
            title,
            CartCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OrderTypeSwitch(
                    value: cart.orderType,
                    lang: lang,
                    onChanged: (v) {
                      ref.read(cartProvider.notifier).setType(v);
                      setState(() {
                        if (v != 'delivery') {
                          paymentMethod = 'on_delivery';
                          paymentBank = '';
                          receiptPath = null;
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  for (var i = 0; i < cart.items.length; i++)
                    _CartItemRow(
                      item: cart.items[i],
                      last: i == cart.items.length - 1,
                      onQty: (q) => ref.read(cartProvider.notifier).setQty(cart.items[i].key, q),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            CartCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FieldLabel('${tr(lang, 'checkout_phone')} *'),
                  DDInput(
                    controller: phone,
                    hint: 'XX XXX XX XX',
                    minHeight: 48,
                    radius: 14,
                    hasError: errors['customer_phone'] != null,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                    textStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0.9, color: t.black),
                    onChanged: (_) => setState(() => errors.remove('customer_phone')),
                    prefix: Container(
                      height: 48,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0x1AF19114),
                        border: Border(right: BorderSide(color: t.border)),
                      ),
                      child: Text('+992', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: t.black)),
                    ),
                  ),
                  if (errors['customer_phone'] != null) FieldError(errors['customer_phone']!),
                  const SizedBox(height: 12),
                  FieldLabel(tr(lang, 'checkout_name')),
                  DDInput(controller: name, hint: tr(lang, 'checkout_namePh'), textCapitalization: TextCapitalization.words),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOut,
                    alignment: Alignment.topCenter,
                    child: !delivery
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                FieldLabel('${tr(lang, 'checkout_address')} *'),
                                DDInput(
                                  controller: address,
                                  hint: tr(lang, 'checkout_addressPh'),
                                  minHeight: 48,
                                  radius: 14,
                                  keyboardType: TextInputType.streetAddress,
                                  hasError: errors['delivery_address'] != null,
                                  onChanged: (_) => setState(() => errors.remove('delivery_address')),
                                  suffix: InkWell(
                                    onTap: _openMap,
                                    child: Container(
                                      width: 48,
                                      height: 48,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: const Color(0x1FF19114),
                                        border: Border(left: BorderSide(color: t.border)),
                                      ),
                                      child: const DDIconView(DDIcon.pin, size: 18, color: brand),
                                    ),
                                  ),
                                ),
                                if (errors['delivery_address'] != null) FieldError(errors['delivery_address']!),
                              ],
                            ),
                          ),
                  ),
                  const SizedBox(height: 12),
                  FieldLabel(tr(lang, 'checkout_comment')),
                  DDInput(controller: comment, hint: tr(lang, 'checkout_commentPh'), maxLines: 4, minHeight: 96),
                  if (delivery) ...[
                    const SizedBox(height: 16),
                    FieldLabel(tr(lang, 'checkout_payment')),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _PayTab(
                            label: tr(lang, 'checkout_payOnDelivery'),
                            active: paymentMethod == 'on_delivery',
                            onTap: () => setState(() {
                              paymentMethod = 'on_delivery';
                              paymentBank = '';
                              receiptPath = null;
                              errors.remove('payment_bank');
                              errors.remove('payment_receipt');
                            }),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _PayTab(
                            label: tr(lang, 'checkout_payOnline'),
                            active: paymentMethod == 'online',
                            onTap: () {
                              setState(() => paymentMethod = 'online');
                              _ensurePointPhone();
                            },
                          ),
                        ),
                      ],
                    ),
                    if (paymentMethod == 'online') ...[
                      const SizedBox(height: 12),
                      Text(tr(lang, 'checkout_payBanks'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.muted)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          for (final b in [
                            (id: 'eskhata', label: tr(lang, 'checkout_bankEskhata'), asset: 'assets/banks/eskhata.png'),
                            (id: 'dc', label: tr(lang, 'checkout_bankDc'), asset: 'assets/banks/dc.png'),
                            (id: 'alif', label: tr(lang, 'checkout_bankAlif'), asset: 'assets/banks/alif.png'),
                          ]) ...[
                            if (b.id != 'eskhata') const SizedBox(width: 8),
                            Expanded(
                              child: _BankChip(
                                label: b.label,
                                asset: b.asset,
                                active: paymentBank == b.id,
                                onTap: () => setState(() {
                                  paymentBank = b.id;
                                  errors.remove('payment_bank');
                                }),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (errors['payment_bank'] != null) FieldError(errors['payment_bank']!),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: t.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: t.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                tr(lang, 'checkout_pointPhone'),
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.muted),
                              ),
                            ),
                            Text(
                              pointPhone.isEmpty ? '…' : pointPhone,
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: t.black),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(tr(lang, 'checkout_showReceiptHint'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: brandHover)),
                      const SizedBox(height: 10),
                      if (receiptPath != null) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.file(File(receiptPath!), height: 160, width: double.infinity, fit: BoxFit.cover),
                        ),
                        const SizedBox(height: 8),
                        Text(tr(lang, 'checkout_receiptAdded'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.muted)),
                      ],
                      const SizedBox(height: 8),
                      DDButton(
                        label: receiptPath == null ? tr(lang, 'checkout_uploadReceipt') : tr(lang, 'checkout_changeReceipt'),
                        variant: DDButtonVariant.ghost,
                        expand: true,
                        onTap: _pickReceipt,
                      ),
                      if (errors['payment_receipt'] != null) FieldError(errors['payment_receipt']!),
                    ],
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            CartCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        DDIconView(DDIcon.tag, size: 16, color: t.black),
                        const SizedBox(width: 8),
                        Text(tr(lang, 'checkout_promo'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: t.black)),
                      ],
                    ),
                  ),
                  if (cart.promo != null)
                    _PromoApplied(promo: cart.promo!, lang: lang, onRemove: _removePromo)
                  else
                    Row(
                      children: [
                        Expanded(
                          child: DDInput(
                            controller: promo,
                            hint: tr(lang, 'checkout_promoPh'),
                            hasError: promoError.isNotEmpty,
                            textCapitalization: TextCapitalization.characters,
                            inputFormatters: [_UpperCase()],
                            onChanged: (_) => setState(() => promoError = ''),
                          ),
                        ),
                        const SizedBox(width: 10),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 128),
                          child: DDButton(
                            label: tr(lang, 'checkout_apply'),
                            variant: DDButtonVariant.dark,
                            height: 50,
                            onTap: promoLoading || promo.text.trim().isEmpty ? null : _applyPromo,
                            child: promoLoading
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : null,
                          ),
                        ),
                      ],
                    ),
                  if (promoError.isNotEmpty)
                    Padding(padding: const EdgeInsets.only(top: 2), child: FieldError(promoError)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            CartCard(
              child: Column(
                children: [
                  _SummaryRow(label: tr(lang, 'cart_subtotal'), value: formatMoney(cart.subtotal)),
                  if (cart.discount > 0)
                    _SummaryRow(label: tr(lang, 'cart_discount'), value: '−${formatMoney(cart.discount)}', color: _success),
                  const SizedBox(height: 4),
                  CustomPaint(
                    painter: _DashedLinePainter(t.border),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: _SummaryRow(
                        label: tr(lang, 'cart_total'),
                        value: formatMoney(cart.total),
                        color: t.black,
                        fontSize: 18,
                        weight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        Positioned(
          left: 5,
          right: 5,
          bottom: 4,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: DDButton(
                label: submitting
                    ? tr(lang, 'checkout_sending')
                    : '${tr(lang, 'checkout_submit')} · ${formatMoney(cart.total)}',
                onTap: submitting ? null : _submit,
                expand: true,
                height: 44,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _page({required List<Widget> children}) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(10, 16, 10, 76),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ),
      ],
    );
  }
}

class _UpperCase extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.copyWith(text: newValue.text.toUpperCase());
}

/// `components/OrderTypeSwitch.jsx` with the sliding black pill.
class OrderTypeSwitch extends StatelessWidget {
  const OrderTypeSwitch({required this.value, required this.lang, required this.onChanged, super.key});
  final String value;
  final String lang;
  final ValueChanged<String> onChanged;

  static const _types = [('delivery', DDIcon.truck), ('pickup', DDIcon.walk)];

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final index = _types.indexWhere((e) => e.$1 == value).clamp(0, 1);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(20)),
      child: LayoutBuilder(
        builder: (context, c) {
          final slot = (c.maxWidth - 8) / 3;
          return SizedBox(
            height: 64,
            child: Stack(
              children: [
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutBack,
                  left: index * (slot + 4),
                  top: 0,
                  bottom: 0,
                  width: slot,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: t.black,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: const [BoxShadow(color: Color(0x400A0A0A), blurRadius: 24, offset: Offset(0, 10))],
                    ),
                  ),
                ),
                for (var i = 0; i < _types.length; i++)
                  Positioned(
                    left: i * (slot + 4),
                    top: 0,
                    bottom: 0,
                    width: slot,
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => onChanged(_types[i].$1),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            DDIconView(_types[i].$2, size: 20, color: i == index ? brand : t.muted),
                            const SizedBox(height: 4),
                            AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 200),
                              style: TextStyle(
                                fontFamily: 'Montserrat',
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: i == index ? t.white : t.muted,
                              ),
                              child: Text(tr(lang, 'orderType_${_types[i].$1}'), maxLines: 1, overflow: TextOverflow.ellipsis),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CartItemRow extends StatelessWidget {
  const _CartItemRow({required this.item, required this.last, required this.onQty});
  final CartItem item;
  final bool last;
  final ValueChanged<int> onQty;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: t.border))),
      child: Row(
        children: [
          FoodImage(src: item.image, size: 64, radius: 16),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.name, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, height: 1.3, color: t.black)),
                if (item.variantName.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(item.variantName, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.muted)),
                ],
                const SizedBox(height: 2),
                Text(formatMoney(item.line), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: t.black)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          QtyStepperSm(value: item.quantity, onChanged: onQty),
        ],
      ),
    );
  }
}

/// `QuantityStepper size="sm"`
class QtyStepperSm extends StatelessWidget {
  const QtyStepperSm({required this.value, required this.onChanged, this.min = 0, super.key});
  final int value;
  final int min;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    Widget btn(DDIcon icon, VoidCallback? onTap) => Material(
          color: t.dark ? t.elevated : Colors.white,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 30,
              height: 30,
              child: Center(child: DDIconView(icon, size: 14, color: onTap == null ? t.muted : t.black)),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          btn(DDIcon.minus, value > min ? () => onChanged(value - 1) : null),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 20),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text('$value', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: t.black)),
            ),
          ),
          btn(DDIcon.plus, () => onChanged(value + 1)),
        ],
      ),
    );
  }
}

class _PromoApplied extends StatelessWidget {
  const _PromoApplied({required this.promo, required this.lang, required this.onRemove});
  final Map<String, dynamic> promo;
  final String lang;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final percent = asDouble(promo['percent']);
    final title = '${promo['title'] ?? ''}'.trim();
    final sub = '${title.isEmpty ? tr(lang, 'checkout_promoApplied') : title}'
        '${percent > 0 ? ' · −${percent % 1 == 0 ? percent.toInt() : percent}%' : ''}';
    return CustomPaint(
      foregroundPainter: _DashedRRectPainter(color: brand, radius: 16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: BoxDecoration(color: t.primarySoft, borderRadius: BorderRadius.circular(16)),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: const BoxDecoration(color: brand, shape: BoxShape.circle),
              child: Center(child: DDIconView(DDIcon.check, size: 16, color: t.white)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${promo['code'] ?? ''}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: t.black)),
                  Text(sub, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.muted)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            DDButton(
              label: tr(lang, 'checkout_remove'),
              variant: DDButtonVariant.ghost,
              height: 36,
              padding: 14,
              fontSize: 13,
              onTap: onRemove,
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.value, this.color, this.fontSize = 14, this.weight = FontWeight.w600});
  final String label;
  final String value;
  final Color? color;
  final double fontSize;
  final FontWeight weight;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: fontSize, fontWeight: weight, height: 1.5, color: color ?? DD.of(context).muted);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [Text(label, style: style), Text(value, style: style)],
    );
  }
}

class _PayTab extends StatelessWidget {
  const _PayTab({required this.label, required this.active, required this.onTap});
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    return Material(
      color: active ? const Color(0x24F19114) : t.elevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: active ? brand : t.border, width: 1.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: active ? brandHover : t.black),
          ),
        ),
      ),
    );
  }
}

class _BankChip extends StatelessWidget {
  const _BankChip({
    required this.label,
    required this.asset,
    required this.active,
    required this.onTap,
  });
  final String label;
  final String asset;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    return Material(
      color: t.elevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: active ? brand : t.border, width: 1.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Column(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.asset(
                  asset,
                  width: 40,
                  height: 40,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.high,
                ),
              ),
              const SizedBox(height: 6),
              Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.black)),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  _DashedLinePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 6) {
      canvas.drawLine(Offset(x, 0.5), Offset((x + 3).clamp(0, size.width), 0.5), paint);
    }
  }

  @override
  bool shouldRepaint(_DashedLinePainter old) => old.color != color;
}

class _DashedRRectPainter extends CustomPainter {
  _DashedRRectPainter({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(0.75), Radius.circular(radius)));
    for (final PathMetric m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRectPainter old) => old.color != color;
}
