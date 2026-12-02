import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/prefs/app_prefs.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/repositories.dart';
import '../../domain/services/recommendation_engine.dart';
import '../../shared/motion.dart';
import '../../shared/widgets.dart';
import '../recommendations/suggestions.dart';
import '../wardrobe/wardrobe_screen.dart';
import '../wheel/outfit_wheel.dart';

final todayEntriesProvider = StreamProvider<List<CalendarItem>>((ref) {
  final today = dayOnly(DateTime.now());
  return ref.watch(calendarRepoProvider).watchRange(today, today.add(const Duration(days: 1)));
});

String _greeting(DateTime now) {
  final h = now.hour;
  if (h < 5) return 'Up late?';
  if (h < 12) return 'Good morning';
  if (h < 17) return 'Good afternoon';
  return 'Good evening';
}

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final items = ref.watch(allItemsProvider);
    final outfits = ref.watch(outfitsProvider);
    final today = ref.watch(todayEntriesProvider);
    final recent = ref.watch(recentlyViewedProvider);
    final showBackupNudge = ref.watch(appPrefsProvider.select((p) => !p.backupNudgeDismissed));
    final itemList = items.value ?? const <ClothingItem>[];
    final now = DateTime.now();
    var i = 0; // stagger index

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            Haptics.light();
            ref.invalidate(suggestionsProvider);
          },
          child: ListView(
            padding: const EdgeInsets.only(bottom: Space.xxl),
            children: [
              Reveal(
                index: i++,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        DateFormat('EEEE, d MMMM').format(now).toUpperCase(),
                        style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.primary, letterSpacing: 1.6),
                      ),
                      const SizedBox(height: Space.xxs),
                      Text(_greeting(now), style: t.textTheme.displaySmall),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Space.lg),
              Reveal(
                index: i++,
                child: Padding(
                  padding: Space.gutter,
                  child: _SummaryPanel(
                    items: itemList.length,
                    outfits: outfits.value?.length ?? 0,
                    favourites: itemList.where((x) => x.isFavorite).length,
                  ),
                ),
              ),
              const SizedBox(height: Space.md),
              Reveal(index: i++, child: const _QuickActions()),
              if (itemList.length >= 20 && showBackupNudge)
                Reveal(
                  index: i++,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, 0),
                    child: _Nudge(
                      icon: Icons.shield_outlined,
                      title: 'Back up your wardrobe',
                      message: 'Your data lives only on this phone. Export a backup so you never lose it.',
                      onTap: () => context.push('/profile/backup'),
                      onDismiss: () => ref.read(appPrefsProvider.notifier).update((p) => p.copyWith(backupNudgeDismissed: true)),
                    ),
                  ),
                ),
              ...today.maybeWhen(
                data: (entries) => entries.isEmpty
                    ? const <Widget>[]
                    : [
                        const SectionHeader("Today's outfit"),
                        for (final e in entries)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.sm),
                            child: _TodayCard(entry: e),
                          ),
                      ],
                orElse: () => const <Widget>[],
              ),
              // An empty wardrobe gets one clear first step instead of suggestion controls with nothing to suggest.
              if (itemList.isNotEmpty || items.isLoading) ...[
                SectionHeader(
                  'What to wear',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(onPressed: () => context.push('/home/suggestions'), child: const Text('More ideas')),
                      IconButton(
                        tooltip: 'Open the wheel full screen',
                        icon: const Icon(Icons.open_in_full_rounded, size: 20),
                        onPressed: () => context.push('/home/wheel'),
                      ),
                    ],
                  ),
                ),
                const SuggestionControls(),
                const SizedBox(height: Space.md),
                const WheelPanel(compact: true),
              ],
              if (itemList.isNotEmpty) ...[
                SectionHeader(
                  'Recently added',
                  trailing: TextButton(onPressed: () => context.go('/wardrobe'), child: const Text('See all')),
                ),
                _ItemStrip(itemList.take(10).toList(), heroPrefix: 'strip'),
              ],
              ...recent.maybeWhen(
                data: (list) => list.isEmpty
                    ? const <Widget>[]
                    : [const SectionHeader('Recently viewed'), _ItemStrip(list, heroPrefix: 'recent')],
                orElse: () => const <Widget>[],
              ),
              if (itemList.isEmpty && !items.isLoading)
                Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: _FirstItemPrompt(onAdd: () => startAddItems(context, ref)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One tinted panel with three counters instead of three separate cards.
class _SummaryPanel extends StatelessWidget {
  const _SummaryPanel({required this.items, required this.outfits, required this.favourites});
  final int items, outfits, favourites;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    Widget stat(int v, String label, VoidCallback onTap) => Expanded(
      child: Pressable(
        onTap: onTap,
        semanticLabel: '$v $label',
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.md),
          child: Column(
            children: [
              AnimatedCount(v, style: t.textTheme.headlineLarge?.copyWith(color: cs.onPrimaryContainer)),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.textTheme.labelMedium?.copyWith(color: cs.onPrimaryContainer.withValues(alpha: 0.75)),
              ),
            ],
          ),
        ),
      ),
    );
    Widget divider() => Container(width: 1, height: 36, color: cs.onPrimaryContainer.withValues(alpha: 0.12));
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: Radii.xlAll,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [cs.primaryContainer, Color.lerp(cs.primaryContainer, cs.tertiaryContainer, 0.55)!],
        ),
      ),
      child: Row(
        children: [
          stat(items, 'Items', () => context.go('/wardrobe')),
          divider(),
          stat(outfits, 'Outfits', () => context.go('/create')),
          divider(),
          stat(favourites, 'Favourites', () => context.push('/profile/analytics')),
        ],
      ),
    );
  }
}

