import 'package:flutter/material.dart';

import '../constants/adaptive_colors.dart';
import '../models/job.dart';
import '../services/session_scope.dart';
import '../theme/app_typography.dart';

class RecruiterPickerOption {
  const RecruiterPickerOption({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.searchText,
    this.trailing,
  });

  RecruiterPickerOption.job(Job job, {int? applicantCount, this.trailing})
    : id = job.id,
      title = job.title,
      subtitle =
          '${job.department.isEmpty ? 'Department unavailable' : job.department}, ${applicantCount ?? job.applicantCount} applicants',
      searchText = '${job.title} ${job.department}';

  final String id, title, subtitle, searchText;
  final String? trailing;
}

class RecruiterPicker extends StatefulWidget {
  const RecruiterPicker({
    super.key,
    required this.label,
    required this.icon,
    required this.placeholder,
    required this.searchHint,
    required this.noResults,
    required this.searchHelp,
    required this.footer,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.searchKey,
  });

  const RecruiterPicker.job({
    super.key,
    required int openCount,
    required this.footer,
    required this.options,
    required this.selected,
    required this.onSelected,
  }) : label = 'Job, $openCount open',
       icon = Icons.work_outline,
       placeholder = 'Choose a job',
       searchHint = 'Search jobs or departments',
       noResults = 'No jobs match',
       searchHelp = 'Try another title or department.',
       searchKey = const ValueKey('job-search');

  final String label, placeholder, searchHint, noResults, searchHelp, footer;
  final IconData icon;
  final List<RecruiterPickerOption> options;
  final String? selected;
  final ValueChanged<String>? onSelected;
  final Key? searchKey;

  @override
  State<RecruiterPicker> createState() => _RecruiterPickerState();
}

const _ink = Color(0xFF101828);
const _muted = Color(0xFF667085);
const _blue = Color(0xFF3146E0);
const _edge = Color(0xFFE4E7EC);
const _tint = Color(0xFFEEF1FF);

class _RecruiterPickerState extends State<RecruiterPicker> {
  final _anchor = GlobalKey();
  bool _open = false;

  bool get _enabled => widget.onSelected != null && widget.options.isNotEmpty;

