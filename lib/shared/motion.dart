import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../core/theme/tokens.dart';

/// True when the user asked the OS to reduce motion; animations collapse to instant.
bool reduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Haptic vocabulary. Keep it small so feedback stays meaningful.
abstract final class Haptics {
  static void tap() => HapticFeedback.selectionClick();
  static void light() => HapticFeedback.lightImpact();
  static void success() => HapticFeedback.mediumImpact();
  static void heavy() => HapticFeedback.heavyImpact();
  static void warning() => HapticFeedback.vibrate();
}

// ───────────────────────── Pressable ─────────────────────────

/// Springy press feedback for any tappable surface: scales down on press and
/// overshoots slightly on release. Ignores taps that arrive within [cooldown]
/// of the previous one so double-taps can't fire an action twice.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.96,
    this.haptic = true,
    this.cooldown = const Duration(milliseconds: 450),
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final bool haptic;
  final Duration cooldown;
  final String? semanticLabel;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Motion.fast, reverseDuration: Motion.medium);
  Duration? _last;

  bool get _enabled => widget.onTap != null || widget.onLongPress != null;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _down() {
    if (_enabled && !reduceMotion(context)) _c.forward();
  }

  void _up() => _c.reverse();

  void _tap() {
    // Frame clock rather than wall clock: same behaviour on device, deterministic under test fake time.
    final now = SchedulerBinding.instance.currentSystemFrameTimeStamp;
    if (_last != null && now - _last! < widget.cooldown) return;
    _last = now;
    if (widget.haptic) Haptics.tap();
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final anim = CurvedAnimation(parent: _c, curve: Curves.easeOut, reverseCurve: Motion.spring);
    return Semantics(
      button: _enabled,
      enabled: _enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _down(),
        onTapUp: (_) => _up(),
        onTapCancel: _up,
        onTap: widget.onTap == null ? null : _tap,
        onLongPress: widget.onLongPress == null
            ? null
            : () {
                _up();
                Haptics.light();
                widget.onLongPress!();
              },
        child: AnimatedBuilder(
          animation: anim,
          builder: (_, child) => Transform.scale(scale: 1 - (1 - widget.scale) * anim.value, child: child),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Adds the press-scale feel to any existing button (FilledButton, IconButton, ListTile…) without
/// taking over its tap handling: it only listens to raw pointer events.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.scale = 0.96, this.enabled = true});
  final Widget child;
  final double scale;
  final bool enabled;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Motion.fast, reverseDuration: Motion.medium);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || reduceMotion(context)) return widget.child;
    final anim = CurvedAnimation(parent: _c, curve: Curves.easeOut, reverseCurve: Motion.spring);
    return Listener(
      onPointerDown: (_) => _c.forward(),
      onPointerUp: (_) => _c.reverse(),
      onPointerCancel: (_) => _c.reverse(),
      child: AnimatedBuilder(
        animation: anim,
        builder: (_, child) => Transform.scale(scale: 1 - (1 - widget.scale) * anim.value, child: child),
        child: widget.child,
      ),
    );
  }
}

// ───────────────────────── Entrances ─────────────────────────

/// Fades and slides its child in once, after [delay]. Use [index] for staggered lists.
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.child, this.index = 0, this.delay = Duration.zero, this.offset = 18, this.axis = Axis.vertical});

  final Widget child;
  final int index;
  final Duration delay;
  final double offset;
  final Axis axis;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Motion.long);
  Timer? _t;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.isAnimating || _c.isCompleted || _t != null) return;
    if (reduceMotion(context)) {
      _c.value = 1;
      return;
    }
    // Cap the stagger so long lists don't make the user wait.
    final wait = widget.delay + Motion.stagger * widget.index.clamp(0, 8);
    _t = Timer(wait, () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = CurvedAnimation(parent: _c, curve: Motion.enter);
    return AnimatedBuilder(
      animation: a,
      builder: (_, child) {
        final d = (1 - a.value) * widget.offset;
        return Opacity(
          opacity: a.value,
          child: Transform.translate(offset: widget.axis == Axis.vertical ? Offset(0, d) : Offset(d, 0), child: child),
        );
      },
      child: widget.child,
    );
  }
}