class _QuickActions extends ConsumerWidget {
  const _QuickActions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = <(IconData, String, VoidCallback)>[
      (Icons.add_a_photo_outlined, 'Add item', () => startAddItems(context, ref)),
      (Icons.accessibility_new_rounded, 'Try on', () => context.push('/try-on')),
      (Icons.calendar_month_outlined, 'Plan', () => context.push('/calendar')),
      (Icons.insights_outlined, 'Insights', () => context.push('/profile/analytics')),
    ];
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    return SizedBox(
      height: 72 + 22 * scale,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: Space.gutter,
        itemCount: actions.length,
        separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
        itemBuilder: (_, i) {
          final (icon, label, onTap) = actions[i];
          return _ActionChip(icon: icon, label: label, onTap: onTap);
        },
      ),
    );
  }
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: SizedBox(
        width: 76,
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: t.colorScheme.surface,
                borderRadius: Radii.lgAll,
                border: Border.all(color: t.colorScheme.outlineVariant.withValues(alpha: 0.5)),
              ),
              child: Icon(icon, color: t.colorScheme.primary),
            ),
            const SizedBox(height: Space.xs),
            Text(label, style: t.textTheme.labelMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
}

class _Nudge extends StatelessWidget {
  const _Nudge({required this.icon, required this.title, required this.message, required this.onTap, required this.onDismiss});
  final IconData icon;
  final String title, message;
  final VoidCallback onTap, onDismiss;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Material(
      color: t.colorScheme.secondaryContainer.withValues(alpha: 0.7),
      borderRadius: Radii.lgAll,
      child: InkWell(
        borderRadius: Radii.lgAll,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.md, Space.md, Space.xxs, Space.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: t.colorScheme.onSecondaryContainer),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(message, style: t.textTheme.bodySmall),
                  ],
                ),
              ),
              IconButton(tooltip: 'Dismiss', icon: const Icon(Icons.close_rounded, size: 20), onPressed: onDismiss),
            ],
          ),
        ),
      ),
    );
  }
}

