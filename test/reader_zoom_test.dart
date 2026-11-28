import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:panovault/core/database/models/chapter.dart';
import 'package:panovault/core/database/models/manga.dart';
import 'package:panovault/core/database/models/manga_page.dart';
import 'package:panovault/features/reader/providers/reader_provider.dart';
import 'package:panovault/features/reader/screens/manga_reader_screen.dart';

const _chapter = MangaChapter(
  id: 'zoom',
  mangaId: 'zoom',
  title: 'Zoom',
  number: 1,
  url: '',
);
const _args = ReaderArgs(
  manga: Manga(
    id: 'zoom',
    title: 'Zoom',
    url: '',
    coverUrl: '',
    sourceId: 'zoom',
  ),
  chapter: _chapter,
);

class _Reader extends ReaderNotifier {
  _Reader(this.pages) : super(_args);
  final List<MangaPage> pages;

  @override
  Future<void> loadPages() async {
    state = ReaderState(
      pages: pages,
      currentChapter: _chapter,
      chapters: const [_chapter],
      items: [
        const ReaderBoundaryItem(
          chapter: _chapter,
          isTop: true,
          hasMore: false,
        ),
        for (final page in pages)
          ReaderPageItem(
            page: page,
            chapter: _chapter,
            pageIndex: page.index,
            totalPages: pages.length,
          ),
      ],
    );
  }
}

LoadState _loadState(WidgetTester tester, Finder finder) {
  final state =
      tester.state<State<ExtendedImage>>(finder) as ExtendedImageState;
  return state.extendedImageLoadState;
}

// Read actual rendering state, never invoke gesture callbacks directly.
double _scale(WidgetTester tester, ReaderMode mode) {
  if (mode == ReaderMode.webtoon) {
    return tester
        .widget<Transform>(find.byKey(const ValueKey('webtoonZoom')))
        .transform
        .getMaxScaleOnAxis();
  }
  return tester
      .state<ExtendedImageGestureState>(find.byType(ExtendedImageGesture).first)
      .gestureDetails!
      .totalScale!;
}

Finder _toolbarButton(String tooltip) {
  return find.ancestor(
    of: find.byTooltip(tooltip),
    matching: find.byType(IconButton),
  );
}

Rect _imageBounds(WidgetTester tester, Finder finder) {
  final box = tester.renderObject<RenderBox>(finder);
  return Rect.fromPoints(
    box.localToGlobal(Offset.zero),
    box.localToGlobal(box.size.bottomRight(Offset.zero)),
  );
}

Future<void> _pinch(
  WidgetTester tester, {
  required double from,
  required double to,
}) async {
  const center = Offset(400, 300);
  final a = await tester.startGesture(center - Offset(0, from), pointer: 1);
  final b = await tester.startGesture(center + Offset(0, from), pointer: 2);
  await tester.pump();
  for (var i = 1; i <= 10; i++) {
    final distance = from + (to - from) * i / 10;
    await a.moveTo(center - Offset(0, distance));
    await b.moveTo(center + Offset(0, distance));
    await tester.pump(const Duration(milliseconds: 20));
  }
  await a.up();
  await b.up();
  await tester.pumpAndSettle();
}

