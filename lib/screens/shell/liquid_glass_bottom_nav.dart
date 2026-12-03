import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../theme/app_colors.dart';
import '../../theme/insync_icons.dart';

class NavItemData {
  final InIconData icon;
  final String label;

  /// Small pink tag on the icon (the Live tab's "LIVE").
  final String? tag;

  /// A red count on the icon (Chat's unread), hidden at 0.
  final ValueListenable<int>? badge;

  /// A picture in place of the icon (Popcorn's character), bigger and
  /// rising above the bar, always in colour, with no name under it.
  final String? image;

  /// While this tab is open its picture becomes a big + (Popcorn: tap it
  /// again to create a room).
  final bool plusWhenSelected;
  const NavItemData(this.icon, this.label,
      {this.tag, this.badge, this.image, this.plusWhenSelected = false});
}

/// Bottom bar (Dec 2026): five labelled tabs, all icons the same size. A red
/// line under the open tab slides along as you switch (like Discover's tabs),
/// whose icon and name turn red. No boxes or dots.
class LiquidGlassBottomNav extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<NavItemData> items;
  // The centre "+"; null leaves it out (create lives in the top bar).
  final VoidCallback? onCreateTap;
  const LiquidGlassBottomNav(
      {super.key,
      required this.currentIndex,
      required this.onTap,
      required this.items,
      this.onCreateTap});

  @override
  Widget build(BuildContext context) {
    final middle = (items.length / 2).ceil();
    return Material(
      color: const Color(0xF5000000),
      child: DecoratedBox(
        decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: Color(0xFFFFFFFF)))),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
            child: LayoutBuilder(builder: (context, box) {
              final slots = items.length + (onCreateTap != null ? 1 : 0);
              final slot = box.maxWidth / slots;
              final at = currentIndex +
                  (onCreateTap != null && currentIndex >= middle ? 1 : 0);
              return Stack(children: [
                Padding(
                  padding: const EdgeInsets.only(top: 7, bottom: 6),
                  child: Row(children: [
                    for (var i = 0; i < items.length; i++) ...[
                      if (i == middle && onCreateTap != null)
                        _CreateButton(onTap: onCreateTap!),
                      Expanded(
                        child: _Tab(
                            item: items[i],
                            selected: i == currentIndex,
                            onTap: () => onTap(i)),
                      ),
                    ],
                  ]),
                ),
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  // Under the open tab's name (Dec 2026).
                  bottom: 0,
                  left: at * slot + (slot - 28) / 2,
                  width: 28,
                  height: 3,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius:
                          BorderRadius.vertical(top: Radius.circular(3)),
                    ),
                  ),
                ),
              ]);
            }),
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  final NavItemData item;
  final bool selected;
  final VoidCallback onTap;
  const _Tab({required this.item, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.primary : Colors.white;
    return Semantics(
      selected: selected,
      button: true,
      label: selected && item.plusWhenSelected ? 'Create a room' : item.label,
      child: InkResponse(
        onTap: onTap,
        radius: 36,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Stack(clipBehavior: Clip.none, children: [
              // Popcorn: its picture, bigger and without a name (a plain red +
              // while open: tap again to create a room). Same height as the
              // other tabs' icon and name together.
              if (item.image != null)
                SizedBox(
                  width: 40,
                  height: 40,
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: selected && item.plusWhenSelected
                          ? InIcon(InIcons.plus,
                              key: const ValueKey('plus'),
                              size: 30,
                              color: color)
                          : Image.asset(item.image!,
                              key: const ValueKey('picture'),
                              width: 40,
                              height: 40,
                              fit: BoxFit.contain),
                    ),
                  ),
                )
              else
                InIcon(item.icon, size: 23, color: color),
              if (item.badge != null)
                Positioned(
                  top: -5,
                  right: -9,
                  child: ValueListenableBuilder<int>(
                    valueListenable: item.badge!,
                    builder: (context, n, _) => n <= 0
                        ? const SizedBox.shrink()
                        : Container(
                            constraints: const BoxConstraints(minWidth: 16),
                            height: 16,
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                                color: const Color(0xFFFF374E),
                                borderRadius: BorderRadius.circular(8)),
                            child: Center(
                              child: Text(n > 99 ? '99+' : '$n',
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9,
                                      fontWeight: FontWeight.w700)),
                            ),
                          ),
                  ),
                ),
              if (item.tag != null)
                Positioned(
                  top: -6,
                  left: 14,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                        color: AppColors.pink,
                        borderRadius: BorderRadius.circular(5)),
                    child: Text(item.tag!,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 8,
                            fontWeight: FontWeight.w800,
                            height: 1.2)),
                  ),
                ),
            ]),
            if (item.image == null) ...[
              const SizedBox(height: 3),
              // Shrinks with large system text instead of cutting off.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                    selected && item.plusWhenSelected ? 'Create' : item.label,
                    maxLines: 1,
                    style: TextStyle(
                        fontSize: 11,
                        color: color,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500)),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

class _CreateButton extends StatelessWidget {
  final VoidCallback onTap;
  const _CreateButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      // heightFactor keeps the bar its own height; a plain Center would
      // stretch it to fill the screen inside bottomNavigationBar.
      child: Center(
        heightFactor: 1,
        child: Semantics(
          button: true,
          label: 'Create',
          child: Tooltip(
            message: 'Create',
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(16),
              child: Ink(
                width: 52,
                height: 40,
                decoration: BoxDecoration(
                    gradient: AppGradients.brandDiagonal,
                    borderRadius: BorderRadius.circular(16)),
                child: const Center(
                    child: InIcon(InIcons.plus, size: 24, color: Colors.white)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
