import 'package:flutter/material.dart';

import '../l10n.dart';
import '../theme.dart';

/// Building blocks shared by sign-up, Complete profile, Edit profile and the
/// ABVP journey form, so all forms look alike: white section cards with an
/// icon header, pill choices instead of small dropdowns, and a searchable
/// picker sheet for long lists (states, districts, years).

/// A white rounded card with a coloured icon, a title and an optional line under it.
class FormCard extends StatelessWidget {
  const FormCard({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
    this.subtitle,
    this.color = AppColors.saffron,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final Color color;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0A7A3A00),
          blurRadius: 12,
          offset: Offset(0, 3),
        ),
      ],
    ),
    child: Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: AppColors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, size: 20, color: color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: AppText.body,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          style: const TextStyle(
                            fontSize: AppText.label,
                            color: AppColors.muted,
                            height: 1.25,
                          ),
                        ),
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 14),
            ...children,
          ],
        ),
      ),
    ),
  );
}

/// One option for [ChoicePills].
class Choice<T> {
  const Choice(this.value, this.label, {this.icon});
  final T value;
  final String label;
  final IconData? icon;
}

/// Pill buttons for a short list of choices (gender, status, now doing…).
/// [multi] lets several be on at once; then [values] and [onToggle] are used.
class ChoicePills<T> extends StatelessWidget {
  const ChoicePills({
    super.key,
    required this.options,
    this.value,
    this.onChanged,
    this.values,
    this.onToggle,
    this.label,
    this.errorText,
    this.expand = false,
  });

  final List<Choice<T>> options;
  final T? value;
  final ValueChanged<T>? onChanged;
  final Set<T>? values;
  final ValueChanged<T>? onToggle;
  final String? label;
  final String? errorText;

  /// Share the row equally (good for 2–3 short options like gender).
  final bool expand;

  bool _on(T v) => values != null ? values!.contains(v) : v == value;

  Widget _pill(Choice<T> c) {
    final on = _on(c.value);
    return Semantics(
      selected: on,
      button: true,
      child: Material(
        color: on ? AppColors.saffronSoft : AppColors.surface,
        shape: StadiumBorder(
          side: BorderSide(
            color: on ? AppColors.saffron : AppColors.line,
            width: on ? 1.6 : 1.2,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => values != null
              ? onToggle?.call(c.value)
              : onChanged?.call(c.value),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: expand ? 6 : 14,
              vertical: 11,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (on)
                  const Padding(
                    padding: EdgeInsets.only(right: 6),
                    child: Icon(
                      Icons.check_rounded,
                      size: 17,
                      color: AppColors.saffronInk,
                    ),
                  )
                else if (c.icon != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(c.icon, size: 17, color: AppColors.muted),
                  ),
                Flexible(
                  child: Text(
                    c.label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                      color: on ? AppColors.saffronInk : AppColors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (label != null)
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            label!,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: AppColors.inkSoft,
              fontSize: AppText.small,
            ),
          ),
        ),
      if (expand)
        Row(
          children: [
            for (var i = 0; i < options.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: _pill(options[i])),
            ],
          ],
        )
      else
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final c in options) _pill(c)],
        ),
      if (errorText != null)
        Padding(
          padding: const EdgeInsets.only(left: 12, top: 6),
          child: Text(
            errorText!,
            style: const TextStyle(
              color: AppColors.bad,
              fontSize: AppText.label,
            ),
          ),
        ),
    ],
  );
}

/// Looks like a text field; tapping opens a picker (sheet, date…).
class PickerField extends StatelessWidget {
  const PickerField({
    super.key,
    required this.label,
    this.icon,
    required this.onTap,
    this.value,
    this.placeholder,
    this.errorText,
    this.enabled = true,
    this.loading = false,
  });

