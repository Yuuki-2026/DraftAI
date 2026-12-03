import '../../notes/presentation/media_widgets.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/presentation/design.dart';
import '../../../core/presentation/strings.dart';
import '../../notes/domain/entities.dart';
import '../../notes/domain/ports.dart';
import '../../notes/presentation/controller.dart';
import '../../ai/presentation/connection_dialog.dart';
import '../domain/source_analysis_limits.dart';
import '../domain/capture_batch.dart';
import 'source_review.dart';

class CapturePage extends ConsumerStatefulWidget {
  final CaptureSource source;
  const CapturePage({super.key, this.source = CaptureSource.gallery});
  @override
  ConsumerState<CapturePage> createState() => _CaptureState();
}

class _CaptureState extends ConsumerState<CapturePage> {
  List<PickedFile> files = [];
  final analyzedDrafts = <PickedFile, SourceDraft>{};
  final manualDrafts = <PickedFile, SourceDraft>{};
  bool busy = false;
  int index = 0;
  final pages = PageController();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _pick(widget.source));
  }

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  Future<void> _pick(CaptureSource source) async {
    if (busy) return;
    setState(() => busy = true);
    await runAction(context, () async {
      await _appendFiles(source);
    });
    if (mounted) setState(() => busy = false);
  }

  Future<List<PickedFile>> _appendFiles(CaptureSource source) async {
    final added = await ref.read(mediaPort).pick(source);
    if (!mounted || added.isEmpty) return const [];
    final batch = CaptureBatch.add(files, added);
    setState(() => files = batch);
    return added;
  }

  Future<void> _analyze() async {
    if (busy || files.isEmpty) return;
    final pendingFiles = files
        .where((file) => !analyzedDrafts.containsKey(file))
        .toList();
    if (pendingFiles.isEmpty) {
      await _review(files.map((file) => analyzedDrafts[file]!).toList());
      return;
    }
    final service = ref.read(aiPort);
    if (!service.configured) {
      if (service is! AiConnection ||
          !await connectAiDialog(context, service as AiConnection)) {
        return;
      }
      if (!mounted) return;
    }
    if (pendingFiles.any(SourceAnalysisLimits.isAudio) &&
        service is AiConnection &&
        (service as AiConnection).provider != AiProvider.openAi) {
      message(
        context,
        tr(context, 'Conecta OpenAI para analizar grabaciones.'),
      );
      return;
    }
    setState(() => busy = true);
    await runAction(context, () async {
      final groups = sourceGroups(pendingFiles);
      final pdfHint = pendingFiles.any(SourceAnalysisLimits.isPdf)
          ? tr(
              context,
              'De cada PDF se enviarán como imágenes hasta las primeras {pages} páginas.',
            ).replaceFirst('{pages}', '${SourceAnalysisLimits.pdfPages}')
          : '';
      final audioHint = pendingFiles.any(SourceAnalysisLimits.isAudio)
          ? tr(
              context,
              'El audio se enviará a OpenAI para transcribirlo. La transcripción y el análisis pueden consumir cuota.',
            )
          : '';
      final consent =
          tr(
                context,
                'Se enviarán {sources} fuentes, los nombres de tus carpetas y los títulos y temas de tus apuntes al servicio de IA. Se procesarán en {groups} grupos. Revisarás cada destino antes de guardar.',
              )
              .replaceFirst('{sources}', '${pendingFiles.length}')
              .replaceFirst('{groups}', '${groups.length}');
      if (!await confirm(
        context,
        'Analizar fuentes',
        [
          consent,
          if (pdfHint.isNotEmpty) pdfHint,
          if (audioHint.isNotEmpty) audioHint,
        ].join('\n\n'),
      )) {
        return;
      }
      if (!mounted) return;
      final lib = ref.read(libraryProvider).value ?? const Library([], [], []);
      final results = await Navigator.push<List<SourceDraft>>(
        context,
        MaterialPageRoute(
          builder: (_) => SourceAnalysisPage(groups: groups, library: lib),
        ),
      );
      if (results != null && mounted) {
        for (final draft in results) {
          analyzedDrafts[draft.file] = draft;
        }
        await _review(files.map((file) => analyzedDrafts[file]!).toList());
      }
    });
    if (mounted) setState(() => busy = false);
  }

  Future<void> _manual() async {
    final lib = ref.read(libraryProvider).value ?? const Library([], [], []);
    SourceDraft draftFor(PickedFile file) =>
        manualDrafts.putIfAbsent(file, () => SourceDraft.manual(file, lib));
    final drafts = files.map(draftFor).toList();
    await _review(
      drafts,
      manual: true,
      onAddPhotos: () async {
        final added = await _appendFiles(CaptureSource.gallery);
        if (!mounted) return const [];
        final newDrafts = added.map(draftFor).toList();
        drafts.addAll(newDrafts);
        return newDrafts;
      },
    );
  }

  Future<void> _review(
    List<SourceDraft> drafts, {
    bool manual = false,
    Future<List<SourceDraft>> Function()? onAddPhotos,
  }) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => SourceReviewPage(
          manual: manual,
          drafts: drafts,
          onAddPhotos: onAddPhotos,
        ),
      ),
    );
    if (!mounted) return;
    setState(() {
      final saved = drafts
          .where((draft) => draft.saved)
          .map((d) => d.file)
          .toSet();
      files.removeWhere(saved.contains);
      for (final file in saved) {
        analyzedDrafts.remove(file);
        manualDrafts.remove(file);
      }
      index = 0;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr(context, 'Captura'))),
    body: SafeArea(
      child: ResponsiveBody(
        maxWidth: 760,
        child: ListView(
          children: [
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    tr(
                      context,
                      files.isEmpty
                          ? 'Añade una fuente para comenzar'
                          : 'Fuentes añadidas',
                    ),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (files.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Pill(
                      '${files.length} ${tr(context, files.length == 1 ? 'elemento' : 'elementos')}',
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),
            Text(
              tr(
                context,
                files.isEmpty
                    ? '¿Qué quieres añadir?'
                    : '¿Dónde irán tus fuentes?',
              ),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              tr(
                context,
                files.isEmpty
                    ? 'Selecciona imágenes o archivos para organizarlos en tus apuntes.'
                    : 'Asigna cada fuente a una carpeta y a un apunte.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            if (files.isNotEmpty)
              Surface(
                radius: 16,
                child: Column(
                  children: [
                    SizedBox(
                      height: 210,
                      child: PageView.builder(
                        controller: pages,
                        itemCount: files.length,
                        onPageChanged: (i) => setState(() => index = i),
                        itemBuilder: (_, i) => Stack(
                          children: [
                            Center(
                              child: files[i].mime.startsWith('image/')
                                  ? GestureDetector(
                                      onTap: () =>
                                          previewPickedFile(context, files[i]),
                                      child: Image.memory(
                                        files[i].bytes,
                                        fit: BoxFit.contain,
                                        cacheWidth: 900,
                                      ),
                                    )
                                  : GestureDetector(
                                      onTap: () =>
                                          previewPickedFile(context, files[i]),
                                      child: Icon(
                                        SourceAnalysisLimits.isAudio(files[i])
                                            ? Icons.audiotrack_outlined
                                            : files[i].mime == 'application/pdf'
                                            ? Icons.picture_as_pdf_outlined
                                            : Icons.text_snippet_outlined,
                                        size: 64,
                                      ),
                                    ),
                            ),
                            Positioned(
                              right: 0,
                              top: 0,
                              child: IconButton(
                                tooltip: tr(context, 'Quitar adjunto'),
                                onPressed: busy
                                    ? null
                                    : () => setState(() {
                                        final removed = files.removeAt(i);
                                        analyzedDrafts.remove(removed);
                                        manualDrafts.remove(removed);
                                        index = index.clamp(
                                          0,
                                          files.isEmpty ? 0 : files.length - 1,
                                        );
                                      }),
                                icon: const Icon(Icons.close),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Meta(
                      '${index + 1} / ${files.length} ${tr(context, 'fuentes')}',
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 20),
            Surface(
              radius: 16,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.auto_awesome_outlined),
                title: Text(
                  tr(context, 'Déjalo a la IA'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  tr(context, 'Contenido y destino sugerido por fuente'),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: busy || files.isEmpty ? null : _analyze,
              ),
            ),
            const SizedBox(height: 12),
            Surface(
              radius: 16,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.folder_outlined),
                title: Text(
                  tr(context, 'Hazlo tú'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  tr(
                    context,
                    files.length > 1
                        ? 'Elige carpeta y apunte por archivo o para todo el lote.'
                        : 'Elige carpeta y apunte.',
                  ),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: busy || files.isEmpty ? null : _manual,
              ),
            ),
            const SizedBox(height: 12),
            Meta(
              tr(
                context,
                'Hasta 20 fuentes por lote. La IA admite grupos de hasta 5 fuentes y 10 MB. Lee hasta dos páginas por PDF.',
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (widget.source == CaptureSource.camera)
                  OutlinedButton.icon(
                    onPressed: busy || !CaptureBatch.canAdd(files)
                        ? null
                        : () => _pick(CaptureSource.camera),
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: Text(
                      tr(
                        context,
                        files.isEmpty ? 'Tomar una foto' : 'Tomar otra foto',
                      ),
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => _pick(CaptureSource.gallery),
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(
                    tr(
                      context,
                      files.isEmpty
                          ? 'Elegir imágenes'
                          : widget.source == CaptureSource.camera
                          ? 'Añadir de la galería'
                          : 'Añadir otra',
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => _pick(CaptureSource.files),
                  icon: const Icon(Icons.attach_file),
                  label: Text(tr(context, 'Seleccionar archivos')),
                ),
                TextButton(
                  onPressed: busy ? null : () => Navigator.pop(context),
                  child: Text(tr(context, 'Descartar lote')),
                ),
              ],
            ),
            if (busy) const LinearProgressIndicator(),
            const SizedBox(height: 24),
          ],
        ),
      ),
    ),
  );
}
