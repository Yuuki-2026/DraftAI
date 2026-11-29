import 'dart:convert';
import 'dart:io';

import 'package:draft_ai/core/presentation/design.dart';
import 'package:draft_ai/core/security/secure_store.dart';
import 'package:draft_ai/features/capture/data/local_media_repository.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/domain/note_document.dart';
import 'package:draft_ai/features/notes/domain/ports.dart';
import 'package:draft_ai/features/notes/domain/use_cases.dart';
import 'package:draft_ai/features/notes/presentation/controller.dart';
import 'package:draft_ai/features/notes/presentation/note_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart' as q;
// Mock the native clipboard bridge in Flutter tests.
// ignore: experimental_member_use
import 'package:flutter_quill/internal.dart'
    show QuillNativeBridge, QuillNativeBridgeFeature, QuillNativeProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ai_adapter_test.dart' show IdentityStub;
import 'support/memory_notes.dart';

final _image = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAACgAAAAYCAIAAAAH5iiXAAAAKElEQVR4nGMIKJgwIIhh1OJRi0ctHrV41OJRi0ctHrV41OJRi4ePxQBOHew9RmApdgAAAABJRU5ErkJggg==',
);

const _clipboard = MethodChannel('draftai/clipboard');

class _TextOnlyBridge extends Fake implements QuillNativeBridge {
  @override
  Future<bool> isSupported(QuillNativeBridgeFeature feature) async => false;
}

class _TestMedia extends Fake implements MediaRepository {
  final bool hasImage;
  _TestMedia(this.hasImage);
  @override
  Future<List<PickedFile>> pick(CaptureSource source) async {
    expect(source, CaptureSource.clipboard);
    return hasImage ? [PickedFile('imagen.png', 'image/png', _image)] : [];
  }

  @override
  Future<Attachment> store(PickedFile file) async =>
      Attachment('image', file.name, file.mime);

