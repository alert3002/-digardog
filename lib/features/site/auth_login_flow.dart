import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_client.dart';
import '../../core/i18n/strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/dd_icons.dart';
import '../../core/ui/dd_modal.dart';
import '../../core/ui/sms_code_modal.dart';
import '../../state/app_state.dart';

/// `components/AuthLoginFlow.jsx`: phone modal → SMS code modal → login.
Future<void> openLoginFlow(BuildContext context, WidgetRef ref, {String seedPhone = ''}) async {
  var phone = seedPhone.replaceAll(RegExp(r'\D'), '');
  if (phone.length > 9) phone = phone.substring(0, 9);
  final router = GoRouter.of(context);

  while (true) {
    if (!context.mounted) return;
    final lang = ref.read(localeProvider);
    final sent = await showDDModal<String>(
      context,
      label: tr(lang, 'close'),
      builder: (_) => _PhoneLoginModal(initial: phone),
    );
    if (sent == null || !context.mounted) return;
    phone = sent;
    final full = '992$phone';
    var changePhone = false;
    var loggedIn = false;

    Future<void> resend() async {
      try {
        await ref.read(apiProvider).smsRequest(full);
        if (context.mounted) showSiteToast(context, tr(lang, 'profile_codeSent'));
      } catch (e) {
        if (context.mounted) showSiteToast(context, errorMessage(e, tr(lang, 'profile_sendFailed')), error: true);
      }
    }

    await showSmsCodeModal(
      context,
      lang: lang,
      phoneLabel: '+992 $phone',
      onResend: resend,
      onChangePhone: () => changePhone = true,
      onSubmit: (code) async {
        try {
          await ref.read(authProvider.notifier).loginSms(full, code);
          if (context.mounted) showSiteToast(context, tr(lang, 'profile_loggedIn'));
          loggedIn = true;
          return true;
        } catch (e) {
          if (context.mounted) showSiteToast(context, errorMessage(e, tr(lang, 'profile_verifyFailed')), error: true);
          return false;
        }
      },
    );
    if (loggedIn) {
      router.go(ref.read(authProvider).isCourier ? '/' : '/profile');
      return;
    }
    if (!changePhone) return;
  }
}

/// `components/PhoneLoginModal.jsx`. Pops with the 9 local digits once the SMS was sent.
class _PhoneLoginModal extends ConsumerStatefulWidget {
  const _PhoneLoginModal({required this.initial});
  final String initial;

  @override
  ConsumerState<_PhoneLoginModal> createState() => _PhoneLoginModalState();
}

class _PhoneLoginModalState extends ConsumerState<_PhoneLoginModal> {
  late final _phone = TextEditingController(text: widget.initial);
  final _focus = FocusNode();
  bool loading = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _phone.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final lang = ref.read(localeProvider);
    if (_phone.text.length != 9) {
      showSiteToast(context, tr(lang, 'profile_phoneInvalid'), error: true);
      return;
    }
    setState(() => loading = true);
    try {
      await ref.read(apiProvider).smsRequest('992${_phone.text}');
      if (!mounted) return;
      showSiteToast(context, tr(lang, 'profile_codeSent'));
      Navigator.of(context).pop(_phone.text);
    } catch (e) {
      if (!mounted) return;
      showSiteToast(context, errorMessage(e, tr(lang, 'profile_sendFailed')), error: true);
      setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final lang = ref.watch(localeProvider);
    final focused = _focus.hasFocus;
    return DDModalCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Text(
              tr(lang, 'profile_loginTitle'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, height: 1.15, letterSpacing: -0.72, color: t.black),
            ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: Text(
              tr(lang, 'profile_loginPhoneHint'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.4, color: t.muted),
            ),
          ),
          const SizedBox(height: 22),
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            height: 55,
            decoration: BoxDecoration(
              color: t.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: focused ? brand : t.border, width: 1.5),
              boxShadow: focused ? [BoxShadow(color: t.primarySoft, spreadRadius: 4)] : null,
            ),
            clipBehavior: Clip.antiAlias,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(color: t.surface, border: Border(right: BorderSide(color: t.border))),
                  child: Row(
                    children: [
                      DDIconView(DDIcon.phone, size: 16, color: t.muted),
                      const SizedBox(width: 6),
                      Text('+992', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: t.muted)),
                    ],
                  ),
                ),
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: TextField(
                        controller: _phone,
                        focusNode: _focus,
                        keyboardType: TextInputType.phone,
                        cursorColor: brand,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
                        onChanged: (_) => setState(() {}),
                        onSubmitted: (_) {
                          if (_phone.text.length == 9) _send();
                        },
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: t.black),
                        decoration: InputDecoration(
                          isCollapsed: true,
                          filled: false,
                          border: InputBorder.none,
                          hintText: 'xx xxx xx xx',
                          hintStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: t.muted.withValues(alpha: 0.8)),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          DDButton(
            label: loading ? tr(lang, 'profile_sending') : tr(lang, 'profile_getCode'),
            onTap: loading || _phone.text.length != 9 ? null : _send,
            expand: true,
            height: 52,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ],
      ),
    );
  }
}
