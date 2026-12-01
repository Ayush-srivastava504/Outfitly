import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/prefs/app_prefs.dart';
import '../community/community_providers.dart';
import '../../domain/wardrobe_enums.dart';
import '../../core/theme/tokens.dart';
import '../../shared/motion.dart';
import '../../shared/widgets.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});
  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _page = PageController();
  int _index = 0;
  final _styles = <ClothingStyle>{};
  final _colors = <String>{};
  final _categories = <ClothingCategory>{...ClothingCategory.values};
  Units _units = Units.metric;
  bool _consent = false;

  /// Icons for the three floating tiles in each page's illustration.
  static const _art = [
    [Icons.dry_cleaning_outlined, Icons.checkroom_rounded, Icons.ice_skating_outlined],
    [Icons.wb_sunny_outlined, Icons.auto_awesome, Icons.palette_outlined],
    [Icons.event_available_outlined, Icons.calendar_month_rounded, Icons.insights_outlined],
  ];

  static const _intro = [
    (
      Icons.checkroom,
      'Your wardrobe, in your pocket',
      'Photograph your clothes once and see everything you own at a glance — organised, searchable and private.',
    ),
    (
      Icons.auto_awesome,
      'Outfits that make sense',
      'Combine pieces into looks, and get daily suggestions that consider weather, occasion, colour harmony and what you wore recently.',
    ),
    (
      Icons.calendar_month,
      'Plan and track',
      'Schedule outfits on a calendar and discover what you really wear. Your photos stay on your device.',
    ),
  ];

  Future<void> _finish({bool skipped = false}) async {
    await ref
        .read(appPrefsProvider.notifier)
        .update(
          (p) => p.copyWith(
            onboardingDone: true,
            preferredStyles: skipped ? p.preferredStyles : _styles,
            preferredColors: skipped ? p.preferredColors : _colors,
            preferredCategories: skipped ? p.preferredCategories : _categories,
            units: skipped ? p.units : _units,
          ),
        );
    if (!skipped && _consent) await setAnalyticsConsent(ref, true);
    if (mounted) context.go('/home');
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final last = _index == _intro.length;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => _finish(skipped: true), child: const Text('Skip')),
            ),
            Expanded(
              child: PageView(
                controller: _page,
                onPageChanged: (i) {
                  Haptics.tap();
                  setState(() => _index = i);
                },
                children: [
                  for (final (pageIndex, (_, title, body)) in _intro.indexed)
                    LayoutBuilder(
                      builder: (context, c) {
                        final art = (c.maxHeight * 0.38).clamp(72.0, 180.0);
                        return SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minHeight: c.maxHeight),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 520),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _ParallaxArt(controller: _page, page: pageIndex, size: art, icons: _art[pageIndex]),
                                    SizedBox(height: art < 120 ? Space.md : Space.xxl),
                                    Text(title, style: t.textTheme.headlineLarge, textAlign: TextAlign.center),
                                    const SizedBox(height: Space.md),
                                    Text(
                                      body,
                                      style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onSurfaceVariant, height: 1.5),
                                      textAlign: TextAlign.center,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  _preferences(t),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Row(
                children: [
                  for (var i = 0; i <= _intro.length; i++)
                    AnimatedContainer(
                      duration: Motion.medium,
                      curve: Motion.standard,
                      margin: const EdgeInsets.only(right: 6),
                      width: i == _index ? 22 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i == _index ? t.colorScheme.primary : t.colorScheme.outlineVariant,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  const SizedBox(width: 16),
                  const Spacer(),
                  // Flexible + scale-down keeps the button inside the row even with very large system fonts.
                  Flexible(
                    flex: 6,
                    child: FilledButton(
                      onPressed: last ? _finish : () => _page.nextPage(duration: Motion.long, curve: Motion.standard),
                      child: AnimatedSwitcher(
                        duration: Motion.short,
                        child: FittedBox(key: ValueKey(last), fit: BoxFit.scaleDown, child: Text(last ? 'Get started' : 'Next', maxLines: 1)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _preferences(ThemeData t) => ListView(
    padding: const EdgeInsets.symmetric(horizontal: 24),
    children: [
      Text('Make it yours', style: t.textTheme.headlineMedium),
      const SizedBox(height: 6),
      Text(
        'Optional — this helps suggestions fit your taste. You can change it later.',
        style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
      ),
      const SizedBox(height: 24),
      Text('Styles you like', style: t.textTheme.titleMedium),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final s in ClothingStyle.values)
            FilterChip(label: Text(s.label), selected: _styles.contains(s), onSelected: (v) => setState(() => v ? _styles.add(s) : _styles.remove(s))),
        ],
      ),
      const SizedBox(height: 20),
      Text('Favourite colours', style: t.textTheme.titleMedium),
      const SizedBox(height: 10),
      ColorPickerChips(
        selected: null,
        multi: true,
        selectedSet: _colors,
        onSelected: (c) => setState(() => _colors.contains(c.name) ? _colors.remove(c.name) : _colors.add(c.name)),
      ),
      const SizedBox(height: 20),
      Text('Categories you wear', style: t.textTheme.titleMedium),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final c in ClothingCategory.values)
            FilterChip(
              label: Text(c.label),
              selected: _categories.contains(c),
              onSelected: (v) => setState(() => v ? _categories.add(c) : _categories.remove(c)),
            ),
        ],
      ),
      const SizedBox(height: 20),
      Text('Measurement units', style: t.textTheme.titleMedium),
      const SizedBox(height: 8),
      SegmentedButton<Units>(
        segments: const [
          ButtonSegment(value: Units.metric, label: Text('Metric (cm)')),
          ButtonSegment(value: Units.imperial, label: Text('Imperial (in)')),
        ],
        selected: {_units},
        onSelectionChanged: (s) => setState(() => _units = s.first),
      ),
      if (ref.watch(communityApiProvider).isConfigured) ...[
        const SizedBox(height: 20),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _consent,
          onChanged: (v) {
            Haptics.tap();
            setState(() => _consent = v);
          },
          title: const Text('Help improve Outfitly'),
          subtitle: const Text('Share anonymous usage, like which features are used. Never photos, names or links. You can change this in Settings.'),
        ),
      ],
      const SizedBox(height: 24),
    ],
  );
}

/// Three tilted tiles over a soft disc. Tiles drift at different speeds as the page is swiped.
class _ParallaxArt extends StatelessWidget {
  const _ParallaxArt({required this.controller, required this.page, required this.size, required this.icons});
  final PageController controller;
  final int page;
  final double size;
  final List<IconData> icons;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tile = size * 0.42;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final current = controller.hasClients && controller.position.haveDimensions ? controller.page ?? page.toDouble() : page.toDouble();
        final d = (current - page).clamp(-1.0, 1.0);
        Widget card(int i, Alignment at, double angle, double depth, {bool hero = false}) => Align(
          alignment: at,
          child: Transform.translate(
            offset: Offset(-d * size * depth, 0),
            child: Transform.rotate(
              angle: angle + d * 0.15,
              child: Container(
                width: hero ? tile * 1.25 : tile,
                height: hero ? tile * 1.25 : tile,
                decoration: BoxDecoration(
                  color: hero ? cs.primary : cs.surface,
                  borderRadius: BorderRadius.circular(tile * 0.28),
                  border: hero ? null : Border.all(color: cs.outlineVariant.withValues(alpha: 0.6)),
                  boxShadow: [BoxShadow(color: cs.primary.withValues(alpha: 0.16), blurRadius: 24, offset: const Offset(0, 10))],
                ),
                child: Icon(icons[i], size: tile * (hero ? 0.5 : 0.44), color: hero ? cs.onPrimary : cs.primary),
              ),
            ),
          ),
        );
        return SizedBox(
          width: size * 1.5,
          height: size,
          child: Stack(
            children: [
              Center(
                child: Transform.scale(
                  scale: 1 - d.abs() * 0.15,
                  child: Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(colors: [cs.primary.withValues(alpha: 0.18), cs.primary.withValues(alpha: 0.02)]),
                    ),
                  ),
                ),
              ),
              card(0, const Alignment(-0.95, 0.55), -0.18, 0.55),
              card(2, const Alignment(0.95, -0.55), 0.16, 0.75),
              card(1, Alignment.center, -0.05, 0.3, hero: true),
            ],
          ),
        );
      },
    );
  }
}
