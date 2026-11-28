import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import 'settings_screens.dart' show packageInfoProvider;

const _privacyUrl = String.fromEnvironment(
  'PRIVACY_POLICY_URL',
  defaultValue: 'https://ayush-srivastava504.github.io/Outfitly/privacy-policy.html',
);
const _supportEmail = String.fromEnvironment('SUPPORT_EMAIL');

/// Branded "About" page. Third-party notices (required by the MIT/BSD/Apache
/// licences of bundled packages) stay reachable, but as a quiet link at the bottom.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final info = ref.watch(packageInfoProvider).value;
    final version = info == null ? '' : 'Version ${info.version} (${info.buildNumber})';
    final year = DateTime.now().year;

    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            const SizedBox(height: 12),
            Center(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [BoxShadow(color: cs.primary.withValues(alpha: .25), blurRadius: 24, offset: const Offset(0, 8))],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: Image.asset('assets/branding/icon.png', width: 96, height: 96, cacheWidth: 288),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text('Outfitly', textAlign: TextAlign.center, style: t.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(version, textAlign: TextAlign.center, style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            const SizedBox(height: 16),
            Text(
              'Your wardrobe, organised. Plan outfits, track what you wear and share your favourite looks.',
              textAlign: TextAlign.center,
              style: t.textTheme.bodyLarge,
            ),
            const SizedBox(height: 28),
            Card(
              elevation: 0,
              color: cs.surfaceContainerHighest.withValues(alpha: .5),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  _LinkTile(
                    icon: Icons.privacy_tip_outlined,
                    title: 'Privacy policy',
                    onTap: () => launchUrl(Uri.parse(_privacyUrl), mode: LaunchMode.externalApplication),
                    external: true,
                  ),
                  const Divider(height: 1, indent: 56),
                  _LinkTile(
                    icon: Icons.shield_outlined,
                    title: 'How your data is handled',
                    onTap: () => context.push('/profile/privacy'),
                  ),
                  if (_supportEmail.isNotEmpty) ...[
                    const Divider(height: 1, indent: 56),
                    _LinkTile(
                      icon: Icons.mail_outline,
                      title: 'Contact support',
                      onTap: () => launchUrl(Uri(
                        scheme: 'mailto',
                        path: _supportEmail,
                        queryParameters: {'subject': 'Outfitly support (v${info?.version ?? ''})'},
                      )),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 36),
            Text(
              '© $year Outfitly. All rights reserved.',
              textAlign: TextAlign.center,
              style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            Center(
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: cs.onSurfaceVariant,
                  textStyle: t.textTheme.bodySmall?.copyWith(decoration: TextDecoration.underline),
                ),
                onPressed: () => showLicensePage(
                  context: context,
                  applicationName: 'Outfitly',
                  applicationVersion: info?.version,
                  applicationIcon: Padding(
                    padding: const EdgeInsets.all(12),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Image.asset('assets/branding/icon.png', width: 56, height: 56, cacheWidth: 168),
                    ),
                  ),
                  applicationLegalese: '© $year Outfitly',
                ),
                child: const Text('Third-party notices'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LinkTile extends StatelessWidget {
  const _LinkTile({required this.icon, required this.title, required this.onTap, this.external = false});
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final bool external;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(title),
    trailing: Icon(external ? Icons.open_in_new : Icons.chevron_right, size: 20),
    onTap: onTap,
  );
}
