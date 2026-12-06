import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/settings/tool_settings.dart';
import '../tools/tool_catalog.dart';
import 'home_memory.dart';

/// Home fits on one screen: "Start here" for a beginner, the tools opened
/// last, then every usable tool as a small icon tile, grouped by layer.
/// Tools that need an ESP32-C6 or exist only as notes sit under "More".
/// Typing in the search shows full rows with the one-line description.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

/// Tools kept out of the main grid: they need hardware few people have, or
/// are notes only.
bool _isRarelyUsable(ToolInfo tool) => tool.needs == ToolNeeds.bridgeC6 || tool.needs == ToolNeeds.learnOnly;

class _HomeScreenState extends ConsumerState<HomeScreen> {
  String _query = '';

  HomeMemory get _memory => HomeMemory(ref.read(sharedPreferencesProvider));

  bool _matches(ToolInfo tool) {
    final text = '${tool.id} ${tool.name} ${tool.oneLine} ${tool.layer.title}'.toLowerCase();
    return text.contains(_query);
  }

  Future<void> _open(ToolInfo tool) async {
    await _memory.rememberOpened(tool.id);
    if (!mounted) return;
    setState(() {}); // Recent and the "Start here" ticks change
    context.go('/tool/${tool.id}');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Protocol Lab')),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            sliver: SliverToBoxAdapter(
              child: SearchBar(
                hintText: 'Search ${toolCatalog.length} tools',
                leading: const Icon(Icons.search),
                elevation: const WidgetStatePropertyAll(0),
                onChanged: (text) => setState(() => _query = text.trim().toLowerCase()),
              ),
            ),
          ),
          if (_query.isNotEmpty) ..._searchResults() else ..._overview(context),
        ],
      ),
    );
  }

  List<Widget> _searchResults() {
    final tools = toolCatalog.where(_matches).toList();
    if (tools.isEmpty) {
      return [const SliverFillRemaining(hasScrollBody: false, child: Center(child: Text('No tool matches.')))];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
        sliver: SliverToBoxAdapter(
          child: Card.outlined(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (index, tool) in tools.indexed) ...[
                  if (index > 0) const Divider(height: 1, indent: 72),
                  _ToolRow(tool: tool, onTap: () => _open(tool)),
                ],
              ],
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _overview(BuildContext context) {
    final memory = _memory;
    final recent = [for (final id in memory.recentToolIds) ?toolById(id)];
    final rarelyUsable = toolCatalog.where(_isRarelyUsable).toList();
    // A beginner sees Start here, someone who knows the app sees Recent:
    // never both, so the grid stays on one screen.
    final isStartHereShown = !memory.isStartHereClosed && !memory.isStartHereDone;
    return [
      if (isStartHereShown)
        SliverToBoxAdapter(
          child: _StartHereCard(
            openedToolIds: memory.openedToolIds,
            onOpen: _open,
            onClose: () async {
              await memory.closeStartHere();
              setState(() {});
            },
          ),
        ),
      if (!isStartHereShown && recent.isNotEmpty) ...[
        const SliverToBoxAdapter(child: _GroupHeader(title: 'Recent', icon: Icons.history)),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final tool in recent)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(
                      key: ValueKey('recent-${tool.id}'),
                      avatar: Icon(tool.icon, size: 18),
                      label: Text(tool.tileName),
                      onPressed: () => _open(tool),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
      for (final layer in ToolLayer.values) ...[
        SliverToBoxAdapter(child: _GroupHeader(title: layer.title, subtitle: layer.subtitle, icon: layer.icon)),
        _tileGrid([for (final tool in toolCatalog) if (tool.layer == layer && !_isRarelyUsable(tool)) tool], keyPrefix: 'tile'),
      ],
      const SliverToBoxAdapter(child: _NeedsLegend()),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 24),
          child: ExpansionTile(
            key: const ValueKey('home-more'),
            leading: const Icon(Icons.more_horiz),
            title: const Text('More'),
            subtitle: Text(rarelyUsable.map((tool) => tool.name).join(', '), maxLines: 1, overflow: TextOverflow.ellipsis),
            shape: const Border(),
            children: [
              for (final tool in rarelyUsable) _ToolRow(tool: tool, onTap: () => _open(tool)),
            ],
          ),
        ),
      ),
    ];
  }

  Widget _tileGrid(List<ToolInfo> tools, {required String keyPrefix}) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
    sliver: SliverGrid.extent(
      maxCrossAxisExtent: 96,
      mainAxisSpacing: 4,
      crossAxisSpacing: 4,
      childAspectRatio: 1.2,
      children: [
        for (final tool in tools) _ToolTileButton(key: ValueKey('$keyPrefix-${tool.id}'), tool: tool, onTap: () => _open(tool)),
      ],
    ),
  );
}

