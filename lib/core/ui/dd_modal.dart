import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'dd_icons.dart';

/// `store/toast` success / error toast.
void showSiteToast(BuildContext context, String message, {bool error = false}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(SnackBar(
    behavior: SnackBarBehavior.floating,
    backgroundColor: error ? const Color(0xFFE5484D) : ink,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    margin: const EdgeInsets.fromLTRB(16, 0, 16, 90),
    content: Text(message, style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.white)),
  ));
}

/// `.sms-modal-overlay` + `.sms-modal` with spring-like entrance.
Future<T?> showDDModal<T>(BuildContext context, {required WidgetBuilder builder, bool dismissible = true, String label = ''}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    barrierLabel: label,
    barrierColor: const Color(0x8C0A0A0A),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (ctx, _, _) => builder(ctx),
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

class DDModalCard extends StatelessWidget {
  const DDModalCard({required this.child, this.onClose, super.key});
  final Widget child;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.viewInsetsOf(context).bottom),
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
                  Padding(padding: const EdgeInsets.fromLTRB(22, 28, 22, 22), child: child),
                  Positioned(
                    top: 14,
                    right: 14,
                    child: Material(
                      color: t.surface,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: onClose ?? () => Navigator.of(context).pop(),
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

/// `.btn` family from brand.css.
class DDButton extends StatelessWidget {
  const DDButton({
    required this.label,
    required this.onTap,
    this.variant = DDButtonVariant.primary,
    this.height = 48,
    this.fontSize = 15,
    this.fontWeight = FontWeight.w700,
    this.padding = 22,
    this.icon,
    this.iconSize = 18,
    this.expand = false,
    this.glow = true,
    this.child,
    super.key,
  });

  final String label;
  final VoidCallback? onTap;
  final DDButtonVariant variant;
  final double height;
  final double fontSize;
  final FontWeight fontWeight;
  final double padding;
  final DDIcon? icon;
  final double iconSize;
  final bool expand;
  final bool glow;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final (bg, fg, border) = switch (variant) {
      DDButtonVariant.primary => (brand, Colors.white, null),
      DDButtonVariant.dark => (t.dark ? const Color(0xFF2C3448) : t.inkStrong, t.dark ? t.black : Colors.white, null),
      DDButtonVariant.ghost => (t.surface, t.black, null),
      DDButtonVariant.outline => (t.white, t.black, BorderSide(color: t.border, width: 1.5)),
      DDButtonVariant.dangerOutline => (
          Colors.transparent,
          const Color(0xFFE5484D),
          const BorderSide(color: Color(0x73E5484D), width: 1.5),
        ),
    };
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[DDIconView(icon!, size: iconSize, color: fg), const SizedBox(width: 8)],
        child ??
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: fg, fontSize: fontSize, fontWeight: fontWeight),
              ),
            ),
      ],
    );
    return Opacity(
      opacity: onTap == null ? 0.5 : 1,
      child: Container(
        height: height,
        width: expand ? double.infinity : null,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          boxShadow: variant == DDButtonVariant.primary && glow
              ? const [BoxShadow(color: Color(0x59F19114), blurRadius: 24, offset: Offset(0, 10))]
              : null,
        ),
        child: Material(
          color: bg,
          shape: StadiumBorder(side: border ?? BorderSide.none),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: Padding(padding: EdgeInsets.symmetric(horizontal: padding), child: content),
          ),
        ),
      ),
    );
  }
}

enum DDButtonVariant { primary, dark, ghost, outline, dangerOutline }

/// `.input` / `.textarea` with the 4px focus ring.
class DDInput extends StatefulWidget {
  const DDInput({
    required this.controller,
    this.hint,
    this.keyboardType,
    this.maxLines = 1,
    this.minHeight = 50,
    this.radius = 16,
    this.hasError = false,
    this.prefix,
    this.suffix,
    this.onChanged,
    this.maxLength,
    this.textStyle,
    this.contentPadding = const EdgeInsets.symmetric(horizontal: 16),
    this.textCapitalization = TextCapitalization.none,
    this.inputFormatters,
    super.key,
  });

  final TextEditingController controller;
  final String? hint;
  final TextInputType? keyboardType;
  final int maxLines;
  final double minHeight;
  final double radius;
  final bool hasError;
  final Widget? prefix;
  final Widget? suffix;
  final ValueChanged<String>? onChanged;
  final int? maxLength;
  final TextStyle? textStyle;
  final EdgeInsets contentPadding;
  final TextCapitalization textCapitalization;
  final List<dynamic>? inputFormatters;

  @override
  State<DDInput> createState() => _DDInputState();
}

class _DDInputState extends State<DDInput> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    final focused = _focus.hasFocus;
    final borderColor = widget.hasError ? const Color(0xFFE11D48) : (focused ? brand : t.border);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      constraints: BoxConstraints(minHeight: widget.minHeight),
      decoration: BoxDecoration(
        color: t.dark ? t.elevated : Colors.white,
        borderRadius: BorderRadius.circular(widget.radius),
        border: Border.all(color: borderColor, width: 1.5),
        boxShadow: focused ? [BoxShadow(color: t.primarySoft, spreadRadius: 4)] : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: widget.maxLines > 1 ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          ?widget.prefix,
          Expanded(
            child: Padding(
              padding: widget.maxLines > 1 ? const EdgeInsets.symmetric(horizontal: 16, vertical: 14) : widget.contentPadding,
              child: TextField(
                controller: widget.controller,
                focusNode: _focus,
                keyboardType: widget.keyboardType,
                maxLines: widget.maxLines,
                minLines: widget.maxLines > 1 ? 3 : 1,
                maxLength: widget.maxLength,
                textCapitalization: widget.textCapitalization,
                inputFormatters: widget.inputFormatters?.cast(),
                onChanged: widget.onChanged,
                cursorColor: brand,
                style: widget.textStyle ?? TextStyle(fontSize: 15, color: t.black),
                decoration: InputDecoration(
                  isCollapsed: true,
                  filled: false,
                  border: InputBorder.none,
                  counterText: '',
                  hintText: widget.hint,
                  hintStyle: TextStyle(fontSize: 15, color: t.muted.withValues(alpha: 0.8), fontWeight: FontWeight.w400, letterSpacing: 0),
                ),
              ),
            ),
          ),
          ?widget.suffix,
        ],
      ),
    );
  }
}

/// `.field-label`
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.72, color: DD.of(context).muted),
      ),
    );
  }
}

/// `.field-error`
class FieldError extends StatelessWidget {
  const FieldError(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFE5484D))),
    );
  }
}

/// `.card.cart-card`
class CartCard extends StatelessWidget {
  const CartCard({required this.child, this.padding = const EdgeInsets.all(14), super.key});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final t = DD.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: t.dark ? t.elevated : Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: brand),
        boxShadow: [
          BoxShadow(color: t.dark ? const Color(0x590A0E1C) : const Color(0x1AF19114), blurRadius: 16, offset: const Offset(0, 6)),
        ],
      ),
      child: child,
    );
  }
}
