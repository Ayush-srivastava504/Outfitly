import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/analytics/analytics.dart';
import '../../core/prefs/app_prefs.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../data/store_import/product_parser.dart';
import '../../data/store_import/store_import_service.dart';
import '../../data/store_import/stores.dart';
import '../../shared/motion.dart';
import '../premium/premium_screen.dart';
import '../../shared/widgets.dart';
import '../community/community_providers.dart';
import '../wardrobe/item_form_screen.dart';
import '../wardrobe/wardrobe_screen.dart';

/// Bundled list first, then the server catalogue (cached by Riverpod for the session).
final storesProvider = FutureProvider<List<StoreInfo>>((ref) async {
  try {
    final rows = await ref.watch(communityApiProvider).stores().timeout(const Duration(seconds: 6));
    return mergeStores(rows);
  } catch (_) {
    return mergeStores(const []);
  }
});

final storeImportServiceProvider = Provider<StoreImportService>((ref) {
  final s = StoreImportService(tempDir: Directory.systemTemp.path);
  ref.onDispose(s.close);
  return s;
});

List<StoreInfo> _storesNow(WidgetRef ref) => ref.read(storesProvider).value ?? mergeStores(const []);

// ───────────────────────────── Picker ─────────────────────────────

class StorePickerScreen extends ConsumerStatefulWidget {
  const StorePickerScreen({super.key});
  @override
  ConsumerState<StorePickerScreen> createState() => _StorePickerScreenState();
}

class _StorePickerScreenState extends ConsumerState<StorePickerScreen> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final stores = ref.watch(storesProvider).value ?? mergeStores(const []);
    final recent = ref.watch(appPrefsProvider.select((p) => p.recentStores));
    final q = _q.trim().toLowerCase();
    final filtered = [
      for (final s in stores)
        if (q.isEmpty || s.name.toLowerCase().contains(q) || s.domains.any((d) => d.contains(q)) || s.isOther) s,
    ];
    final recentStores = [
      for (final id in recent)
        ...stores.where((s) => s.id == id && !s.isOther),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Import from a store')),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(Space.lg, Space.xs, Space.lg, Space.md),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Pick the store, then paste or share the product link. We fill in the photo and details for you.', style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: Space.md),
                  TextField(
                    onChanged: (v) => setState(() => _q = v),
                    decoration: const InputDecoration(hintText: 'Search stores', prefixIcon: Icon(Icons.search_rounded)),
                  ),
                ],
              ),
            ),
          ),
          if (recentStores.isNotEmpty && q.isEmpty) ...[
            const SliverToBoxAdapter(child: SectionHeader('Recently used')),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: Space.gutter,
                  children: [
                    for (final s in recentStores)
                      Padding(
                        padding: const EdgeInsets.only(right: Space.xs),
                        child: ActionChip(
                          avatar: CircleAvatar(backgroundColor: s.color, child: Text(s.initials[0], style: const TextStyle(color: Colors.white, fontSize: 11))),
                          label: Text(s.name),
                          onPressed: () => _open(s),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: Space.sm)),
          ],
          const SliverToBoxAdapter(child: SectionHeader('All stores')),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.xxl),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 130, mainAxisSpacing: Space.sm, crossAxisSpacing: Space.sm, childAspectRatio: 0.9),
              delegate: SliverChildBuilderDelegate(
                (_, i) => Reveal(index: i, child: _StoreTile(store: filtered[i], onTap: () => _open(filtered[i]))),
                childCount: filtered.length,
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.xl),
              child: Text(
                'Store names are shown only to say where a link comes from. Outfitly isn\'t affiliated with these stores.',
                style: t.textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _open(StoreInfo s) => context.push('/wardrobe/import/${s.id}');
}

class _StoreTile extends StatelessWidget {
  const _StoreTile({required this.store, required this.onTap});
  final StoreInfo store;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Pressable(
      onTap: onTap,
      semanticLabel: 'Import from ${store.name}',
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(Space.sm),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              StoreBadge(store: store, size: 52),
              const SizedBox(height: Space.sm),
              Text(store.isOther ? 'Any link' : store.name, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: t.textTheme.labelLarge),
            ],
          ),
        ),
      ),
    );
  }
}

