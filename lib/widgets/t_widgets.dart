import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/services/photo_store.dart';

// =============================================================================
// TRIDETA — Soft Pastel building blocks. Presentation only.
// =============================================================================

/// Round grey 44 px icon button (back, close, bell, settings).
class TRoundButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final Color? background;
  final Color? color;
  final double size;
  final String? tooltip;
  const TRoundButton({
    super.key,
    required this.icon,
    this.onTap,
    this.background,
    this.color,
    this.size = 44,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final btn = Material(
      color: background ?? TD.card(d),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, size: size * 0.5, color: color ?? TD.ink(d)),
        ),
      ),
    );
    return tooltip == null ? btn : Tooltip(message: tooltip!, child: btn);
  }
}

/// Back button in the design's style; pops the current route.
class TBackButton extends StatelessWidget {
  final VoidCallback? onTap;
  const TBackButton({super.key, this.onTap});
  @override
  Widget build(BuildContext context) => TRoundButton(
    icon: Icons.arrow_back_rounded,
    tooltip: 'Back',
    onTap: onTap ?? () => Navigator.of(context).maybePop(),
  );
}

/// Sub-page header: round back button, centred title, optional trailing.
class THeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final bool showBack;
  final VoidCallback? onBack;
  const THeader({
    super.key,
    required this.title,
    this.trailing,
    this.showBack = true,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    // NavigationToolbar keeps the title centred while the side slots take the
    // width they need (a "Log in" pill or two buttons used to overflow a
    // fixed 44 px slot).
    return SizedBox(
      height: 44,
      child: NavigationToolbar(
        middleSpacing: 10,
        leading: showBack ? TBackButton(onTap: onBack) : const SizedBox(width: 44),
        middle: Text(
          title,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TD.h(d, size: 18),
        ),
        trailing: trailing == null ? const SizedBox(width: 44) : ConstrainedBox(constraints: const BoxConstraints(minWidth: 44), child: Align(alignment: Alignment.centerRight, widthFactor: 1, child: trailing)),
      ),
    );
  }
}

/// Big left-aligned page title used on top-level tabs ("Announcements").
class TPageTitle extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  const TPageTitle(this.title, {super.key, this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TD.h(d, size: 34)),
                if (subtitle != null) ...[
                  const SizedBox(height: 6),
                  Text(subtitle!, style: TD.u(d, size: 15)),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// A page in the design: white/black background, 20 px side padding, the
/// round-back header at the top, then scrolling content.
class TPage extends StatelessWidget {
  final String? title;
  final Widget? trailing;
  final List<Widget> children;
  final Widget? bottom;
  final bool showBack;
  final Future<void> Function()? onRefresh;
  final Widget? floatingActionButton;
  final EdgeInsets padding;
  const TPage({
    super.key,
    this.title,
    this.trailing,
    required this.children,
    this.bottom,
    this.showBack = true,
    this.onRefresh,
    this.floatingActionButton,
    this.padding = const EdgeInsets.fromLTRB(20, 8, 20, 28),
  });

  @override
  Widget build(BuildContext context) {
    Widget list = ListView(
      padding: padding,
      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      children: children,
    );
    if (onRefresh != null) {
      list = RefreshIndicator(onRefresh: onRefresh!, child: list);
    }
    return Scaffold(
      floatingActionButton: floatingActionButton,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
                child: THeader(title: title!, trailing: trailing, showBack: showBack),
              ),
            Expanded(child: list),
            if (bottom != null)
              Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 16), child: bottom),
          ],
        ),
      ),
    );
  }
}

/// Upper-case section label ("MANAGE").
class TLabel extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const TLabel(this.text, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
      child: Row(
        children: [
          Expanded(child: Text(text.toUpperCase(), style: TD.label(d))),
          ?trailing,
        ],
      ),
    );
  }
}

/// White rounded square (or circle) behind an icon or initial.
class TChip extends StatelessWidget {
  final IconData? icon;
  final String? letter;
  final Widget? child;
  final double size;
  final bool round;
  final Color? background;
  final Color? color;
  const TChip({
    super.key,
    this.icon,
    this.letter,
    this.child,
    this.size = 48,
    this.round = false,
    this.background,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final c = color ?? TD.ink(d);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: background ?? TD.chip(d),
        shape: round ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: round ? null : BorderRadius.circular(TD.rChip),
      ),
      child:
          child ??
          (icon != null
              ? Icon(icon, size: size * 0.46, color: c)
              : Text(
                  (letter ?? '').isEmpty ? '?' : letter!.substring(0, 1).toUpperCase(),
                  style: TD.h(d, size: size * 0.38, color: c),
                )),
    );
  }
}

