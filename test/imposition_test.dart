import 'package:flutter_test/flutter_test.dart';
import 'package:printivo/core/imposition.dart';
import 'package:printivo/core/models.dart';

void main() {
  final a4 = PageSize(PaperSize.a4.w, PaperSize.a4.h);
  List<PageSize> doc(int n) => List.filled(n, a4);

  test('page range parsing', () {
    expect(parsePageRange('1-3, 5', 10), [0, 1, 2, 4]);
    expect(parsePageRange('٢-٣', 10), [1, 2]);
    expect(parsePageRange('8-', 10), [7, 8, 9]);
    expect(parsePageRange('', 3), [0, 1, 2]);
    expect(parsePageRange('11', 10), isNull);
    expect(parsePageRange('abc', 10), isNull);
  });

  test('odd / even', () {
    final s = PrintSettings(subset: PageSubset.odd);
    expect(selectPages(s, 5), [0, 2, 4]);
    s.subset = PageSubset.even;
    expect(selectPages(s, 5), [1, 3]);
  });

  test('1-up fit keeps portrait sheet', () {
    final l = Imposer(PrintSettings(), doc(3)).build();
    expect(l.sides.length, 3);
    final p = l.sides.first.items.first;
    expect(p.rotation, 0);
    expect(p.scale, lessThan(1));
  });

  test('landscape page is rotated onto portrait sheet', () {
    final l = Imposer(PrintSettings(), [PageSize(a4.h, a4.w)]).build();
    final p = l.sides.first.items.first;
    expect(p.rotation, 90);
    final d = p.drawn(PageSize(a4.h, a4.w));
    expect(d.w, lessThan(l.sheetW));
    expect(d.h, lessThan(l.sheetH));
  });

  test('2-up RTL puts page 1 on the visual right of a landscape sheet', () {
    final l = Imposer(PrintSettings(nUp: 2), doc(4)).build();
    expect(l.sides.length, 2);
    final it = l.sides.first.items;
    expect(it.map((e) => e.src), [0, 1]);
    // Logical landscape rotated CW: logical right side -> physical bottom.
    expect(it[0].y, greaterThan(it[1].y));
    expect(it[0].rotation, 90);
  });

  test('duplex pads odd side count, booklet forces short edge', () {
    final l = Imposer(PrintSettings(sides: Sides.longEdge), doc(3)).build();
    expect(l.sides.length, 4);
    expect(l.sheetsPerCopy, 2);
    final b = Imposer(PrintSettings(booklet: true), doc(10)).build();
    expect(b.duplex, Sides.shortEdge);
    expect(b.sides.length, 6); // 12 pages -> 3 sheets -> 6 sides
  });

  test('booklet page order RTL and LTR', () {
    List<List<int>> order(BookletDir d) {
      final l = Imposer(PrintSettings(booklet: true, bookletDir: d), doc(8)).build();
      // Physical order after CW rotation: logical left = physical top (smaller y)... sort by logical x.
      return l.sides.map((s) {
        final its = [...s.items]..sort((a, b) => a.y.compareTo(b.y)); // physical top = logical left
        return its.map((e) => e.src + 1).toList();
      }).toList();
    }

    expect(order(BookletDir.ltr), [
      [8, 1], [2, 7], [6, 3], [4, 5]
    ]);
    expect(order(BookletDir.rtl), [
      [1, 8], [7, 2], [3, 6], [5, 4]
    ]);
  });

  test('poster 2x2 makes 4 tiles that cover the page', () {
    final l = Imposer(PrintSettings(poster: true, sides: Sides.longEdge), doc(1)).build();
    expect(l.sides.length, 4);
    expect(l.duplex, Sides.one);
    expect(l.sides.map((s) => s.label), ['A1', 'A2', 'B1', 'B2']);
    expect(l.sides.first.items.first.scale, greaterThan(1.5));
  });

  test('reverse keeps duplex pairs together', () {
    final l = Imposer(PrintSettings(sides: Sides.longEdge, reverse: true), doc(4)).build();
    expect(l.sides.map((s) => s.items.first.src), [2, 3, 0, 1]);
  });
}
