import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api/api_client.dart';
import '../core/push/push_service.dart';

final prefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError());

final apiProvider = Provider<ApiClient>((ref) => ApiClient(ref.watch(prefsProvider)));

class ThemeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    final saved = ref.watch(prefsProvider).getString('dd_theme');
    return saved == 'dark' ? ThemeMode.dark : ThemeMode.light;
  }

  Future<void> set(ThemeMode mode) async {
    state = mode;
    await ref.read(prefsProvider).setString('dd_theme', mode == ThemeMode.dark ? 'dark' : 'light');
  }
}

final themeProvider = NotifierProvider<ThemeController, ThemeMode>(ThemeController.new);

class LocaleController extends Notifier<String> {
  @override
  String build() => ref.watch(prefsProvider).getString('dd_lang_v2') ?? 'ru';

  Future<void> set(String code) async {
    state = code;
    await ref.read(prefsProvider).setString('dd_lang_v2', code);
  }
}

final localeProvider = NotifierProvider<LocaleController, String>(LocaleController.new);

class AuthState {
  const AuthState({this.status = 'guest', this.user});
  final String status;
  final Map<String, dynamic>? user;

  bool get isCourier => user?['role'] == 'courier';
  bool get isClient => user?['role'] == 'client';
  bool get isAdmin => user?['role'] == 'super_admin' || user?['role'] == 'dashboard_admin';
}

class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() {
    final api = ref.watch(apiProvider);
    if (api.access != null) {
      Future.microtask(loadMe);
      return const AuthState(status: 'loading');
    }
    return const AuthState();
  }

  Future<void> loadMe() async {
    try {
      final me = await ref.read(apiProvider).me();
      state = AuthState(status: 'ready', user: me);
      await PushService.instance.bindApi(ref.read(apiProvider));
    } catch (_) {
      await logout();
    }
  }

  Future<void> logout() async {
    await PushService.instance.unregister();
    await ref.read(apiProvider).clearTokens();
    state = const AuthState();
  }

  Future<void> deleteAccount() async {
    await ref.read(apiProvider).deleteMe();
    await logout();
  }

  Future<void> loginSms(String phone, String code) async {
    final data = await ref.read(apiProvider).smsVerify(phone, code);
    await ref.read(apiProvider).setTokens(data['access']?.toString(), data['refresh']?.toString());
    // Always /auth/me/ so courier `location_ids` (work points) are present.
    final user = await ref.read(apiProvider).me();
    state = AuthState(status: 'ready', user: user);
    await PushService.instance.bindApi(ref.read(apiProvider));
  }

  Future<void> updateProfile(Object payload) async {
    final user = await ref.read(apiProvider).updateMe(payload);
    state = AuthState(status: 'ready', user: user);
  }

  Future<void> loginPassword(String username, String password) async {
    final data = await ref.read(apiProvider).login(username, password);
    await ref.read(apiProvider).setTokens(data['access']?.toString(), data['refresh']?.toString());
    final me = await ref.read(apiProvider).me();
    if (me['role'] != 'super_admin' && me['role'] != 'dashboard_admin') {
      await logout();
      throw ApiException('Нет доступа к панели');
    }
    state = AuthState(status: 'ready', user: me);
    await PushService.instance.bindApi(ref.read(apiProvider));
  }
}

final authProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);

class CartItem {
  CartItem({
    required this.productId,
    this.variantId,
    required this.name,
    this.variantName = '',
    this.image = '',
    required this.unitPrice,
    required this.quantity,
  });

  final int productId;
  final int? variantId;
  final String name;
  final String variantName;
  final String image;
  final double unitPrice;
  int quantity;

