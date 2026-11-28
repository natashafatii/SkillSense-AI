import 'package:flutter/material.dart';

import '../constants/adaptive_colors.dart';
import '../theme/app_typography.dart';

class SidebarAccountCard extends StatefulWidget {
  const SidebarAccountCard({
    super.key,
    required this.name,
    required this.email,
    required this.accent,
    required this.expanded,
    required this.avatar,
    required this.onTap,
    this.selected = false,
  });

  final String name, email;
  final Color accent;
  final bool expanded, selected;
  final Widget Function(TextStyle initialsStyle) avatar;
  final VoidCallback onTap;

  @override
  State<SidebarAccountCard> createState() => _SidebarAccountCardState();
}

class _SidebarAccountCardState extends State<SidebarAccountCard> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final focusVisible =
        _focused &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    final highlighted = _hovered || focusVisible;
    final accent = widget.accent;
    final secondary = highlighted
        ? const Color(0xFFF1F5FF)
        : context.secondaryTextColor;
    final tint = Color.alphaBlend(accent.withValues(alpha: .12), Colors.white);
    final border = focusVisible
        ? Colors.white
        : highlighted || widget.selected
        ? accent
        : context.themeOutline(const Color(0xFFE2E8F0));
    const radius = BorderRadius.all(Radius.circular(10));
    final card = Semantics(
      button: true,
      selected: widget.selected,
      label: 'Open profile for ${widget.name}',
      child: Material(
        color: highlighted
            ? accent
            : context.themeSurface(
                widget.selected ? tint : const Color(0xFFF8FAFF),
              ),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: border, width: focusVisible ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        animationDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 140),
        child: InkWell(
          onTap: widget.onTap,
          onHover: (value) => setState(() => _hovered = value),
          onFocusChange: (value) => setState(() => _focused = value),
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          borderRadius: radius,
          child: Padding(
            padding: EdgeInsets.all(widget.expanded ? 9 : 5),
            child: Row(
              mainAxisAlignment: widget.expanded
                  ? MainAxisAlignment.start
                  : MainAxisAlignment.center,
              children: [
                Container(
                  width: widget.expanded ? 36 : 32,
                  height: widget.expanded ? 36 : 32,
                  decoration: BoxDecoration(
                    color: highlighted
                        ? Colors.white
                        : context.themeSurface(tint),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: highlighted
                          ? Colors.white
                          : context.themeOutline(tint),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: widget.avatar(
                    AppType.caption.style(
                      context,
                      weight: FontWeight.w700,
                      color: highlighted
                          ? accent
                          : context.themeForeground(accent),
                    ),
                  ),
                ),
                if (widget.expanded) ...[
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.bodySm.style(
                            context,
                            weight: FontWeight.w600,
                            color: highlighted
                                ? Colors.white
                                : context.primaryTextColor,
                          ),
                        ),
                        if (widget.email.isNotEmpty)
                          Text(
                            widget.email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.caption.style(
                              context,
                              color: secondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.chevron_right, size: 17, color: secondary),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return widget.expanded
        ? card
        : Center(child: SizedBox(width: 44, child: card));
  }
}
