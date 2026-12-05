/// Page description encoders used when a printer cannot take PDF:
/// PWG Raster (IPP Everywhere), Apple Raster/URF (AirPrint), PCL 5 monochrome
/// raster (HP-compatible lasers and copiers), PostScript level 2 and PJL wrappers.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../models.dart';

/// One rendered sheet side. [data] is 8-bit gray (channels 1) or RGB (channels 3), rows top-down.
class RasterPage {
  final int width, height, channels, dpi;
  final Uint8List data;
  RasterPage(this.width, this.height, this.channels, this.dpi, this.data);

  int get stride => width * channels;

  /// Rotate 180° (used for some printers' duplex back sides).
  RasterPage rotated180() {
    final out = Uint8List(data.length);
    final px = width * height;
    for (var i = 0; i < px; i++) {
      final s = i * channels, d = (px - 1 - i) * channels;
      for (var c = 0; c < channels; c++) {
        out[d + c] = data[s + c];
      }
    }
    return RasterPage(width, height, channels, dpi, out);
  }

  /// Flip top-bottom.
  RasterPage flippedV() {
    final out = Uint8List(data.length);
    for (var y = 0; y < height; y++) {
      out.setRange((height - 1 - y) * stride, (height - y) * stride, data, y * stride);
    }
    return RasterPage(width, height, channels, dpi, out);
  }

  /// Mirror left-right.
  RasterPage mirroredH() {
    final out = Uint8List(data.length);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final s = (y * width + x) * channels, d = (y * width + width - 1 - x) * channels;
        for (var c = 0; c < channels; c++) {
          out[d + c] = data[s + c];
        }
      }
    }
    return RasterPage(width, height, channels, dpi, out);
  }

  RasterPage toGray() {
    if (channels == 1) return this;
    final out = Uint8List(width * height);
    for (var i = 0, j = 0; i < out.length; i++, j += 3) {
      out[i] = (data[j] * 77 + data[j + 1] * 150 + data[j + 2] * 29) >> 8;
    }
    return RasterPage(width, height, 1, dpi, out);
  }
}

typedef Sink = void Function(List<int> bytes);

/// PWG/URF run-length encoding of one line of [bpp]-byte pixels.
void _encodePwgLine(Uint8List line, int bpp, BytesBuilder out) {
  final n = line.length ~/ bpp;
  bool same(int a, int b) {
    for (var c = 0; c < bpp; c++) {
      if (line[a * bpp + c] != line[b * bpp + c]) return false;
    }
    return true;
  }

  var i = 0;
  while (i < n) {
    var run = 1;
    while (i + run < n && run < 128 && same(i, i + run)) {
      run++;
    }
    if (run > 1) {
      out.addByte(run - 1);
      out.add(Uint8List.sublistView(line, i * bpp, (i + 1) * bpp));
      i += run;
      continue;
    }
    // literal run until two equal neighbours start
    var lit = 1;
    while (i + lit < n && lit < 128 && !(i + lit + 1 < n && same(i + lit, i + lit + 1))) {
      lit++;
    }
    if (lit == 1) {
      out.addByte(0);
    } else {
      out.addByte(257 - lit);
    }
    out.add(Uint8List.sublistView(line, i * bpp, (i + lit) * bpp));
    i += lit;
  }
}

Uint8List _encodePwgBitmap(RasterPage p) {
  final out = BytesBuilder(copy: false);
  final stride = p.stride;
  var y = 0;
  while (y < p.height) {
    var rep = 1;
    final a = Uint8List.sublistView(p.data, y * stride, (y + 1) * stride);
    while (y + rep < p.height && rep < 256) {
      final b = Uint8List.sublistView(p.data, (y + rep) * stride, (y + rep + 1) * stride);
      var eq = true;
      for (var k = 0; k < stride; k++) {
        if (a[k] != b[k]) {
          eq = false;
          break;
        }
      }
      if (!eq) break;
      rep++;
    }
    out.addByte(rep - 1);
    _encodePwgLine(a, p.channels, out);
    y += rep;
  }
  return out.takeBytes();
}

/// How a printer wants duplex back sides oriented in raster formats.
/// [sheetBack] is the IPP pwg-raster-document-sheet-back keyword.
RasterPage backSide(RasterPage p, String sheetBack, Sides sides) {
  final tumble = sides == Sides.shortEdge;
  switch (sheetBack) {
    case 'flipped':
      return tumble ? p.mirroredH() : p.flippedV();
    case 'rotated':
      return tumble ? p : p.rotated180();
    case 'manual-tumble':
      return tumble ? p.rotated180() : p;
    default:
      return p;
  }
}

