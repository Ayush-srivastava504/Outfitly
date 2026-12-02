import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/analytics/analytics.dart';
import '../../core/prefs/app_prefs.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../data/community/community_api.dart';
import '../../shared/motion.dart';
import '../../shared/widgets.dart';
import '../community/community_providers.dart';

const _privacyUrl = 'https://ayush-srivastava504.github.io/Outfitly/privacy-policy.html';

/// Marks the sign-in step as done; the router then moves on (or we pop back in link mode).
Future<void> _finishAuth(BuildContext context, WidgetRef ref, String method, {required bool linkMode}) async {
  Haptics.success();
  ref.read(analyticsProvider).track(AEvent.signIn, {'method': method});
  ref.invalidate(myProfileProvider);
  await ref.read(appPrefsProvider.notifier).update((p) => p.copyWith(authStepDone: true));
  if (!context.mounted) return;
  if (linkMode) {
    if (context.canPop()) context.pop();
  } else {
    context.go('/home');
  }
}

/// First screen after the intro, and the "create account" screen for guests ([linkMode]).
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key, this.linkMode = false});
  final bool linkMode;

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  String? _busy; // which button is working
  String? _error;

  Future<void> _run(String which, Future<void> Function() action) async {
    if (_busy != null) return;
    Haptics.light();
    setState(() {
      _busy = which;
      _error = null;
    });
    try {
      await action();
      if (mounted) await _finishAuth(context, ref, which, linkMode: widget.linkMode);
    } on SignInCancelled {
      // User closed the picker — stay quietly.
    } catch (e) {
      Haptics.warning();
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _guest() async {
    if (_busy != null) return;
    Haptics.light();
    setState(() => _busy = 'guest');
    try {
      await ref.read(communityApiProvider).continueAsGuest();
    } catch (_) {
      // Offline: carry on as a local guest; an anonymous session is created later when needed.
    }
    if (mounted) {
      setState(() => _busy = null);
      await _finishAuth(context, ref, 'guest', linkMode: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final link = widget.linkMode;
    return Scaffold(
      appBar: link ? AppBar(title: const Text('Create your account')) : null,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.xxl, Space.xl, Space.xl),
              shrinkWrap: true,
              children: [
                Reveal(
                  child: Center(
                    child: Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.1), shape: BoxShape.circle),
                      child: Icon(Icons.checkroom_rounded, size: 42, color: cs.primary),
                    ),
                  ),
                ),
                const SizedBox(height: Space.xl),
                Reveal(
                  index: 1,
                  child: Text(
                    link ? 'Keep everything, add an account' : 'Your wardrobe, with you',
                    textAlign: TextAlign.center,
                    style: t.textTheme.headlineMedium,
                  ),
                ),
                const SizedBox(height: Space.sm),
                Reveal(
                  index: 2,
                  child: Text(
                    link
                        ? 'Your clothes and outfits stay exactly as they are. An account lets you join the community and keep your settings.'
                        : 'Sign in to join the community and keep your settings. Your photos stay on this phone.',
                    textAlign: TextAlign.center,
                    style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                const SizedBox(height: Space.xxl),
                Reveal(
                  index: 3,
                  child: _AuthButton(
                    key: const Key('google'),
                    label: 'Continue with Google',
                    icon: const _GoogleMark(),
                    busy: _busy == 'google',
                    style: _AuthStyle.surface,
                    onTap: () => _run('google', ref.read(communityApiProvider).signInWithGoogle),
                  ),
                ),
                if (!link) ...[
                  const SizedBox(height: Space.xs),
                  Reveal(
                    index: 5,
                    child: _AuthButton(
                      key: const Key('guest'),
                      label: 'Continue as guest',
                      busy: _busy == 'guest',
                      style: _AuthStyle.text,
                      onTap: _guest,
                    ),
                  ),
                ],
                AnimatedSize(
                  duration: Motion.short,
                  child: _error == null
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(top: Space.md),
                          child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: cs.error)),
                        ),
                ),
                const SizedBox(height: Space.xl),
                Text.rich(
                  TextSpan(
                    text: 'By continuing you agree to the ',
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.baseline,
                        baseline: TextBaseline.alphabetic,
                        child: GestureDetector(
                          onTap: () => launchUrl(Uri.parse(_privacyUrl), mode: LaunchMode.externalApplication),
                          child: Text('privacy policy', style: t.textTheme.bodySmall?.copyWith(color: cs.primary, decoration: TextDecoration.underline)),
                        ),
                      ),
                      const TextSpan(text: '.'),
                    ],
                  ),
                  textAlign: TextAlign.center,
                  style: t.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _AuthStyle { filled, surface, text }

/// Full-width 52dp button with press-scale, haptics and an inline spinner.
class _AuthButton extends StatelessWidget {
  const _AuthButton({super.key, required this.label, this.icon, required this.busy, required this.style, required this.onTap});
  final String label;
  final Widget? icon;
  final bool busy;
  final _AuthStyle style;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final child = AnimatedSwitcher(
      duration: Motion.short,
      child: busy
          ? const SizedBox(key: ValueKey('busy'), width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
          : Row(
              key: const ValueKey('label'),
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[icon!, const SizedBox(width: Space.sm)],
                Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
              ],
            ),
    );
    const size = Size.fromHeight(52);
    final button = switch (style) {
      _AuthStyle.filled => FilledButton(onPressed: busy ? null : onTap, style: FilledButton.styleFrom(minimumSize: size), child: child),
      _AuthStyle.surface => OutlinedButton(
        onPressed: busy ? null : onTap,
        style: OutlinedButton.styleFrom(minimumSize: size, backgroundColor: cs.surface, foregroundColor: cs.onSurface),
        child: child,
      ),
      _AuthStyle.text => TextButton(onPressed: busy ? null : onTap, style: TextButton.styleFrom(minimumSize: size), child: child),
    };
    return PressScale(enabled: !busy, child: button);
  }
}