  @override
  Future<Uint8List> read(Attachment attachment) async => _image;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  test('el portapapeles valida PNG y lo guarda como adjunto cifrado', () async {
    final root = await Directory.systemTemp.createTemp('draftai_clipboard');
    addTearDown(() => root.delete(recursive: true));
    final media = LocalMediaRepository(
      root,
      root,
      await VaultCipher.open(MemorySecureStore()),
      () => 'clip',
    );
    final messenger = binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(_clipboard, null));

    messenger.setMockMethodCallHandler(_clipboard, (call) async {
      expect(call.method, 'readImage');
      return _image;
    });
    final file = (await media.pick(CaptureSource.clipboard)).single;
    expect(file.mime, 'image/png');
    final attachment = await media.store(file);
    expect(await media.read(attachment), _image);
    expect(await File('${root.path}/clip.bin').readAsBytes(), isNot(_image));
  });

  test(
    'el portapapeles deja pasar el texto y avisa cuando la imagen no es válida',
    () async {
      final root = Directory.systemTemp;
      final media = LocalMediaRepository(
        root,
        root,
        await VaultCipher.open(MemorySecureStore()),
        () => 'unused',
      );
      final messenger = binding.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(_clipboard, null));
      messenger.setMockMethodCallHandler(_clipboard, (_) async => null);
      expect(await media.pick(CaptureSource.clipboard), isEmpty);
      final cases = <(Object?, String)>[
        (
          Uint8List.fromList([1, 2, 3]),
          'La imagen del portapapeles debe ser PNG, JPEG o WebP.',
        ),
        (
          PlatformException(code: 'clipboard_image_too_large'),
          'El archivo supera 15 MB.',
        ),
        (
          PlatformException(code: 'clipboard_image_unavailable'),
          'No se pudo leer la imagen del portapapeles.',
        ),
      ];
      for (final (result, message) in cases) {
        messenger.setMockMethodCallHandler(_clipboard, (_) async {
          if (result is PlatformException) throw result;
          return result;
        });
        await expectLater(
          media.pick(CaptureSource.clipboard),
          throwsA(
            isA<AppFailure>().having(
              (error) => error.message,
              'message',
              message,
            ),
          ),
        );
      }
    },
  );

  for (final (hasImage, emptyNote) in [
    (true, false),
    (false, false),
    (true, true),
  ]) {
    testWidgets(
      'Pegar desde pulsación larga (imagen: $hasImage, vacío: $emptyNote)',
      (tester) async {
        tester.view.physicalSize = const Size(400, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        QuillNativeProvider.instance = _TextOnlyBridge();
        addTearDown(() => QuillNativeProvider.instance = null);
        final messenger = tester.binding.defaultBinaryMessenger;
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          return switch (call.method) {
            'Clipboard.hasStrings' => {'value': !hasImage},
            'Clipboard.getData' when !hasImage => {'text': 'Texto copiado'},
            _ => null,
          };
        });

        final date = DateTime(2026, 11, 29);
        final note = Note(
          id: 'n',
          folderId: 'f',
          title: 'Apunte',
          plainText: emptyNote ? '' : 'Antes después',
          createdAt: date,
          updatedAt: date,
        );
        final repo = MemoryNotes()
          ..folders['f'] = const Folder('f', 'Clases', 0xffffffff)
          ..notes['n'] = note;
        addTearDown(repo.close);
        String newId() => 'test-id';
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              notesPort.overrideWithValue(repo),
              mediaPort.overrideWithValue(_TestMedia(hasImage)),
              identityPort.overrideWithValue(IdentityStub()),
              profileVaultPort.overrideWithValue(MemoryProfiles()),
              idPort.overrideWithValue(newId),
              actionsPort.overrideWithValue(
                NoteActions(repo, DateTime.now, newId),
              ),
            ],
            child: MaterialApp(
              theme: appTheme(Brightness.light),
              locale: const Locale('es'),
              supportedLocales: const [Locale('es')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
                q.FlutterQuillLocalizations.delegate,
              ],
              home: NotePage(note: note, edit: true),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final raw = find.byType(q.QuillRawEditor);
        await tester.ensureVisible(raw);
        await tester.pumpAndSettle();
        final state = tester.state<q.QuillRawEditorState>(raw);
        final position = state.renderEditor
            .getLocalRectForCaret(TextPosition(offset: emptyNote ? 0 : 3))
            .center;
        await tester.tapAt(state.renderEditor.localToGlobal(position));
        await tester.pumpAndSettle();
        expect(
          tester.widget<q.QuillRawEditor>(raw).config.focusNode.hasFocus,
          isTrue,
        );
        // Let the preceding tap finish so the long press is a separate gesture.
        await tester.pump(const Duration(milliseconds: 350));
        await tester.longPressAt(state.renderEditor.localToGlobal(position));
        await tester.pumpAndSettle();
        final paste = find.text('Pegar');
        expect(paste.hitTestable(), findsOneWidget);
        await tester.tap(paste);
        await tester.pumpAndSettle();

        final editor = tester
            .widget<q.QuillEditor>(find.byType(q.QuillEditor))
            .controller;
        if (!hasImage) {
          expect(editor.document.toPlainText(), contains('Texto copiado'));
          expect(
            editor.document.toDelta().toJson().every(
              (op) => op['insert'] is String,
            ),
            isTrue,
          );
          return;
        }
        final ops = editor.document.toDelta().toJson();
        final index = ops.indexWhere((op) => op['insert'] is Map);
        expect(index, isNonNegative);
        if (!emptyNote) {
          expect(
            ops.take(index).map((op) => op['insert']).join(),
            contains('Antes'),
          );
          expect(
            ops.skip(index + 1).map((op) => op['insert']).join(),
            contains('después'),
          );
        }
        expect(
          NoteDocument.mediaId(ops[index]['insert'][NoteDocument.mediaKey]),
          'image',
        );
        expect(repo.notes['n']!.attachments, isEmpty);
        await tester.tap(find.text('Guardar'));
        await tester.pumpAndSettle();
        expect(repo.notes['n']!.attachments.single.id, 'image');
      },
      variant: const TargetPlatformVariant({TargetPlatform.android}),
    );
  }
}