(int, int) _backTransform(String sheetBack, Sides sides) {
  final tumble = sides == Sides.shortEdge;
  switch (sheetBack) {
    case 'flipped':
      return tumble ? (-1, 1) : (1, -1);
    case 'rotated':
      return tumble ? (1, 1) : (-1, -1);
    case 'manual-tumble':
      return tumble ? (-1, -1) : (1, 1);
    default:
      return (1, 1);
  }
}

class PwgRasterWriter {
  final Sink sink;
  final PaperSize paper;
  final Sides sides;
  final String sheetBack;
  final int totalPages;
  final Quality quality;
  PwgRasterWriter(this.sink, {required this.paper, required this.sides, required this.sheetBack, required this.totalPages, this.quality = Quality.normal}) {
    sink(ascii.encode('RaS2'));
  }

  void page(RasterPage p, {required bool back}) {
    final h = ByteData(1796);
    void str(int off, String s) {
      final b = ascii.encode(s);
      for (var i = 0; i < b.length && i < 63; i++) {
        h.setUint8(off + i, b[i]);
      }
    }

    str(0, 'PwgRaster'); // MediaClass
    str(192, ''); // OutputType
    h.setUint32(272, sides == Sides.one ? 0 : 1); // Duplex
    h.setUint32(276, p.dpi);
    h.setUint32(280, p.dpi);
    h.setUint32(340, 1); // NumCopies
    h.setUint32(352, paper.w.round()); // PageSize (points)
    h.setUint32(356, paper.h.round());
    h.setUint32(368, sides == Sides.shortEdge ? 1 : 0); // Tumble
    h.setUint32(372, p.width);
    h.setUint32(376, p.height);
    h.setUint32(384, 8); // BitsPerColor
    h.setUint32(388, p.channels * 8); // BitsPerPixel
    h.setUint32(392, p.stride); // BytesPerLine
    h.setUint32(396, 0); // chunky
    h.setUint32(400, p.channels == 3 ? 19 : 18); // sRGB : sGray
    h.setUint32(420, p.channels); // NumColors
    h.setUint32(452, totalPages); // TotalPageCount
    final (cross, feed) = back ? _backTransform(sheetBack, sides) : (1, 1);
    h.setInt32(456, cross); // CrossFeedTransform
    h.setInt32(460, feed); // FeedTransform
    h.setUint32(480, 0xffffff); // AlternatePrimary (cupsInteger[7])
    h.setUint32(484, switch (quality) { Quality.draft => 3, Quality.normal => 4, Quality.high => 5 });
    str(1732, paper.id); // PageSizeName
    sink(h.buffer.asUint8List());
    final img = back ? backSide(p, sheetBack, sides) : p;
    sink(_encodePwgBitmap(img));
  }
}

/// Apple Raster ("UNIRAST"), for AirPrint-only printers.
class UrfWriter {
  final Sink sink;
  final Sides sides;
  final String sheetBack; // derived from urf-supported DM1..DM4
  final Quality quality;
  UrfWriter(this.sink, {required int totalPages, required this.sides, required this.sheetBack, this.quality = Quality.normal}) {
    final h = ByteData(12);
    final m = ascii.encode('UNIRAST');
    for (var i = 0; i < 7; i++) {
      h.setUint8(i, m[i]);
    }
    h.setUint32(8, totalPages);
    sink(h.buffer.asUint8List());
  }

  static String sheetBackFromUrf(List<String> urf) {
    final dm = urf.firstWhere((s) => s.startsWith('DM'), orElse: () => 'DM1');
    return switch (dm) { 'DM2' => 'flipped', 'DM3' => 'rotated', 'DM4' => 'manual-tumble', _ => 'normal' };
  }

  void page(RasterPage p, {required bool back}) {
    final h = ByteData(32);
    h.setUint8(0, p.channels * 8);
    h.setUint8(1, p.channels == 3 ? 1 : 0); // sRGB : sGray
    h.setUint8(2, sides == Sides.one ? 1 : (sides == Sides.shortEdge ? 2 : 3));
    h.setUint8(3, switch (quality) { Quality.draft => 3, Quality.normal => 4, Quality.high => 5 });
    h.setUint32(12, p.width);
    h.setUint32(16, p.height);
    h.setUint32(20, p.dpi);
    sink(h.buffer.asUint8List());
    final img = back ? backSide(p, sheetBack, sides) : p;
    sink(_encodePwgBitmap(img));
  }
}