// ───────────────────────── Async button ─────────────────────────

enum _BtnState { idle, busy, done, failed }

/// A filled (or tonal) button that runs an async action and shows its progress:
/// idle → spinner → check (or a shake on failure). Disabled while running so the
/// action can't be triggered twice.
class AsyncButton extends StatefulWidget {
  const AsyncButton({super.key, required this.label, required this.onPressed, this.icon, this.tonal = false, this.expand = false});

  final String label;
  final IconData? icon;
  final Future<void> Function()? onPressed;
  final bool tonal;
  final bool expand;

  @override
  State<AsyncButton> createState() => _AsyncButtonState();
}

class _AsyncButtonState extends State<AsyncButton> with SingleTickerProviderStateMixin {
  var _state = _BtnState.idle;
  late final _shake = AnimationController(vsync: this, duration: Motion.long);
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    _shake.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    if (_state != _BtnState.idle) return;
    Haptics.tap();
    setState(() => _state = _BtnState.busy);
    try {
      await widget.onPressed!();
      if (!mounted) return;
      Haptics.success();
      setState(() => _state = _BtnState.done);
    } catch (_) {
      if (!mounted) return;
      Haptics.warning();
      setState(() => _state = _BtnState.failed);
      _shake.forward(from: 0);
      rethrow;
    } finally {
      _reset?.cancel();
      _reset = Timer(const Duration(milliseconds: 1100), () {
        if (mounted) setState(() => _state = _BtnState.idle);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = widget.tonal ? cs.onSecondaryContainer : cs.onPrimary;
    final Widget content = switch (_state) {
      _BtnState.busy => SizedBox(key: const ValueKey('busy'), width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: fg)),
      _BtnState.done => Icon(Icons.check_rounded, key: const ValueKey('done'), color: fg),
      _BtnState.failed => Icon(Icons.error_outline_rounded, key: const ValueKey('fail'), color: fg),
      _BtnState.idle => Row(
        key: const ValueKey('idle'),
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.icon != null) ...[Icon(widget.icon, size: 20), const SizedBox(width: Space.xs)],
          Flexible(child: Text(widget.label, overflow: TextOverflow.ellipsis)),
        ],
      ),
    };
    final child = AnimatedSwitcher(
      duration: Motion.short,
      transitionBuilder: (c, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: 0.7, end: 1.0).animate(a), child: c)),
      child: content,
    );
    final onPressed = widget.onPressed == null ? null : () => _run().catchError((_) {});
    final style = _state == _BtnState.failed ? FilledButton.styleFrom(backgroundColor: cs.error, foregroundColor: cs.onError) : null;
    Widget btn = widget.tonal
        ? FilledButton.tonal(onPressed: onPressed, style: style, child: child)
        : FilledButton(onPressed: onPressed, style: style, child: child);
    if (widget.expand) btn = SizedBox(width: double.infinity, child: btn);
    btn = PressScale(enabled: widget.onPressed != null && _state == _BtnState.idle, child: btn);
    return AnimatedBuilder(
      animation: _shake,
      builder: (_, c) {
        final t = _shake.value;
        final dx = t == 0 || t == 1 ? 0.0 : 8 * (1 - t) * (((t * 8).floor().isEven) ? 1 : -1);
        return Transform.translate(offset: Offset(dx, 0), child: c);
      },
      child: btn,
    );
  }
}

// ───────────────────────── Skeletons ─────────────────────────

