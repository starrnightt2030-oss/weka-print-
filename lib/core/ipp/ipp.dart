/// Minimal, complete IPP/1.1–2.0 message codec (RFC 8010).
library;

import 'dart:convert';
import 'dart:typed_data';

abstract class Tag {
  static const operation = 0x01, job = 0x02, end = 0x03, printer = 0x04, unsupported = 0x05;
  static const unsupportedValue = 0x10, unknown = 0x12, noValue = 0x13;
  static const integer = 0x21, boolean = 0x22, enumeration = 0x23;
  static const octetString = 0x30, dateTime = 0x31, resolution = 0x32, rangeOfInteger = 0x33;
  static const begCollection = 0x34, textWithLanguage = 0x35, nameWithLanguage = 0x36, endCollection = 0x37;
  static const text = 0x41, name = 0x42, keyword = 0x44, uri = 0x45, uriScheme = 0x46;
  static const charset = 0x47, naturalLanguage = 0x48, mimeMediaType = 0x49, memberAttrName = 0x4A;
}

abstract class Op {
  static const printJob = 0x0002, validateJob = 0x0004, createJob = 0x0005, sendDocument = 0x0006;
  static const cancelJob = 0x0008, getJobAttributes = 0x0009, getJobs = 0x000A, getPrinterAttributes = 0x000B;
}

class IppResolution {
  final int x, y, units; // units 3 = dpi
  const IppResolution(this.x, this.y, [this.units = 3]);
  @override
  String toString() => '${x}x$y';
}

class IppRange {
  final int lo, hi;
  const IppRange(this.lo, this.hi);
}

/// One attribute: a name, a value tag and one or more values.
/// Values are int, bool, String, IppResolution, IppRange, Uint8List or a `Map<String, IppAttr>` collection.
class IppAttr {
  final String name;
  final int tag;
  final List<Object?> values;
  IppAttr(this.name, this.tag, this.values);

  Object? get value => values.isEmpty ? null : values.first;
  String? get string => value is String ? value as String : null;
  int? get integer => value is int ? value as int : null;
  List<String> get strings => values.whereType<String>().toList();
  List<int> get ints => values.whereType<int>().toList();

  @override
  String toString() => '$name=${values.join(',')}';
}

class IppGroup {
  final int tag;
  final List<IppAttr> attrs = [];
  IppGroup(this.tag);
  IppAttr? operator [](String n) {
    for (final a in attrs) {
      if (a.name == n) return a;
    }
    return null;
  }
}

class IppMessage {
  int version; // 0x0101 or 0x0200
  int code; // operation id or status code
  int requestId;
  final List<IppGroup> groups = [];
  IppMessage(this.code, {this.version = 0x0101, this.requestId = 1});

  IppGroup group(int tag) {
    for (final g in groups) {
      if (g.tag == tag) return g;
    }
    final g = IppGroup(tag);
    groups.add(g);
    return g;
  }

  /// First attribute with this name in any group.
  IppAttr? operator [](String n) {
    for (final g in groups) {
      final a = g[n];
      if (a != null) return a;
    }
    return null;
  }

  Map<String, IppAttr> attrsOf(int tag) => {for (final g in groups.where((g) => g.tag == tag)) for (final a in g.attrs) a.name: a};

  bool get ok => code < 0x0100;

  // ---------------- encoding ----------------

  Uint8List encode() {
    final b = BytesBuilder();
    void u8(int v) => b.addByte(v & 0xff);
    void u16(int v) {
      u8(v >> 8);
      u8(v);
    }

    void u32(int v) {
      u16(v >> 16);
      u16(v);
    }

    void bytesWithLen(List<int> v) {
      u16(v.length);
      b.add(v);
    }

    void value(int tag, Object? v) {
      switch (v) {
        case null:
          u16(0);
        case bool x:
          u16(1);
          u8(x ? 1 : 0);
        case int x:
          u16(4);
          u32(x);
        case IppResolution r:
          u16(9);
          u32(r.x);
          u32(r.y);
          u8(r.units);
        case IppRange r:
          u16(8);
          u32(r.lo);
          u32(r.hi);
        case Uint8List x:
          bytesWithLen(x);
        case String s:
          bytesWithLen(utf8.encode(s));
        default:
          throw ArgumentError('Unsupported IPP value $v');
      }
    }

    void attr(String name, int tag, List<Object?> values) {
      for (var i = 0; i < values.length; i++) {
        final v = values[i];
        final n = i == 0 ? name : '';
        if (v is Map<String, IppAttr>) {
          u8(Tag.begCollection);
          bytesWithLen(utf8.encode(n));
          u16(0);
          for (final m in v.values) {
            u8(Tag.memberAttrName);
            u16(0);
            bytesWithLen(utf8.encode(m.name));
            // member values: written with empty names
            for (var j = 0; j < m.values.length; j++) {
              if (m.values[j] is Map<String, IppAttr>) {
                attr('', m.tag, [m.values[j]]);
              } else {
                u8(m.tag);
                u16(0);
                value(m.tag, m.values[j]);
              }
            }
          }
          u8(Tag.endCollection);
          u16(0);
          u16(0);
        } else {
          u8(tag);
          bytesWithLen(utf8.encode(n));
          value(tag, v);
        }
      }
    }

    u16(version);
    u16(code);
    u32(requestId);
    for (final g in groups) {
      u8(g.tag);
      for (final a in g.attrs) {
        attr(a.name, a.tag, a.values);
      }
    }
    u8(Tag.end);
    return b.toBytes();
  }

