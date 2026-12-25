import 'dart:convert';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:share_plus/share_plus.dart';

import '../services/material_files.dart';
import '../services/office_reader.dart';
import '../services/text_cleaner.dart';
import '../widgets/office_preview_widget.dart';

enum FileClass { pdf, image, office, plainText, legacy }

FileClass classify(String mimeType, String fileName) {
  final ext = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : '';
  if (mimeType == 'application/pdf' || ext == 'pdf') return FileClass.pdf;
  if (mimeType.startsWith('image/') || ['png', 'jpg', 'jpeg', 'webp'].contains(ext)) return FileClass.image;
  if (mimeType == 'text/plain' || ext == 'txt' || ext == 'md') return FileClass.plainText;
  if (['docx', 'pptx', 'xlsx', 'odt'].contains(ext) ||
      mimeType.contains('officedocument') ||
      mimeType.contains('oasis.opendocument')) {
    return FileClass.office;
  }
  if (['doc', 'xls', 'ppt', 'key'].contains(ext) ||
      mimeType == 'application/msword' ||
      mimeType == 'application/vnd.ms-excel' ||
      mimeType == 'application/vnd.ms-powerpoint') {
    return FileClass.legacy;
  }
  return FileClass.legacy;
}

class DocumentViewerScreen extends StatefulWidget {
  const DocumentViewerScreen({
    super.key,
    required this.title,
    required this.subjectName,
    this.kind = '',
    this.uploadDate = '',
    this.fileSize = '',
    this.fileUrl,
    this.fileRef,
    this.initialLoaded,
  });

  final String title, subjectName, kind, uploadDate, fileSize;
  final String? fileUrl;
  final MaterialFileRef? fileRef;
  final LoadedMaterialFile? initialLoaded;

  @override State<DocumentViewerScreen> createState() => _DocumentViewerScreenState();
}

