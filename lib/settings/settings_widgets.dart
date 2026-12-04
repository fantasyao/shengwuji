import 'package:flutter/material.dart';

import '../theme/app_theme_extension.dart';
import '../widgets/neu_widgets.dart';

class SettingsSectionTitle extends StatelessWidget {
  const SettingsSectionTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 10),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.bold,
          color: ext.textSecondary,
        ),
      ),
    );
  }
}

class SettingsCard extends StatelessWidget {
  const SettingsCard({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    if (ext.isNeumorphic) {
      return Container(
        decoration: neuRaisedDecoration(context, radius: 18),
        padding: padding ?? const EdgeInsets.all(16),
        child: child,
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: ext.cardBackground,
        borderRadius: BorderRadius.circular(15),
        boxShadow: [
          BoxShadow(
            color: ext.textPrimary.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: padding ?? const EdgeInsets.all(16),
      child: child,
    );
  }
}

class SettingsEntryRow extends StatelessWidget {
  const SettingsEntryRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.titleSuffix,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  final Widget? titleSuffix;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Icon(icon, color: ext.primary, size: 22),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      title,
                      style: TextStyle(fontSize: 15, color: ext.textPrimary),
                    ),
                    if (titleSuffix != null) ...[
                      const SizedBox(width: 6),
                      titleSuffix!,
                    ],
                  ],
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: TextStyle(fontSize: 12, color: ext.textSecondary),
                  ),
                ],
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: ext.textHint, size: 22),
        ],
      ),
    );
    if (ext.isNeumorphic) {
      return NeuPressable(
        onTap: onTap,
        radius: 18,
        padding: EdgeInsets.zero,
        child: content,
      );
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(15),
      child: content,
    );
  }
}

Widget buildSettingsSwitchTile(
  BuildContext context, {
  required Widget title,
  Widget? subtitle,
  required bool value,
  required ValueChanged<bool>? onChanged,
}) {
  final ext = AppThemeExtension.of(context);
  if (ext.isNeumorphic) {
    return NeuSwitchTile(
      title: title,
      subtitle: subtitle,
      value: value,
      onChanged: onChanged,
    );
  }
  return SwitchListTile(
    title: title,
    subtitle: subtitle,
    value: value,
    onChanged: onChanged,
    dense: true,
    contentPadding: EdgeInsets.zero,
    controlAffinity: ListTileControlAffinity.leading,
  );
}

Widget buildSettingsChoiceChip(
  BuildContext context, {
  required Widget label,
  IconData? icon,
  double iconSize = 16,
  Widget? avatar,
  bool showCheckmark = true,
  EdgeInsetsGeometry? labelPadding,
  required bool selected,
  required VoidCallback onTap,
}) {
  final ext = AppThemeExtension.of(context);
  if (ext.isNeumorphic) {
    return NeuChoiceChip(
      selected: selected,
      onSelected: (_) => onTap(),
      avatar: avatar ?? (icon == null ? null : Icon(icon, size: iconSize)),
      label: label,
    );
  }
  return ChoiceChip(
    avatar:
        avatar ??
        (icon == null
            ? null
            : Icon(
                icon,
                size: iconSize,
                color: selected ? ext.textOnPrimary : ext.primary,
              )),
    label: label,
    labelPadding: labelPadding,
    showCheckmark: showCheckmark,
    selected: selected,
    selectedColor: ext.primary,
    labelStyle: TextStyle(
      color: selected ? ext.textOnPrimary : ext.textPrimary,
      fontSize: 13,
    ),
    onSelected: (_) => onTap(),
  );
}

Widget buildSettingsPrimaryButton(
  BuildContext context, {
  required IconData icon,
  required String label,
  required VoidCallback? onPressed,
  bool busy = false,
  double minHeight = 46,
  bool expand = true,
}) {
  final ext = AppThemeExtension.of(context);
  final disabled = onPressed == null;
  if (ext.isNeumorphic) {
    final fg = disabled ? ext.textHint : ext.primaryDark;
    final button = NeuPressable(
      onTap: busy ? null : onPressed,
      radius: 12,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy)
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: fg),
            )
          else
            Icon(icon, size: 20, color: fg),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: fg,
            ),
          ),
        ],
      ),
    );
    return expand
        ? SizedBox(width: double.infinity, height: minHeight, child: button)
        : button;
  }
  return ElevatedButton.icon(
    onPressed: busy ? null : onPressed,
    icon: busy
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(icon, size: 20),
    label: Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
    style: ElevatedButton.styleFrom(
      backgroundColor: ext.primary,
      foregroundColor: ext.textOnPrimary,
      disabledBackgroundColor: ext.primary.withValues(alpha: 0.4),
      disabledForegroundColor: ext.textOnPrimary,
      elevation: 0,
      minimumSize: expand ? Size.fromHeight(minHeight) : Size(0, minHeight),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
  );
}

Widget buildSettingsSecondaryButton(
  BuildContext context, {
  required IconData icon,
  required String label,
  required VoidCallback? onPressed,
  bool busy = false,
  double minHeight = 46,
  bool expand = true,
}) {
  final ext = AppThemeExtension.of(context);
  if (ext.isNeumorphic) {
    final fg = onPressed == null ? ext.textHint : ext.primary;
    final button = NeuPressable(
      onTap: busy ? null : onPressed,
      radius: 12,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy)
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: fg),
            )
          else
            Icon(icon, size: 20, color: fg),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
        ],
      ),
    );
    return expand
        ? SizedBox(width: double.infinity, height: minHeight, child: button)
        : button;
  }
  return OutlinedButton.icon(
    onPressed: busy ? null : onPressed,
    icon: busy
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(icon, size: 20),
    label: Text(label),
    style: OutlinedButton.styleFrom(
      foregroundColor: ext.primary,
      side: BorderSide(color: ext.primary),
      minimumSize: expand ? Size.fromHeight(minHeight) : Size(0, minHeight),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
  );
}

Widget buildSettingsFieldShell(
  BuildContext context, {
  required Widget field,
  String? label,
}) {
  final ext = AppThemeExtension.of(context);
  if (!ext.isNeumorphic) return field;
  final inset = NeuInset(radius: 15, child: field);
  if (label == null) return inset;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 6),
        child: Text(
          label,
          style: TextStyle(fontSize: 12, color: ext.textSecondary),
        ),
      ),
      inset,
    ],
  );
}

class SettingsProBadge extends StatelessWidget {
  const SettingsProBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppThemeExtension.of(context).goldAccent,
        borderRadius: BorderRadius.circular(6),
      ),
      child: const Text(
        'Pro',
        style: TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
