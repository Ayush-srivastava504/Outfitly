import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/prefs/app_prefs.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/repositories.dart';
import '../../domain/services/recommendation_engine.dart';
import '../../domain/wardrobe_enums.dart';
import '../../shared/motion.dart';
import '../../shared/widgets.dart';
import '../recommendations/suggestions.dart';
import '../wardrobe/wardrobe_screen.dart';

const _twoPi = math.pi * 2;

/// Up to 8 diverse suggestions for the wheel, same inputs as the suggestion list.
final wheelSuggestionsProvider = FutureProvider<RecoResult>((ref) async {
  final items = await ref.watch(allItemsProvider.future);
  await ref.watch(wearLogsProvider.future);
  final prefs = ref.watch(appPrefsProvider);
  final occasion = ref.watch(suggestionOccasionProvider);
  final combos = await ref.read(calendarRepoProvider).recentCombos();
  final ctx = RecoContext(
    today: DateTime.now(),
    weather: prefs.lastWeather,
    occasion: occasion,
    preferredColors: prefs.preferredColors,
    preferredStyles: prefs.preferredStyles,
    recentCombos: combos,
  );
  return ref.read(recoEngineProvider).suggest(items.map((e) => e.toReco()).toList(), ctx, count: 8);
});

class WheelSegment {
  WheelSegment(this.s, this.start, this.sweep, this.tint);
  final Suggestion s;
  final double start, sweep; // radians, clockwise from 12 o'clock, in wheel coordinates
  final Color tint;
  double get center => start + sweep / 2;
}

List<WheelSegment> _layout(List<Suggestion> list, List<ClothingItem> all) {
  if (list.isEmpty) return const [];
  final lo = list.map((s) => s.score).reduce(math.min);
  final hi = list.map((s) => s.score).reduce(math.max);
  // Better outfits get slightly bigger slices (0.7–1.0 weight).
  final w = [for (final s in list) 0.7 + 0.3 * (hi == lo ? 1 : (s.score - lo) / (hi - lo))];
  final total = w.fold<double>(0, (a, b) => a + b);
  var at = 0.0;
  return [
    for (var i = 0; i < list.length; i++)
      () {
        final sweep = _twoPi * w[i] / total;
        final first = all.where((x) => x.id == list[i].items.first.id).firstOrNull;
        final seg = WheelSegment(list[i], at, sweep, first == null ? Colors.grey : _hex(first.colorHex));
        at += sweep;
        return seg;
      }(),
  ];
}