  String get key => '$productId:${variantId ?? 0}';
  double get line => unitPrice * quantity;

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'variantId': variantId,
        'name': name,
        'variantName': variantName,
        'image': image,
        'unitPrice': unitPrice,
        'quantity': quantity,
      };

  factory CartItem.fromJson(Map<String, dynamic> j) => CartItem(
        productId: (j['productId'] as num).toInt(),
        variantId: (j['variantId'] as num?)?.toInt(),
        name: '${j['name'] ?? ''}',
        variantName: '${j['variantName'] ?? ''}',
        image: '${j['image'] ?? ''}',
        unitPrice: (j['unitPrice'] as num?)?.toDouble() ?? 0,
        quantity: (j['quantity'] as num?)?.toInt() ?? 1,
      );
}

class CartState {
  const CartState({this.location, this.items = const [], this.orderType = 'delivery', this.promo});
  final Map<String, dynamic>? location;
  final List<CartItem> items;
  final String orderType;
  final Map<String, dynamic>? promo;

  int get count => items.fold(0, (s, i) => s + i.quantity);
  double get subtotal => items.fold(0, (s, i) => s + i.line);

  double get discount {
    final p = promo;
    if (p == null) return 0;
    final percent = double.tryParse('${p['percent'] ?? ''}') ?? 0;
    final amount = double.tryParse('${p['amount'] ?? ''}') ?? 0;
    if (percent > 0) return subtotal * percent / 100;
    return amount;
  }

  double get total => (subtotal - discount).clamp(0, double.infinity);
}

class CartController extends Notifier<CartState> {
  static const _key = 'dd_cart_v1';

  @override
  CartState build() {
    final raw = ref.watch(prefsProvider).getString(_key);
    if (raw == null) return const CartState();
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final items = (j['items'] as List? ?? []).whereType<Map>().map((e) => CartItem.fromJson(Map<String, dynamic>.from(e))).toList();
      return CartState(
        location: j['location'] is Map ? Map<String, dynamic>.from(j['location'] as Map) : null,
        items: items,
        orderType: j['orderType'] == 'pickup' ? 'pickup' : 'delivery',
        promo: j['promo'] is Map ? Map<String, dynamic>.from(j['promo'] as Map) : null,
      );
    } catch (_) {
      return const CartState();
    }
  }

  Future<void> _save(CartState next) async {
    state = next;
    await ref.read(prefsProvider).setString(
          _key,
          jsonEncode({
            'location': next.location,
            'items': next.items.map((e) => e.toJson()).toList(),
            'orderType': next.orderType,
            'promo': next.promo,
          }),
        );
  }

  Future<void> setLocation(Map<String, dynamic> location) async {
    final changed = state.location?['id'] != location['id'];
    await _save(CartState(
      location: {
        'id': location['id'],
        'name': location['display_name'] ?? location['name'],
        'address': location['display_address'] ?? location['address'],
        'phone': location['phone'],
      },
      items: changed ? [] : state.items,
      orderType: state.orderType,
      promo: changed ? null : state.promo,
    ));
  }

  Future<void> add(CartItem item) async {
    final items = [...state.items];
    final i = items.indexWhere((e) => e.key == item.key);
    if (i >= 0) {
      items[i].quantity += item.quantity;
    } else {
      items.add(item);
    }
    await _save(CartState(location: state.location, items: items, orderType: state.orderType, promo: state.promo));
  }

  Future<void> setQty(String key, int qty) async {
    final items = state.items.map((e) => e.key == key ? (e..quantity = qty) : e).where((e) => e.quantity > 0).toList();
    await _save(CartState(location: state.location, items: items, orderType: state.orderType, promo: items.isEmpty ? null : state.promo));
  }

  Future<void> setType(String type) => _save(CartState(location: state.location, items: state.items, orderType: type, promo: state.promo));

  Future<void> setPromo(Map<String, dynamic>? promo) =>
      _save(CartState(location: state.location, items: state.items, orderType: state.orderType, promo: promo));

  Future<void> clear() => _save(CartState(location: state.location));
}

final cartProvider = NotifierProvider<CartController, CartState>(CartController.new);
