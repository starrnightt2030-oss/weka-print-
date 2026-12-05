/// Small JSON persistence on SharedPreferences.
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class Store {
  final SharedPreferences _p;
  Store._(this._p);
  static Future<Store> open() async => Store._(await SharedPreferences.getInstance());

  dynamic read(String k) {
    final s = _p.getString(k);
    if (s == null) return null;
    try {
      return jsonDecode(s);
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String k, Object? v) => _p.setString(k, jsonEncode(v));
}