Color _hex(String h) => Color(int.tryParse('FF${h.replaceAll('#', '')}', radix: 16) ?? 0xFF888888);

double _norm(double a) => ((a % _twoPi) + _twoPi) % _twoPi;

// ───────────────────────────── The wheel ─────────────────────────────

class OutfitWheel extends StatefulWidget {
  const OutfitWheel({super.key, required this.segments, required this.items, required this.size, required this.onLanded, this.onSpinStart});
  final List<WheelSegment> segments;
  final List<ClothingItem> items;
  final double size;
  final void Function(Suggestion s, String method) onLanded;
  final VoidCallback? onSpinStart;

  @override
  State<OutfitWheel> createState() => OutfitWheelState();
}

class OutfitWheelState extends State<OutfitWheel> with TickerProviderStateMixin {
  late final _rot = AnimationController.unbounded(vsync: this)..addListener(_onTick);
  late final _wiggle = AnimationController(vsync: this, duration: const Duration(milliseconds: 160));
  late final _idle = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  late final _land = AnimationController(vsync: this, duration: Motion.medium);
  final _rand = math.Random();

  int? _lastIdx;
  Duration _lastTick = Duration.zero;
  int? _landed;
  bool _spinning = false;
  bool _touched = false;
  Offset? _prev;
  String _method = 'tap';

  bool get spinning => _spinning;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_touched && !reduceMotion(context) && !_idle.isAnimating) _idle.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(OutfitWheel oldWidget) {
    final old = oldWidget;
    super.didUpdateWidget(old);
    if (old.segments.length != widget.segments.length || (old.segments.isNotEmpty && widget.segments.isNotEmpty && old.segments.first.s.key != widget.segments.first.s.key)) {
      _landed = null;
      _land.value = 0;
    }
  }

  @override
  void dispose() {
    _rot.dispose();
    _wiggle.dispose();
    _idle.dispose();
    _land.dispose();
    super.dispose();
  }

  int _segmentAt(double wheelAngle) {
    final a = _norm(wheelAngle);
    for (var i = 0; i < widget.segments.length; i++) {
      final s = widget.segments[i];
      if (a >= s.start && a < s.start + s.sweep) return i;
    }
    return widget.segments.length - 1;
  }

  /// Segment under the pointer (12 o'clock) for the current rotation.
  int get _underPointer => _segmentAt(-_rot.value);

  void _onTick() {
    if (widget.segments.isEmpty) return;
    final idx = _underPointer;
    if (idx != _lastIdx) {
      _lastIdx = idx;
      final now = Duration(microseconds: DateTime.now().microsecondsSinceEpoch);
      if (now - _lastTick > const Duration(milliseconds: 35)) {
        _lastTick = now;
        Haptics.tap();
        _wiggle.forward(from: 0);
      }
    }
  }

  void _stopIdle() {
    if (_touched) return;
    _touched = true;
    _idle.stop();
    _idle.animateTo(0.5, duration: Motion.short);
  }

  /// Rotation that puts segment [i]'s centre under the pointer after at least [turns] turns in [dir].
  double _targetFor(int i, double turns, int dir) {
    final c = widget.segments[i].center;
    final cur = _rot.value;
    if (dir >= 0) {
      final base = cur + turns * _twoPi;
      return base + _norm(-c - base);
    }
    final base = cur - turns * _twoPi;
    return base - _norm(base + c);
  }

  int _weightedPick() {
    final total = widget.segments.fold<double>(0, (a, s) => a + s.sweep);
    var r = _rand.nextDouble() * total;
    for (var i = 0; i < widget.segments.length; i++) {
      r -= widget.segments[i].sweep;
      if (r <= 0) return i;
    }
    return widget.segments.length - 1;
  }

  /// Tap "Spin" / "Spin again" / "Pick for me".
  Future<void> spin({String method = 'tap', bool instant = false}) async {
    if (_spinning || widget.segments.isEmpty) return;
    _stopIdle();
    final i = _weightedPick();
    if (instant || reduceMotion(context)) {
      _rot.value = _targetFor(i, 0, 1);
      _finish(i, method);
      return;
    }
    await _animateTo(_targetFor(i, 3 + _rand.nextDouble() * 2, 1), method, const Duration(milliseconds: 3200));
  }

  Future<void> _animateTo(double target, String method, Duration duration) async {
    _spinning = true;
    _method = method;
    widget.onSpinStart?.call();
    Haptics.light();
    setState(() => _landed = null);
    _land.value = 0;
    final dir = (target - _rot.value).sign;
    // Decelerate a hair past the target, then spring back onto the slice centre.
    await _rot.animateTo(target + dir * 0.07, duration: duration, curve: Curves.easeOutCubic);
    if (!mounted) return;
    await _rot.animateTo(target, duration: const Duration(milliseconds: 260), curve: Curves.easeOutBack);
    if (!mounted) return;
    _finish(_underPointer, _method);
  }

  void _finish(int i, String method) {
    _spinning = false;
    Haptics.success();
    setState(() => _landed = i);
    _land.forward(from: 0);
    widget.onLanded(widget.segments[i].s, method);
  }

  Offset _center() => Offset(widget.size / 2, widget.size / 2);

  void _panStart(DragStartDetails d) {
    if (_spinning) return;
    _stopIdle();
    _rot.stop();
    _prev = d.localPosition - _center();
  }

  void _panUpdate(DragUpdateDetails d) {
    if (_spinning || _prev == null) return;
    final cur = d.localPosition - _center();
    var delta = cur.direction - _prev!.direction;
    if (delta > math.pi) delta -= _twoPi;
    if (delta < -math.pi) delta += _twoPi;
    _rot.value += delta;
    _prev = cur;
  }

  void _panEnd(DragEndDetails d) {
    if (_spinning || _prev == null || widget.segments.isEmpty) return;
    final r = _prev!;
    _prev = null;
    final v = d.velocity.pixelsPerSecond;
    final dist2 = math.max(r.distanceSquared, 400.0);
    final omega = (r.dx * v.dy - r.dy * v.dx) / dist2; // rad/s, + = clockwise
    if (omega.abs() < 2.0) {
      // A slow drag: settle on the nearest slice without "picking" it.
      final i = _underPointer;
      final c = widget.segments[i].center;
      final target = _rot.value + ((-c - _rot.value + math.pi) % _twoPi - math.pi);
      _rot.animateTo(target, duration: Motion.medium, curve: Motion.spring);
      return;
    }
    if (reduceMotion(context)) {
      _finish(_underPointer, 'flick');
      return;
    }
    // Faster flicks travel further; land on the slice the throw would naturally stop at.
    final travel = (omega.abs() * 0.9).clamp(_twoPi * 1.5, _twoPi * 7);
    final natural = _rot.value + omega.sign * travel;
    final i = _segmentAt(-natural);
    final target = _targetFor(i, travel / _twoPi - 1, omega.sign.toInt());
    final ms = (1400 + travel / _twoPi * 420).clamp(1800, 4600).toInt();
    _animateTo(target, 'flick', Duration(milliseconds: ms));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final size = widget.size;
    final R = size / 2;
    final byId = {for (final i in widget.items) i.id: i};
    final thumb = (size * 0.17).clamp(30.0, 64.0);

    final disc = AnimatedBuilder(
      animation: Listenable.merge([_rot, _idle, _land]),
      builder: (_, child) {
        final sway = _touched ? 0.0 : (_idle.value - 0.5) * 0.07;
        return Transform.rotate(angle: _rot.value + sway, child: child);
      },
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _land,
              builder: (_, _) => CustomPaint(
                painter: _WheelPainter(
                  segments: widget.segments,
                  surface: cs.surface,
                  sunken: cs.surfaceContainerHighest,
                  line: cs.outlineVariant,
                  accent: cs.primary,
                  landed: _landed,
                  landT: _land.value,
                ),
              ),
            ),
          ),
          for (final (i, seg) in widget.segments.indexed)
            Positioned(
              left: R + R * 0.6 * math.sin(seg.center) - thumb * 0.8,
              top: R - R * 0.6 * math.cos(seg.center) - thumb * 0.62,
              width: thumb * 1.6,
              height: thumb * 1.24,
              child: AnimatedBuilder(
                animation: _land,
                builder: (_, child) {
                  final on = _landed == i;
                  final scale = on ? 1 + 0.12 * Curves.easeOutBack.transform(_land.value) : 1.0;
                  final opacity = _landed == null || on ? 1.0 : 1 - 0.45 * _land.value;
                  return Opacity(opacity: opacity, child: Transform.scale(scale: scale, child: child));
                },
                child: Transform.rotate(angle: seg.center, child: _Collage([for (final r in seg.s.items) ?byId[r.id]], thumb: thumb)),
              ),
            ),
        ],
      ),
    );

    return Semantics(
      label: 'Outfit wheel with ${widget.segments.length} outfits',
      child: SizedBox(
        width: size,
        height: size + 18,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            Positioned(
              top: 18,
              width: size,
              height: size,
              child: GestureDetector(
                onPanStart: _panStart,
                onPanUpdate: _panUpdate,
                onPanEnd: _panEnd,
                child: RepaintBoundary(child: disc),
              ),
            ),
            // Hub: the big Spin button.
            Positioned(
              top: 18 + R - 38,
              child: Pressable(
                onTap: _spinning ? null : () => spin(),
                semanticLabel: 'Spin',
                scale: 0.9,
                child: Container(
                  width: 76,
                  height: 76,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: cs.primary,
                    shape: BoxShape.circle,
                    border: Border.all(color: cs.surface, width: 4),
                    boxShadow: [BoxShadow(color: cs.primary.withValues(alpha: 0.35), blurRadius: 16, offset: const Offset(0, 6))],
                  ),
                  child: Text('Spin', style: t.textTheme.titleLarge?.copyWith(color: cs.onPrimary, fontSize: 19)),
                ),
              ),
            ),
            // Pointer at 12 o'clock; it flicks each time a slice passes.
            Positioned(
              top: 0,
              child: AnimatedBuilder(
                animation: _wiggle,
                builder: (_, child) => Transform.rotate(
                  angle: math.sin(_wiggle.value * math.pi) * -0.35,
                  alignment: Alignment.topCenter,
                  child: child,
                ),
                child: CustomPaint(size: const Size(30, 40), painter: _PointerPainter(cs.primary, cs.surface)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Collage extends StatelessWidget {
  const _Collage(this.items, {required this.thumb});
  final List<ClothingItem> items;
  final double thumb;

  @override
  Widget build(BuildContext context) {
    final shown = items.take(3).toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    final w = thumb * 0.8, h = thumb;
    final step = shown.length == 1 ? 0.0 : (thumb * 1.6 - w) / (shown.length - 1);
    return Stack(
      children: [
        for (final (i, it) in shown.indexed)
          Positioned(
            left: step * i + (shown.length == 1 ? (thumb * 1.6 - w) / 2 : 0),
            top: (i.isOdd ? thumb * 0.18 : 0),
            width: w,
            height: h,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: Radii.smAll,
                border: Border.all(color: Theme.of(context).colorScheme.surface, width: 1.5),
                boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 4, offset: Offset(0, 2))],
              ),
              child: ItemImage(it, borderRadius: Radii.smAll),
            ),
          ),
      ],
    );
  }
}

