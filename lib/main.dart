import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/api/api_client.dart';
import 'core/i18n/strings.dart';
import 'core/push/push_service.dart';
import 'core/theme/app_theme.dart';
import 'core/ui/dd_icons.dart';
import 'core/ui/site_header.dart';
import 'features/dashboard/dash_pages.dart';
import 'features/site/app_splash.dart';
import 'features/site/site_pages.dart';
import 'state/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final api = ApiClient(prefs);
  PushService.instance.onOpened = (message) {
    // Handled after router is up via GoRouter — order id in data.
    debugPrint('Push opened: ${message.data}');
  };
  await PushService.instance.init(api: api.access != null ? api : null);
  runApp(ProviderScope(overrides: [prefsProvider.overrideWithValue(prefs)], child: const DigarDogApp()));
}

class DigarDogApp extends ConsumerWidget {
  const DigarDogApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeProvider);
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'DigarDog',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: mode,
      routerConfig: router,
      builder: (context, child) => AppSplash(child: child ?? const SizedBox.shrink()),
    );
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/',
    routes: [
      ShellRoute(
        builder: (context, state, child) => SiteShell(child: child),
        routes: [
          GoRoute(path: '/', builder: (_, _) => const SiteHomeScreen()),
          GoRoute(path: '/points', builder: (_, _) => const PointsScreen()),
          GoRoute(path: '/discounts', builder: (_, _) => const DiscountsScreen()),
          GoRoute(path: '/cart', builder: (_, _) => const CartScreen()),
          GoRoute(path: '/profile', builder: (_, _) => const ProfileScreen()),
          GoRoute(
            path: '/order/:id',
            builder: (_, state) {
              final id = int.parse(state.pathParameters['id']!);
              final extra = state.extra;
              final order = extra is Map ? Map<String, dynamic>.from(extra) : null;
              return OrderSuccessScreen(orderId: id, order: order);
            },
          ),
          GoRoute(
            path: '/menu/:id',
            builder: (_, state) => MenuScreen(
              locationId: int.parse(state.pathParameters['id']!),
              discountsOnly: state.uri.queryParameters['tab'] == 'discounts',
            ),
          ),
          GoRoute(path: '/courier', redirect: (_, _) => '/'),
        ],
      ),
      GoRoute(path: '/dashboard/login', builder: (_, _) => const DashLoginScreen()),
      ShellRoute(
        builder: (context, state, child) => DashShell(child: child),
        routes: [
          GoRoute(path: '/dashboard', builder: (_, _) => const OverviewScreen()),
          GoRoute(path: '/dashboard/orders', builder: (_, _) => const OrdersAdminScreen()),
          GoRoute(path: '/dashboard/couriers', builder: (_, _) => const CouriersAdminScreen()),
          GoRoute(path: '/dashboard/catalog', builder: (_, _) => const CatalogAdminScreen()),
          GoRoute(path: '/dashboard/locations', builder: (_, _) => const LocationsAdminScreen()),
          GoRoute(path: '/dashboard/more', builder: (_, _) => const MoreAdminScreen()),
        ],
      ),
    ],
  );
});

/// Client home hero, or courier deliveries board on `/`.
class SiteHomeScreen extends ConsumerWidget {
  const SiteHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(authProvider).isCourier) return const CourierScreen();
    return const HomeScreen();
  }
}

class SiteShell extends ConsumerWidget {
  const SiteShell({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(localeProvider);
    final cart = ref.watch(cartProvider);
    final courier = ref.watch(authProvider).isCourier;
    final path = GoRouterState.of(context).uri.path;
    // Courier shell matches site mobile: Deliveries / Points / Profile.
    final destinations = courier
        ? [
            (path: '/', icon: DDIcon.truck, label: tr(lang, 'deliveries')),
            (path: '/points', icon: DDIcon.pin, label: tr(lang, 'points')),
            (path: '/profile', icon: DDIcon.user, label: tr(lang, 'profile')),
          ]
        : [
            (path: '/', icon: DDIcon.home, label: tr(lang, 'home')),
            (path: '/discounts', icon: DDIcon.percent, label: tr(lang, 'discounts')),
            (path: '/points', icon: DDIcon.pin, label: tr(lang, 'points')),
            (path: '/cart', icon: DDIcon.bag, label: tr(lang, 'cart')),
            (path: '/profile', icon: DDIcon.user, label: tr(lang, 'profile')),
          ];
    final uri = GoRouterState.of(context).uri;
    final onMenu = path.startsWith('/menu/');
    final onMenuDiscounts = onMenu && uri.queryParameters['tab'] == 'discounts';
    final menuPath = cart.location?['id'] != null ? '/menu/${cart.location!['id']}' : null;
    var index = destinations.indexWhere((d) => path == d.path || (d.path != '/' && path.startsWith(d.path)));
    if (!courier && onMenu) index = onMenuDiscounts ? 1 : 0;
    if (index < 0) index = 0;
    String target(String p) {
      if (courier) return p;
      if (menuPath == null) return p;
      if (p == '/') return menuPath;
      if (p == '/discounts') return '$menuPath?tab=discounts';
      return p;
    }
    final t = DD.of(context);
    return Scaffold(
      backgroundColor: t.white,
      body: Column(
        children: [
          const SiteHeader(),
          Expanded(child: child),
        ],
      ),
      bottomNavigationBar: ColoredBox(
        color: t.white,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(5, 4, 5, 15),
            child: Container(
              height: 58,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                color: t.dark ? const Color(0xF51A1F2E) : const Color(0xF5FFFFFF),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: const Color(0x47F19114)),
                boxShadow: const [
                  BoxShadow(color: Color(0x1A0A0A0A), blurRadius: 24, offset: Offset(0, 8)),
                  BoxShadow(color: Color(0x1FF19114), blurRadius: 8, offset: Offset(0, 2)),
                ],
              ),
              child: Row(
                children: [
                  for (var i = 0; i < destinations.length; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => context.go(target(destinations[i].path)),
                        child: _Tab(
                          icon: destinations[i].icon,
                          label: destinations[i].label,
                          active: i == index,
                          badge: destinations[i].path == '/cart' ? cart.count : 0,
                          muted: t.muted,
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

class _Tab extends StatelessWidget {
  const _Tab({required this.icon, required this.label, required this.active, required this.badge, required this.muted});
  final DDIcon icon;
  final String label;
  final bool active;
  final int badge;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final color = active ? brand : muted;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            DDIconView(icon, size: 22, color: color),
            if (badge > 0)
              Positioned(
                top: -6,
                right: -10,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 16),
                  height: 16,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: brand, borderRadius: BorderRadius.circular(999)),
                  child: Text(
                    badge > 99 ? '99+' : '$badge',
                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800, height: 1),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, height: 1.1, color: color),
        ),
      ],
    );
  }
}
