import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../services/app_version.dart';
import '../services/home_feed.dart';
import 'edu_animated_icon.dart';

class HomeFeedCarousel extends StatefulWidget {
  const HomeFeedCarousel({super.key, required this.items});
  final List<HomeFeedItem> items;

  @override
  State<HomeFeedCarousel> createState() => _HomeFeedCarouselState();
}

class _HomeFeedCarouselState extends State<HomeFeedCarousel> {
  final PageController _pageController = PageController(viewportFraction: 0.92);
  int _page = 0;
  Timer? _autoPlayTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _startAutoPlay();
    });
  }

  void _startAutoPlay() {
    _autoPlayTimer?.cancel();
    if (widget.items.length <= 1) return;
    if (!mounted) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;

    _autoPlayTimer = Timer.periodic(const Duration(seconds: 4), (timer) {
      if (!mounted || !_pageController.hasClients) return;
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
        timer.cancel();
        return;
      }
      final nextPage = (_page + 1) % widget.items.length;
      _pageController.animateToPage(
        nextPage,
        duration: const Duration(milliseconds: 650),
        curve: Curves.easeInOutCubicEmphasized,
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _autoPlayTimer?.cancel();
      _autoPlayTimer = null;
    } else if ((_autoPlayTimer == null || !_autoPlayTimer!.isActive) &&
        widget.items.length > 1) {
      _startAutoPlay();
    }
  }

  @override
  void didUpdateWidget(covariant HomeFeedCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length) {
      _startAutoPlay();
    }
  }

  @override
  void dispose() {
    _autoPlayTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  String _formatRelativeDate(DateTime? dt) {
    if (dt == null) return '';
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inDays == 0) return 'Hoje';
    if (diff.inDays == 1) return 'Ontem';
    if (diff.inDays > 1 && diff.inDays <= 7) return 'Há ${diff.inDays} dias';
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
  }

  void _handleCardTap(
      BuildContext context, HomeFeedItem item, String dateLabel) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    switch (item.kind) {
      case HomeFeedKind.update:
        AppUpdateService.showWhatsNewDialog(context);
        break;

      case HomeFeedKind.notice:
        showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          builder: (sheetContext) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color:
                              scheme.tertiaryContainer.withValues(alpha: 0.8),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(LucideIcons.bell,
                                size: 12, color: scheme.onTertiaryContainer),
                            const SizedBox(width: 4),
                            Text(
                              'Aviso',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: scheme.onTertiaryContainer,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      if (dateLabel.isNotEmpty)
                        Text(
                          dateLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    item.title,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 16),
                  SelectableText(
                    item.body,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      height: 1.5,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (item.roomId != null && item.roomId!.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          context.push(
                            '/subjects/${Uri.encodeComponent(item.roomId!)}/notices',
                          );
                        },
                        icon: const Icon(LucideIcons.bellRing, size: 16),
                        label: const Text('Ver todos os avisos da turma'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
        break;

      case HomeFeedKind.material:
        if (item.subjectId != null) {
          final query = item.roomId != null && item.roomId!.isNotEmpty
              ? '?roomId=${Uri.encodeQueryComponent(item.roomId!)}'
              : '';
          context.push(
            '/subject/${Uri.encodeComponent(item.subjectId!)}$query',
            extra: {
              if (item.roomId != null) 'roomId': item.roomId,
            },
          );
        } else {
          showModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            isScrollControlled: true,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            builder: (sheetContext) => SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color:
                                scheme.primaryContainer.withValues(alpha: 0.75),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              EduAnimatedIcon(
                                iconName: 'file-document-plus-filled',
                                size: 12,
                                color: scheme.onPrimaryContainer,
                                replayOnTap: true,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Material',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: scheme.onPrimaryContainer,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        if (dateLabel.isNotEmpty)
                          Text(
                            dateLabel,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      item.title,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 16),
                    SelectableText(
                      item.body,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        height: 1.5,
                        color: scheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final largeText = scaler.scale(12.5) > 15;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: largeText
                ? 36 +
                    scaler.scale(9.5) * 1.5 +
                    scaler.scale(10) * 1.5 +
                    scaler.scale(12.5) * 3.1 +
                    scaler.scale(10.5) * 2.8
                : 94,
            child: PageView.builder(
              key: const ValueKey('home-feed-carousel'),
              controller: _pageController,
              padEnds: false,
              itemCount: widget.items.length,
              onPageChanged: (page) => setState(() => _page = page),
              itemBuilder: (context, index) {
                final item = widget.items[index];
                final dateLabel = _formatRelativeDate(item.createdAt);

                final String tagLabel;
                final Color tagBg;
                final Color tagFg;
                final Widget tagIcon;
                final String actionLabel;

                switch (item.kind) {
                  case HomeFeedKind.notice:
                    tagLabel = 'Aviso';
                    tagBg = scheme.tertiaryContainer.withValues(alpha: 0.85);
                    tagFg = scheme.onTertiaryContainer;
                    tagIcon = Icon(LucideIcons.bell, size: 10.5, color: tagFg);
                    actionLabel = 'Ver aviso';
                    break;
                  case HomeFeedKind.update:
                    tagLabel = 'Novidade';
                    tagBg = scheme.secondaryContainer.withValues(alpha: 0.85);
                    tagFg = scheme.onSecondaryContainer;
                    tagIcon =
                        Icon(LucideIcons.sparkles, size: 10.5, color: tagFg);
                    actionLabel = 'Ver o que mudou';
                    break;
                  case HomeFeedKind.material:
                    tagLabel = 'Material';
                    tagBg = scheme.primaryContainer.withValues(alpha: 0.75);
                    tagFg = scheme.onPrimaryContainer;
                    tagIcon = EduAnimatedIcon(
                      iconName: 'file-document-plus-filled',
                      size: 11,
                      color: tagFg,
                      replayOnTap: true,
                    );
                    actionLabel = item.subjectId == null
                        ? 'Ver resumo'
                        : 'Abrir disciplina';
                    break;
                }

                final tag = Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: tagBg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      tagIcon,
                      const SizedBox(width: 4.5),
                      Text(
                        tagLabel,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: tagFg,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ],
                  ),
                );
                final date = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.clock,
                        size: 10,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.7)),
                    const SizedBox(width: 3.5),
                    Text(
                      dateLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                );

                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Material(
                    color: Colors.transparent,
                    elevation: 0,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => _handleCardTap(context, item, dateLabel),
                      child: Container(
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color:
                                scheme.outlineVariant.withValues(alpha: 0.28),
                            width: 1.0,
                          ),
                        ),
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 7),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (largeText)
                              Wrap(spacing: 8, runSpacing: 2, children: [
                                tag,
                                if (dateLabel.isNotEmpty) date,
                              ])
                            else
                              Row(children: [
                                tag,
                                const Spacer(),
                                if (dateLabel.isNotEmpty) date,
                              ]),
                            const SizedBox(height: 3),
                            Expanded(
                              child: Text(
                                item.title,
                                maxLines: largeText ? 2 : 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: scheme.onSurface,
                                  fontSize: 12.5,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                            Text(
                              item.body,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontSize: 10.5,
                                height: 1.15,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    actionLabel,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: scheme.primary,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 10.5,
                                      letterSpacing: 0.1,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(LucideIcons.arrowRight,
                                    size: 11.5, color: scheme.primary),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (widget.items.length > 1) ...[
            const SizedBox(height: 5),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                widget.items.length,
                (i) => AnimatedContainer(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 250),
                  curve: Curves.easeInOut,
                  margin: const EdgeInsets.symmetric(horizontal: 2.5),
                  width: _page == i ? 16 : 4,
                  height: 4,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(2),
                    color: _page == i
                        ? scheme.primary
                        : scheme.outlineVariant.withValues(alpha: 0.35),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
