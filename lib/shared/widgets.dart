import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/providers.dart';
import '../data/community/community_api.dart';
import '../data/db/app_database.dart';
import '../core/theme/tokens.dart';
import '../domain/services/color_analyzer.dart';
import 'motion.dart';

Color hexColor(String hex) => Color(int.parse('FF${hex.replaceFirst('#', '')}', radix: 16));

/// Thumbnail from local storage with a graceful placeholder.
class ItemImage extends ConsumerWidget {
  const ItemImage(this.item, {super.key, this.full = false, this.fit = BoxFit.cover, this.borderRadius});
  final ClothingItem item;
  final bool full;
  final BoxFit fit;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(imageStoreProvider);
    final path = store.resolve(full ? item.imagePath : item.thumbPath);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    Widget img = Image.file(
      File(path),
      fit: fit,
      cacheWidth: full ? null : (300 * dpr).round().clamp(200, 900),
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => Container(
        color: hexColor(item.colorHex).withValues(alpha: 0.25),
        alignment: Alignment.center,
        child: Icon(Icons.checkroom_outlined, color: hexColor(item.colorHex), size: 36),
      ),
      semanticLabel: item.name,
    );
    if (borderRadius != null) img = ClipRRect(borderRadius: borderRadius!, child: img);
    return img;
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action, this.tone});
  final IconData icon;
  final Color? tone;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    // Scrollable + centred: never overflows in landscape, small screens or large text.
    return LayoutBuilder(
      builder: (context, c) {
        final tight = c.maxHeight.isFinite && c.maxHeight < 360;
        final content = Padding(
          padding: EdgeInsets.symmetric(horizontal: 32, vertical: tight ? 12 : 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!tight) ...[
                Floating(child: _EmptyIllustration(icon: icon, color: tone ?? t.colorScheme.primary)),
                const SizedBox(height: Space.xl),
              ] else ...[
                Icon(icon, size: 32, color: tone ?? t.colorScheme.primary),
                const SizedBox(height: 8),
              ],
              Reveal(index: 1, child: Text(title, style: t.textTheme.headlineSmall, textAlign: TextAlign.center)),
              const SizedBox(height: Space.xs),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Reveal(
                  index: 2,
                  child: Text(
                    message,
                    style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant, height: 1.45),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              if (action != null) ...[SizedBox(height: tight ? Space.sm : Space.xl), Reveal(index: 3, child: action!)],
            ],
          ),
        );
        if (!c.maxHeight.isFinite) return Center(child: content);
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: c.maxHeight, minWidth: c.maxWidth),
            child: Center(child: content),
          ),
        );
      },
    );
  }
}

/// Layered circle illustration used by [EmptyState].
class _EmptyIllustration extends StatelessWidget {
  const _EmptyIllustration({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 112,
    height: 112,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Container(decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.07))),
        Container(
          width: 80,
          height: 80,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.13)),
        ),
        Positioned(top: 10, right: 14, child: _Dot(color: color, size: 10)),
        Positioned(bottom: 16, left: 10, child: _Dot(color: color, size: 6)),
        Icon(icon, size: 38, color: color),
      ],
    ),
  );
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color, required this.size});
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.45)),
  );
}

