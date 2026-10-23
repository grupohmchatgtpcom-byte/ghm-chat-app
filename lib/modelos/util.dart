import 'dart:math';

import 'package:flutter/material.dart';

/// Lectores tolerantes: el PHP del chat a veces manda un número como texto o
/// un booleano como 0/1. Ninguno lanza: un dato raro no tumba la pantalla.
int aInt(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse('${v ?? ''}'.trim()) ?? 0;
}

bool aBool(dynamic v) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  final s = '${v ?? ''}'.trim().toLowerCase();
  return s == '1' || s == 'true';
}

String aTexto(dynamic v) => v == null ? '' : '$v';

/// Un monto: el PHP lo manda como número o como texto (`"150.00"`, las columnas DECIMAL). Null si no hay nada.
double? aNumONulo(dynamic v) {
  if (v is num) return v.toDouble();
  final s = aTexto(v).trim();
  return s.isEmpty ? null : double.tryParse(s);
}

double aNum(dynamic v) => aNumONulo(v) ?? 0;

/// Las fechas del chat llegan en la hora del negocio y sin zona
/// (`2026-10-17 07:38:13`). Los teléfonos están en el mismo huso, así que se
/// leen como hora local.
DateTime? aFecha(dynamic v) {
  final s = aTexto(v).trim();
  if (s.isEmpty) return null;
  return DateTime.tryParse(s.contains('T') ? s : s.replaceFirst(' ', 'T'));
}

Map<String, dynamic> aMapa(dynamic v) => v is Map<String, dynamic> ? v : <String, dynamic>{};

List<Map<String, dynamic>> aListaDeMapas(dynamic v) =>
    v is List ? v.whereType<Map<String, dynamic>>().toList() : <Map<String, dynamic>>[];

/// `#2563eb` → Color. Null si no es un color.
Color? aColor(dynamic v) {
  var s = aTexto(v).trim().replaceFirst('#', '');
  if (s.length == 6) s = 'FF$s';
  final n = int.tryParse(s, radix: 16);
  return (s.length == 8 && n != null) ? Color(n) : null;
}

/// Las iniciales de un nombre: «Juan Pérez» → «JP».
String inicialesDe(String nombre) {
  final partes = nombre.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (partes.isEmpty) return '?';
  final a = partes.first.characters.first;
  final b = partes.length > 1 ? partes[1].characters.first : '';
  return (a + b).toUpperCase();
}

/// Un identificador para no duplicar un mensaje al reintentarlo
/// (`cliente_uuid` de `ajax/enviar`): UUID v4 con números seguros.
String nuevoUuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}