class _WheelPainter extends CustomPainter {
  _WheelPainter({required this.segments, required this.surface, required this.sunken, required this.line, required this.accent, this.landed, this.landT = 0});
  final List<WheelSegment> segments;
  final Color surface, sunken, line, accent;
  final int? landed;
  final double landT;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(c + const Offset(0, 6), r, Paint()..color = const Color(0x1F000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12));
    canvas.drawCircle(c, r, Paint()..color = surface);
    for (final (i, s) in segments.indexed) {
      final base = Color.lerp(i.isEven ? surface : sunken, s.tint, 0.16)!;
      canvas.drawArc(rect.deflate(4), s.start - math.pi / 2, s.sweep, true, Paint()..color = base);
    }
    if (landed != null && landT > 0) {
      final s = segments[landed!];
      canvas.drawArc(
        rect.deflate(5),
        s.start - math.pi / 2,
        s.sweep,
        true,
        Paint()
          ..color = accent.withValues(alpha: 0.9 * landT)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeJoin = StrokeJoin.round,
      );
    }
    final divider = Paint()
      ..color = line
      ..strokeWidth = 1.2;
    for (final s in segments) {
      final a = s.start - math.pi / 2;
      canvas.drawLine(c + Offset(math.cos(a), math.sin(a)) * 44, c + Offset(math.cos(a), math.sin(a)) * (r - 4), divider);
    }
    canvas.drawCircle(c, r - 2, Paint()..color = line..style = PaintingStyle.stroke..strokeWidth = 3);
    // Little studs around the rim make the motion readable.
    final stud = Paint()..color = accent.withValues(alpha: 0.55);
    for (var k = 0; k < 24; k++) {
      final a = k * _twoPi / 24;
      canvas.drawCircle(c + Offset(math.cos(a), math.sin(a)) * (r - 9), 2, stud);
    }
  }

  @override
  bool shouldRepaint(_WheelPainter old) => old.landed != landed || old.landT != landT || old.segments != segments || old.surface != surface;
}