class _DocumentViewerScreenState extends State<DocumentViewerScreen> {
  late final PdfViewerController _pdfController;
  Future<LoadedMaterialFile>? _loading;
  bool _busy = false;
  String get _metadata {
    bool present(String value) {
      final normalized = value.trim().toLowerCase();
      return normalized.isNotEmpty && normalized != 'não informado' && normalized != 'não informada';
    }
    final date = widget.uploadDate.trim();
    final size = widget.fileSize.trim();
    return [if (present(date)) 'Publicado em $date', if (present(size)) size].join(' • ');
  }
  MaterialFileRef? get _ref => widget.fileRef ?? (widget.fileUrl == null ? null :
    MaterialFileRef(materialId: '', roomId: '', subjectId: '', legacyUrl: widget.fileUrl));
  @override void initState() {
    super.initState();
    _pdfController = PdfViewerController();
    _reload();
  }
  @override void didUpdateWidget(covariant DocumentViewerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.fileRef != oldWidget.fileRef || widget.fileUrl != oldWidget.fileUrl ||
        widget.initialLoaded != oldWidget.initialLoaded) {
      _reload();
    }
  }
  void _reload() {
    if (widget.initialLoaded != null) {
      _loading = Future.value(widget.initialLoaded);
      return;
    }
    final ref = _ref;
    _loading = ref != null && (ref.isPrivate || MaterialFiles.validatedUrl(ref.legacyUrl) != null)
      ? MaterialFiles.load(ref) : null;
  }
  void _retry() => setState(_reload);
  void _message(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
  Future<void> _download(LoadedMaterialFile file) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final ext = MaterialFiles.types.entries
          .firstWhere((e) => e.value == file.mimeType,
              orElse: () => MapEntry(file.fileName.split('.').last, file.mimeType))
          .key;
      final name = file.fileName.replaceAll(RegExp(r'[/\\\x00-\x1f\x7f]'), '_');
      final base = name.toLowerCase().endsWith('.$ext') ? name.substring(0, name.length - ext.length - 1) : name;
      final result = await FileSaver.instance.saveAs(name: base, bytes: file.bytes,
        fileExtension: ext, mimeType: MimeType.custom, customMimeType: file.mimeType);
      if (result != null) _message(kIsWeb ? 'Download solicitado ao navegador.' : 'Arquivo exportado.');
    } catch (_) { _message('Não foi possível baixar o arquivo.'); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _share(LoadedMaterialFile file, BuildContext buttonContext) async {
    if (_busy) return;
    final box = buttonContext.findRenderObject() as RenderBox?;
    final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    setState(() => _busy = true);
    try {
      await SharePlus.instance.share(ShareParams(files: [XFile.fromData(file.bytes, mimeType: file.mimeType)],
        fileNameOverrides: [file.fileName], sharePositionOrigin: origin));
    } catch (_) { _message('Não foi possível compartilhar o arquivo.'); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  Widget _buildPdfZoomControls(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 3,
      borderRadius: BorderRadius.circular(24),
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.95),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Diminuir zoom',
              icon: const Icon(LucideIcons.minus, size: 18),
              onPressed: () {
                if (_pdfController.isReady) {
                  try {
                    _pdfController.zoomDown();
                  } catch (_) {}
                }
              },
            ),
            SizedBox(
              width: 48,
              child: ListenableBuilder(
                listenable: _pdfController,
                builder: (context, _) {
                  int percent = 100;
                  if (_pdfController.isReady) {
                    try {
                      percent = (_pdfController.currentZoom * 100).round();
                    } catch (_) {
                      percent = 100;
                    }
                  }
                  return Text(
                    '$percent%',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'PlusJakartaSans',
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  );
                },
              ),
            ),
            IconButton(
              tooltip: 'Aumentar zoom',
              icon: const Icon(LucideIcons.plus, size: 18),
              onPressed: () {
                if (_pdfController.isReady) {
                  try {
                    _pdfController.zoomUp();
                  } catch (_) {}
                }
              },
            ),
            Container(
              width: 1,
              height: 18,
              color: scheme.outlineVariant.withValues(alpha: 0.6),
              margin: const EdgeInsets.symmetric(horizontal: 2),
            ),
            IconButton(
              tooltip: 'Ajustar à largura',
              icon: const Icon(LucideIcons.maximize2, size: 18),
              onPressed: () {
                if (_pdfController.isReady) {
                  try {
                    final matrix = _pdfController.calcMatrixFitWidthForPage(
                      pageNumber: _pdfController.pageNumber ?? 1,
                    );
                    if (matrix != null) {
                      _pdfController.goTo(matrix);
                    } else {
                      _pdfController.setZoom(_pdfController.centerPosition, 1.0);
                    }
                  } catch (_) {}
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _render(LoadedMaterialFile loaded) {
    final fileClass = classify(loaded.mimeType, loaded.fileName);
    switch (fileClass) {
      case FileClass.pdf:
        return Stack(
          children: [
            PdfViewer.data(
              loaded.bytes,
              sourceName: loaded.fileName,
              controller: _pdfController,
              params: PdfViewerParams(
                onGeneralTap: (context, controller, details) {
                  if (details.type == PdfViewerGeneralTapType.doubleTap) {
                    try {
                      final fitMatrix = controller.calcMatrixFitWidthForPage(
                        pageNumber: controller.pageNumber ?? 1,
                      );
                      final fitZoom = fitMatrix != null ? fitMatrix.zoom : 1.0;
                      final isZoomed = controller.currentZoom > fitZoom * 1.15;
                      if (!isZoomed) {
                        final targetZoom = (fitZoom * 2.0).clamp(fitZoom * 1.25, 5.0);
                        controller.zoomOnLocalPosition(
                          localPosition: details.localPosition,
                          newZoom: targetZoom,
                        );
                      } else {
                        if (fitMatrix != null) {
                          controller.goTo(fitMatrix);
                        } else {
                          controller.setZoom(controller.centerPosition, 1.0);
                        }
                      }
                      return true;
                    } catch (_) {
                      return false;
                    }
                  }
                  return false;
                },
              ),
            ),
            Positioned(
              bottom: 12,
              left: 0,
              right: 0,
              child: Center(
                child: _buildPdfZoomControls(context),
              ),
            ),
          ],
        );
      case FileClass.image:
        return InteractiveViewer(minScale: 0.5, maxScale: 5,
          child: Center(child: Image.memory(loaded.bytes, fit: BoxFit.contain, cacheWidth: 2048,
            errorBuilder: (context, error, stackTrace) => const Text('Imagem inválida.'))));
      case FileClass.office:
        return FutureBuilder<OfficeDocument>(
          future: OfficeReader.readCached(
            cacheKey: '${loaded.fileName}:${loaded.bytes.length}',
            bytes: loaded.bytes,
            mimeType: loaded.mimeType,
          ),
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.alertCircle, size: 44, color: Theme.of(context).colorScheme.error),
                      const SizedBox(height: 12),
                      const Text(
                        'Não foi possível carregar a pré-visualização simplificada.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontFamily: 'PlusJakartaSans', fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Ocorreu uma falha ao processar o arquivo.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 20),
                      TextButton.icon(
                        onPressed: _retry,
                        icon: const Icon(LucideIcons.rotateCw, size: 16),
                        label: const Text('Tentar novamente'),
                      ),
                    ],
                  ),
                ),
              );
            }
            return OfficeDocumentView(
              doc: snapshot.requireData,
            );
          },
        );
      case FileClass.plainText:
        String text;
        try {
          text = utf8.decode(loaded.bytes);
        } catch (_) {
          text = latin1.decode(loaded.bytes);
        }
        return PlainTextView(text: text);
      case FileClass.legacy:
        return LegacyFallbackView(
          fileName: loaded.fileName,
        );
    }
  }
  @override Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(TextCleaner.singleLine(widget.title), maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: SafeArea(child: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: Row(children: [
          Icon(LucideIcons.fileText, color: scheme.primary), const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.subjectName),
            if (_metadata.isNotEmpty)
              Text(_metadata, style: Theme.of(context).textTheme.bodySmall),
          ])),
        ])),
        const Divider(height: 1),
        Expanded(child: _loading == null
          ? const Center(child: Text('Arquivo original indisponível. Solicite o arquivo ao professor.'))
          : FutureBuilder<LoadedMaterialFile>(future: _loading, builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
              if (snapshot.hasError) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Não foi possível carregar o arquivo.', textAlign: TextAlign.center),
                      const SizedBox(height: 8),
                      TextButton(onPressed: _retry, child: const Text('Tentar novamente')),
                    ],
                  ),
                );
              }
              final loaded = snapshot.requireData;
              return Column(children: [
                if (loaded.fromCache) ...[const Text('Cópia offline')],
                Expanded(child: _render(loaded)),
                SafeArea(child: Padding(padding: const EdgeInsets.all(8), child: Wrap(spacing: 8, children: [
                  OutlinedButton.icon(onPressed: _busy ? null : () => _download(loaded),
                    icon: const Icon(LucideIcons.download), label: const Text('Download')),
                  Builder(builder: (ctx) => OutlinedButton.icon(onPressed: _busy ? null : () => _share(loaded, ctx),
                    icon: const Icon(LucideIcons.share2), label: const Text('Compartilhar'))),
                ]))),
              ]);
            })),
      ])),
    );
  }
}