/// A soft shimmering block used as a loading placeholder.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.width, this.height, this.radius = Radii.md, this.circle = false});
  final double? width;
  final double? height;
  final double radius;
  final bool circle;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!reduceMotion(context) && !_c.isAnimating) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).colorScheme.surfaceContainerHighest;
    final hi = Color.lerp(base, Theme.of(context).colorScheme.surface, 0.6)!;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          shape: widget.circle ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: widget.circle ? null : BorderRadius.circular(widget.radius),
          gradient: LinearGradient(
            begin: Alignment(-1.0 + 3 * _c.value - 1, 0),
            end: Alignment(1.0 + 3 * _c.value - 1, 0),
            colors: [base, hi, base],
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── Success feedback ─────────────────────────

/// A brief centred check-mark badge that pops in and fades away. Use after
/// meaningful completions (saved, posted, logged) instead of a plain snackbar.
void showSuccess(BuildContext context, String message) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  Haptics.success();
  late OverlayEntry entry;
  entry = OverlayEntry(builder: (_) => _SuccessBadge(message: message, onDone: () => entry.remove()));
  overlay.insert(entry);
}

class _SuccessBadge extends StatefulWidget {
  const _SuccessBadge({required this.message, required this.onDone});
  final String message;
  final VoidCallback onDone;

  @override
  State<_SuccessBadge> createState() => _SuccessBadgeState();
}

class _SuccessBadgeState extends State<_SuccessBadge> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))
    ..forward().whenComplete(widget.onDone);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final pop = CurvedAnimation(parent: _c, curve: const Interval(0, 0.3, curve: Motion.spring));
    final check = CurvedAnimation(parent: _c, curve: const Interval(0.12, 0.45, curve: Curves.easeOut));
    final fade = CurvedAnimation(parent: _c, curve: const Interval(0.8, 1, curve: Curves.easeIn));
    return IgnorePointer(
      child: Center(
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => Opacity(
            opacity: 1 - fade.value,
            child: Transform.scale(
              scale: 0.6 + 0.4 * pop.value,
              child: Material(
                color: t.colorScheme.inverseSurface.withValues(alpha: 0.92),
                borderRadius: Radii.xlAll,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.lg),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 52,
                        height: 52,
                        child: CustomPaint(painter: _CheckPainter(check.value, t.colorScheme.primaryContainer)),
                      ),
                      const SizedBox(height: Space.sm),
                      Text(widget.message, style: t.textTheme.titleSmall?.copyWith(color: t.colorScheme.onInverseSurface)),
                    ],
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

class _CheckPainter extends CustomPainter {
  _CheckPainter(this.progress, this.color);
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final ring = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    final r = size.width / 2 - 2;
    canvas.drawArc(Rect.fromCircle(center: size.center(Offset.zero), radius: r), -1.57, 6.283 * progress, false, ring);
    final path = Path()
      ..moveTo(size.width * 0.3, size.height * 0.52)
      ..lineTo(size.width * 0.45, size.height * 0.66)
      ..lineTo(size.width * 0.72, size.height * 0.38);
    final metric = path.computeMetrics().first;
    canvas.drawPath(metric.extractPath(0, metric.length * progress), ring);
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.progress != progress;
}

// ───────────────────────── Numbers ─────────────────────────

/// Counts up to [value] when it first appears or changes.
class AnimatedCount extends StatelessWidget {
  const AnimatedCount(this.value, {super.key, this.style});
  final int value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: value.toDouble()),
    duration: reduceMotion(context) ? Duration.zero : Motion.long,
    curve: Motion.enter,
    builder: (_, v, _) => Text('${v.round()}', style: style),
  );
}

/// A gentle vertical bob, for empty-state illustrations.
class Floating extends StatefulWidget {
  const Floating({super.key, required this.child, this.amplitude = 6});
  final Widget child;
  final double amplitude;

  @override
  State<Floating> createState() => _FloatingState();
}

class _FloatingState extends State<Floating> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!reduceMotion(context) && !_c.isAnimating) _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, child) => Transform.translate(
      offset: Offset(0, -widget.amplitude * Curves.easeInOut.transform(_c.value)),
      child: child,
    ),
    child: widget.child,
  );
}