  final String label;
  final IconData? icon;
  final String? value;
  final String? placeholder;
  final String? errorText;
  final VoidCallback onTap;
  final bool enabled;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final empty = value == null || value!.isEmpty;
    return InkWell(
      onTap: enabled && !loading ? onTap : null,
      borderRadius: BorderRadius.circular(16),
      child: InputDecorator(
        isEmpty: false,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: icon == null ? null : Icon(icon),
          errorText: errorText,
          enabled: enabled,
          suffixIcon: loading
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : const Icon(Icons.unfold_more_rounded),
        ),
        child: Text(
          empty ? (placeholder ?? t('Choose')) : value!,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: AppText.body,
            color: empty ? AppColors.muted : AppColors.ink,
            fontWeight: empty ? FontWeight.w500 : FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// One row in [showSearchPicker].
class PickItem<T> {
  const PickItem(this.value, this.label, {this.subtitle});
  final T value;
  final String label;
  final String? subtitle;
}

/// A tall sheet with a search box and a list; returns the chosen value.
Future<T?> showSearchPicker<T>({
  required BuildContext context,
  required String title,
  required List<PickItem<T>> items,
  T? selected,
  String? searchHint,
}) {
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    builder: (ctx) => _SearchSheet<T>(
      title: title,
      items: items,
      selected: selected,
      searchHint: searchHint,
    ),
  );
}

class _SearchSheet<T> extends StatefulWidget {
  const _SearchSheet({
    required this.title,
    required this.items,
    this.selected,
    this.searchHint,
  });
  final String title;
  final List<PickItem<T>> items;
  final T? selected;
  final String? searchHint;

  @override
  State<_SearchSheet<T>> createState() => _SearchSheetState<T>();
}

class _SearchSheetState<T> extends State<_SearchSheet<T>> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final list = q.isEmpty
        ? widget.items
        : widget.items
              .where(
                (x) =>
                    x.label.toLowerCase().contains(q) ||
                    (x.subtitle ?? '').toLowerCase().contains(q),
              )
              .toList();
    final h = MediaQuery.sizeOf(context).height;
    final kb = MediaQuery.viewInsetsOf(context).bottom;
    final many = widget.items.length > 8;
    return Padding(
      padding: EdgeInsets.only(bottom: kb),
      child: SizedBox(
        height: many ? h * 0.78 - kb * 0.3 : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                widget.title,
                style: const TextStyle(
                  fontSize: AppText.section,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (many)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  onChanged: (v) => setState(() => _q = v),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: widget.searchHint ?? t('Search'),
                    prefixIcon: const Icon(Icons.search_rounded),
                    filled: true,
                    fillColor: AppColors.ground,
                  ),
                ),
              ),
            Flexible(
              fit: many ? FlexFit.tight : FlexFit.loose,
              child: list.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        t('Nothing matches “{x}”.', {'x': _q.trim()}),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.muted),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: !many,
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final x = list[i];
                        final on = x.value == widget.selected;
                        return ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          tileColor: on ? AppColors.saffronSoft : null,
                          title: Text(
                            x.label,
                            style: TextStyle(
                              fontWeight: on
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                            ),
                          ),
                          subtitle: x.subtitle == null
                              ? null
                              : Text(x.subtitle!),
                          trailing: on
                              ? const Icon(
                                  Icons.check_circle_rounded,
                                  color: AppColors.saffron,
                                )
                              : null,
                          onTap: () => Navigator.pop(context, x.value),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Male / Female / Other as three equal pills.
class GenderPills extends StatelessWidget {
  const GenderPills({
    super.key,
    required this.value,
    required this.onChanged,
    this.errorText,
  });
  final String? value;
  final ValueChanged<String> onChanged;
  final String? errorText;

  @override
  Widget build(BuildContext context) => ChoicePills<String>(
    label: t('Gender'),
    expand: true,
    value: value,
    onChanged: onChanged,
    errorText: errorText,
    options: [
      Choice('male', t('Male')),
      Choice('female', t('Female')),
      Choice('other', t('Other')),
    ],
  );
}
