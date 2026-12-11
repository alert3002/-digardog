import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api/api_client.dart';
import '../../core/config.dart';
import '../../core/format/money.dart';
import '../../core/i18n/strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/dd_icons.dart';
import '../../core/ui/dd_modal.dart';
import '../../state/app_state.dart';
import 'address_map_picker.dart';
import 'auth_login_flow.dart';

const _panels = {'menu', 'settings', 'edit', 'points'};

String _formatPhone(dynamic phone) {
  final raw = '${phone ?? ''}';
  if (raw.isEmpty) return '';
  final d = raw.replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('992') && d.length == 12) return '+992 ${d.substring(3)}';
  if (d.length == 9) return '+992 $d';
  return raw.startsWith('+') ? raw : '+$raw';
}

const _months = {
  'ru': ['янв.', 'февр.', 'мар.', 'апр.', 'мая', 'июн.', 'июл.', 'авг.', 'сент.', 'окт.', 'нояб.', 'дек.'],
  'tg': ['янв', 'фев', 'мар', 'апр', 'май', 'июн', 'июл', 'авг', 'сен', 'окт', 'ноя', 'дек'],
  'en': ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
  'uz': ['yan', 'fev', 'mar', 'apr', 'may', 'iyn', 'iyl', 'avg', 'sen', 'okt', 'noy', 'dek'],
};

String _formatOrderDate(dynamic iso, String lang) {
  final s = '${iso ?? ''}';
  if (s.isEmpty) return '';
  final d = DateTime.tryParse(s)?.toLocal();
  if (d == null) return s.length > 16 ? s.substring(0, 16) : s;
  String two(int v) => v.toString().padLeft(2, '0');
  final month = (_months[lang] ?? _months['ru']!)[d.month - 1];
  return '${two(d.day)} $month, ${two(d.hour)}:${two(d.minute)}';
}

DateTime _yearsAgo(int years) {
  final n = DateTime.now();
  return DateTime(n.year - years, n.month, n.day);
}

