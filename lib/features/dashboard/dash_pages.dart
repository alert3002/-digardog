import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_client.dart';
import '../../core/format/money.dart';
import '../../core/i18n/strings.dart';
import '../../core/theme/app_theme.dart';
import '../../state/app_state.dart';

class DashLoginScreen extends ConsumerStatefulWidget {
  const DashLoginScreen({super.key});

  @override
  ConsumerState<DashLoginScreen> createState() => _DashLoginScreenState();
}

class _DashLoginScreenState extends ConsumerState<DashLoginScreen> {
  final user = TextEditingController();
  final pass = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    user.dispose();
    pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const LogoWord()),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            TextField(controller: user, decoration: const InputDecoration(labelText: 'Логин')),
            TextField(controller: pass, obscureText: true, decoration: const InputDecoration(labelText: 'Пароль')),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setState(() => busy = true);
                      try {
                        await ref.read(authProvider.notifier).loginPassword(user.text.trim(), pass.text);
                        if (context.mounted) context.go('/dashboard');
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorMessage(e))));
                        }
                      } finally {
                        if (mounted) setState(() => busy = false);
                      }
                    },
              child: const Text('Войти'),
            ),
          ],
        ),
      ),
    );
  }
}

class DashShell extends ConsumerWidget {
  const DashShell({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final lang = ref.watch(localeProvider);
    if (auth.status == 'loading') return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (!auth.isAdmin) {
      Future.microtask(() {
        if (context.mounted) context.go('/dashboard/login');
      });
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final path = GoRouterState.of(context).uri.path;
    int index = 0;
    if (path.contains('orders')) index = 1;
    if (path.contains('couriers')) index = 2;
    if (path.contains('catalog')) index = 3;
    if (path.contains('locations')) index = 4;
    if (path.contains('more')) index = 5;
    return Scaffold(
      appBar: AppBar(
        title: const LogoWord(size: 20),
        actions: [
          IconButton(
            onPressed: () => ref.read(themeProvider.notifier).set(ref.read(themeProvider) == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark),
            icon: Icon(ref.watch(themeProvider) == ThemeMode.dark ? Icons.light_mode : Icons.dark_mode),
          ),
        ],
      ),
      body: child,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) {
          const routes = ['/dashboard', '/dashboard/orders', '/dashboard/couriers', '/dashboard/catalog', '/dashboard/locations', '/dashboard/more'];
          context.go(routes[i]);
        },
        destinations: [
          NavigationDestination(icon: const Icon(Icons.grid_view), label: tr(lang, 'home')),
          NavigationDestination(icon: const Icon(Icons.receipt_long), label: tr(lang, 'orders')),
          NavigationDestination(icon: const Icon(Icons.delivery_dining), label: tr(lang, 'deliveries')),
          NavigationDestination(icon: const Icon(Icons.restaurant_menu), label: tr(lang, 'menu')),
          NavigationDestination(icon: const Icon(Icons.place), label: tr(lang, 'points')),
          NavigationDestination(icon: const Icon(Icons.more_horiz), label: '…'),
        ],
      ),
    );
  }
}

class OverviewScreen extends ConsumerStatefulWidget {
  const OverviewScreen({super.key});

  @override
  ConsumerState<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends ConsumerState<OverviewScreen> {
  List<Map<String, dynamic>> orders = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    orders = await ref.read(apiProvider).adminList('orders');
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final active = orders.where((o) => o['status'] != 'completed' && o['status'] != 'cancelled').length;
    final sum = orders.fold<double>(0, (s, o) => s + ((o['total'] as num?)?.toDouble() ?? 0));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Stat('Заказы', '${orders.length}'),
        _Stat('В работе', '$active'),
        _Stat('Сумма', formatMoney(sum)),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(title: Text(label), trailing: Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20))),
    );
  }
}

class OrdersAdminScreen extends ConsumerStatefulWidget {
  const OrdersAdminScreen({super.key});

  @override
  ConsumerState<OrdersAdminScreen> createState() => _OrdersAdminScreenState();
}