class _PointerPainter extends CustomPainter {
  _PointerPainter(this.color, this.edge);
  final Color color, edge;
  @override
  void paint(Canvas canvas, Size s) {
    final path = Path()
      ..moveTo(s.width / 2, s.height)
      ..cubicTo(s.width * 0.1, s.height * 0.45, 0, s.height * 0.3, 0, s.height * 0.3)
      ..arcToPoint(Offset(s.width, s.height * 0.3), radius: Radius.circular(s.width / 2))
      ..cubicTo(s.width, s.height * 0.3, s.width * 0.9, s.height * 0.45, s.width / 2, s.height)
      ..close();
    canvas.drawShadow(path, const Color(0x55000000), 3, false);
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawCircle(Offset(s.width / 2, s.height * 0.3), s.width * 0.16, Paint()..color = edge);
  }

  @override
  bool shouldRepaint(_PointerPainter old) => old.color != color;
}

// ───────────────────────────── Panel: wheel + result + reels ─────────────────────────────

/// The "What to wear" experience. Used on Home ([compact]) and full screen.
class WheelPanel extends ConsumerStatefulWidget {
  const WheelPanel({super.key, this.compact = false});
  final bool compact;
  @override
  ConsumerState<WheelPanel> createState() => _WheelPanelState();
}