String _isoDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// `pages/site/Profile.jsx`
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final guestPhone = TextEditingController();
  final firstName = TextEditingController();
  final lastName = TextEditingController();
  final address = TextEditingController();
  String birthDate = '';
  Uint8List? avatarBytes;
  String avatarName = '';
  bool saving = false;
  bool deleting = false;
  String panel = 'menu';
  List<Map<String, dynamic>> orders = [];
  bool ordersLoading = false;
  String ordersTab = 'active';
  int? openOrderId;
  List<Map<String, dynamic>> workPoints = [];
  Timer? _poll;
  Object? _userKey;
  bool _loginShown = false;
  final _panelKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final p = GoRouterState.of(context).uri.queryParameters['panel'];
      if (p != null && _panels.contains(p)) setState(() => panel = p);
      _syncAuth(ref.read(authProvider));
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    guestPhone.dispose();
    firstName.dispose();
    lastName.dispose();
    address.dispose();
    super.dispose();
  }

  bool _loggedIn(AuthState a) => a.status == 'ready' && a.user != null;

  void _syncAuth(AuthState auth) {
    if (!mounted) return;
    if (auth.status == 'guest' && !_loginShown) {
      _loginShown = true;
      openLoginFlow(context, ref);
    }
    if (!_loggedIn(auth)) {
      _poll?.cancel();
      _userKey = null;
      if (panel != 'menu' || orders.isNotEmpty) {
        setState(() {
          panel = 'menu';
          orders = [];
        });
      }
      return;
    }
    final user = auth.user!;
    _fillForm(user);
    final key = '${user['id']}:${user['phone']}:${user['role']}';
    if (key == _userKey) return;
    _userKey = key;
    if (auth.isClient) {
      _fetchOrders();
      _poll?.cancel();
      _poll = Timer.periodic(const Duration(seconds: 20), (_) => _fetchOrders(silent: true));
    }
    if (auth.isCourier) _loadWorkPoints(user);
  }

  void _fillForm(Map<String, dynamic> user) {
    firstName.text = '${user['first_name'] ?? ''}';
    lastName.text = '${user['last_name'] ?? ''}';
    address.text = '${user['address'] ?? ''}';
    final b = '${user['birth_date'] ?? ''}';
    birthDate = b.length >= 10 ? b.substring(0, 10) : '';
    avatarBytes = null;
    avatarName = '';
    setState(() {});
  }

  Future<void> _fetchOrders({bool silent = false}) async {
    if (!silent) setState(() => ordersLoading = true);
    try {
      final list = await ref.read(apiProvider).myOrders();
      if (mounted) setState(() => orders = list);
    } catch (_) {
      if (mounted && !silent) setState(() => orders = []);
    } finally {
      if (mounted && !silent) setState(() => ordersLoading = false);
    }
  }

  Future<void> _loadWorkPoints(Map<String, dynamic> user) async {
    try {
      final list = await ref.read(apiProvider).locations({'lang': ref.read(localeProvider)});
      final ids = ((user['location_ids'] as List?) ?? const []).map((e) => '$e').toSet();
      if (mounted) setState(() => workPoints = list.where((l) => ids.contains('${l['id']}')).toList());
    } catch (_) {
      if (mounted) setState(() => workPoints = []);
    }
  }

  void _openPanel(String next) {
    setState(() => panel = next);
    if (next == 'menu') return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _panelKey.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    });
  }

  bool _dirty(Map<String, dynamic>? user) {
    if (user == null) return false;
    final b = '${user['birth_date'] ?? ''}';
    return avatarBytes != null ||
        firstName.text != '${user['first_name'] ?? ''}' ||
        lastName.text != '${user['last_name'] ?? ''}' ||
        address.text != '${user['address'] ?? ''}' ||
        birthDate != (b.length >= 10 ? b.substring(0, 10) : '');
  }

  Future<void> _pickAvatar() async {
    final lang = ref.read(localeProvider);
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null || !mounted) return;
    final mime = file.mimeType ?? '';
    final name = file.name.toLowerCase();
    final isImage = mime.startsWith('image/') || RegExp(r'\.(jpe?g|png|webp|gif|heic)$').hasMatch(name);
    if (!isImage) {
      showSiteToast(context, tr(lang, 'profile_avatarInvalid'), error: true);
      return;
    }
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    if (bytes.length > 5 * 1024 * 1024) {
      showSiteToast(context, tr(lang, 'profile_avatarTooBig'), error: true);
      return;
    }
    setState(() {
      avatarBytes = bytes;
      avatarName = file.name;
    });
  }

  Future<void> _pickBirthDate() async {
    final min = _yearsAgo(90);
    final max = _yearsAgo(15);
    final current = DateTime.tryParse(birthDate);
    final picked = await showDatePicker(
      context: context,
      firstDate: min,
      lastDate: max,
      initialDate: current != null && !current.isBefore(min) && !current.isAfter(max) ? current : max,
    );
    if (picked != null) setState(() => birthDate = _isoDate(picked));
  }

  Future<void> _save() async {
    final lang = ref.read(localeProvider);
    if (!_dirty(ref.read(authProvider).user)) return;
    if (birthDate.isNotEmpty) {
      final d = DateTime.tryParse(birthDate);
      if (d == null || d.isBefore(_yearsAgo(90)) || d.isAfter(_yearsAgo(15))) {
        showSiteToast(context, tr(lang, 'profile_birthRange'), error: true);
        return;
      }
    }
    setState(() => saving = true);
    try {
      final fields = <String, dynamic>{
        'first_name': firstName.text.trim(),
        'last_name': lastName.text.trim(),
        'address': address.text.trim(),
        'birth_date': birthDate.isEmpty ? null : birthDate,
      };
      final Object payload = avatarBytes == null
          ? fields
          : FormData.fromMap({
              ...fields..removeWhere((k, v) => v == null),
              if (birthDate.isEmpty) 'birth_date': '',
              'avatar': MultipartFile.fromBytes(avatarBytes!, filename: avatarName.isEmpty ? 'avatar.jpg' : avatarName),
            });
      await ref.read(authProvider.notifier).updateProfile(payload);
      if (!mounted) return;
      showSiteToast(context, tr(lang, 'profile_saved'));
      _openPanel('menu');
    } catch (e) {
      final data = e is DioException ? e.response?.data : null;
      String? first(dynamic v) => v is List && v.isNotEmpty ? '${v.first}' : null;
      final msg = data is Map
          ? first(data['birth_date']) ?? first(data['avatar']) ?? first(data['address']) ?? data['detail']?.toString()
          : null;
      if (mounted) showSiteToast(context, msg ?? errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authProvider, (_, next) => _syncAuth(next));
    final t = DD.of(context);
    final lang = ref.watch(localeProvider);
    final auth = ref.watch(authProvider);
    final loggedIn = _loggedIn(auth);
    final loading = auth.status == 'loading';

    final sub = loading
        ? tr(lang, 'common_loading')
        : !loggedIn
            ? tr(lang, 'profile_subtitle')
            : auth.isCourier
                ? tr(lang, 'profile_subtitleCourier')
                : tr(lang, 'profile_subtitleIn');

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 40),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr(lang, 'profile_title'),
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, height: 1.15, color: t.black),
                ),
                const SizedBox(height: 6),
                Text(sub, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: t.muted)),
                const SizedBox(height: 24),
                if (loading)
                  const Padding(
                    padding: EdgeInsets.all(48),
                    child: Center(child: CircularProgressIndicator(color: brand, strokeWidth: 3)),
                  ),
                if (!loading && !loggedIn) _guestCard(t, lang),
                if (loggedIn) ..._loggedInLayout(t, lang, auth),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _guestCard(DD t, String lang) {
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: _ProfileCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(lang, 'profile_authHint'),
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.4, color: t.muted),
              ),
              const SizedBox(height: 12),
              const _OrangeLabel(key: ValueKey('phone-label'), textKey: 'profile_phone'),
              DDInput(
                controller: guestPhone,
                hint: 'xx xxx xx xx',
                minHeight: 48,
                radius: 14,
                keyboardType: TextInputType.phone,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
                textStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0.9, color: t.black),
                prefix: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: const Color(0x1AF19114),
                    border: Border(right: BorderSide(color: t.border)),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      DDIconView(DDIcon.phone, size: 16, color: t.black),
                      Text('+992', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, height: 1.3, color: t.black)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              DDButton(
                label: tr(lang, 'profile_login'),
                expand: true,
                onTap: () => openLoginFlow(context, ref, seedPhone: guestPhone.text),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _loggedInLayout(DD t, String lang, AuthState auth) {
    final user = auth.user!;
    final isCourier = auth.isCourier;
    final isClient = auth.isClient;
    final displayPhone = _formatPhone(user['phone']).isNotEmpty ? _formatPhone(user['phone']) : '${user['username'] ?? ''}';
    final role = '${user['role'] ?? ''}';
    final roleKey = 'profile_roles_$role';
    final roleLabel = tr(lang, roleKey) == roleKey ? role : tr(lang, roleKey);
    final fullName = [user['first_name'], user['last_name']]
        .where((e) => e != null && '$e'.isNotEmpty)
        .join(' ');

    return [
      _ProfileCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _CardTitle('profile_account'),
            Row(
              children: [
                _Avatar(
                  size: 72,
                  user: user,
                  bytes: avatarBytes,
                  onTap: () {
                    _openPanel('edit');
                    _pickAvatar();
                  },
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(displayPhone, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: t.black)),
                      if (fullName.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(fullName, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.muted)),
                      ],
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: isCourier
                              ? Color(t.dark ? 0x3822C55E : 0x2922C55E)
                              : const Color(0x24F19114),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          roleLabel,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: isCourier ? Color(t.dark ? 0xFF86EFAC : 0xFF15803D) : const Color(0xFFB86A00),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      if (isCourier)
        _ProfileCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => context.go('/'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(color: brand, borderRadius: BorderRadius.circular(16)),
                    child: const Center(child: DDIconView(DDIcon.truck, size: 22, color: Colors.white)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr(lang, 'courier_title'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: t.black)),
                        const SizedBox(height: 2),
                        Text(tr(lang, 'courier_profileCta'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.muted)),
                      ],
                    ),
                  ),
                  DDIconView(DDIcon.arrowRight, size: 18, color: t.black),
                ],
              ),
            ),
          ),
        ),
      if (isClient && panel == 'menu') _ordersSection(t, lang),
      _ProfileCard(
        child: Column(
          children: [
            for (final (i, item) in [
              ('settings', DDIcon.settings, tr(lang, 'profile_settingsMenu')),
              ('edit', DDIcon.edit, tr(lang, 'profile_edit')),
              ('points', DDIcon.pin, isCourier ? tr(lang, 'profile_workPoints') : tr(lang, 'nav_points')),
            ].indexed)
              _MenuItem(
                icon: item.$2,
                label: item.$3,
                active: panel == item.$1,
                first: i == 0,
                last: i == 2,
                onTap: () => _openPanel(item.$1),
              ),
          ],
        ),
      ),
      _ProfileCard(
        child: Column(
          children: [
            DDButton(
              label: deleting ? tr(lang, 'profile_deleting') : tr(lang, 'profile_deleteAccount'),
              variant: DDButtonVariant.dangerOutline,
              expand: true,
              glow: false,
              onTap: deleting
                  ? null
                  : () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text(tr(lang, 'profile_deleteAccount')),
                          content: Text(tr(lang, 'profile_deleteConfirm')),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr(lang, 'cancel'))),
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              style: TextButton.styleFrom(foregroundColor: const Color(0xFFE5484D)),
                              child: Text(tr(lang, 'profile_deleteAccount')),
                            ),
                          ],
                        ),
                      );
                      if (ok != true || !mounted) return;
                      setState(() => deleting = true);
                      try {
                        await ref.read(authProvider.notifier).deleteAccount();
                        if (mounted) showSiteToast(context, tr(lang, 'profile_deleteDone'));
                      } catch (e) {
                        if (mounted) showSiteToast(context, errorMessage(e, tr(lang, 'profile_deleteFailed')), error: true);
                      } finally {
                        if (mounted) setState(() => deleting = false);
                      }
                    },
            ),
            const SizedBox(height: 10),
            DDButton(
              label: tr(lang, 'profile_logout'),
              variant: DDButtonVariant.ghost,
              expand: true,
              onTap: () => ref.read(authProvider.notifier).logout(),
            ),
          ],
        ),
      ),
      if (panel == 'menu' && isCourier)
        _ProfileCard(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(color: const Color(0x24F19114), borderRadius: BorderRadius.circular(18)),
                child: const Center(child: DDIconView(DDIcon.truck, size: 28, color: brand)),
              ),
              const SizedBox(height: 10),
              Text(tr(lang, 'courier_title'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: t.black)),
              const SizedBox(height: 10),
              Text(
                tr(lang, 'courier_profileCta'),
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.4, color: t.muted),
              ),
              const SizedBox(height: 16),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 180),
                child: DDButton(label: tr(lang, 'courier_tabActive'), onTap: () => context.go('/')),
              ),
            ],
          ),
        ),
      if (panel != 'menu')
        _ProfileCard(
          key: _panelKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _openPanel('menu'),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const DDIconView(DDIcon.arrowLeft, size: 16, color: brand),
                      const SizedBox(width: 8),
                      Text(
                        {
                          'settings': tr(lang, 'profile_settingsMenu'),
                          'edit': tr(lang, 'profile_edit'),
                          'points': tr(lang, 'nav_points'),
                        }[panel]!,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: brand),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              if (panel == 'settings') _settingsPanel(t, lang),
              if (panel == 'edit') _editPanel(t, lang, user),
              if (panel == 'points') _pointsPanel(t, lang, isCourier),
            ],
          ),
        ),
    ];
  }

  Widget _ordersSection(DD t, String lang) {
    final filtered = orders.where((o) {
      final done = o['status'] == 'completed' || o['status'] == 'cancelled';
      return ordersTab == 'done' ? done : !done;
    }).toList();
    Widget tab(String id, String label) {
      final active = ordersTab == id;
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() {
            ordersTab = id;
            openOrderId = null;
          }),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: active ? brand : Colors.transparent, borderRadius: BorderRadius.circular(11)),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: active ? Colors.white : t.muted),
            ),
          ),
        ),
      );
    }

    final empty = TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.muted);
    return _ProfileCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _CardTitle('profile_myOrders'),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: t.dark ? const Color(0x0FFFFFFF) : const Color(0x0A000000),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                tab('active', tr(lang, 'profile_ordersActive')),
                const SizedBox(width: 6),
                tab('done', tr(lang, 'profile_ordersDone')),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (ordersLoading)
            Text(tr(lang, 'common_loading'), style: empty)
          else if (filtered.isEmpty)
            Text(ordersTab == 'done' ? tr(lang, 'profile_noDoneOrders') : tr(lang, 'profile_noActiveOrders'), style: empty)
          else
            for (final (i, o) in filtered.indexed) ...[
              if (i > 0) const SizedBox(height: 8),
              _OrderTile(
                order: o,
                lang: lang,
                open: openOrderId == o['id'],
                onTap: () => setState(() => openOrderId = openOrderId == o['id'] ? null : o['id'] as int?),
              ),
            ],
        ],
      ),
    );
  }

  Widget _settingsPanel(DD t, String lang) {
    final mode = ref.watch(themeProvider);
    final dark = mode == ThemeMode.dark || (mode == ThemeMode.system && t.dark);
    Widget row(String title, String hint, Widget trailing, {bool last = false}) => Container(
          padding: EdgeInsets.only(top: 12, bottom: last ? 0 : 12),
          decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: t.border))),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: t.black)),
                    const SizedBox(height: 2),
                    Text(hint, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.muted)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              trailing,
            ],
          ),
        );
    Widget themeBtn(DDIcon icon, bool active, ThemeMode m) => GestureDetector(
          onTap: () => ref.read(themeProvider.notifier).set(m),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: active ? t.black : Colors.transparent, shape: BoxShape.circle),
            child: Center(child: DDIconView(icon, size: 18, color: active ? t.white : t.muted)),
          ),
        );
    return Column(
      children: [
        row(
          tr(lang, 'profile_theme'),
          tr(lang, 'profile_themeHint'),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(999)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                themeBtn(DDIcon.sun, !dark, ThemeMode.light),
                const SizedBox(width: 4),
                themeBtn(DDIcon.moon, dark, ThemeMode.dark),
              ],
            ),
          ),
        ),
        row(tr(lang, 'profile_language'), tr(lang, 'profile_languageHint'), const LangSwitch(), last: true),
      ],
    );
  }

  Widget _editPanel(DD t, String lang, Map<String, dynamic> user) {
    final dirty = _dirty(user);
    final birthLabel = birthDate.isEmpty ? '' : birthDate.split('-').reversed.join('.');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.border))),
          child: Row(
            children: [
              _Avatar(size: 96, user: user, bytes: avatarBytes, onTap: _pickAvatar),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr(lang, 'profile_avatar'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: t.black)),
                    const SizedBox(height: 4),
                    Text(tr(lang, 'profile_avatarHint'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.muted)),
                    const SizedBox(height: 8),
                    DDButton(
                      label: tr(lang, 'profile_avatarChange'),
                      variant: DDButtonVariant.ghost,
                      height: 36,
                      padding: 14,
                      fontSize: 13,
                      onTap: _pickAvatar,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        const _OrangeLabel(textKey: 'profile_firstName'),
        DDInput(
          controller: firstName,
          hint: tr(lang, 'profile_firstNamePh'),
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        const _OrangeLabel(textKey: 'profile_lastName'),
        DDInput(
          controller: lastName,
          hint: tr(lang, 'profile_lastNamePh'),
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        const _OrangeLabel(textKey: 'profile_address'),
        DDInput(
          controller: address,
          hint: tr(lang, 'profile_addressPh'),
          minHeight: 48,
          radius: 14,
          keyboardType: TextInputType.streetAddress,
          onChanged: (_) => setState(() {}),
          suffix: InkWell(
            onTap: () async {
              final picked = await showAddressMapPicker(context);
              if (picked != null && mounted) setState(() => address.text = picked.address);
            },
            child: Container(
              width: 48,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: const Color(0x1FF19114), border: Border(left: BorderSide(color: t.border))),
              child: const DDIconView(DDIcon.pin, size: 18, color: brand),
            ),
          ),
        ),
        const SizedBox(height: 12),
        const _OrangeLabel(textKey: 'profile_birthDate'),
        InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _pickBirthDate,
          child: Container(
            height: 50,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: t.dark ? t.elevated : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: t.border, width: 1.5),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    birthLabel.isEmpty ? 'дд.мм.гггг' : birthLabel,
                    style: TextStyle(
                      fontSize: 15,
                      color: birthLabel.isEmpty ? t.muted.withValues(alpha: 0.8) : t.black,
                    ),
                  ),
                ),
                if (birthDate.isNotEmpty)
                  GestureDetector(
                    onTap: () => setState(() => birthDate = ''),
                    child: DDIconView(DDIcon.close, size: 16, color: t.muted),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(tr(lang, 'profile_birthRange'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.muted)),
        const SizedBox(height: 12),
        DDButton(
          label: saving ? tr(lang, 'profile_saving') : tr(lang, 'profile_save'),
          expand: true,
          onTap: saving || !dirty ? null : _save,
        ),
      ],
    );
  }

  Widget _pointsPanel(DD t, String lang, bool isCourier) {
    final location = ref.watch(cartProvider).location;
    if (isCourier) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr(lang, 'profile_workPointsHint'),
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.4, color: t.muted),
          ),
          const SizedBox(height: 12),
          if (workPoints.isEmpty)
            Text(tr(lang, 'profile_noWorkPoints'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.muted))
          else
            for (final (i, loc) in workPoints.indexed) ...[
              if (i > 0) const SizedBox(height: 10),
              _PointRow(
                name: '${loc['display_name'] ?? loc['name'] ?? ''}',
                address: '${loc['display_address'] ?? loc['address'] ?? ''}',
                onTap: () async {
                  await ref.read(cartProvider.notifier).setLocation(loc);
                  if (!mounted) return;
                  context.go('/menu/${loc['id']}');
                },
              ),
            ],
          const SizedBox(height: 14),
          DDButton(label: tr(lang, 'courier_title'), expand: true, onTap: () => context.go('/')),
        ],
      );
    }
    if (location == null) {
      return DDButton(label: tr(lang, 'nav_points'), expand: true, onTap: () => context.go('/points'));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PointRow(
          name: '${location['display_name'] ?? location['name'] ?? ''}',
          address: '${location['display_address'] ?? location['address'] ?? ''}',
          onTap: () => context.go('/menu/${location['id']}'),
        ),
        const SizedBox(height: 14),
        DDButton(label: tr(lang, 'nav_changePoint'), expand: true, onTap: () => context.go('/points')),
      ],
    );
  }
}