/// Two form fields side by side only when each gets at least [minFieldWidth];
/// otherwise stacked, so nothing is squeezed on a phone.
class TFieldPair extends StatelessWidget {
  final Widget first;
  final Widget second;
  final int firstFlex;
  final int secondFlex;
  final double gap;
  final double minFieldWidth;
  const TFieldPair({
    super.key,
    required this.first,
    required this.second,
    this.firstFlex = 1,
    this.secondFlex = 1,
    this.gap = 12,
    this.minFieldWidth = 200,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final double share =
            (c.maxWidth - gap) *
            (firstFlex < secondFlex ? firstFlex : secondFlex) /
            (firstFlex + secondFlex);
        if (c.maxWidth.isFinite && share >= minFieldWidth) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: firstFlex, child: first),
              SizedBox(width: gap),
              Expanded(flex: secondFlex, child: second),
            ],
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [first, SizedBox(height: gap), second],
        );
      },
    );
  }
}

/// Pastel card: chip + title + subtitle + optional trailing, tappable.
class TCard extends StatelessWidget {
  final Color? color;
  final IconData? icon;
  final Widget? leading;
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final EdgeInsets padding;
  final EdgeInsets margin;
  final double radius;
  final Color? titleColor;
  const TCard({
    super.key,
    this.color,
    this.icon,
    this.leading,
    this.title,
    this.subtitle,
    this.trailing,
    this.child,
    this.onTap,
    this.onLongPress,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    this.margin = const EdgeInsets.only(bottom: 8),
    this.radius = TD.rCard,
    this.titleColor,
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final content =
        child ??
        Row(
          children: [
            if (leading != null)
              leading!
            else if (icon != null)
              TChip(icon: icon, color: titleColor),
            if (leading != null || icon != null) const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (title != null)
                    Text(
                      title!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TD.t(d, color: titleColor),
                    ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 3),
                    Text(subtitle!, style: TD.u(d)),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 10), trailing!],
          ],
        );
    return Padding(
      padding: margin,
      child: Material(
        color: color ?? TD.card(d),
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(padding: padding, child: content),
        ),
      ),
    );
  }
}

/// White pill tag ("Open", "TEACHER", "1st term").
class TPill extends StatelessWidget {
  final String text;
  final Widget? leading;
  final Color? background;
  final Color? color;
  final bool small;
  final VoidCallback? onTap;
  const TPill(
    this.text, {
    super.key,
    this.leading,
    this.background,
    this.color,
    this.small = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final pill = Container(
      padding: small
          ? const EdgeInsets.symmetric(horizontal: 10, vertical: 6)
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: background ?? TD.chip(d),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 6)],
          Text(
            text,
            style: TextStyle(
              fontSize: small ? 11 : 14,
              fontWeight: small ? FontWeight.w600 : FontWeight.w500,
              letterSpacing: small ? 0.6 : 0,
              color: color ?? TD.ink(d),
            ),
          ),
        ],
      ),
    );
    return onTap == null ? pill : GestureDetector(onTap: onTap, child: pill);
  }
}

/// Small coloured status dot.
class TDot extends StatelessWidget {
  final Color color;
  final double size;
  const TDot(this.color, {super.key, this.size = 8});
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// Pastel stat tile ("Collected ₦3.16M").
class TStat extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;
  final VoidCallback? onTap;
  const TStat({super.key, required this.label, required this.value, this.color, this.onTap});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Material(
      color: color ?? TD.card(d),
      borderRadius: BorderRadius.circular(TD.rCard),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TD.u(d), maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value, style: TD.h(d, size: 22)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// White inner tile used inside a hero card ("Outstanding ₦2.4M").
class TMiniStat extends StatelessWidget {
  final String label;
  final String value;
  const TMiniStat({super.key, required this.label, required this.value});
  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: TD.chip(d), borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TD.u(d, size: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: TD.t(d)),
          ),
        ],
      ),
    );
  }
}