class _WheelPanelState extends ConsumerState<WheelPanel> {
  final _wheelKey = GlobalKey<OutfitWheelState>();
  List<ClothingItem>? _pick; // current result, after locks and reel swaps
  List<String> _reasons = const [];
  bool _tweak = false;
  final _locked = <ClothingCategory, ClothingItem>{};

  void _landed(Suggestion s, String method, List<ClothingItem> all) {
    final byId = {for (final i in all) i.id: i};
    var items = [for (final r in s.items) ?byId[r.id]];
    // Locked pieces survive a re-spin.
    items = [for (final i in items) _locked[i.categoryEnum] ?? i];
    for (final l in _locked.values) {
      if (!items.any((i) => i.categoryEnum == l.categoryEnum)) items.add(l);
    }
    setState(() {
      _pick = items;
      _reasons = s.reasons;
    });
    ref.read(analyticsProvider).track(AEvent.wheelSpin, {'method': method});
    ref.read(appPrefsProvider.notifier).update((p) => p.copyWith(wheelHintSeen: true));
    SemanticsService.sendAnnouncement(View.of(context), 'Outfit: ${items.map((e) => e.name).join(', ')}', Directionality.of(context));
  }

  String _name(List<ClothingItem> items) =>
      '${items.first.colorName} ${items.first.categoryEnum.label.toLowerCase().replaceAll(RegExp(r's$'), '')} look';

  Future<String> _ensureOutfit() => ref.read(outfitRepoProvider).findOrCreateForItems(_pick!.map((e) => e.id).toList(), _name(_pick!));

  Future<void> _wear() async {
    final id = await _ensureOutfit();
    await ref.read(calendarRepoProvider).wearOn(DateTime.now(), id);
    ref.read(analyticsProvider)
      ..track(AEvent.wheelResultAction, {'action': 'wear'})
      ..track(AEvent.wearLogged);
    if (mounted) showSuccess(context, 'Logged for today');
  }