/// `.profile-card`
class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.child, this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 14), super.key});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: padding,
      decoration: BoxDecoration(
        color: t.dark ? t.elevated : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: brand),
        boxShadow: [
          BoxShadow(color: t.dark ? const Color(0x590A0E1C) : const Color(0x1AF19114), blurRadius: 16, offset: const Offset(0, 6)),
        ],
      ),
      child: child,
    );
  }
}

/// `.profile-card h2`
class _CardTitle extends ConsumerWidget {
  const _CardTitle(this.textKey);
  final String textKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        tr(ref.watch(localeProvider), textKey).toUpperCase(),
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 0.52, color: brand),
      ),
    );
  }
}

/// `.profile-auth-form .field-label` / `.profile-settings-form .field-label`
class _OrangeLabel extends ConsumerWidget {
  const _OrangeLabel({required this.textKey, super.key});
  final String textKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        tr(ref.watch(localeProvider), textKey).toUpperCase(),
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.48, color: brand),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.size, required this.user, required this.onTap, this.bytes});
  final double size;
  final Map<String, dynamic> user;
  final Uint8List? bytes;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final src = mediaUrl(user['avatar']?.toString());
    final first = '${user['first_name'] ?? ''}';
    final phone = '${user['phone'] ?? ''}';
    final initial = (first.isNotEmpty ? first[0] : (phone.isNotEmpty ? phone[phone.length - 1] : 'D')).toUpperCase();
    final fallback = ColoredBox(
      color: const Color(0x1FF19114),
      child: Center(
        child: Text(
          initial,
          style: TextStyle(fontSize: size >= 96 ? 36 : 28, fontWeight: FontWeight.w800, color: brand),
        ),
      ),
    );
    final Widget image = bytes != null
        ? Image.memory(bytes!, fit: BoxFit.cover)
        : src.isNotEmpty
            ? CachedNetworkImage(imageUrl: src, fit: BoxFit.cover, errorWidget: (_, _, _) => fallback)
            : fallback;
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: size,
              height: size,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(color: brand, shape: BoxShape.circle),
              child: ClipOval(child: ColoredBox(color: t.surface, child: SizedBox.expand(child: image))),
            ),
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: 28,
                height: 28,
                decoration: const BoxDecoration(
                  color: brand,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 2))],
                ),
                child: Center(child: DDIconView(DDIcon.camera, size: size >= 96 ? 16 : 14, color: Colors.white)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuItem extends StatelessWidget {
  const _MenuItem({
    required this.icon,
    required this.label,
    required this.active,
    required this.first,
    required this.last,
    required this.onTap,
  });
  final DDIcon icon;
  final String label;
  final bool active;
  final bool first;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    return Container(
      decoration: BoxDecoration(
        color: active ? const Color(0x1AF19114) : null,
        borderRadius: active ? BorderRadius.circular(12) : null,
        border: last || active ? null : Border(bottom: BorderSide(color: t.border)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(2, first ? 2 : 12, 2, last ? 2 : 12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: const Color(0x1FF19114), borderRadius: BorderRadius.circular(12)),
                child: Center(child: DDIconView(icon, size: 18, color: brand)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: active ? brand : t.black),
                ),
              ),
              DDIconView(DDIcon.arrowRight, size: 18, color: t.black),
            ],
          ),
        ),
      ),
    );
  }
}