// ---------------- PJL ----------------

const _uel = '\x1B%-12345X';

String pjlHeader({required String language, required int copies, required Sides sides, required bool collate, String jobName = 'WEKA'}) {
  final b = StringBuffer('$_uel@PJL\r\n');
  b.write('@PJL JOB NAME="$jobName"\r\n');
  if (copies > 1) b.write('@PJL SET ${collate ? 'QTY' : 'COPIES'}=$copies\r\n');
  if (sides == Sides.one) {
    b.write('@PJL SET DUPLEX=OFF\r\n');
  } else {
    b.write('@PJL SET DUPLEX=ON\r\n@PJL SET BINDING=${sides == Sides.longEdge ? 'LONGEDGE' : 'SHORTEDGE'}\r\n');
  }
  b.write('@PJL ENTER LANGUAGE=$language\r\n');
  return b.toString();
}

String pjlFooter() => '$_uel@PJL EOJ\r\n$_uel';

// ---------------- PCL 5 monochrome raster ----------------

int _pclPaper(PaperSize p) => switch (p.label) {
      'A4' => 26,
      'A3' => 27,
      'A5' => 25,
      'B5' => 100,
      'Letter' => 2,
      'Legal' => 3,
      _ => 101, // custom
    };

/// Floyd–Steinberg dither 8-bit gray to packed 1-bit (1 = black).
Uint8List dither1bit(RasterPage g) {
  final w = g.width, h = g.height;
  final bpr = (w + 7) >> 3;
  final out = Uint8List(bpr * h);
  var cur = Int16List(w + 2), nxt = Int16List(w + 2);
  for (var x = 0; x < w; x++) {
    cur[x + 1] = g.data[x];
  }
  for (var y = 0; y < h; y++) {
    if (y + 1 < h) {
      for (var x = 0; x < w; x++) {
        nxt[x + 1] = g.data[(y + 1) * w + x];
      }
    }
    for (var x = 0; x < w; x++) {
      final old = cur[x + 1];
      final v = old < 128 ? 0 : 255;
      if (v == 0) out[y * bpr + (x >> 3)] |= 0x80 >> (x & 7);
      final e = old - v;
      cur[x + 2] += (e * 7) >> 4;
      nxt[x] += (e * 3) >> 4;
      nxt[x + 1] += (e * 5) >> 4;
      nxt[x + 2] += e >> 4;
    }
    final t = cur;
    cur = nxt;
    nxt = t..fillRange(0, t.length, 0);
  }
  return out;
}

/// TIFF PackBits (PCL compression mode 2, PostScript RunLengthDecode without EOD).
Uint8List packBits(Uint8List d, [int start = 0, int? end]) {
  end ??= d.length;
  final out = BytesBuilder(copy: false);
  var i = start;
  while (i < end) {
    var run = 1;
    while (i + run < end && run < 128 && d[i + run] == d[i]) {
      run++;
    }
    if (run >= 2) {
      out.addByte(257 - run);
      out.addByte(d[i]);
      i += run;
      continue;
    }
    var lit = 1;
    while (i + lit < end && lit < 128 && !(i + lit + 1 < end && d[i + lit] == d[i + lit + 1])) {
      lit++;
    }
    out.addByte(lit - 1);
    out.add(Uint8List.sublistView(d, i, i + lit));
    i += lit;
  }
  return out.takeBytes();
}

class PclWriter {
  final Sink sink;
  final PaperSize paper;
  final int dpi;
  PclWriter(this.sink, {required this.paper, required this.dpi, required int copies, required Sides sides, required bool collate}) {
    sink(latin1.encode(pjlHeader(language: 'PCL', copies: copies, sides: sides, collate: collate)));
    final duplex = switch (sides) { Sides.one => 0, Sides.longEdge => 1, Sides.shortEdge => 2 };
    sink(latin1.encode('\x1BE\x1B&l${_pclPaper(paper)}A\x1B&l0O\x1B&l${duplex}S\x1B&l0E\x1B&u${dpi}D\x1B*t${dpi}R'));
  }