/// A group title, clearly not a tool: larger, colored text, no tile behind it.
class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.title, required this.icon, this.subtitle});

  final String title;
  final String? subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
      child: Row(
        children: [
          Icon(icon, size: 20, color: colors.primary),
          const SizedBox(width: 10),
          Text(title, style: theme.textTheme.titleMedium?.copyWith(color: colors.primary, fontWeight: FontWeight.w600)),
          if (subtitle != null) ...[
            const SizedBox(width: 10),
            Expanded(
              child: Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Says what the small badges on the tiles mean.
class _NeedsLegend extends StatelessWidget {
  const _NeedsLegend();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Padding(
      key: const ValueKey('home-needs-legend'),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
      child: Wrap(
        spacing: 16,
        children: [
          for (final needs in [ToolNeeds.bridge, ToolNeeds.usbAdapter])
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [Icon(needs.icon, size: 14, color: style?.color), const SizedBox(width: 4), Text('needs ${needs.label}', style: style)],
            ),
        ],
      ),
    );
  }
}

/// One tool as an icon with its name. Long-press shows what it does and what
/// it needs; a small badge marks tools that need more than the phone.
class _ToolTileButton extends StatelessWidget {
  const _ToolTileButton({super.key, required this.tool, required this.onTap});

  final ToolInfo tool;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final needsMore = tool.needs != ToolNeeds.phone;
    return Tooltip(
      message: needsMore ? '${tool.name}: ${tool.oneLine}\nNeeds ${tool.needs.label}' : '${tool.name}: ${tool.oneLine}',
      triggerMode: TooltipTriggerMode.longPress,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Column(
            children: [
              Badge(
                isLabelVisible: needsMore,
                backgroundColor: colors.surfaceContainerHighest,
                offset: const Offset(6, -4),
                label: Icon(tool.needs.icon, size: 11, color: colors.onSurfaceVariant),
                child: CircleAvatar(
                  radius: 22,
                  backgroundColor: colors.secondaryContainer,
                  foregroundColor: colors.onSecondaryContainer,
                  child: Icon(tool.icon, size: 22),
                ),
              ),
              const SizedBox(height: 4),
              Text(tool.tileName, maxLines: 1, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelMedium),
            ],
          ),
        ),
      ),
    );
  }
}

/// Three phone-only first steps in one short strip; a step gets a tick once
/// its tool was opened, and the line below says what to try next. The card
/// goes away when all three are done, or when it is closed.
class _StartHereCard extends StatelessWidget {
  const _StartHereCard({required this.openedToolIds, required this.onOpen, required this.onClose});

  final Set<String> openedToolIds;
  final void Function(ToolInfo tool) onOpen;
  final VoidCallback onClose;

  static const _whatToTry = {
    'tcp': 'send "hello" and see the bytes',
    'mqtt': 'publish to a public test broker',
    'ble': 'scan the devices around you',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final onCard = colors.onPrimaryContainer;
    final steps = [for (final id in HomeMemory.startHereToolIds) ?toolById(id)];
    final next = steps.where((tool) => !openedToolIds.contains(tool.id)).firstOrNull;
    return Card.filled(
      key: const ValueKey('home-start-here'),
      color: colors.primaryContainer,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 0, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.school, size: 20, color: onCard),
                const SizedBox(width: 8),
                Expanded(child: Text('Start here: 3 first steps, phone only', style: theme.textTheme.titleSmall?.copyWith(color: onCard, fontWeight: FontWeight.w600))),
                IconButton(key: const ValueKey('home-start-here-close'), tooltip: 'Hide', icon: const Icon(Icons.close, size: 20), color: onCard, onPressed: onClose),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Row(
                children: [
                  for (final (index, tool) in steps.indexed) ...[
                    if (index > 0) Icon(Icons.arrow_forward, size: 16, color: onCard),
                    Expanded(
                      child: InkWell(
                        key: ValueKey('start-${tool.id}'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => onOpen(tool),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              openedToolIds.contains(tool.id)
                                  ? Icon(Icons.check_circle, size: 22, color: colors.primary)
                                  : CircleAvatar(radius: 11, backgroundColor: colors.primary, child: Text('${index + 1}', style: theme.textTheme.labelSmall?.copyWith(color: colors.onPrimary))),
                              const SizedBox(width: 6),
                              Flexible(child: Text(tool.tileName, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelLarge?.copyWith(color: onCard))),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (next != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 12, 0),
                child: Text('Next: ${next.name}, ${_whatToTry[next.id] ?? next.oneLine}', style: theme.textTheme.bodySmall?.copyWith(color: onCard)),
              ),
          ],
        ),
      ),
    );
  }
}

/// A full row with the one-line description: search results and "More".
class _ToolRow extends StatelessWidget {
  const _ToolRow({required this.tool, required this.onTap});

  final ToolInfo tool;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hint = theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant);
    return ListTile(
      key: ValueKey('tool-${tool.id}'),
      leading: CircleAvatar(
        backgroundColor: colors.secondaryContainer,
        foregroundColor: colors.onSecondaryContainer,
        child: Icon(tool.icon, size: 22),
      ),
      title: Text(tool.name, style: const TextStyle(fontWeight: FontWeight.w500)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tool.oneLine),
          if (tool.needs != ToolNeeds.phone)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(children: [
                Icon(tool.needs.icon, size: 13, color: colors.onSurfaceVariant),
                const SizedBox(width: 4),
                Text(tool.needs == ToolNeeds.learnOnly ? tool.needs.label : 'needs ${tool.needs.label}', style: hint),
              ]),
            ),
        ],
      ),
      trailing: Icon(Icons.chevron_right, color: colors.outline),
      onTap: onTap,
    );
  }
}