class _PointRow extends StatelessWidget {
  const _PointRow({required this.name, required this.address, this.onTap});
  final String name;
  final String address;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final row = Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: const Color(0x1FF19114), borderRadius: BorderRadius.circular(12)),
          child: const Center(child: DDIconView(DDIcon.pin, size: 18, color: brand)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: t.black)),
              if (address.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(address, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.muted)),
              ],
            ],
          ),
        ),
        if (onTap != null) DDIconView(DDIcon.arrowRight, size: 18, color: t.black),
      ],
    );
    return onTap == null ? row : InkWell(onTap: onTap, borderRadius: BorderRadius.circular(12), child: row);
  }
}

class _OrderTile extends StatelessWidget {
  const _OrderTile({required this.order, required this.lang, required this.open, required this.onTap});
  final Map<String, dynamic> order;
  final String lang;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final status = '${order['status'] ?? ''}';
    final statusKey = 'profile_orderStatus_$status';
    final statusLabel = tr(lang, statusKey) == statusKey ? status : tr(lang, statusKey);
    final (statusBg, statusFg) = switch (status) {
      'completed' => (const Color(0x1F16A34A), const Color(0xFF15803D)),
      'cancelled' => (const Color(0x1AE11D48), const Color(0xFFBE123C)),
      'on_the_way' || 'cooking' || 'ready' => (t.dark ? const Color(0x14FFFFFF) : const Color(0x14000000), t.black),
      _ => (const Color(0x24F19114), const Color(0xFFB86A00)),
    };
    final finished = status == 'completed' || status == 'cancelled';
    final small = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.muted);
    final serviceType = '${order['service_type'] ?? ''}';
    final typeKey = 'orderType_$serviceType';

    Widget line(String label, String value) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.muted)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  value,
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.black),
                ),
              ),
            ],
          ),
        );

    final items = (order['items'] as List?) ?? const [];
    return Container(
      decoration: BoxDecoration(
        color: t.dark ? t.elevated : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('#${order['id']}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: t.black)),
                        const SizedBox(height: 2),
                        Text(_formatOrderDate(order['created_at'], lang), style: small),
                        if (order['promised_at'] != null && !finished) ...[
                          const SizedBox(height: 2),
                          Text(
                            '${tr(lang, 'profile_promisedAt')}: ${_formatOrderDate(order['promised_at'], lang)}',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: brand),
                          ),
                        ],
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: statusBg, borderRadius: BorderRadius.circular(999)),
                          child: Text(statusLabel, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: statusFg)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(formatMoney(order['total']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: t.black)),
                ],
              ),
            ),
          ),
          if (open)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: t.border))),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  line(tr(lang, 'orderType_label'), tr(lang, typeKey) == typeKey ? serviceType : tr(lang, typeKey)),
                  if ('${order['location_name'] ?? ''}'.isNotEmpty) line(tr(lang, 'checkout_point'), '${order['location_name']}'),
                  if (order['promised_at'] != null || order['delivery_eta_minutes'] != null)
                    line(
                      tr(lang, 'profile_promisedAt'),
                      order['promised_at'] != null
                          ? _formatOrderDate(order['promised_at'], lang)
                          : tr(lang, 'profile_etaMinutes').replaceAll('{{min}}', '${order['delivery_eta_minutes']}'),
                    ),
                  if ('${order['delivery_address'] ?? ''}'.isNotEmpty)
                    line(tr(lang, 'checkout_address'), '${order['delivery_address']}'),
                  if ('${order['payment_method'] ?? ''}'.isNotEmpty)
                    line(
                      tr(lang, 'checkout_payment'),
                      () {
                        final method = '${order['payment_method']}';
                        if (method == 'online') {
                          final bank = '${order['payment_bank'] ?? ''}';
                          final bankLabel = switch (bank) {
                            'eskhata' => tr(lang, 'checkout_bankEskhata'),
                            'dc' => tr(lang, 'checkout_bankDc'),
                            'alif' => tr(lang, 'checkout_bankAlif'),
                            _ => bank,
                          };
                          return bankLabel.isEmpty
                              ? tr(lang, 'checkout_payOnline')
                              : '${tr(lang, 'checkout_payOnline')} · $bankLabel';
                        }
                        return tr(lang, 'checkout_payOnDelivery');
                      }(),
                    ),
                  if (mediaUrl('${order['payment_receipt'] ?? ''}').isNotEmpty) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Image.network(
                            mediaUrl('${order['payment_receipt']}'),
                            height: 180,
                            width: double.infinity,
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
                  const SizedBox(height: 10),
                  for (final (i, raw) in items.indexed)
                    if (raw is Map)
                      Padding(
                        padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                '${raw['product_name'] ?? ''}'
                                '${'${raw['variant_name'] ?? ''}'.isNotEmpty ? ' · ${raw['variant_name']}' : ''}'
                                '${(raw['quantity'] as num? ?? 1) > 1 ? ' ×${raw['quantity']}' : ''}',
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.black),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              formatMoney(raw['line_total']),
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.black),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// `components/LangSwitch.jsx` with round flags and sliding black pill.
class LangSwitch extends ConsumerWidget {
  const LangSwitch({super.key});