  void page(RasterPage p) {
    final g = p.toGray();
    final bits = dither1bit(g);
    final bpr = (g.width + 7) >> 3;
    final b = BytesBuilder(copy: false);
    b.add(latin1.encode('\x1B*p0x0Y\x1B*r${g.width}S\x1B*r${g.height}T\x1B*r1A\x1B*b2M'));
    for (var y = 0; y < g.height; y++) {
      // trim trailing white bytes
      var e = (y + 1) * bpr;
      while (e > y * bpr && bits[e - 1] == 0) {
        e--;
      }
      if (e == y * bpr) {
        b.add(latin1.encode('\x1B*b0W'));
        continue;
      }
      final row = packBits(bits, y * bpr, e);
      b.add(latin1.encode('\x1B*b${row.length}W'));
      b.add(row);
    }
    b.add(latin1.encode('\x1B*rC\x0C'));
    sink(b.takeBytes());
  }

  void end() => sink(latin1.encode('\x1BE${pjlFooter()}'));
}

// ---------------- PostScript ----------------

Uint8List ascii85(Uint8List d) {
  final out = BytesBuilder(copy: false);
  var col = 0;
  void put(int c) {
    out.addByte(c);
    if (++col >= 76) {
      out.addByte(10);
      col = 0;
    }
  }

  var i = 0;
  for (; i + 4 <= d.length; i += 4) {
    final v = (d[i] << 24) | (d[i + 1] << 16) | (d[i + 2] << 8) | d[i + 3];
    if (v == 0) {
      put(0x7a); // 'z'
      continue;
    }
    var x = v;
    final c = List<int>.filled(5, 0);
    for (var k = 4; k >= 0; k--) {
      c[k] = x % 85 + 33;
      x ~/= 85;
    }
    c.forEach(put);
  }
  final rem = d.length - i;
  if (rem > 0) {
    var v = 0;
    for (var k = 0; k < 4; k++) {
      v = (v << 8) | (k < rem ? d[i + k] : 0);
    }
    final c = List<int>.filled(5, 0);
    var x = v;
    for (var k = 4; k >= 0; k--) {
      c[k] = x % 85 + 33;
      x ~/= 85;
    }
    for (var k = 0; k <= rem; k++) {
      put(c[k]);
    }
  }
  out.add(ascii.encode('~>\n'));
  return out.takeBytes();
}

class PostScriptWriter {
  final Sink sink;
  final PaperSize paper;
  int _n = 0;
  PostScriptWriter(this.sink, {required this.paper, required int copies, required Sides sides, required bool collate, required int totalPages, bool pjl = true}) {
    if (pjl) sink(latin1.encode(pjlHeader(language: 'POSTSCRIPT', copies: 1, sides: sides, collate: collate)));
    final w = paper.w.round(), h = paper.h.round();
    sink(latin1.encode('%!PS-Adobe-3.0\n%%Creator: WEKA PRINT\n%%Pages: $totalPages\n%%BoundingBox: 0 0 $w $h\n%%EndComments\n'
        '%%BeginSetup\n'
        '{ << /PageSize [$w $h] /ImagingBBox null >> setpagedevice } stopped pop\n'
        '{ << /Duplex ${sides != Sides.one} /Tumble ${sides == Sides.shortEdge} >> setpagedevice } stopped pop\n'
        '{ << /NumCopies $copies >> setpagedevice } stopped pop\n'
        '%%EndSetup\n'));
  }

  void page(RasterPage p) {
    _n++;
    final w = paper.w, h = paper.h;
    final rle = BytesBuilder(copy: false)
      ..add(packBits(p.data))
      ..addByte(128);
    final cs = p.channels == 3 ? '/DeviceRGB' : '/DeviceGray';
    final dec = p.channels == 3 ? '[0 1 0 1 0 1]' : '[0 1]';
    sink(latin1.encode('%%Page: $_n $_n\nsave\n$cs setcolorspace\n0 0 translate ${w.toStringAsFixed(2)} ${h.toStringAsFixed(2)} scale\n'
        '<< /ImageType 1 /Width ${p.width} /Height ${p.height} /BitsPerComponent 8 /Decode $dec '
        '/ImageMatrix [${p.width} 0 0 -${p.height} 0 ${p.height}] '
        '/DataSource currentfile /ASCII85Decode filter /RunLengthDecode filter >> image\n'));
    sink(ascii85(rle.takeBytes()));
    sink(latin1.encode('restore\nshowpage\n'));
  }

  void end({bool pjl = true}) => sink(latin1.encode('%%EOF\n${pjl ? pjlFooter() : ''}'));
}
