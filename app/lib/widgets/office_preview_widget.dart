import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../services/office_reader.dart';

class OfficeDocumentView extends StatefulWidget {
  final OfficeDocument doc;

  const OfficeDocumentView({
    super.key,
    required this.doc,
  });

  @override
  State<OfficeDocumentView> createState() => _OfficeDocumentViewState();
}

class _OfficeDocumentViewState extends State<OfficeDocumentView> {
  int _currentSlide = 0;
  int _currentSheet = 0;
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Widget _buildWarningBanner(ColorScheme scheme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.info, size: 16, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              widget.doc.warning,
              style: TextStyle(
                fontFamily: 'PlusJakartaSans',
                fontSize: 12,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // SLIDES VIEW
  // ---------------------------------------------------------------------------
  Widget _buildSlidesView(ColorScheme scheme) {
    final slides = widget.doc.slides ?? [];
    if (slides.isEmpty) {
      return const Center(child: Text('Nenhum slide encontrado na apresentação.'));
    }

    final total = slides.length;

    return Column(
      children: [
        _buildWarningBanner(scheme),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: 'Slide anterior',
                icon: const Icon(LucideIcons.chevronLeft),
                onPressed: _currentSlide > 0
                    ? () {
                        _pageController.previousPage(
                          duration: const Duration(milliseconds: 250),
                          curve: Curves.easeInOut,
                        );
                      }
                    : null,
              ),
              Text(
                'Slide ${_currentSlide + 1} de $total',
                style: const TextStyle(
                  fontFamily: 'PlusJakartaSans',
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
              IconButton(
                tooltip: 'Próximo slide',
                icon: const Icon(LucideIcons.chevronRight),
                onPressed: _currentSlide < total - 1
                    ? () {
                        _pageController.nextPage(
                          duration: const Duration(milliseconds: 250),
                          curve: Curves.easeInOut,
                        );
                      }
                    : null,
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: PageView.builder(
            controller: _pageController,
            itemCount: total,
            onPageChanged: (i) => setState(() => _currentSlide = i),
            itemBuilder: (context, index) {
              final slide = slides[index];
              return SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: scheme.outlineVariant),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (slide.title != null) ...[
                          Text(
                            slide.title!,
                            style: const TextStyle(
                              fontFamily: 'PlusJakartaSans',
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Divider(),
                          const SizedBox(height: 12),
                        ],
                        ...slide.blocks.map((block) => _buildBlock(block, scheme)),
                        if (slide.notes != null) ...[
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(LucideIcons.fileText, size: 14, color: scheme.primary),
                                    const SizedBox(width: 6),
                                    const Text(
                                      'Notas do slide',
                                      style: TextStyle(
                                        fontFamily: 'PlusJakartaSans',
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(slide.notes!, style: const TextStyle(fontSize: 13)),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // SHEET VIEW
  // ---------------------------------------------------------------------------
  Widget _buildSheetView(ColorScheme scheme) {
    final sheets = widget.doc.sheets ?? [];
    if (sheets.isEmpty) {
      return const Center(child: Text('Nenhuma planilha encontrada.'));
    }

    final currentSheet = sheets[_currentSheet];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildWarningBanner(scheme),
        if (sheets.length > 1)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: List.generate(sheets.length, (i) {
                final isSelected = i == _currentSheet;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(sheets[i].name),
                    selected: isSelected,
                    onSelected: (val) {
                      if (val) setState(() => _currentSheet = i);
                    },
                  ),
                );
              }),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                currentSheet.name,
                style: const TextStyle(
                  fontFamily: 'PlusJakartaSans',
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
              if (currentSheet.truncated)
                Text(
                  'Limite de 500 linhas atingido',
                  style: TextStyle(
                    fontFamily: 'PlusJakartaSans',
                    color: scheme.error,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.vertical,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Builder(
                  builder: (context) {
                    final rows = currentSheet.rows;
                    if (rows.isEmpty) return const SizedBox.shrink();
                    int maxCols = 0;
                    for (final r in rows) {
                      if (r.length > maxCols) maxCols = r.length;
                    }
                    if (maxCols == 0) return const SizedBox.shrink();

                    return Table(
                      defaultColumnWidth: const IntrinsicColumnWidth(),
                      border: TableBorder.all(color: scheme.outlineVariant, width: 0.8),
                      children: rows.map((row) {
                        final padded = row.length < maxCols
                            ? [...row, ...List.filled(maxCols - row.length, '')]
                            : row;
                        return TableRow(
                          children: padded.map((cell) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              child: Text(
                                cell,
                                style: const TextStyle(
                                  fontFamily: 'PlusJakartaSans',
                                  fontSize: 13,
                                ),
                              ),
                            );
                          }).toList(),
                        );
                      }).toList(),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TEXT VIEW (DOCX / ODT / TXT)
  // ---------------------------------------------------------------------------
  Widget _buildTextView(ColorScheme scheme) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildWarningBanner(scheme),
          if (widget.doc.title != null && widget.doc.blocks.firstOrNull?.text != widget.doc.title) ...[
            Text(
              widget.doc.title!,
              style: const TextStyle(
                fontFamily: 'PlusJakartaSans',
                fontWeight: FontWeight.bold,
                fontSize: 20,
              ),
            ),
            const SizedBox(height: 16),
          ],
          ...widget.doc.blocks.map((block) => _buildBlock(block, scheme)),
        ],
      ),
    );
  }

  Widget _buildBlock(OfficeBlock block, ColorScheme scheme) {
    switch (block.type) {
      case OfficeBlockType.title:
        final fontSize = block.level == 1 ? 20.0 : (block.level == 2 ? 17.0 : 15.0);
        return Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 6),
          child: Text(
            block.text,
            style: TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontWeight: FontWeight.bold,
              fontSize: fontSize,
              color: scheme.onSurface,
            ),
          ),
        );
      case OfficeBlockType.bullet:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 8),
                child: Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  block.text,
                  style: TextStyle(
                    fontFamily: 'PlusJakartaSans',
                    fontSize: 14,
                    height: 1.4,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        );
      case OfficeBlockType.paragraph:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            block.text,
            style: TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: 14,
              height: 1.4,
              fontWeight: block.isBold ? FontWeight.bold : FontWeight.normal,
              fontStyle: block.isItalic ? FontStyle.italic : FontStyle.normal,
              color: scheme.onSurface,
            ),
          ),
        );
      case OfficeBlockType.table:
        final table = block.table;
        if (table == null || table.rows.isEmpty) return const SizedBox.shrink();
        int maxCols = 0;
        for (final r in table.rows) {
          if (r.length > maxCols) maxCols = r.length;
        }
        if (maxCols == 0) return const SizedBox.shrink();

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              border: TableBorder.all(color: scheme.outlineVariant, width: 0.8),
              children: table.rows.map((row) {
                final padded = row.length < maxCols
                    ? [...row, ...List.filled(maxCols - row.length, '')]
                    : row;
                return TableRow(
                  children: padded.map((cell) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      child: Text(
                        cell,
                        style: const TextStyle(
                          fontFamily: 'PlusJakartaSans',
                          fontSize: 13,
                        ),
                      ),
                    );
                  }).toList(),
                );
              }).toList(),
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    switch (widget.doc.kind) {
      case OfficeKind.slides:
        return _buildSlidesView(scheme);
      case OfficeKind.sheet:
        return _buildSheetView(scheme);
      case OfficeKind.text:
        return _buildTextView(scheme);
    }
  }
}

class PlainTextView extends StatelessWidget {
  final String text;

  const PlainTextView({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: SelectableText(
        text,
        style: TextStyle(
          fontFamily: 'PlusJakartaSans',
          fontSize: 14,
          height: 1.5,
          color: scheme.onSurface,
        ),
      ),
    );
  }
}

class LegacyFallbackView extends StatelessWidget {
  final String fileName;
  final VoidCallback? onAskTeacher;

  const LegacyFallbackView({
    super.key,
    required this.fileName,
    this.onAskTeacher,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ext = fileName.contains('.') ? fileName.split('.').last.toUpperCase() : 'LEGADO';

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.fileQuestion, size: 56, color: scheme.primary),
            const SizedBox(height: 16),
            Text(
              'Formato .$ext',
              style: const TextStyle(
                fontFamily: 'PlusJakartaSans',
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Este formato não é exibido no app. Baixe ou compartilhe para abrir onde preferir.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'PlusJakartaSans',
                fontSize: 14,
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            if (onAskTeacher != null) ...[
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: onAskTeacher,
                icon: const Icon(LucideIcons.messageSquare, size: 16),
                label: const Text('Pedir ao professor (PDF)'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