  static const _codes = ['ru', 'tg', 'en', 'uz'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = DD.of(context);
    final lang = ref.watch(localeProvider);
    final index = _codes.indexOf(lang).clamp(0, 3);
    const size = 36.0;
    const gap = 2.0;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(999)),
      child: SizedBox(
        width: size * 4 + gap * 3,
        height: size,
        child: Stack(
          children: [
            AnimatedPositioned(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutBack,
              left: index * (size + gap),
              top: 0,
              width: size,
              height: size,
              child: DecoratedBox(decoration: BoxDecoration(color: t.black, shape: BoxShape.circle)),
            ),
            for (var i = 0; i < _codes.length; i++)
              Positioned(
                left: i * (size + gap),
                top: 0,
                width: size,
                height: size,
                child: GestureDetector(
                  onTap: () => ref.read(localeProvider.notifier).set(_codes[i]),
                  child: Center(
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: Color(0x0F000000), spreadRadius: 1)],
                      ),
                      child: SvgPicture.string(_flags[_codes[i]]!, width: 22, height: 22),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

const _flags = {
  'ru': '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><defs><clipPath id="c"><circle cx="12" cy="12" r="10.5"/></clipPath></defs>'
      '<circle cx="12" cy="12" r="11" fill="#fff" stroke="rgba(0,0,0,0.12)" stroke-width="1"/><g clip-path="url(#c)">'
      '<rect x="1.5" y="1.5" width="21" height="7" fill="#fff"/><rect x="1.5" y="8.5" width="21" height="7" fill="#0039A6"/>'
      '<rect x="1.5" y="15.5" width="21" height="7" fill="#D52B1E"/></g></svg>',
  'tg': '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><defs><clipPath id="c"><circle cx="12" cy="12" r="10.5"/></clipPath></defs>'
      '<circle cx="12" cy="12" r="11" fill="#fff" stroke="rgba(0,0,0,0.12)" stroke-width="1"/><g clip-path="url(#c)">'
      '<rect x="1.5" y="1.5" width="21" height="6.2" fill="#C8102E"/><rect x="1.5" y="7.7" width="21" height="8.6" fill="#fff"/>'
      '<rect x="1.5" y="16.3" width="21" height="6.2" fill="#006A44"/><g fill="#F8C300">'
      '<circle cx="8.2" cy="9.35" r="0.42"/><circle cx="9.35" cy="8.55" r="0.42"/><circle cx="10.65" cy="8.1" r="0.42"/>'
      '<circle cx="12" cy="7.95" r="0.42"/><circle cx="13.35" cy="8.1" r="0.42"/><circle cx="14.65" cy="8.55" r="0.42"/>'
      '<circle cx="15.8" cy="9.35" r="0.42"/></g><path fill="#F8C300" d="M8.6 14.2 9.3 11.4l1.35 1.55L12 10.5l1.35 2.45 1.35-1.55.7 2.8z"/>'
      '<rect x="8.8" y="14.05" width="6.4" height="0.85" rx="0.2" fill="#F8C300"/></g></svg>',
  'en': '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><defs><clipPath id="c"><circle cx="12" cy="12" r="10.5"/></clipPath></defs>'
      '<circle cx="12" cy="12" r="11" fill="#012169" stroke="rgba(0,0,0,0.12)" stroke-width="1"/><g clip-path="url(#c)">'
      '<rect x="1.5" y="1.5" width="21" height="21" fill="#012169"/>'
      '<path d="M1.5 1.5 22.5 22.5M22.5 1.5 1.5 22.5" stroke="#fff" stroke-width="3.2"/>'
      '<path d="M1.5 1.5 22.5 22.5M22.5 1.5 1.5 22.5" stroke="#C8102E" stroke-width="1.6"/>'
      '<path d="M12 1.5v21M1.5 12h21" stroke="#fff" stroke-width="5"/><path d="M12 1.5v21M1.5 12h21" stroke="#C8102E" stroke-width="2.6"/></g></svg>',
  'uz': '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><defs><clipPath id="c"><circle cx="12" cy="12" r="10.5"/></clipPath></defs>'
      '<circle cx="12" cy="12" r="11" fill="#fff" stroke="rgba(0,0,0,0.12)" stroke-width="1"/><g clip-path="url(#c)">'
      '<rect x="1.5" y="1.5" width="21" height="6.6" fill="#0099B5"/><rect x="1.5" y="8.1" width="21" height="7.8" fill="#fff"/>'
      '<rect x="1.5" y="15.9" width="21" height="6.6" fill="#1EB53A"/><rect x="1.5" y="7.85" width="21" height="0.55" fill="#CE1126"/>'
      '<rect x="1.5" y="15.6" width="21" height="0.55" fill="#CE1126"/><circle cx="5.85" cy="4.85" r="1.7" fill="#fff"/>'
      '<circle cx="6.55" cy="4.85" r="1.35" fill="#0099B5"/><g fill="#fff">'
      '<circle cx="8.35" cy="3.15" r="0.28"/><circle cx="9.2" cy="3.15" r="0.28"/><circle cx="10.05" cy="3.15" r="0.28"/>'
      '<circle cx="8.0" cy="4.05" r="0.28"/><circle cx="8.85" cy="4.05" r="0.28"/><circle cx="9.7" cy="4.05" r="0.28"/>'
      '<circle cx="10.55" cy="4.05" r="0.28"/><circle cx="7.65" cy="4.95" r="0.28"/><circle cx="8.5" cy="4.95" r="0.28"/>'
      '<circle cx="9.35" cy="4.95" r="0.28"/><circle cx="10.2" cy="4.95" r="0.28"/><circle cx="11.05" cy="4.95" r="0.28"/></g></g></svg>',
};