/// Turns an exception into a sentence a user can act on. Never shows raw exception text.
String friendlyError(Object error) {
  final s = error.toString().toLowerCase();
  if (s.contains('socketexception') || s.contains('failed host lookup') || s.contains('clientexception') || s.contains('network')) {
    return 'You seem to be offline. Check your connection and try again.';
  }
  if (s.contains('timeout') || s.contains('timed out')) return 'That took too long. Please try again.';
  if (s.contains('invalid login') || s.contains('invalid credentials')) return "That email and password don't match.";
  if (s.contains('already registered') || s.contains('already been registered') || s.contains('email_exists')) {
    return 'That email already has an account. Sign in instead.';
  }
  if (s.contains('anonymous sign-ins are disabled')) return 'Guest mode is switched off right now. Sign in with Google or email.';
  if (s.contains('provider is not enabled') || s.contains('unsupported provider')) return 'This sign-in method is not switched on yet. Try email instead.';
  if (s.contains('email not confirmed')) return 'Please confirm your email first. Check your inbox.';
  if (s.contains('rate limit') || s.contains('too many')) return 'Too many attempts. Wait a minute and try again.';
  if (s.contains('permission') || s.contains('denied')) return "Outfitly doesn't have permission to do that.";
  // Messages the app wrote itself are already user-facing; pass them through unless they look technical.
  if (error is CommunityException && error.message.length < 120 && !RegExp(r'exception|null|[{}]|sql|code', caseSensitive: false).hasMatch(error.message)) {
    return error.message;
  }
  if (error is String && error.length < 120 && !RegExp(r'exception|null|[{}]', caseSensitive: false).hasMatch(error)) return error;
  return "Something didn't work as expected. Please try again.";
}

class ErrorView extends StatelessWidget {
  const ErrorView(this.error, {super.key, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    debugPrint('ErrorView: $error');
    return EmptyState(
      icon: Icons.cloud_off_rounded,
      tone: Theme.of(context).colorScheme.error,
      title: 'Something went wrong',
      message: friendlyError(error),
      action: onRetry == null
          ? null
          : OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh_rounded), label: const Text('Try again')),
    );
  }
}

/// Compact inline error row for small sections (lists inside a screen).
class InlineError extends StatelessWidget {
  const InlineError(this.error, {super.key, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, color: t.colorScheme.error, size: 20),
          const SizedBox(width: Space.sm),
          Expanded(child: Text(friendlyError(error), style: t.textTheme.bodySmall)),
          if (onRetry != null) TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key});
  @override
  Widget build(BuildContext context) =>
      const Center(child: SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)));
}

/// Placeholder grid shown while wardrobe-style grids load.
class GridSkeleton extends StatelessWidget {
  const GridSkeleton({super.key, this.count = 6, this.crossAxisCount = 2});
  final int count;
  final int crossAxisCount;

  @override
  Widget build(BuildContext context) => GridView.count(
    crossAxisCount: crossAxisCount,
    padding: const EdgeInsets.all(Space.md),
    mainAxisSpacing: Space.sm,
    crossAxisSpacing: Space.sm,
    childAspectRatio: 0.78,
    physics: const NeverScrollableScrollPhysics(),
    children: [for (var i = 0; i < count; i++) const Skeleton(radius: Radii.lg)],
  );
}

/// Renders AsyncValue with consistent loading/error states.
class AsyncBody<T> extends StatelessWidget {
  const AsyncBody(this.value, {super.key, required this.data});
  final AsyncValue<T> value;
  final Widget Function(T) data;

  @override
  Widget build(BuildContext context) => value.when(data: data, loading: () => const LoadingView(), error: (e, _) => ErrorView(e));
}

Future<bool> confirm(BuildContext context, {required String title, required String message, String confirmLabel = 'Delete', bool destructive = true}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(
          style: destructive ? FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  if (r == true && destructive) Haptics.heavy();
  return r ?? false;
}

void showSnack(BuildContext context, String message, {String? actionLabel, VoidCallback? onAction}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        duration: Duration(seconds: onAction == null ? 3 : 5),
        action: onAction == null ? null : SnackBarAction(label: actionLabel ?? 'Undo', onPressed: onAction),
      ),
    );
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 24, 12, 10),
    child: Row(
      children: [
        Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
        ?trailing,
      ],
    ),
  );
}

class ColorDot extends StatelessWidget {
  const ColorDot(this.hex, {super.key, this.size = 14});
  final String hex;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: hexColor(hex),
      shape: BoxShape.circle,
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
  );
}