/// Simple four-colour "G" mark drawn in code (no bundled brand asset needed).
class _GoogleMark extends StatelessWidget {
  const _GoogleMark();
  @override
  Widget build(BuildContext context) => SizedBox(width: 20, height: 20, child: CustomPaint(painter: _GPainter()));
}

class _GPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(2, 2, size.width - 4, size.height - 4);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.18;
    const colors = [Color(0xFFEA4335), Color(0xFFFBBC05), Color(0xFF34A853), Color(0xFF4285F4)];
    const starts = [-2.6, 2.4, 1.1, -0.1];
    const sweeps = [1.7, 1.2, 1.3, 0.9];
    for (var i = 0; i < 4; i++) {
      canvas.drawArc(r, starts[i], sweeps[i], false, p..color = colors[i]);
    }
    canvas.drawLine(Offset(size.width / 2, size.height / 2), Offset(size.width - 2, size.height / 2), p..color = colors[3]);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ───────────────────────────── Account ─────────────────────────────

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final api = ref.watch(communityApiProvider);
    final auth = ref.watch(authInfoProvider).value;
    final consent = ref.watch(appPrefsProvider.select((p) => p.analyticsConsent));
    final online = api.isConfigured;
    final isGuest = auth == null || auth.isGuest;

    return Scaffold(
      appBar: AppBar(title: const Text('Account')),
      body: ListView(
        padding: const EdgeInsets.all(Space.md),
        children: [
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.all(Space.md),
              leading: CircleAvatar(
                radius: 24,
                backgroundColor: t.colorScheme.primary.withValues(alpha: 0.12),
                child: Icon(isGuest ? Icons.person_outline_rounded : Icons.verified_user_outlined, color: t.colorScheme.primary),
              ),
              title: Text(isGuest ? 'Guest' : (auth.name ?? 'Signed in'), style: t.textTheme.titleMedium),
              subtitle: Text(
                isGuest
                    ? 'Your wardrobe is saved on this phone. Create an account to join the community.'
                    : '${auth.email ?? ''}${auth.provider == 'google' ? ' · Google' : ''}',
              ),
            ),
          ),
          if (online && isGuest) ...[
            const SizedBox(height: Space.sm),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: () {
                Haptics.light();
                context.push('/auth/link');
              },
              icon: const Icon(Icons.person_add_alt_1_outlined),
              label: const Text('Create account'),
            ),
          ],
          const SizedBox(height: Space.lg),
          if (online)
            SwitchListTile(
              value: consent,
              onChanged: (v) {
                Haptics.tap();
                setAnalyticsConsent(ref, v);
              },
              title: const Text('Help improve Outfitly'),
              subtitle: const Text('Share anonymous usage (which features are used). Never photos, names or links.'),
            ),
          if (online && auth != null) ...[
            ListTile(
              leading: const Icon(Icons.logout_rounded),
              title: Text(isGuest ? 'Leave guest session' : 'Sign out'),
              subtitle: const Text('Your wardrobe stays on this phone'),
              onTap: () async {
                final ok = await confirm(
                  context,
                  title: isGuest ? 'Leave guest session?' : 'Sign out?',
                  message: 'Your clothes, outfits and calendar stay on this phone.',
                  confirmLabel: 'Sign out',
                  destructive: false,
                );
                if (!ok) return;
                await api.signOut();
                await ref.read(appPrefsProvider.notifier).update((p) => p.copyWith(authStepDone: false));
              },
            ),
            if (!isGuest)
              ListTile(
                leading: Icon(Icons.delete_forever_outlined, color: t.colorScheme.error),
                title: Text('Delete account', style: TextStyle(color: t.colorScheme.error)),
                subtitle: const Text('Removes your profile, posts and usage data from our servers'),
                onTap: () => _deleteAccount(context, ref),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final ok = await confirm(
      context,
      title: 'Delete your account?',
      message: 'Your profile, shared posts, likes and usage data are deleted from our servers. This cannot be undone.',
      confirmLabel: 'Delete account',
    );
    if (!ok || !context.mounted) return;
    final again = await confirm(context, title: 'Are you sure?', message: 'This is permanent.', confirmLabel: 'Yes, delete');
    if (!again || !context.mounted) return;
    try {
      await ref.read(communityApiProvider).deleteAccount();
      if (!context.mounted) return;
      final wipe = await confirm(
        context,
        title: 'Also clear this phone?',
        message: 'Your account is deleted. Do you also want to delete the wardrobe stored on this phone?',
        confirmLabel: 'Clear phone',
      );
      if (wipe) await ref.read(backupServiceProvider).wipe();
      await ref.read(appPrefsProvider.notifier).update((p) => p.copyWith(authStepDone: false));
    } catch (e) {
      if (context.mounted) showSnack(context, friendlyError(e));
    }
  }
}
