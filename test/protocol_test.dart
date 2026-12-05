import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:printivo/core/ipp/ipp.dart';
import 'package:printivo/core/models.dart';
import 'package:printivo/core/raster/encoders.dart';
import 'package:printivo/services/printer.dart';

Uint8List unpack(Uint8List d) {
  final out = <int>[];
  var i = 0;
  while (i < d.length) {
    final n = d[i++];
    if (n < 128) {
      out.addAll(d.sublist(i, i + n + 1));
      i += n + 1;
    } else if (n > 128) {
      out.addAll(List.filled(257 - n, d[i++]));
    }
  }
  return Uint8List.fromList(out);
}

void main() {
  test('IPP encode/decode round trip', () {
    final m = IppMessage(Op.printJob, requestId: 7);
    final o = m.group(Tag.operation);
    o.add('attributes-charset', Tag.charset, 'utf-8');
    o.add('printer-uri', Tag.uri, 'ipp://10.0.0.5/ipp/print');
    final j = m.group(Tag.job);
    j.add('copies', Tag.integer, 3);
    j.add('sides', Tag.keyword, 'two-sided-long-edge');
    j.add('media-col', Tag.begCollection, {
      'media-size': member('media-size', Tag.begCollection, {
        'x-dimension': member('x-dimension', Tag.integer, 21000),
        'y-dimension': member('y-dimension', Tag.integer, 29700),
      }),
      'media-source': member('media-source', Tag.keyword, 'auto'),
    });
    final d = IppMessage.decode(m.encode());
    expect(d.code, Op.printJob);
    expect(d.requestId, 7);
    expect(d['copies']!.integer, 3);
    expect(d['sides']!.string, 'two-sided-long-edge');
    expect(d['printer-uri']!.string, 'ipp://10.0.0.5/ipp/print');
    final col = d['media-col']!.value as Map<String, IppAttr>;
    final size = col['media-size']!.value as Map<String, IppAttr>;
    expect(size['y-dimension']!.integer, 29700);
    expect(col['media-source']!.string, 'auto');
  }, skip: false);

  test('PackBits round trip', () {
    final src = Uint8List.fromList([0, 0, 0, 0, 1, 2, 3, 4, 4, 4, ...List.filled(300, 9), 5]);
    expect(unpack(packBits(src)), src);
  });

  test('PWG raster header is 1796 bytes and well formed', () {
    final chunks = <Uint8List>[];
    final w = PwgRasterWriter((b) => chunks.add(Uint8List.fromList(b)), paper: PaperSize.a4, sides: Sides.longEdge, sheetBack: 'normal', totalPages: 1);
    w.page(RasterPage(8, 4, 1, 300, Uint8List(32)..fillRange(0, 32, 255)), back: false);
    expect(String.fromCharCodes(chunks[0]), 'RaS2');
    expect(chunks[1].length, 1796);
    final h = ByteData.sublistView(chunks[1]);
    expect(h.getUint32(372), 8);
    expect(h.getUint32(376), 4);
    expect(h.getUint32(400), 18);
    expect(h.getUint32(484), 4);
  });

  test('Device ID detection', () {
    final hp = DeviceId('MFG:HP;MDL:LaserJet Pro M402;CMD:PJL,PCL,PCLXL,POSTSCRIPT,URF;');
    expect(hp.bestLang, Lang.postscript); // PS beats URF on raw links
    expect(hp.hostBased, isNull);
    final canon = DeviceId('MFG:Canon;CMD:CAPT;MDL:LBP2900;');
    expect(canon.bestLang, isNull);
    expect(canon.hostBased, 'Canon CAPT');
    final zj = DeviceId('MFG:Hewlett-Packard;MDL:HP LaserJet Professional P1102;CMD:ZJS,MLC,PJL;');
    expect(zj.hostBased, 'HP ZjStream');
  });
}