/// Grid tile for a clothing item.
class ItemCard extends StatelessWidget {
  const ItemCard({super.key, required this.item, this.onTap, this.selected = false, this.heroPrefix = 'item'});
  final ClothingItem item;
  final VoidCallback? onTap;
  final bool selected;
  final String heroPrefix;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Pressable(
      onTap: onTap,
      semanticLabel: item.name,
      child: AnimatedContainer(
        duration: Motion.short,
        curve: Motion.enter,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: t.colorScheme.surface,
          borderRadius: Radii.lgAll,
          border: Border.all(
            color: selected ? t.colorScheme.primary : t.colorScheme.outlineVariant.withValues(alpha: 0.5),
            width: selected ? 2.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Hero(tag: '$heroPrefix-${item.id}', child: ItemImage(item)),
                  if (item.isFavorite)
                    const Positioned(
                      top: 8,
                      right: 8,
                      child: _Badge(icon: Icons.favorite, color: Colors.redAccent),
                    ),
                  Positioned(
                    top: 8,
                    left: 8,
                    child: AnimatedScale(
                      scale: selected ? 1 : 0,
                      duration: Motion.short,
                      curve: Motion.spring,
                      child: _Badge(icon: Icons.check, color: t.colorScheme.primary),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Row(
                children: [
                  ColorDot(item.colorHex, size: 10),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.labelLarge),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.color});
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(5),
    decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.9), shape: BoxShape.circle),
    child: Icon(icon, size: 14, color: color),
  );
}

/// Collage of an outfit's item thumbnails.
class OutfitCollage extends StatelessWidget {
  const OutfitCollage(this.items, {super.key});
  final List<ClothingItem> items;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5);
    if (items.isEmpty) {
      return Container(
        color: bg,
        child: const Center(child: Icon(Icons.hide_image_outlined)),
      );
    }
    final shown = items.take(4).toList();
    return Container(
      color: bg,
      padding: const EdgeInsets.all(4),
      child: GridView.count(
        crossAxisCount: shown.length == 1 ? 1 : 2,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
        padding: EdgeInsets.zero,
        children: [for (final i in shown) ItemImage(i, borderRadius: BorderRadius.circular(10))],
      ),
    );
  }
}

/// Wraps multi-select chips for an enum bitmask.
class MaskChips<T> extends StatelessWidget {
  const MaskChips({super.key, required this.values, required this.label, required this.bit, required this.mask, required this.onChanged});
  final List<T> values;
  final String Function(T) label;
  final int Function(T) bit;
  final int mask;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      for (final v in values) FilterChip(label: Text(label(v)), selected: mask & bit(v) != 0, onSelected: (s) => onChanged(s ? mask | bit(v) : mask & ~bit(v))),
    ],
  );
}

class ColorPickerChips extends StatelessWidget {
  const ColorPickerChips({super.key, required this.selected, required this.onSelected, this.multi = false, this.selectedSet = const {}});
  final String? selected;
  final Set<String> selectedSet;
  final bool multi;
  final ValueChanged<NamedColor> onSelected;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final c in kNamedColors)
          Semantics(
            button: true,
            selected: multi ? selectedSet.contains(c.name) : selected == c.name,
            label: c.name,
            child: Tooltip(
              message: c.name,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => onSelected(c),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Color.fromARGB(255, c.r, c.g, c.b),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: (multi ? selectedSet.contains(c.name) : selected == c.name) ? t.colorScheme.primary : t.colorScheme.outlineVariant,
                      width: (multi ? selectedSet.contains(c.name) : selected == c.name) ? 3 : 1,
                    ),
                  ),
                  child: (multi ? selectedSet.contains(c.name) : selected == c.name)
                      ? Icon(Icons.check, size: 18, color: c.r + c.g + c.b > 450 ? Colors.black : Colors.white)
                      : null,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// An empty "drop zone": sunken fill with a dashed rounded outline.
class DashedSlot extends StatelessWidget {
  const DashedSlot({super.key, required this.child, this.radius = Radii.lg});
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return CustomPaint(
      painter: _DashedBorderPainter(color: cs.outline.withValues(alpha: 0.45), radius: radius),
      child: Container(
        decoration: BoxDecoration(color: cs.surfaceContainerHighest.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(radius)),
        child: child,
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  _DashedBorderPainter({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)).deflate(0.7));
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 10) {
        canvas.drawPath(m.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) => old.color != color || old.radius != radius;
}