  Future<void> _showPicker() async {
    final anchor = _anchor.currentContext?.findRenderObject() as RenderBox?;
    if (anchor == null || _open) return;
    final position = anchor.localToGlobal(Offset.zero);
    final screen = MediaQuery.sizeOf(context);
    final width = (screen.width - 32).clamp(0.0, 430.0);
    final top = position.dy + anchor.size.height + 8;
    final left = position.dx.clamp(
      16.0,
      (screen.width - width - 16).clamp(16.0, double.infinity),
    );
    final session = SessionScope.generation;
    final picker = widget;
    setState(() => _open = true);
    final selected = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (context, animation, secondaryAnimation) => AnimatedBuilder(
        animation: SessionScope.invalidations,
        builder: (context, _) => SessionScope.generation != session
            ? Center(
                child: Material(
                  borderRadius: BorderRadius.circular(12),
                  child: const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Session changed.'),
                  ),
                ),
              )
            : LayoutBuilder(
                builder: (context, bounds) {
                  final keyboard = MediaQuery.viewInsetsOf(context).bottom;
                  final bottom = bounds.maxHeight - keyboard - 16;
                  final menuTop = top.clamp(
                    16.0,
                    (bottom - 240).clamp(16.0, double.infinity),
                  );
                  return Stack(
                    children: [
                      Positioned(
                        left: left,
                        top: menuTop,
                        width: width,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: (bottom - menuTop).clamp(100.0, 494.0),
                          ),
                          child: _RecruiterPickerMenu(picker: picker),
                        ),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
    if (!mounted) return;
    setState(() => _open = false);
    if (session == SessionScope.generation &&
        _enabled &&
        selected != null &&
        selected != widget.selected &&
        widget.options.any((option) => option.id == selected)) {
      widget.onSelected?.call(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.options
        .where((option) => option.id == widget.selected)
        .firstOrNull;
    final muted = context.themeForeground(_muted);
    final blue = context.themeForeground(_blue);
    final ink = context.themeForeground(_ink);
    final radius = BorderRadius.circular(10);
    return Semantics(
      button: true,
      enabled: _enabled,
      label: widget.placeholder,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _enabled ? _showPicker : null,
          borderRadius: radius,
          child: Container(
            key: _anchor,
            constraints: const BoxConstraints(minHeight: 50),
            padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
            decoration: BoxDecoration(
              color: context.themeSurface(Colors.white),
              border: Border.all(
                color: _open ? blue : context.themeOutline(_edge),
              ),
              borderRadius: radius,
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0D101828),
                  blurRadius: 2,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: context.themeSurface(_tint),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    widget.icon,
                    size: 19,
                    color: _enabled ? blue : muted,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.caption.style(context, color: muted),
                      ),
                      Text(
                        selected?.title ?? widget.placeholder,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.h4.style(
                          context,
                          color: _enabled || selected != null ? ink : muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Icon(Icons.keyboard_arrow_down, size: 16, color: muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecruiterPickerMenu extends StatefulWidget {
  const _RecruiterPickerMenu({required this.picker});

  final RecruiterPicker picker;

  @override
  State<_RecruiterPickerMenu> createState() => _RecruiterPickerMenuState();
}

class _RecruiterPickerMenuState extends State<_RecruiterPickerMenu> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final picker = widget.picker;
    final options = picker.options
        .where((option) => option.searchText.toLowerCase().contains(_query))
        .toList();
    final line = context.themeOutline(_edge);
    TextStyle style(AppType type, {Color? color}) => type.style(
      context,
      color: context.themeForeground(color ?? TypographyColors.primary),
    );
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(9),
      borderSide: BorderSide(color: line),
    );
    return Material(
      elevation: 12,
      shadowColor: const Color(0x40101828),
      color: context.themeSurface(Colors.white),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: line),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(10),
              child: TextField(
                autofocus: true,
                key: picker.searchKey,
                style: style(AppType.body),
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
                onSubmitted: (_) {
                  if (options.isNotEmpty) {
                    Navigator.pop(context, options.first.id);
                  }
                },
                decoration: InputDecoration(
                  focusedBorder: border.copyWith(
                    borderSide: const BorderSide(color: _blue, width: 2),
                  ),
                  enabledBorder: border,
                  border: border,
                  hintText: picker.searchHint,
                  hintStyle: style(AppType.caption, color: _muted),
                  prefixIcon: const Icon(Icons.search, size: 16),
                  prefixIconConstraints: const BoxConstraints(minWidth: 35),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 10,
                  ),
                ),
              ),
            ),
            Flexible(
              child: options.isEmpty
                  ? SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 34,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(picker.noResults, style: style(AppType.bodySm)),
                          const SizedBox(height: 4),
                          Text(
                            picker.searchHelp,
                            style: style(AppType.caption, color: _muted),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
                      itemCount: options.length,
                      itemBuilder: (context, index) {
                        final option = options[index];
                        final selected = option.id == picker.selected;
                        return Semantics(
                          selected: selected,
                          button: true,
                          child: Material(
                            color: selected
                                ? context.themeSurface(_tint)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                            child: InkWell(
                              onTap: () => Navigator.pop(context, option.id),
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 9,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            option.title,
                                            style: style(AppType.h4),
                                          ),
                                          if (option.subtitle.isNotEmpty)
                                            Text(
                                              option.subtitle,
                                              style: style(
                                                AppType.numeric,
                                                color: _muted,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (option.trailing
                                        case final trailing?) ...[
                                      const SizedBox(width: 10),
                                      Text(
                                        trailing,
                                        style: style(
                                          AppType.caption,
                                          color: const Color(0xFFB54708),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: context.themeSurface(const Color(0xFFF8F9FB)),
                border: Border(top: BorderSide(color: line)),
              ),
              child: Text(
                picker.footer,
                style: style(AppType.caption, color: _muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