  Future<void> _save() async {
    final id = await _ensureOutfit();
    ref.read(analyticsProvider).track(AEvent.wheelResultAction, {'action': 'save'});
    if (mounted) showSnack(context, 'Saved to My outfits', actionLabel: 'View', onAction: () => context.push('/outfit/$id'));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final result = ref.watch(wheelSuggestionsProvider);
    final all = ref.watch(allItemsProvider).value ?? const <ClothingItem>[];
    final width = MediaQuery.sizeOf(context).width;
    final wheelSize = widget.compact ? math.min(300.0, width - 72) : math.min(420.0, width * 0.88);
    final hintSeen = ref.watch(appPrefsProvider.select((p) => p.wheelHintSeen));
    // A piece in the shown result (or a lock) was deleted: clear the stale result.
    ref.listen(allItemsProvider, (_, next) {
      final ids = next.value?.map((e) => e.id).toSet();
      if (ids == null) return;
      final stalePick = _pick?.any((i) => !ids.contains(i.id)) ?? false;
      final staleLock = _locked.values.any((i) => !ids.contains(i.id));
      if (!stalePick && !staleLock) return;
      setState(() {
        _locked.removeWhere((_, i) => !ids.contains(i.id));
        if (stalePick) {
          _pick = null;
          _reasons = const [];
          _tweak = false;
        }
      });
    });

    return result.when(
      loading: () => Padding(
        padding: Space.gutter,
        child: Center(child: Skeleton(width: wheelSize, height: wheelSize, circle: true)),
      ),
      error: (e, _) => InlineError(e, onRetry: () => ref.invalidate(wheelSuggestionsProvider)),
      data: (r) {
        final list = switch (r) {
          Suggestions(:final list) => list,
          InsufficientWardrobe() => const <Suggestion>[],
        };
        if (list.isEmpty) {
          final missing = r is InsufficientWardrobe ? r.missing : const ['a few more pieces for this weather and occasion'];
          return _LockedWheel(size: wheelSize, missing: missing, items: all);
        }
        // One outfit is enough to play: repeat outfits so the wheel always has at least 6 slices.
        final few = list.length < 3;
        final segs = _layout([for (var i = 0; i < math.max(6, list.length); i++) list[i % list.length]], all);
        return Column(
          children: [
            Center(
              child: OutfitWheel(
                key: _wheelKey,
                segments: segs,
                items: all,
                size: wheelSize,
                onLanded: (s, m) => _landed(s, m, all),
                onSpinStart: () => setState(() => _tweak = false),
              ),
            ),
            const SizedBox(height: Space.sm),
            AnimatedSwitcher(
              duration: Motion.short,
              child: _pick == null
                  ? Column(
                      key: const ValueKey('hint'),
                      children: [
                        Text(hintSeen ? 'Flick the wheel or tap Spin' : 'New: flick the wheel to spin it, or tap Spin', style: t.textTheme.bodySmall),
                        if (few)
                          Padding(
                            padding: const EdgeInsets.only(top: Space.xxs),
                            child: Text('Add more clothes for more outfit ideas', style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                          ),
                        TextButton(onPressed: () => _wheelKey.currentState?.spin(method: 'pick', instant: true), child: const Text('Pick for me')),
                      ],
                    )
                  : const SizedBox(key: ValueKey('none'), height: Space.xs),
            ),
            AnimatedSize(
              duration: Motion.medium,
              curve: Motion.standard,
              alignment: Alignment.topCenter,
              child: _pick == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: Space.gutter,
                      child: Reveal(
                        key: ValueKey(_pick!.map((e) => e.id).join()),
                        child: _ResultCard(
                          items: _pick!,
                          reasons: _reasons,
                          tweak: _tweak,
                          onWear: _wear,
                          onSpinAgain: () => _wheelKey.currentState?.spin(method: 'again'),
                          onTweak: () {
                            Haptics.tap();
                            setState(() => _tweak = !_tweak);
                            if (_tweak) ref.read(analyticsProvider).track(AEvent.wheelResultAction, {'action': 'tweak'});
                          },
                          onSave: _save,
                          onTryOn: () {
                            ref.read(analyticsProvider).track(AEvent.wheelResultAction, {'action': 'try_on'});
                            context.push('/try-on', extra: _pick!.map((e) => e.id).toList());
                          },
                        ),
                      ),
                    ),
            ),
            AnimatedSize(
              duration: Motion.medium,
              curve: Motion.standard,
              alignment: Alignment.topCenter,
              child: (_pick != null && _tweak)
                  ? _SlotReels(
                      pick: _pick!,
                      all: all,
                      locked: _locked,
                      // A hand-picked swap: the engine's reasons described the old pieces.
                      onChanged: (items) => setState(() {
                        _pick = items;
                        _reasons = const ['Your own mix'];
                      }),
                      onLock: (it) => setState(() {
                        if (_locked[it.categoryEnum]?.id == it.id) {
                          _locked.remove(it.categoryEnum);
                        } else {
                          _locked[it.categoryEnum] = it;
                        }
                      }),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        );
      },
    );
  }
}

class _LockedWheel extends ConsumerWidget {
  const _LockedWheel({required this.size, required this.missing, required this.items});
  final double size;
  final List<String> missing;
  final List<ClothingItem> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    return Padding(
      padding: Space.gutter,
      child: Column(
        children: [
          Container(
            width: size * 0.6,
            height: size * 0.6,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: cs.outlineVariant, width: 3), color: cs.surfaceContainerHighest.withValues(alpha: 0.5)),
            child: Icon(Icons.lock_outline_rounded, size: 40, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: Space.md),
          Text('Unlock the outfit wheel', style: t.textTheme.titleLarge),
          const SizedBox(height: Space.xxs),
          Text('Add ${missing.join(', ')} to spin the wheel.', textAlign: TextAlign.center, style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.xs,
            runSpacing: Space.xs,
            alignment: WrapAlignment.center,
            children: [
              for (final (label, cats) in const [
                ('Top', [ClothingCategory.tops, ClothingCategory.dresses]),
                ('Bottom', [ClothingCategory.bottoms, ClothingCategory.dresses]),
                ('Shoes (optional)', [ClothingCategory.shoes]),
              ])
                () {
                  final has = items.any((i) => cats.contains(i.categoryEnum));
                  return Chip(
                    avatar: Icon(has ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 18, color: has ? cs.primary : cs.onSurfaceVariant),
                    label: Text(label),
                    visualDensity: VisualDensity.compact,
                  );
                }(),
            ],
          ),
          const SizedBox(height: Space.sm),
          Text('Tip: in Myntra, Ajio or Amazon tap Share, then Outfitly, to add a piece in one tap.',
              textAlign: TextAlign.center, style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.xs,
            alignment: WrapAlignment.center,
            children: [
              FilledButton.icon(onPressed: () => startAddItems(context, ref), icon: const Icon(Icons.add_a_photo_outlined), label: const Text('Add item')),
              OutlinedButton.icon(onPressed: () => context.push('/wardrobe/import'), icon: const Icon(Icons.storefront_outlined), label: const Text('Import from store')),
            ],
          ),
        ],
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({
    required this.items,
    required this.reasons,
    required this.tweak,
    required this.onWear,
    required this.onSpinAgain,
    required this.onTweak,
    required this.onSave,
    required this.onTryOn,
  });
  final List<ClothingItem> items;
  final List<String> reasons;
  final bool tweak;
  final Future<void> Function() onWear;
  final VoidCallback onSpinAgain, onTweak, onTryOn;
  final Future<void> Function() onSave;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Your outfit', style: t.textTheme.labelMedium?.copyWith(color: cs.primary, letterSpacing: 1.2)),
            const SizedBox(height: Space.xs),
            SizedBox(
              height: 120,
              child: Row(
                children: [
                  for (final i in items.take(4))
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Pressable(
                          onTap: () => context.push('/wardrobe/item/${i.id}'),
                          semanticLabel: i.name,
                          child: ItemImage(i, borderRadius: Radii.smAll),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: Space.sm),
            Text(items.map((e) => e.name).join(' · '), style: t.textTheme.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (reasons.isNotEmpty) ...[
              const SizedBox(height: Space.xxs),
              Text(reasons.join(' · '), style: t.textTheme.bodySmall),
            ],
            const SizedBox(height: Space.md),
            AsyncButton(label: 'Wear this', icon: Icons.check_rounded, onPressed: onWear, expand: true),
            const SizedBox(height: Space.xs),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(onPressed: onSpinAgain, icon: const Icon(Icons.refresh_rounded, size: 18), label: const Text('Spin again')),
                ),
                const SizedBox(width: Space.xs),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onTweak,
                    icon: Icon(tweak ? Icons.expand_less_rounded : Icons.tune_rounded, size: 18),
                    label: Text(tweak ? 'Done' : 'Tweak'),
                  ),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                TextButton.icon(onPressed: () => onSave(), icon: const Icon(Icons.bookmark_add_outlined, size: 18), label: const Text('Save')),
                TextButton.icon(onPressed: onTryOn, icon: const Icon(Icons.accessibility_new_rounded, size: 18), label: const Text('Try on')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One swipeable reel per slot. Candidates are ranked by how well they go with the other pieces.
class _SlotReels extends ConsumerWidget {
  const _SlotReels({required this.pick, required this.all, required this.locked, required this.onChanged, required this.onLock});
  final List<ClothingItem> pick;
  final List<ClothingItem> all;
  final Map<ClothingCategory, ClothingItem> locked;
  final ValueChanged<List<ClothingItem>> onChanged;
  final ValueChanged<ClothingItem> onLock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.read(recoEngineProvider);
    final prefs = ref.read(appPrefsProvider);
    final ctx = RecoContext(today: DateTime.now(), weather: prefs.lastWeather, preferredColors: prefs.preferredColors, preferredStyles: prefs.preferredStyles);
    return Padding(
      padding: const EdgeInsets.only(top: Space.sm),
      child: Column(
        children: [
          for (final (slot, current) in pick.indexed)
            Reveal(
              index: slot,
              child: _Reel(
                key: ValueKey('reel-${current.categoryEnum.name}'),
                current: current,
                candidates: () {
                  final others = [for (final p in pick) if (p.id != current.id) p.toReco()];
                  final same = all.where((i) => i.categoryEnum == current.categoryEnum && i.id != current.id).toList();
                  double score(ClothingItem c) => engine.scoreItems([...others, c.toReco()], ctx).$1;
                  same.sort((a, b) => score(b).compareTo(score(a)));
                  return [current, ...same.take(14)];
                }(),
                isLocked: locked[current.categoryEnum]?.id == current.id,
                onLock: () => onLock(current),
                onSelect: (c) {
                  ref.read(analyticsProvider).track(AEvent.reelSwap, {'slot': c.categoryEnum.name});
                  onChanged([for (final p in pick) p.categoryEnum == c.categoryEnum ? c : p]);
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _Reel extends StatefulWidget {
  const _Reel({super.key, required this.current, required this.candidates, required this.isLocked, required this.onLock, required this.onSelect});
  final ClothingItem current;
  final List<ClothingItem> candidates;
  final bool isLocked;
  final VoidCallback onLock;
  final ValueChanged<ClothingItem> onSelect;

  @override
  State<_Reel> createState() => _ReelState();
}

class _ReelState extends State<_Reel> {
  late final List<ClothingItem> _items = widget.candidates; // frozen while the reel is open so it doesn't jump
  late final _pc = PageController(viewportFraction: 0.36, initialPage: math.max(0, _items.indexWhere((i) => i.id == widget.current.id)));

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.sm, 0),
            child: Row(
              children: [
                Text(widget.current.categoryEnum.label, style: t.textTheme.titleSmall),
                const SizedBox(width: Space.xs),
                Text(_items.length > 1 ? 'swipe to change' : 'only one in your wardrobe', style: t.textTheme.bodySmall),
                const Spacer(),
                IconButton(
                  tooltip: widget.isLocked ? 'Unlock ${widget.current.categoryEnum.label}' : 'Keep this ${widget.current.categoryEnum.label.toLowerCase()} when re-spinning',
                  isSelected: widget.isLocked,
                  icon: const Icon(Icons.lock_open_rounded),
                  selectedIcon: Icon(Icons.lock_rounded, color: cs.primary),
                  onPressed: () {
                    Haptics.tap();
                    widget.onLock();
                  },
                ),
              ],
            ),
          ),
          SizedBox(
            height: 128,
            child: PageView.builder(
              controller: _pc,
              itemCount: _items.length,
              onPageChanged: (i) {
                Haptics.tap();
                widget.onSelect(_items[i]);
              },
              itemBuilder: (_, i) => AnimatedBuilder(
                animation: _pc,
                builder: (_, child) {
                  final page = _pc.hasClients && _pc.position.haveDimensions ? (_pc.page ?? 0) : _pc.initialPage.toDouble();
                  final d = (page - i).abs().clamp(0.0, 1.0);
                  return Transform.scale(scale: 1 - 0.18 * d, child: Opacity(opacity: 1 - 0.4 * d, child: child));
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Pressable(
                    onTap: () => _pc.animateToPage(i, duration: Motion.medium, curve: Motion.standard),
                    semanticLabel: _items[i].name,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: Radii.mdAll,
                        border: Border.all(color: widget.isLocked && _items[i].id == widget.current.id ? cs.primary : Colors.transparent, width: 2),
                      ),
                      child: AspectRatio(aspectRatio: 4 / 5, child: ItemImage(_items[i], borderRadius: Radii.mdAll)),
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

// ───────────────────────────── Full screen ─────────────────────────────

class OutfitWheelScreen extends StatelessWidget {
  const OutfitWheelScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('What to wear?')),
    body: ListView(
      padding: const EdgeInsets.only(bottom: Space.xxl),
      children: const [SuggestionControls(), SizedBox(height: Space.md), WheelPanel()],
    ),
  );
}