/// Coloured monogram for a store.
class StoreBadge extends StatelessWidget {
  const StoreBadge({super.key, required this.store, this.size = 40});
  final StoreInfo store;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: store.color, borderRadius: BorderRadius.circular(size * 0.3)),
    child: store.isOther
        ? Icon(Icons.link_rounded, color: Colors.white, size: size * 0.5)
        : Text(store.initials, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.36, letterSpacing: -0.5)),
  );
}

// ───────────────────────────── Link screen ─────────────────────────────

enum _RowState { waiting, working, done, failed }

class _LinkRow {
  _LinkRow(this.url, this.store);
  final Uri url;
  StoreInfo store;
  _RowState state = _RowState.waiting;
  ImportedProduct? result;
  String? error;
}

class ImportLinkScreen extends ConsumerStatefulWidget {
  const ImportLinkScreen({super.key, required this.storeId, this.initialText});
  final String storeId;
  final String? initialText;
  @override
  ConsumerState<ImportLinkScreen> createState() => _ImportLinkScreenState();
}

class _ImportLinkScreenState extends ConsumerState<ImportLinkScreen> {
  final _text = TextEditingController();
  String? _clipboard;
  List<_LinkRow> _rows = [];
  bool _running = false;

  StoreInfo get _store => _storesNow(ref).firstWhere((s) => s.id == widget.storeId, orElse: () => kBundledStores.last);

  @override
  void initState() {
    super.initState();
    if (widget.initialText != null) {
      _text.text = widget.initialText!;
      WidgetsBinding.instance.addPostFrameCallback((_) => _import());
    } else {
      _checkClipboard();
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _checkClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final links = extractLinks(data?.text ?? '');
      if (links.isEmpty || !mounted) return;
      final fits = _store.isOther || links.any(_store.matches);
      if (fits && _text.text.trim().isEmpty) setState(() => _clipboard = data!.text);
    } catch (_) {}
  }

  Future<void> _import() async {
    final links = extractLinks(_text.text);
    if (links.isEmpty) {
      Haptics.warning();
      showSnack(context, 'Paste a link that starts with https://');
      return;
    }
    final stores = _storesNow(ref);
    final max = (ref.read(entitlementsProvider).maxItems - await ref.read(wardrobeRepoProvider).countItems()).clamp(0, 10);
    if (!mounted) return;
    if (max == 0) {
      showLimitDialog(context, 'You\'ve reached the free limit of ${ref.read(entitlementsProvider).maxItems} items.');
      return;
    }
    FocusScope.of(context).unfocus();
    Haptics.light();
    setState(() {
      _running = true;
      _rows = [for (final u in links.take(max)) _LinkRow(u, storeForUri(stores, u) ?? _store)];
    });
    await ref.read(appPrefsProvider.notifier).update((p) => p.copyWith(recentStores: [_store.id, ...p.recentStores.where((x) => x != _store.id)].take(4).toList()));
    final svc = ref.read(storeImportServiceProvider);
    final analytics = ref.read(analyticsProvider);
    for (final row in _rows) {
      if (!mounted) return;
      setState(() => row.state = _RowState.working);
      analytics.track(AEvent.importStarted, {'store': row.store.id});
      try {
        row.result = await svc.importLink(row.url, row.store);
        row.state = _RowState.done;
        analytics.track(AEvent.importSucceeded, {'store': row.store.id});
      } on ImportException catch (e) {
        row.state = _RowState.failed;
        row.error = e.reason.message;
        analytics.track(AEvent.importFailed, {'store': row.store.id, 'reason': e.reason.name});
      } catch (e) {
        row.state = _RowState.failed;
        row.error = friendlyError(e);
        analytics.track(AEvent.importFailed, {'store': row.store.id, 'reason': 'other'});
      }
      if (mounted) setState(() {});
    }
    if (!mounted) return;
    setState(() => _running = false);
    final ok = _rows.where((r) => r.state == _RowState.done).toList();
    if (ok.isEmpty) {
      Haptics.warning();
      return;
    }
    Haptics.success();
    // Every row succeeded → go straight to review; otherwise let the user see what failed first.
    if (ok.length == _rows.length) _review();
  }