class _TodayCard extends ConsumerWidget {
  const _TodayCard({required this.entry});
  final CalendarItem entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final worn = entry.entry.worn;
    return Pressable(
      onTap: () => context.push('/outfit/${entry.outfit.outfit.id}'),
      scale: 0.98,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(Space.sm),
          child: Row(
            children: [
              SizedBox(
                width: 64,
                height: 64,
                child: ClipRRect(borderRadius: Radii.mdAll, child: OutfitCollage(entry.outfit.items)),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(entry.outfit.outfit.name, style: t.textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(worn ? 'Worn today' : 'Planned for today', style: t.textTheme.bodySmall),
                  ],
                ),
              ),
              AnimatedSwitcher(
                duration: Motion.medium,
                transitionBuilder: (c, a) => ScaleTransition(scale: CurvedAnimation(parent: a, curve: Motion.spring), child: c),
                child: worn
                    ? Padding(
                        key: const ValueKey('worn'),
                        padding: const EdgeInsets.all(Space.sm),
                        child: Icon(Icons.check_circle_rounded, color: t.colorScheme.primary, size: 28),
                      )
                    : FilledButton.tonal(
                        key: const ValueKey('mark'),
                        onPressed: () async {
                          await ref.read(calendarRepoProvider).setWorn(entry.entry, true);
                          if (context.mounted) showSuccess(context, 'Logged as worn');
                        },
                        style: FilledButton.styleFrom(minimumSize: const Size(48, 40)),
                        child: const Text('Mark worn'),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SuggestionCarousel extends ConsumerStatefulWidget {
  const _SuggestionCarousel();

  @override
  ConsumerState<_SuggestionCarousel> createState() => _SuggestionCarouselState();
}

class _SuggestionCarouselState extends ConsumerState<_SuggestionCarousel> {
  PageController? _pc;
  double? _fraction;
  int _page = 0;

  @override
  void dispose() {
    _pc?.dispose();
    super.dispose();
  }

  /// Created once per viewport fraction (it used to be rebuilt on every frame of build).
  PageController _controller(double fraction) {
    if (_pc == null || _fraction != fraction) {
      _pc?.dispose();
      _fraction = fraction;
      _pc = PageController(viewportFraction: fraction, initialPage: _page);
    }
    return _pc!;
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = ref.watch(suggestionsProvider);
    // Room for photos + text; grows with the user's font size.
    final height = 230 + 110 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return AnimatedSwitcher(
      duration: Motion.medium,
      child: suggestions.when(
        loading: () => SizedBox(
          key: const ValueKey('loading'),
          height: height,
          child: const Padding(padding: Space.gutter, child: Skeleton(radius: Radii.xl)),
        ),
        error: (e, _) => InlineError(e, key: const ValueKey('error'), onRetry: () => ref.invalidate(suggestionsProvider)),
        data: (r) => switch (r) {
          InsufficientWardrobe(:final missing) => InsufficientCard(missing),
          Suggestions(:final list) when list.isEmpty => const InsufficientCard(['more clothes for this season and occasion']),
          Suggestions(:final list) => _carousel(list.take(3).toList(), height),
        },
      ),
    );
  }

  Widget _carousel(List<Suggestion> list, double height) {
    final wide = MediaQuery.sizeOf(context).width > 600;
    final pc = _controller(wide ? 0.48 : 0.88);
    final cs = Theme.of(context).colorScheme;
    final page = _page.clamp(0, list.length - 1);
    return Column(
      key: const ValueKey('data'),
      children: [
        SizedBox(
          height: height,
          child: PageView.builder(
            controller: pc,
            padEnds: false,
            itemCount: list.length,
            onPageChanged: (p) {
              Haptics.tap();
              setState(() => _page = p);
            },
            itemBuilder: (_, i) => Padding(
              padding: EdgeInsets.only(left: i == 0 ? Space.lg : 6, right: 6),
              child: Reveal(index: i, axis: Axis.horizontal, offset: 28, child: SuggestionCard(list[i], compact: true)),
            ),
          ),
        ),
        if (list.length > 1 && !wide)
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < list.length; i++)
                  AnimatedContainer(
                    duration: Motion.medium,
                    curve: Motion.standard,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == page ? 18 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: i == page ? cs.primary : cs.outlineVariant,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _FirstItemPrompt extends StatelessWidget {
  const _FirstItemPrompt({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(Space.xl),
      decoration: BoxDecoration(
        borderRadius: Radii.xlAll,
        border: Border.all(color: t.colorScheme.outlineVariant, width: 1.2),
      ),
      child: Column(
        children: [
          Floating(child: Icon(Icons.checkroom_rounded, size: 44, color: t.colorScheme.primary)),
          const SizedBox(height: Space.md),
          Text('Start your wardrobe', style: t.textTheme.headlineSmall, textAlign: TextAlign.center),
          const SizedBox(height: Space.xs),
          Text(
            'Snap a few favourite pieces. Outfit ideas appear once you have a top, a bottom and shoes.',
            style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant, height: 1.45),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Space.lg),
          FilledButton.icon(onPressed: onAdd, icon: const Icon(Icons.add_a_photo_outlined), label: const Text('Add your first item')),
        ],
      ),
    );
  }
}

class _ItemStrip extends StatelessWidget {
  const _ItemStrip(this.items, {required this.heroPrefix});
  final List<ClothingItem> items;
  final String heroPrefix;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 176,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: Space.gutter,
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
      itemBuilder: (_, i) => SizedBox(
        width: 124,
        child: Reveal(
          index: i,
          axis: Axis.horizontal,
          child: ItemCard(
            item: items[i],
            heroPrefix: heroPrefix,
            onTap: () => context.push('/wardrobe/item/${items[i].id}?h=$heroPrefix'),
          ),
        ),
      ),
    ),
  );
}
