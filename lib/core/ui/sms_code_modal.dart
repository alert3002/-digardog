import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../i18n/strings.dart';
import '../theme/app_theme.dart';
import 'dd_modal.dart';

/// `components/SmsCodeModal.jsx`. [onSubmit] returns true when the modal may close.
Future<void> showSmsCodeModal(
  BuildContext context, {
  required String lang,
  required String phoneLabel,
  required Future<bool> Function(String code) onSubmit,
  required Future<void> Function() onResend,
  VoidCallback? onChangePhone,
}) {
  return showDDModal(
    context,
    label: tr(lang, 'close'),
    builder: (_) => _SmsCodeModal(
      lang: lang,
      phoneLabel: phoneLabel,
      onSubmit: onSubmit,
      onResend: onResend,
      onChangePhone: onChangePhone,
    ),
  );
}

class _SmsCodeModal extends StatefulWidget {
  const _SmsCodeModal({
    required this.lang,
    required this.phoneLabel,
    required this.onSubmit,
    required this.onResend,
    this.onChangePhone,
  });

  final String lang;
  final String phoneLabel;
  final Future<bool> Function(String code) onSubmit;
  final Future<void> Function() onResend;
  final VoidCallback? onChangePhone;

  @override
  State<_SmsCodeModal> createState() => _SmsCodeModalState();
}

class _SmsCodeModalState extends State<_SmsCodeModal> {
  final _ctrls = List.generate(4, (_) => TextEditingController());
  final _nodes = List.generate(4, (_) => FocusNode());
  bool loading = false;
  int cooldown = 60;
  Timer? _timer;

  String get code => _ctrls.map((c) => c.text).join();

  @override
  void initState() {
    super.initState();
    for (final n in _nodes) {
      n.addListener(() => setState(() {}));
    }
    _startCooldown();
    WidgetsBinding.instance.addPostFrameCallback((_) => _nodes.first.requestFocus());
  }

  void _startCooldown() {
    _timer?.cancel();
    cooldown = 60;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() => cooldown = (cooldown - 1).clamp(0, 60));
      if (cooldown == 0) timer.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in _ctrls) {
      c.dispose();
    }
    for (final n in _nodes) {
      n.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (code.length != 4 || loading) return;
    setState(() => loading = true);
    final ok = await widget.onSubmit(code);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      return;
    }
    for (final c in _ctrls) {
      c.clear();
    }
    setState(() => loading = false);
    _nodes.first.requestFocus();
  }

  void _onChanged(int i, String v) {
    final digits = v.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 1) {
      for (var k = 0; k < 4; k++) {
        _ctrls[k].text = k < digits.length ? digits[k] : '';
      }
      _nodes[(digits.length).clamp(0, 3)].requestFocus();
    } else {
      _ctrls[i].text = digits;
      if (digits.isNotEmpty && i < 3) _nodes[i + 1].requestFocus();
    }
    setState(() {});
    if (code.length == 4) _submit();
  }

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final lang = widget.lang;
    final narrow = MediaQuery.sizeOf(context).width <= 380;
    return DDModalCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Text(
              tr(lang, 'profile_confirmTitle'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, height: 1.15, letterSpacing: -0.72, color: t.black),
            ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: Text(
              tr(lang, 'profile_codeSentTo').replaceAll('{{phone}}', widget.phoneLabel),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.4, color: t.muted),
            ),
          ),
          const SizedBox(height: 22),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < 4; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                _cell(i, t, narrow),
              ],
            ],
          ),
          const SizedBox(height: 18),
          DDButton(
            label: loading ? tr(lang, 'profile_checking') : tr(lang, 'profile_login'),
            onTap: loading || code.length != 4 ? null : _submit,
            expand: true,
            height: 52,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: loading || cooldown > 0
                ? null
                : () async {
                    await widget.onResend();
                    if (mounted) _startCooldown();
                  },
            child: Opacity(
              opacity: loading || cooldown > 0 ? 0.7 : 1,
              child: Text(
                cooldown > 0
                    ? tr(lang, 'profile_resendInSec').replaceAll('{{sec}}', '$cooldown')
                    : tr(lang, 'profile_resend'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.muted),
              ),
            ),
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () {
              Navigator.of(context).pop();
              widget.onChangePhone?.call();
            },
            child: Text(
              tr(lang, 'profile_changePhone'),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: brand,
                decoration: TextDecoration.underline,
                decorationColor: brand,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cell(int i, DD t, bool narrow) {
    final focused = _nodes[i].hasFocus;
    final hasValue = _ctrls[i].text.isNotEmpty;
    final active = focused || hasValue;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: narrow ? 48 : 56,
      height: narrow ? 54 : 60,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: active
            ? (t.dark ? const Color(0x14FFFFFF) : Colors.white)
            : (t.dark ? const Color(0x0AFFFFFF) : t.surface),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: active ? brand : t.border, width: 1.5),
        boxShadow: focused ? [BoxShadow(color: t.primarySoft, spreadRadius: 4)] : null,
      ),
      child: KeyboardListener(
        focusNode: FocusNode(skipTraversal: true),
        onKeyEvent: (e) {
          if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.backspace && _ctrls[i].text.isEmpty && i > 0) {
            _ctrls[i - 1].clear();
            _nodes[i - 1].requestFocus();
            setState(() {});
          }
        },
        child: TextField(
          controller: _ctrls[i],
          focusNode: _nodes[i],
          enabled: !loading,
          textAlign: TextAlign.center,
          keyboardType: TextInputType.number,
          cursorColor: brand,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
          style: TextStyle(fontSize: narrow ? 24 : 28, fontWeight: FontWeight.w800, color: t.black),
          decoration: const InputDecoration(isCollapsed: true, filled: false, border: InputBorder.none, counterText: ''),
          onTap: () => _ctrls[i].selection = TextSelection(baseOffset: 0, extentOffset: _ctrls[i].text.length),
          onChanged: (v) => _onChanged(i, v),
        ),
      ),
    );
  }
}