  void _review() {
    final ok = _rows.where((r) => r.state == _RowState.done).map((r) => r.result!).toList();
    if (ok.isEmpty) return;
    context.pushReplacement(
      '/wardrobe/add',
      extra: AddItemsArgs(
        [for (final r in ok) r.imagePath],
        [
          for (final r in ok)
            ImportPrefill(
              name: r.info.title,
              brand: r.info.brand,
              category: r.info.category,
              subcategory: r.info.subcategory,
              price: r.info.price,
              currency: r.info.currency,
              storeId: r.store.id,
              storeName: r.store.name,
              url: r.url.toString(),
            ),
        ],
      ),
    );
  }

  /// Blocked page: pick a screenshot and keep what the link tells us (name from the shared text / URL, store, link).
  Future<void> _screenshotFallback(_LinkRow row) async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (f == null || !mounted) return;
    final name = guessNameFromLink(row.url, widget.initialText);
    final guess = guessCategory('${name ?? ''} ${row.url.path.replaceAll(RegExp(r'[-_/]'), ' ')}');
    final prefill = ImportPrefill(
      name: name,
      category: guess?.$1,
      subcategory: guess?.$2,
      storeId: row.store.isOther ? null : row.store.id,
      storeName: row.store.isOther ? row.url.host.replaceFirst('www.', '') : row.store.name,
      url: row.url.toString(),
    );
    context.pushReplacement('/wardrobe/add', extra: AddItemsArgs([f.path], [prefill]));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final store = _store;
    final done = _rows.where((r) => r.state == _RowState.done).length;
    final failed = _rows.where((r) => r.state == _RowState.failed).length;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            StoreBadge(store: store, size: 30),
            const SizedBox(width: Space.sm),
            Flexible(child: Text(store.isOther ? 'Import any link' : store.name, overflow: TextOverflow.ellipsis)),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(Space.lg),
        children: [
          Text(
            store.isOther ? 'Paste a product link from any shop.' : 'Open the item in ${store.name}, tap Share → Copy link (or Share → Outfitly), then paste it here.',
            style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: Space.md),
          AnimatedSwitcher(
            duration: Motion.medium,
            transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
            child: _clipboard == null
                ? const SizedBox.shrink()
                : Align(
                    alignment: Alignment.centerLeft,
                    child: ActionChip(
                      key: const ValueKey('clip'),
                      avatar: const Icon(Icons.content_paste_rounded, size: 18),
                      label: Text(store.isOther ? 'Paste link from clipboard' : 'Paste link from ${store.name}'),
                      onPressed: () {
                        Haptics.tap();
                        setState(() {
                          _text.text = _clipboard!;
                          _clipboard = null;
                        });
                      },
                    ),
                  ),
          ),
          const SizedBox(height: Space.sm),
          TextField(
            controller: _text,
            minLines: 3,
            maxLines: 6,
            keyboardType: TextInputType.url,
            enabled: !_running,
            decoration: InputDecoration(
              hintText: 'https://…\nYou can paste several links, one per line',
              suffixIcon: IconButton(
                tooltip: 'Paste',
                icon: const Icon(Icons.content_paste_go_rounded),
                onPressed: () async {
                  final d = await Clipboard.getData(Clipboard.kTextPlain);
                  if (d?.text != null) setState(() => _text.text = d!.text!);
                },
              ),
            ),
          ),
          const SizedBox(height: Space.md),
          Row(
            children: [
              if (store.url != null)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => launchUrl(Uri.parse(store.url!), mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: Text('Open ${store.name}', overflow: TextOverflow.ellipsis),
                  ),
                ),
              if (store.url != null) const SizedBox(width: Space.sm),
              Expanded(
                child: AsyncButton(label: 'Import', icon: Icons.download_rounded, onPressed: _running ? null : _import),
              ),
            ],
          ),
          if (_rows.isNotEmpty) ...[
            const SizedBox(height: Space.xl),
            for (final (i, r) in _rows.indexed) Reveal(index: i, child: _RowTile(row: r)),
            if (!_running && done > 0 && failed > 0) ...[
              const SizedBox(height: Space.md),
              FilledButton(onPressed: _review, child: Text('Review $done item${done == 1 ? '' : 's'}')),
            ],
            if (!_running && done == 0 && failed > 0) ...[
              const SizedBox(height: Space.md),
              Text(
                'Some stores block apps from reading their pages. Take a screenshot of the product in the store app, then pick it here and we will keep the name and link.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: Space.sm),
              FilledButton.icon(
                onPressed: () => _screenshotFallback(_rows.first),
                icon: const Icon(Icons.screenshot_outlined),
                label: const Text('Use a screenshot'),
              ),
              const SizedBox(height: Space.xs),
              OutlinedButton.icon(
                onPressed: () => startAddItems(context, ref),
                icon: const Icon(Icons.add_a_photo_outlined),
                label: const Text('Add a photo instead'),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _RowTile extends StatelessWidget {
  const _RowTile({required this.row});
  final _LinkRow row;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final Widget leading = switch (row.state) {
      _RowState.waiting => Icon(Icons.schedule_rounded, color: cs.onSurfaceVariant),
      _RowState.working => const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4)),
      _RowState.done => ClipRRect(
        borderRadius: Radii.smAll,
        child: Image.file(File(row.result!.imagePath), width: 44, height: 55, fit: BoxFit.cover, cacheWidth: 120, errorBuilder: (_, _, _) => const Icon(Icons.image_outlined)),
      ),
      _RowState.failed => Icon(Icons.error_outline_rounded, color: cs.error),
    };
    final title = row.result?.info.title ?? row.url.host;
    final sub = switch (row.state) {
      _RowState.waiting => 'Waiting…',
      _RowState.working => 'Reading product…',
      _RowState.done => [row.store.name, row.result!.info.brand].whereType<String>().join(' · '),
      _RowState.failed => row.error ?? 'Couldn\'t read this page',
    };
    return Card(
      margin: const EdgeInsets.only(bottom: Space.sm),
      child: ListTile(
        leading: AnimatedSwitcher(duration: Motion.short, child: KeyedSubtree(key: ValueKey(row.state), child: leading)),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: row.state == _RowState.failed ? TextStyle(color: cs.error) : null),
      ),
    );
  }
}

/// Best-effort item name when the page itself can't be read: the shared text minus links and
/// store boilerplate, else the product slug from the URL ("/netplay-men-slim-fit-shirt/p/…").
String? guessNameFromLink(Uri url, String? sharedText) {
  if (sharedText != null) {
    RegExp ci(String p) => RegExp(p, caseSensitive: false);
    var t = sharedText.replaceAll(RegExp(r'https?://\S+'), ' ');
    t = t.replaceAll(ci(r'\b(hey|check out|check this out|look at|this|on|at|from|i found|found|shop now|buy now)\b'), ' ');
    t = t.replaceAll(ci(r'\b(myntra|ajio|amazon(\.in)?|flipkart|nykaa( fashion)?|zara|uniqlo)\b|h&m'), ' ');
    t = t.replaceAll(RegExp(r'[!,:|\n]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.length >= 4) return t.length > 80 ? t.substring(0, 80) : t;
  }
  final segs = url.pathSegments.where((s) => s.contains('-') && RegExp('[a-z]').hasMatch(s)).toList();
  if (segs.isEmpty) return null;
  final slug = segs.reduce((a, b) => a.length >= b.length ? a : b).replaceAll(RegExp(r'[-_]+'), ' ').trim();
  if (slug.isEmpty) return null;
  final name = slug[0].toUpperCase() + slug.substring(1);
  return name.length > 80 ? name.substring(0, 80) : name;
}