class _OrdersAdminScreenState extends ConsumerState<OrdersAdminScreen> {
  static const statuses = ['new', 'confirmed', 'cooking', 'ready', 'on_the_way', 'completed', 'cancelled'];
  List<Map<String, dynamic>> orders = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    orders = await ref.read(apiProvider).adminList('orders');
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        itemCount: orders.length,
        itemBuilder: (_, i) {
          final o = orders[i];
          return ListTile(
            title: Text('#${o['id']} · ${o['customer_name'] ?? o['customer_phone'] ?? ''}'),
            subtitle: Text('${o['location_name'] ?? ''} · ${formatMoney(o['total'])}\n${o['distance_km'] ?? '—'} км · ${o['scooter_eta_minutes'] ?? '—'} мин'),
            isThreeLine: true,
            trailing: DropdownButton<String>(
              value: statuses.contains(o['status']) ? '${o['status']}' : null,
              items: statuses.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
              onChanged: (v) async {
                if (v == null) return;
                await ref.read(apiProvider).adminPatch('orders', (o['id'] as num).toInt(), {'status': v});
                await _load();
              },
            ),
          );
        },
      ),
    );
  }
}

class CouriersAdminScreen extends ConsumerStatefulWidget {
  const CouriersAdminScreen({super.key});

  @override
  ConsumerState<CouriersAdminScreen> createState() => _CouriersAdminScreenState();
}