/// Black (white in dark mode) 56 px pill button; [secondary] is the grey one.
class TButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool secondary;
  final bool danger;
  final bool loading;
  final bool expand;
  final double height;
  const TButton(
    this.label, {
    super.key,
    this.onPressed,
    this.icon,
    this.secondary = false,
    this.danger = false,
    this.loading = false,
    this.expand = true,
    this.height = 56,
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final bg = danger ? TD.danger(d) : (secondary ? TD.card(d) : TD.ink(d));
    final fg = danger ? Colors.white : (secondary ? TD.ink(d) : TD.onInk(d));
    final child = loading
        ? SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.4, color: fg),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 20, color: fg), const SizedBox(width: 8)],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TD.button(color: fg),
                ),
              ),
            ],
          );
    final btn = FilledButton(
      onPressed: loading ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: fg,
        disabledBackgroundColor: loading ? bg : TD.line(d),
        disabledForegroundColor: loading ? fg : TD.faint(d),
        minimumSize: Size(expand ? double.infinity : 64, height),
        shape: const StadiumBorder(),
        elevation: 0,
      ),
      child: child,
    );
    return btn;
  }
}

/// Grey pill search field.
class TSearchField extends StatelessWidget {
  final TextEditingController? controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  const TSearchField({
    super.key,
    this.controller,
    this.hint = 'Search…',
    this.onChanged,
    this.onSubmitted,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return TextField(
      controller: controller,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 18, right: 10),
          child: Icon(Icons.search_rounded, color: TD.muted(d)),
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        suffixIcon: onClear == null
            ? null
            : IconButton(icon: const Icon(Icons.close_rounded, size: 20), onPressed: onClear),
        contentPadding: const EdgeInsets.symmetric(vertical: 15),
      ),
    );
  }
}

