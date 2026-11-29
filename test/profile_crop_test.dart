import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:draft_ai/core/presentation/design.dart';
import 'package:draft_ai/core/security/secure_store.dart';
import 'package:draft_ai/features/ai/data/gateway_ai.dart';
import 'package:draft_ai/features/notes/presentation/controller.dart';
import 'package:draft_ai/features/settings/presentation/settings_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'ai_adapter_test.dart' show IdentityStub;
import 'support/memory_notes.dart';

Future<Uint8List> _stripedPhoto({required bool portrait}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const colors = [Color(0xffff0000), Color(0xff00ff00), Color(0xff0000ff)];
  for (final (index, color) in colors.indexed) {
    final offset = index * 200.0;
    final strip = portrait
        ? Rect.fromLTWH(0, offset, 300, 200)
        : Rect.fromLTWH(offset, 0, 200, 300);
    canvas.drawRect(strip, Paint()..color = color);
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    portrait ? 300 : 600,
    portrait ? 600 : 300,
  );
  try {
    final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } finally {
    image.dispose();
    picture.dispose();
  }
}

Future<MemoryNotes> _openProfile(WidgetTester tester) async {
  final repo = MemoryNotes();
  final profiles = MemoryProfiles();
  final client = MockClient((_) async => http.Response('{}', 401));
  final ai = GatewayAi(MemorySecureStore(), client, profiles);
  await ai.loadProfile();
  addTearDown(repo.close);
  addTearDown(client.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        notesPort.overrideWithValue(repo),
        identityPort.overrideWithValue(IdentityStub()),
        profileVaultPort.overrideWithValue(profiles),
        aiPort.overrideWithValue(ai),
      ],
      child: MaterialApp(
        theme: appTheme(Brightness.light),
        locale: const Locale('es'),
        supportedLocales: const [Locale('es')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const ProfilePage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

Future<void> _waitFor(WidgetTester tester, bool Function() ready) async {
  for (var check = 0; check < 60 && !ready(); check++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump(const Duration(milliseconds: 32));
  }
  expect(ready(), isTrue);
  await tester.pumpAndSettle();
}

Future<List<List<int>>> _cropSamples(String encoded) async {
  final codec = await ui.instantiateImageCodec(base64Decode(encoded));
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      expect(image.width, 300);
      expect(image.height, 300);
      final pixels = (await image.toByteData())!.buffer.asUint8List();
      List<int> pixel(int x, int y) {
        final offset = (y * image.width + x) * 4;
        return pixels.sublist(offset, offset + 4);
      }

      return [pixel(0, 0), pixel(150, 150), pixel(15, 150), pixel(150, 15)];
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

Future<void> _zoomAndPan(
  WidgetTester tester,
  Finder viewport,
  Finder image,
) async {
  final center = tester.getCenter(viewport);
  final controller = tester
      .widget<InteractiveViewer>(viewport)
      .transformationController!;
  final first = await tester.startGesture(center - const Offset(20, 0));
  final second = await tester.startGesture(center + const Offset(20, 0));
  await tester.pump();
  for (var step = 0; step < 3; step++) {
    await first.moveBy(const Offset(-13, 0));
    await second.moveBy(const Offset(13, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await first.up();
  await second.up();
  await tester.pumpAndSettle();
  expect(controller.value.getMaxScaleOnAxis(), greaterThan(1));

  final previousTop = tester.getRect(image).top - tester.getRect(viewport).top;
  await tester.drag(viewport, const Offset(0, 85));
  await tester.pumpAndSettle();
  final view = tester.getRect(viewport);
  final moved = tester.getRect(image);
  expect(moved.top - view.top, greaterThan(previousTop));
  expect(moved.left, lessThanOrEqualTo(view.left + .1));
  expect(moved.top, lessThanOrEqualTo(view.top + .1));
  expect(moved.right, greaterThanOrEqualTo(view.right - .1));
  expect(moved.bottom, greaterThanOrEqualTo(view.bottom - .1));
}

void main() {
  for (final portrait in [false, true]) {
    testWidgets(
      'profile crop centers the photo and saves only the chosen area (portrait: $portrait)',
      (tester) async {
        tester.view.physicalSize = portrait
            ? const Size(320, 480)
            : const Size(390, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.platformDispatcher.textScaleFactorTestValue = portrait ? 1.5 : 1;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final file = (await tester.runAsync(() async {
          final temp = await Directory.systemTemp.createTemp(
            'draftai-profile-photo',
          );
          return File('${temp.path}/sample.png')
              .writeAsBytes(await _stripedPhoto(portrait: portrait));
        }))!;
        addTearDown(() async {
          await file.delete();
          await file.parent.delete();
        });
        const picker = MethodChannel('plugins.flutter.io/image_picker');
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(picker, (call) async {
          expect(call.method, 'pickImage');
          return file.path;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(picker, null));

        final repo = await _openProfile(tester);
        await tester.tap(find.byIcon(Icons.camera_alt_outlined));
        final save = find.widgetWithText(FilledButton, 'Usar foto');
        await _waitFor(
          tester,
          () =>
              save.evaluate().isNotEmpty &&
              tester.widget<FilledButton>(save).onPressed != null,
        );

        final viewport = find.byType(InteractiveViewer);
        expect(viewport.hitTestable(), findsOneWidget);
        await tester.pumpAndSettle();
        expect(save.hitTestable(), findsOneWidget);
        final view = tester.getRect(viewport);
        expect(view.width, greaterThan(64));
        expect(
          view.center.dy,
          inInclusiveRange(0, tester.view.physicalSize.height),
        );
        final image = find.descendant(
          of: viewport,
          matching: find.byType(RawImage),
        );
        final initialPhoto = tester.getRect(image);
        expect((initialPhoto.center - view.center).distance, lessThan(0.1));

        if (portrait) await _zoomAndPan(tester, viewport, image);

        await tester.tap(save);
        await _waitFor(tester, () => repo.prefs['profile_image'] != null);
        expect(find.text('Ajustar foto de perfil'), findsNothing);
        final samples = (await tester.runAsync(
          () => _cropSamples(repo.prefs['profile_image']!),
        ))!;
        expect(samples.first[3], 0);
        if (!portrait) {
          expect(samples[1], [0, 255, 0, 255]);
        }
        for (final pixel in samples.skip(1)) {
          expect(pixel[3], 255);
          expect(
            pixel.take(3).reduce((a, b) => a + b),
            inInclusiveRange(250, 260),
          );
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
      },
    );
  }
}
