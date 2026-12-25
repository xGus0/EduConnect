import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../services/holmium_service.dart';

class HolmiumReferenceCard extends StatelessWidget {
  const HolmiumReferenceCard({
    super.key,
    required this.reference,
    required this.onOpen,
    this.isCarousel = false,
  });

  final HolmiumReference reference;
  final Future<void> Function(HolmiumReference) onOpen;
  final bool isCarousel;

  IconData _iconForType(String type) {
    switch (type) {
      case 'event':
        return LucideIcons.calendar;
      case 'notice':
        return LucideIcons.bell;
      case 'material':
      default:
        return LucideIcons.fileText;
    }
  }

  String _badgeLabel(String type) {
    switch (type) {
      case 'event':
        return 'Evento';
      case 'notice':
        return 'Aviso';
      case 'material':
      default:
        return 'Material';
    }
  }

  Color _badgeColor(BuildContext context, String type) {
    switch (type) {
      case 'event':
        return Colors.teal;
      case 'notice':
        return Colors.amber.shade800;
      case 'material':
      default:
        return const Color(0xFF6750A4);
    }
  }

  String _actionLabel(String type) {
    switch (type) {
      case 'event':
        return 'Ver evento';
      case 'notice':
        return 'Ver aviso';
      case 'material':
      default:
        return 'Ver material';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badgeCol = _badgeColor(context, reference.type);

    return Card(
      elevation: 0,
      margin: EdgeInsets.symmetric(
        horizontal: isCarousel ? 4 : 0,
        vertical: 4,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
          width: 1,
        ),
      ),
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: badgeCol.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _iconForType(reference.type),
                        size: 14,
                        color: badgeCol,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _badgeLabel(reference.type),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: badgeCol,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                if (reference.date != null && reference.date!.isNotEmpty)
                  Flexible(
                    child: Text(
                      reference.date!,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              reference.title,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (reference.description != null && reference.description!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Flexible(
                fit: isCarousel ? FlexFit.loose : FlexFit.loose,
                child: Text(
                  reference.description!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  maxLines: isCarousel ? 2 : 4,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                onPressed: () => onOpen(reference),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(LucideIcons.arrowUpRight, size: 14),
                label: Text(
                  _actionLabel(reference.type),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class HolmiumReferencesView extends StatelessWidget {
  const HolmiumReferencesView({
    super.key,
    required this.references,
    required this.onOpen,
  });

  final List<HolmiumReference> references;
  final Future<void> Function(HolmiumReference) onOpen;

  void _showAllModal(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.3,
          maxChildSize: 0.9,
          expand: false,
          builder: (context, scrollController) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Column(
                  children: [
                    Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.outlineVariant,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Referências da resposta',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                        IconButton(
                          icon: const Icon(LucideIcons.x, size: 20),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                    const Divider(),
                    Expanded(
                      child: ListView.separated(
                        controller: scrollController,
                        itemCount: references.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          return HolmiumReferenceCard(
                            reference: references[index],
                            onOpen: (ref) async {
                              Navigator.of(context).pop();
                              await onOpen(ref);
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (references.isEmpty) return const SizedBox.shrink();

    if (references.length == 1) {
      return HolmiumReferenceCard(
        reference: references.first,
        onOpen: onOpen,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Referências encontradas (${references.length})',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary,
                    ),
              ),
              TextButton.icon(
                onPressed: () => _showAllModal(context),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: const Icon(LucideIcons.list, size: 14),
                label: const Text(
                  'Ver todos',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 205,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: references.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              return SizedBox(
                width: 260,
                child: HolmiumReferenceCard(
                  reference: references[index],
                  onOpen: onOpen,
                  isCarousel: true,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class HolmiumProposalCard extends StatelessWidget {
  const HolmiumProposalCard({
    super.key,
    required this.proposal,
  });

  final HolmiumProposal proposal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = proposal.arguments['title'] as String? ?? proposal.tool;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant,
          width: 1,
        ),
      ),
      color: theme.colorScheme.tertiaryContainer,
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  LucideIcons.fileClock,
                  size: 16,
                  color: theme.colorScheme.onTertiaryContainer,
                ),
                const SizedBox(width: 6),
                Text(
                  'Proposta (Rascunho)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onTertiaryContainer,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.tertiaryContainer,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Pendente',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onTertiaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              title,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onTertiaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Rascunho gerado pelo assistente. Apenas líderes e professores autorizados podem revisar e publicar alterações na gestão da turma.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onTertiaryContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