/// Horizontal choice chips (class filter, term filter).
class TChoiceRow extends StatelessWidget {
  final List<String> options;
  final String? selected;
  final ValueChanged<String> onSelected;
  const TChoiceRow({super.key, required this.options, required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return SizedBox(
      height: 42,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: options.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final o = options[i];
          final on = o == selected;
          return Material(
            color: on ? TD.ink(d) : TD.card(d),
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => onSelected(o),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Center(
                  child: Text(
                    o,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: on ? TD.onInk(d) : TD.ink(d),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Empty / nothing-here state.
class TEmpty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;
  const TEmpty({super.key, required this.icon, required this.title, this.message, this.action});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TChip(icon: icon, size: 72, round: true, background: TD.card(d)),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: TD.h(d, size: 20)),
          if (message != null) ...[
            const SizedBox(height: 8),
            Text(message!, textAlign: TextAlign.center, style: TD.u(d, size: 15)),
          ],
          if (action != null) ...[const SizedBox(height: 20), action!],
        ],
      ),
    );
  }
}

/// One floating pill bottom navigation, as in the design.
class TFloatingNavItem {
  final IconData icon;
  final IconData? activeIcon;
  final String label;
  final int badge;
  const TFloatingNavItem({required this.icon, this.activeIcon, required this.label, this.badge = 0});
}

class TFloatingNav extends StatelessWidget {
  final List<TFloatingNavItem> items;
  final int index;
  final ValueChanged<int> onTap;
  const TFloatingNav({super.key, required this.items, required this.index, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14, top: 6),
      child: Center(
        heightFactor: 1,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: d ? const Color(0xFF1C1C1F) : Colors.white,
            borderRadius: BorderRadius.circular(32),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: d ? 0.5 : 0.10),
                blurRadius: 28,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                _navButton(context, d, i),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _navButton(BuildContext context, bool d, int i) {
    final it = items[i];
    final on = i == index;
    return Semantics(
      selected: on,
      button: true,
      label: it.label,
      child: Tooltip(
        message: it.label,
        child: Material(
          color: on ? TD.ink(d) : Colors.transparent,
          borderRadius: BorderRadius.circular(22),
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: () => onTap(i),
            child: SizedBox(
              width: 60,
              height: 56,
              child: Badge(
                isLabelVisible: it.badge > 0,
                label: Text(it.badge > 99 ? '99+' : '${it.badge}'),
                offset: const Offset(10, -6),
                alignment: Alignment.center,
                child: Center(
                  child: Icon(
                    on ? (it.activeIcon ?? it.icon) : it.icon,
                    size: 24,
                    color: on ? TD.onInk(d) : TD.ink(d),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Popups in the design's style
// -----------------------------------------------------------------------------

/// A dialog with a round icon, Poppins title, message and pill buttons.
/// Returns true when the confirm button is pressed.
Future<bool> showTConfirm(
  BuildContext context, {
  required String title,
  String? message,
  Widget? content,
  String confirmLabel = 'Continue',
  String? cancelLabel = 'Cancel',
  IconData? icon,
  bool danger = false,
  bool barrierDismissible = true,
}) async {
  final res = await showDialog<bool>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (ctx) => TDialog(
      title: title,
      message: message,
      content: content,
      icon: icon,
      danger: danger,
      actions: [
        if (cancelLabel != null)
          Expanded(
            child: TButton(
              cancelLabel,
              secondary: true,
              height: 52,
              onPressed: () => Navigator.of(ctx).pop(false),
            ),
          ),
        if (cancelLabel != null) const SizedBox(width: 10),
        Expanded(
          child: TButton(
            confirmLabel,
            danger: danger,
            height: 52,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ),
      ],
    ),
  );
  return res == true;
}

/// A one-button notice ("Action locked").
Future<void> showTNotice(
  BuildContext context, {
  required String title,
  String? message,
  IconData? icon,
  String buttonLabel = 'OK',
}) => showTConfirm(
  context,
  title: title,
  message: message,
  icon: icon,
  confirmLabel: buttonLabel,
  cancelLabel: null,
);

class TDialog extends StatelessWidget {
  final String title;
  final String? message;
  final Widget? content;
  final IconData? icon;
  final Color? iconColor;
  final Color? iconBackground;
  final bool danger;
  final List<Widget> actions;
  const TDialog({
    super.key,
    required this.title,
    this.message,
    this.content,
    this.icon,
    this.iconColor,
    this.iconBackground,
    this.danger = false,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Dialog(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (icon != null) ...[
              TChip(
                icon: icon,
                size: 52,
                round: true,
                background: iconBackground ?? (danger ? TD.red(d) : TD.card(d)),
                color: iconColor ?? (danger ? TD.danger(d) : TD.ink(d)),
              ),
              const SizedBox(height: 16),
            ],
            Text(title, style: TD.h(d, size: 22)),
            if (message != null) ...[
              const SizedBox(height: 10),
              Text(message!, style: TextStyle(fontSize: 15, height: 1.45, color: TD.ink(d))),
            ],
            if (content != null) ...[
              const SizedBox(height: 14),
              Flexible(child: SingleChildScrollView(child: content!)),
            ],
            if (actions.isNotEmpty) ...[const SizedBox(height: 22), Row(children: actions)],
          ],
        ),
      ),
    );
  }
}

/// Bottom sheet in the design's style (rounded, drag handle, safe bottom).
Future<R?> showTSheet<R>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool isScrollControlled = true,
}) {
  return showModalBottomSheet<R>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
      ),
      child: builder(ctx),
    ),
  );
}

/// Shows a short message in the design's floating snackbar.
void showTSnack(BuildContext context, String message, {bool error = false}) {
  final d = TD.dark(context);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? TD.danger(d) : null,
      ),
    );
}

// -----------------------------------------------------------------------------
// More building blocks for sub-screens (Dec 2026 pass)
// -----------------------------------------------------------------------------

/// Black-pill segmented toggle ("Academics | Records").
class TSegmented extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  const TSegmented({super.key, required this.labels, required this.index, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(color: TD.card(d), borderRadius: BorderRadius.circular(27)),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Material(
                color: i == index ? TD.ink(d) : Colors.transparent,
                borderRadius: BorderRadius.circular(22),
                child: InkWell(
                  borderRadius: BorderRadius.circular(22),
                  onTap: () => onChanged(i),
                  child: SizedBox(
                    height: 44,
                    child: Center(
                      child: Text(
                        labels[i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: i == index ? TD.onInk(d) : TD.ink(d),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Round photo, or the first letter of [name] when there is no photo.
class TAvatar extends StatelessWidget {
  final String? imageUrl;
  final String name;
  final double size;
  final Color? background;
  final ImageProvider? image;
  const TAvatar({super.key, this.imageUrl, required this.name, this.size = 48, this.background, this.image});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final ImageProvider? img =
        image ?? (PhotoStore.isUsable(imageUrl) ? PhotoStore.image(imageUrl!) : null);
    final initial = Text(
      name.trim().isEmpty ? '?' : name.trim().substring(0, 1).toUpperCase(),
      style: TD.h(d, size: size * 0.4),
    );
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: background ?? TD.chip(d),
      child: img == null ? initial : ClipOval(child: _AvatarPhoto(image: img, size: size, fallback: initial)),
    );
  }
}

/// The photo inside a [TAvatar]. Shows the initial while it loads or if it
/// fails, and tries again by itself (after 3 s, then 15 s, then 60 s) instead
/// of staying blank.
class _AvatarPhoto extends StatefulWidget {
  final ImageProvider image;
  final double size;
  final Widget fallback;
  const _AvatarPhoto({required this.image, required this.size, required this.fallback});

  @override
  State<_AvatarPhoto> createState() => _AvatarPhotoState();
}

class _AvatarPhotoState extends State<_AvatarPhoto> {
  static const _waits = [3, 15, 60];
  int _attempt = 0;
  Timer? _timer;

  @override
  void didUpdateWidget(_AvatarPhoto old) {
    super.didUpdateWidget(old);
    if (old.image != widget.image) {
      _timer?.cancel();
      _timer = null;
      _attempt = 0;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _scheduleRetry() {
    if (_timer != null || _attempt >= _waits.length) return;
    _timer = Timer(Duration(seconds: _waits[_attempt]), () {
      _timer = null;
      if (!mounted) return;
      // Evict by the same key the photo was cached under (it carries the size).
      widget.image.evict(configuration: createLocalImageConfiguration(context, size: Size.square(widget.size)));
      setState(() => _attempt++);
    });
  }

  @override
  Widget build(BuildContext context) {
    final centred = Center(child: widget.fallback);
    return Image(
      key: ValueKey(_attempt),
      image: widget.image,
      width: widget.size,
      height: widget.size,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      frameBuilder: (_, child, frame, sync) => (frame == null && !sync) ? centred : child,
      errorBuilder: (_, _, _) {
        _scheduleRetry();
        return centred;
      },
    );
  }
}

/// Grey (or pastel) rounded block holding rows, split by thin lines.
class TGroup extends StatelessWidget {
  final List<Widget> children;
  final Color? color;
  final EdgeInsets margin;
  final bool dividers;
  const TGroup({
    super.key,
    required this.children,
    this.color,
    this.margin = const EdgeInsets.only(bottom: 8),
    this.dividers = true,
  });

  /// The same rounded block as [TGroup], but as one widget per row, to spread
  /// straight into a ListView's children. A ListView builds only the rows on
  /// screen, so a list of hundreds of students asks only for the photos you
  /// can see (a [TGroup] is one widget and builds every row at once).
  static List<Widget> lazy(BuildContext context, List<Widget> children,
      {Color? color, EdgeInsets margin = const EdgeInsets.only(bottom: 8), bool dividers = true}) {
    final d = TD.dark(context);
    const r = Radius.circular(TD.rCard);
    final n = children.length;
    return [
      for (var i = 0; i < n; i++)
        Padding(
          padding: EdgeInsets.only(
            left: margin.left,
            right: margin.right,
            top: i == 0 ? margin.top : 0,
            bottom: i == n - 1 ? margin.bottom : 0,
          ),
          child: Material(
            color: color ?? TD.card(d),
            borderRadius: BorderRadius.vertical(top: i == 0 ? r : Radius.zero, bottom: i == n - 1 ? r : Radius.zero),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (i > 0 && dividers) Divider(height: 1, indent: 18, endIndent: 18, color: TD.line(d)),
                children[i],
              ],
            ),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Padding(
      padding: margin,
      child: Material(
        color: color ?? TD.card(d),
        borderRadius: BorderRadius.circular(TD.rCard),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0 && dividers) Divider(height: 1, indent: 18, endIndent: 18, color: TD.line(d)),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// One row inside a [TGroup]: leading chip/avatar, title, subtitle, trailing.
class TRow extends StatelessWidget {
  final Widget? leading;
  final IconData? icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? titleColor;
  final bool chevron;
  final int subtitleLines;
  const TRow({
    super.key,
    this.leading,
    this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.titleColor,
    this.chevron = false,
    this.subtitleLines = 2,
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            if (leading != null)
              leading!
            else if (icon != null)
              TChip(icon: icon, size: 44, color: titleColor),
            if (leading != null || icon != null) const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TD.t(d, color: titleColor).copyWith(fontSize: 15.5),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: subtitleLines,
                      overflow: TextOverflow.ellipsis,
                      style: TD.u(d, size: 13.5),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 10), trailing!],
            if (chevron) ...[
              const SizedBox(width: 6),
              Icon(Icons.chevron_right_rounded, color: TD.muted(d)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Small status tag on its pastel ("PAID", "Owing", "Draft").
class TTag extends StatelessWidget {
  final String text;
  final TTone tone;
  final IconData? icon;
  const TTag(this.text, {super.key, this.tone = TTone.neutral, this.icon});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final fg = TD.toneFg(tone, d);
    final bg = tone == TTone.neutral ? TD.chip(d) : TD.toneBg(tone, d);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: fg), const SizedBox(width: 5)],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Label ........ value" line for details cards.
class TInfoRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final bool bold;
  const TInfoRow(this.label, this.value, {super.key, this.valueColor, this.bold = false});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: TD.u(d, size: 14))),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                color: valueColor ?? TD.ink(d),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Coloured hero card at the top of a sub-screen: label, big value, extras.
class THero extends StatelessWidget {
  final String label;
  final String value;
  final String? caption;
  final Color? color;
  final Widget? trailing;
  final List<Widget> children;
  const THero({
    super.key,
    required this.label,
    required this.value,
    this.caption,
    this.color,
    this.trailing,
    this.children = const [],
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: color ?? TD.mint(d), borderRadius: BorderRadius.circular(32)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label.toUpperCase(), style: TD.label(d).copyWith(color: TD.ink(d))),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(value, style: TD.h(d, size: 34)),
                    ),
                    if (caption != null) ...[
                      const SizedBox(height: 4),
                      Text(caption!, style: TD.u(d, size: 13.5, color: TD.ink(d).withValues(alpha: 0.72))),
                    ],
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          if (children.isNotEmpty) ...[const SizedBox(height: 16), ...children],
        ],
      ),
    );
  }
}

/// Centres content and caps its width on tablets / desktop.
class TMaxWidth extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  const TMaxWidth({super.key, required this.child, this.maxWidth = 760});
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
  );
}

/// Full-page loader in the design.
class TLoading extends StatelessWidget {
  final String? title;
  const TLoading({super.key, this.title});
  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
                child: THeader(title: title!),
              ),
            Expanded(
              child: Center(
                child: SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 2.6, color: TD.ink(d)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Grey pill dropdown with a floating label, matching the text fields.
class TDropdown<T> extends StatelessWidget {
  final String label;
  final List<T> items;
  final T? value;
  final ValueChanged<T?>? onChanged;
  final String Function(T)? itemLabel;
  final IconData? icon;
  final String? Function(T?)? validator;
  const TDropdown({
    super.key,
    required this.label,
    required this.items,
    required this.value,
    required this.onChanged,
    this.itemLabel,
    this.icon,
    this.validator,
  });

  @override
  Widget build(BuildContext context) {
    final list = [...items];
    if (value != null && !list.contains(value)) list.add(value as T);
    return DropdownButtonFormField<T>(
      key: ValueKey('$label|$value'),
      initialValue: value,
      isExpanded: true,
      validator: validator,
      icon: const Icon(Icons.keyboard_arrow_down_rounded),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: icon == null ? null : Icon(icon, size: 20),
      ),
      items: [
        for (final e in list)
          DropdownMenuItem<T>(
            value: e,
            child: Text(
              itemLabel != null ? itemLabel!(e) : e.toString(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

/// Soft notice card (info / warning / success / danger).
class TNotice extends StatelessWidget {
  final String text;
  final String? title;
  final TTone tone;
  final IconData? icon;
  final Widget? action;
  const TNotice(this.text, {super.key, this.title, this.tone = TTone.info, this.icon, this.action});

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final fg = TD.toneFg(tone, d);
    final ic = icon ??
        switch (tone) {
          TTone.success => Icons.check_circle_rounded,
          TTone.warning => Icons.warning_amber_rounded,
          TTone.danger => Icons.error_outline_rounded,
          _ => Icons.info_outline_rounded,
        };
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
      decoration: BoxDecoration(color: TD.toneBg(tone, d), borderRadius: BorderRadius.circular(22)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TChip(icon: ic, size: 36, color: fg),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(title!, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: fg)),
                  const SizedBox(height: 3),
                ],
                Text(text, style: TextStyle(fontSize: 13.5, height: 1.4, color: TD.ink(d))),
                if (action != null) ...[const SizedBox(height: 10), action!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Wrap of pill chips for picking several values (classes, categories).
/// Selected chips are ink-filled; tapping toggles.
class TMultiChips extends StatelessWidget {
  final List<String> options;
  final Set<String> selected;
  final ValueChanged<String> onToggle;
  final Color? background;
  const TMultiChips({
    super.key,
    required this.options,
    required this.selected,
    required this.onToggle,
    this.background,
  });

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final o in options)
          Material(
            color: selected.contains(o) ? TD.ink(d) : (background ?? TD.card(d)),
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => onToggle(o),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (selected.contains(o)) ...[
                      Icon(Icons.check_rounded, size: 16, color: TD.onInk(d)),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      o,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: selected.contains(o) ? TD.onInk(d) : TD.ink(d),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