class _CouriersAdminScreenState extends ConsumerState<CouriersAdminScreen> {
  List<Map<String, dynamic>> couriers = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final staff = await ref.read(apiProvider).adminList('staff-users');
    couriers = staff.where((u) => u['role'] == 'courier').toList();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(localeProvider);
    return ListView.builder(
      itemCount: couriers.length,
      itemBuilder: (_, i) {
        final c = couriers[i];
        final pace = TextEditingController(text: '${c['minutes_per_km'] ?? 3}');
        return Card(
          margin: const EdgeInsets.all(8),
          child: ListTile(
            title: Text('${c['first_name'] ?? ''} ${c['last_name'] ?? ''} ${c['phone'] ?? c['username']}'),
            subtitle: Row(
              children: [
                Text(tr(lang, 'pace')),
                const SizedBox(width: 8),
                SizedBox(
                  width: 64,
                  child: TextField(
                    controller: pace,
                    keyboardType: TextInputType.number,
                    onSubmitted: (v) async {
                      final n = int.tryParse(v) ?? 3;
                      await ref.read(apiProvider).adminPatch('staff-users', (c['id'] as num).toInt(), {'minutes_per_km': n.clamp(1, 30)});
                      await _load();
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class CatalogAdminScreen extends ConsumerStatefulWidget {
  const CatalogAdminScreen({super.key});

  @override
  ConsumerState<CatalogAdminScreen> createState() => _CatalogAdminScreenState();
}

class _CatalogAdminScreenState extends ConsumerState<CatalogAdminScreen> {
  List<Map<String, dynamic>> products = [];
  int? locationId;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    final locs = await ref.read(apiProvider).adminList('locations');
    if (locs.isEmpty) return;
    locationId = (locs.first['id'] as num).toInt();
    products = await ref.read(apiProvider).adminList('products', {'location': locationId, 'lang': 'ru'});
    if (mounted) setState(() {});
  }

  Future<void> _edit(Map<String, dynamic> p) async {
    final fields = {
      'name_ru': TextEditingController(text: '${p['name_ru'] ?? ''}'),
      'name_tg': TextEditingController(text: '${p['name_tg'] ?? ''}'),
      'name_en': TextEditingController(text: '${p['name_en'] ?? ''}'),
      'name_uz': TextEditingController(text: '${p['name_uz'] ?? ''}'),
      'description_ru': TextEditingController(text: '${p['description_ru'] ?? ''}'),
      'description_tg': TextEditingController(text: '${p['description_tg'] ?? ''}'),
      'description_en': TextEditingController(text: '${p['description_en'] ?? ''}'),
      'description_uz': TextEditingController(text: '${p['description_uz'] ?? ''}'),
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${p['name']}'),
        content: SingleChildScrollView(
          child: Column(
            children: fields.entries.map((e) => TextField(controller: e.value, decoration: InputDecoration(labelText: e.key))).toList(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('×')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
        ],
      ),
    );
    if (ok == true) {
      final payload = {for (final e in fields.entries) e.key: e.value.text};
      await ref.read(apiProvider).adminPatch('products', (p['id'] as num).toInt(), payload);
      await _boot();
    }
    for (final c in fields.values) {
      c.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      itemCount: products.length,
      itemBuilder: (_, i) {
        final p = products[i];
        return ListTile(
          title: Text('${p['display_name'] ?? p['name']}'),
          subtitle: Text(formatMoney(p['effective_price'] ?? p['price'])),
          trailing: const Icon(Icons.edit, color: brand),
          onTap: () => _edit(p),
        );
      },
    );
  }
}

class LocationsAdminScreen extends ConsumerStatefulWidget {
  const LocationsAdminScreen({super.key});

  @override
  ConsumerState<LocationsAdminScreen> createState() => _LocationsAdminScreenState();
}

class _LocationsAdminScreenState extends ConsumerState<LocationsAdminScreen> {
  List<Map<String, dynamic>> rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    rows = await ref.read(apiProvider).adminList('locations', {'lang': 'ru'});
    if (mounted) setState(() {});
  }

  Future<void> _edit(Map<String, dynamic> loc) async {
    final fields = {
      'name_ru': TextEditingController(text: '${loc['name_ru'] ?? ''}'),
      'name_tg': TextEditingController(text: '${loc['name_tg'] ?? ''}'),
      'name_en': TextEditingController(text: '${loc['name_en'] ?? ''}'),
      'name_uz': TextEditingController(text: '${loc['name_uz'] ?? ''}'),
      'address_ru': TextEditingController(text: '${loc['address_ru'] ?? ''}'),
      'address_tg': TextEditingController(text: '${loc['address_tg'] ?? ''}'),
      'address_en': TextEditingController(text: '${loc['address_en'] ?? ''}'),
      'address_uz': TextEditingController(text: '${loc['address_uz'] ?? ''}'),
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${loc['name']}'),
        content: SingleChildScrollView(
          child: Column(children: fields.entries.map((e) => TextField(controller: e.value, decoration: InputDecoration(labelText: e.key))).toList()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('×')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(apiProvider).adminPatch('locations', (loc['id'] as num).toInt(), {for (final e in fields.entries) e.key: e.value.text});
      await _load();
    }
    for (final c in fields.values) {
      c.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      itemCount: rows.length,
      itemBuilder: (_, i) => ListTile(
        title: Text('${rows[i]['display_name'] ?? rows[i]['name']}'),
        subtitle: Text('${rows[i]['display_address'] ?? rows[i]['address'] ?? ''}'),
        onTap: () => _edit(rows[i]),
      ),
    );
  }
}

class MoreAdminScreen extends ConsumerStatefulWidget {
  const MoreAdminScreen({super.key});

  @override
  ConsumerState<MoreAdminScreen> createState() => _MoreAdminScreenState();
}

class _MoreAdminScreenState extends ConsumerState<MoreAdminScreen> {
  String info = '';

  Future<void> _sync() async {
    try {
      final res = await ref.read(apiProvider).iikoSync();
      setState(() => info = '$res');
    } catch (e) {
      setState(() => info = errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(localeProvider);
    return ListView(
      children: [
        ListTile(title: Text(tr(lang, 'discounts')), onTap: () => _open('discounts')),
        ListTile(title: Text(tr(lang, 'promos')), onTap: () => _open('promo-codes')),
        ListTile(title: Text(tr(lang, 'staff')), onTap: () => _open('staff-users')),
        ListTile(title: Text(tr(lang, 'sync')), onTap: _sync),
        if (info.isNotEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(info)),
        ListTile(
          title: Text(tr(lang, 'logout')),
          onTap: () async {
            await ref.read(authProvider.notifier).logout();
            if (context.mounted) context.go('/');
          },
        ),
      ],
    );
  }

  Future<void> _open(String path) async {
    final rows = await ref.read(apiProvider).adminList(path);
    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      builder: (_) => ListView(
        children: rows
            .map((r) => ListTile(title: Text('${r['title'] ?? r['code'] ?? r['username'] ?? r['name'] ?? r['id']}')))
            .toList(),
      ),
    );
  }
}