  // ---------------- decoding ----------------

  static IppMessage decode(Uint8List d) {
    final bd = ByteData.sublistView(d);
    var p = 0;
    int u8() => d[p++];
    int u16() {
      final v = bd.getUint16(p);
      p += 2;
      return v;
    }

    Uint8List take(int n) {
      final v = Uint8List.sublistView(d, p, p + n);
      p += n;
      return v;
    }

    if (d.length < 8) throw const FormatException('IPP response too short');
    final m = IppMessage(0);
    m.version = u16();
    m.code = u16();
    m.requestId = bd.getUint32(p);
    p += 4;

    Object? readValue(int tag, Uint8List v) {
      final vb = ByteData.sublistView(v);
      switch (tag) {
        case Tag.integer:
        case Tag.enumeration:
          return v.length >= 4 ? vb.getInt32(0) : 0;
        case Tag.boolean:
          return v.isNotEmpty && v[0] != 0;
        case Tag.resolution:
          return v.length >= 9 ? IppResolution(vb.getInt32(0), vb.getInt32(4), v[8]) : null;
        case Tag.rangeOfInteger:
          return v.length >= 8 ? IppRange(vb.getInt32(0), vb.getInt32(4)) : null;
        case Tag.textWithLanguage:
        case Tag.nameWithLanguage:
          if (v.length < 4) return '';
          final ll = vb.getUint16(0);
          final tl = vb.getUint16(2 + ll);
          return utf8.decode(v.sublist(4 + ll, 4 + ll + tl), allowMalformed: true);
        case Tag.octetString:
        case Tag.dateTime:
          return Uint8List.fromList(v);
        case Tag.unsupportedValue:
        case Tag.unknown:
        case Tag.noValue:
          return null;
        default:
          return utf8.decode(v, allowMalformed: true);
      }
    }

    // Reads a collection body after its begCollection header.
    Map<String, IppAttr> readCollection() {
      final map = <String, IppAttr>{};
      IppAttr? cur;
      while (p < d.length) {
        final tag = u8();
        final nl = u16();
        take(nl);
        final vl = u16();
        final v = take(vl);
        if (tag == Tag.endCollection) break;
        if (tag == Tag.memberAttrName) {
          cur = null;
          final name = utf8.decode(v, allowMalformed: true);
          // value follows with its own tag
          cur = IppAttr(name, 0, []);
          map[name] = cur;
          continue;
        }
        if (cur == null) continue;
        final target = cur;
        final val = tag == Tag.begCollection ? readCollection() : readValue(tag, v);
        if (target.values.isEmpty) {
          map[target.name] = IppAttr(target.name, tag, [val]);
          cur = map[target.name];
        } else {
          target.values.add(val);
        }
      }
      return map;
    }

    IppGroup? g;
    IppAttr? last;
    while (p < d.length) {
      final tag = u8();
      if (tag == Tag.end) break;
      if (tag < 0x10) {
        g = IppGroup(tag);
        m.groups.add(g);
        last = null;
        continue;
      }
      final nl = u16();
      final name = utf8.decode(take(nl), allowMalformed: true);
      final vl = u16();
      final v = take(vl);
      final val = tag == Tag.begCollection ? readCollection() : readValue(tag, v);
      if (name.isEmpty && last != null) {
        last.values.add(val);
      } else {
        last = IppAttr(name, tag, [val]);
        (g ??= m.group(Tag.operation)).attrs.add(last);
      }
    }
    return m;
  }
}

/// Builder helpers.
extension IppGroupAdd on IppGroup {
  void add(String name, int tag, Object? v) => attrs.add(IppAttr(name, tag, v is List ? v.cast<Object?>() : [v]));
}

IppAttr member(String name, int tag, Object? v) => IppAttr(name, tag, v is List ? v.cast<Object?>() : [v]);

String ippStatusText(int code) {
  const t = {
    0x0400: 'client-error-bad-request',
    0x0401: 'client-error-forbidden',
    0x0402: 'client-error-not-authenticated',
    0x0403: 'client-error-not-authorized',
    0x0404: 'client-error-not-possible',
    0x0405: 'client-error-timeout',
    0x0406: 'client-error-not-found',
    0x040A: 'client-error-document-format-not-supported',
    0x040B: 'client-error-attributes-or-values-not-supported',
    0x0500: 'server-error-internal-error',
    0x0501: 'server-error-operation-not-supported',
    0x0503: 'server-error-version-not-supported',
    0x0506: 'server-error-not-accepting-jobs',
    0x0507: 'server-error-busy',
  };
  return t[code] ?? '0x${code.toRadixString(16)}';
}