Future<void> _doubleTap(WidgetTester tester) async {
  await tester.tapAt(const Offset(400, 300));
  await tester.pump(const Duration(milliseconds: 80));
  await tester.tapAt(const Offset(400, 300));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  late Directory directory;
  late String imagePath;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('reader_zoom_');
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 400, 800),
      Paint()..color = Colors.white,
    );
    final image = await recorder.endRecording().toImage(400, 800);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    imagePath = '${directory.path}/page.png';
    await File(imagePath).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
  tearDownAll(() => directory.delete(recursive: true));

  Future<ProviderContainer> open(WidgetTester tester, ReaderMode mode) async {
    final pages = List.generate(4, (i) => MangaPage(index: i, url: imagePath));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          readerProvider(_args).overrideWith((ref) => _Reader(pages)),
          readerModeProvider.overrideWith((ref) => mode),
        ],
        child: MaterialApp(
          home: const MangaReaderScreen(args: _args),
        ),
      ),
    );
    await tester.pump();
    final imageFinder = find.byType(ExtendedImage).first;
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      if (_loadState(tester, imageFinder) == LoadState.completed) {
        break;
      }
    }
    expect(
      _loadState(tester, imageFinder),
      LoadState.completed,
      reason: 'The reader fixture image must finish loading before gestures are tested.',
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MangaReaderScreen)),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
    return container;
  }

  for (final mode in ReaderMode.values) {
    testWidgets('$mode toolbar zooms in 0.5x steps and clamps at both limits', (
      tester,
    ) async {
      await open(tester, mode);
      final zoomOut = _toolbarButton('Zoom out');
      final zoomIn = _toolbarButton('Zoom in');
      expect(tester.widget<IconButton>(zoomOut).onPressed, isNull);
      expect(find.text('1.0x'), findsOneWidget);

      for (final scale in [1.5, 2.0, 2.5, 3.0]) {
        await tester.tap(find.byTooltip('Zoom in'));
        await tester.pump();
        expect(_scale(tester, mode), closeTo(scale, 0.01));
        expect(find.text('${scale.toStringAsFixed(1)}x'), findsOneWidget);
      }
      expect(tester.widget<IconButton>(zoomIn).onPressed, isNull);
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pump();
      expect(_scale(tester, mode), closeTo(3, 0.01));

      for (final scale in [2.5, 2.0, 1.5, 1.0]) {
        await tester.tap(find.byTooltip('Zoom out'));
        await tester.pump();
        expect(_scale(tester, mode), closeTo(scale, 0.01));
        expect(find.text('${scale.toStringAsFixed(1)}x'), findsOneWidget);
      }
      expect(tester.widget<IconButton>(zoomOut).onPressed, isNull);
      await tester.tap(find.byTooltip('Zoom out'));
      await tester.pump();
      expect(_scale(tester, mode), closeTo(1, 0.01));
    });

    testWidgets('$mode toolbar stays synchronized with pinch and double tap', (
      tester,
    ) async {
      await open(tester, mode);
      await _pinch(tester, from: 40, to: 70);
      final pinched = _scale(tester, mode);
      expect(find.text('${pinched.toStringAsFixed(1)}x'), findsOneWidget);
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pump();
      expect(
        _scale(tester, mode),
        closeTo((pinched + 0.5).clamp(1.0, 3.0), 0.01),
      );

      await tester.tap(find.byTooltip('Reset zoom'));
      await tester.pump();
      expect(_scale(tester, mode), closeTo(1, 0.01));
      expect(find.text('1.0x'), findsOneWidget);
      await _doubleTap(tester);
      expect(find.text('2.0x'), findsOneWidget);
      await tester.tap(find.byTooltip('Zoom out'));
      await tester.pump();
      expect(_scale(tester, mode), closeTo(1.5, 0.01));
      await _doubleTap(tester);
      expect(_scale(tester, mode), closeTo(1, 0.01));
    });

    testWidgets('$mode switching reading mode resets zoom', (tester) async {
      await open(tester, mode);
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pump();
      final nextMode =
          ReaderMode.values[(mode.index + 1) % ReaderMode.values.length];
      final label = switch (nextMode) {
        ReaderMode.webtoon => 'Webtoon (Vertical Continuous)',
        ReaderMode.pagedRtl => 'Paged RTL (Manga Standard)',
        ReaderMode.pagedLtr => 'Paged LTR (Western Comic)',
      };
      await tester.tap(find.byTooltip('Reader Mode'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.text('1.0x'), findsOneWidget);
      expect(_scale(tester, nextMode), closeTo(1, 0.01));
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pump();
      expect(_scale(tester, nextMode), closeTo(1.5, 0.01));
    });

    testWidgets('$mode pinches in and out with two real pointers', (
      tester,
    ) async {
      await open(tester, mode);
      await _pinch(tester, from: 40, to: 100);
      expect(_scale(tester, mode), greaterThan(1.3));
      final enlarged = _scale(tester, mode);
      await _pinch(tester, from: 100, to: 30);
      expect(_scale(tester, mode), lessThan(enlarged));
      expect(_scale(tester, mode), closeTo(1, 0.01));
    });

    testWidgets('$mode double tap zooms and resets without toggling HUD', (
      tester,
    ) async {
      await open(tester, mode);
      await _doubleTap(tester);
      expect(_scale(tester, mode), closeTo(2, 0.01));
      await _doubleTap(tester);
      expect(_scale(tester, mode), closeTo(1, 0.01));
      final topHud = tester
          .widgetList<AnimatedPositioned>(find.byType(AnimatedPositioned))
          .first;
      expect(topHud.top, 0);
      await tester.tapAt(const Offset(400, 300));
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        tester
            .widgetList<AnimatedPositioned>(find.byType(AnimatedPositioned))
            .first
            .top,
        -100,
      );
    });

    testWidgets('$mode baseline drag still advances reading progress', (
      tester,
    ) async {
      final container = await open(tester, mode);
      final delta = mode == ReaderMode.webtoon
          ? const Offset(0, -500)
          : Offset(mode == ReaderMode.pagedRtl ? 600 : -600, 0);
      await tester.dragFrom(const Offset(400, 300), delta);
      await tester.pump(const Duration(seconds: 1));
      if (mode == ReaderMode.webtoon) {
        // As in HEAD, a 500px drag stays within the 1600px fixture page.
        final state = container.read(readerProvider(_args));
        expect(state.currentPage, 0);
        expect(state.currentOffset, closeTo(-0.8, 0.01));
        for (var i = 0; i < 3; i++) {
          await tester.dragFrom(const Offset(400, 300), delta);
          await tester.pump(const Duration(seconds: 1));
        }
      }
      expect(container.read(readerProvider(_args)).currentPage, greaterThan(0));
    });
  }

  for (final gesture in ['toolbar', 'pinch', 'double tap']) {
    testWidgets('Webtoon scrolls to the chapter end while zoomed via $gesture', (
      tester,
    ) async {
      final container = await open(tester, ReaderMode.webtoon);
      final originalHeight = _imageBounds(
        tester,
        find.byType(ExtendedImage).first,
      ).height;
      switch (gesture) {
        case 'toolbar':
          for (var i = 0; i < 4; i++) {
            await tester.tap(find.byTooltip('Zoom in'));
            await tester.pump();
          }
        case 'pinch':
          await _pinch(tester, from: 40, to: 100);
        case 'double tap':
          await _doubleTap(tester);
      }
      final scale = _scale(tester, ReaderMode.webtoon);
      expect(scale, greaterThan(1.3));
      expect(
        _imageBounds(tester, find.byType(ExtendedImage).first).height,
        closeTo(originalHeight * scale, 0.01),
      );

      for (var i = 0; i < 45; i++) {
        await tester.dragFrom(const Offset(400, 300), const Offset(0, -500));
        await tester.pumpAndSettle();
      }
      final state = container.read(readerProvider(_args));
      expect(state.currentPage, state.pages.length - 1);
      expect(state.currentOffset, lessThan(0));
      expect(_scale(tester, ReaderMode.webtoon), closeTo(scale, 0.01));
      expect(
        _imageBounds(tester, find.byType(ExtendedImage).last).bottom,
        closeTo(tester.getSize(find.byType(Scaffold)).height, 0.01),
      );
    });
  }

  testWidgets('Webtoon horizontal pan clamps at both edges and resets', (
    tester,
  ) async {
    final container = await open(tester, ReaderMode.webtoon);
    await _doubleTap(tester);
    final imageFinder = find.byType(ExtendedImage).first;
    final viewportWidth = tester.getSize(find.byType(Scaffold)).width;
    await tester.dragFrom(const Offset(400, 300), const Offset(-1000, 0));
    await tester.pumpAndSettle();
    expect(_imageBounds(tester, imageFinder).right, closeTo(viewportWidth, 0.01));
    await tester.dragFrom(const Offset(400, 300), const Offset(1000, 0));
    await tester.pumpAndSettle();
    expect(_imageBounds(tester, imageFinder).left, closeTo(0, 0.01));
    expect(container.read(readerProvider(_args)).currentPage, 0);

    await tester.tap(find.byTooltip('Reset zoom'));
    await tester.pumpAndSettle();
    expect(_scale(tester, ReaderMode.webtoon), closeTo(1, 0.01));
    expect(_imageBounds(tester, imageFinder).left, closeTo(0, 0.01));
    expect(_imageBounds(tester, imageFinder).width, closeTo(viewportWidth, 0.01));
    await tester.dragFrom(const Offset(400, 300), const Offset(0, -500));
    await tester.pumpAndSettle();
    final state = container.read(readerProvider(_args));
    expect(state.currentPage, 0);
    expect(state.currentOffset, closeTo(-0.8, 0.01));
  });
}
