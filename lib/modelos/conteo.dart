import 'package:flutter/material.dart';

import '../config.dart';
import 'fichas.dart';
import 'util.dart';

// El «Conteo de inventario» de Mi panel (app 0.9.8, 29 oct 2026): lo que comparten la lista, el detalle y contar en el
// teléfono, con las mismas cuentas y los mismos textos de la web (`chat/conteos.blade.php` y `chat/conteo_contar.blade.php`).

/// Una cantidad redondeada a cuatro decimales, como las guarda el servidor (`decimal(22,4)`).
double r4(num n) => (n * 10000).round() / 10000;

String _miles(String s) => s.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');

/// «1.234», «2,5» o «−3» (`cant` de la web): hasta cuatro decimales, sin ceros de más, con el menos de verdad. Lo
/// contado en blanco (null, «sin contar», 29 oct 2026) es «—»: el 0 ya es «no hay ninguno».
String cantConteo(num? n) {
  if (n == null) return '—';
  final r = r4(n);
  final partes = r.abs().toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '').split('.');
  return '${r < 0 ? '−' : ''}${_miles(partes[0])}${partes.length > 1 ? ',${partes[1]}' : ''}';
}

/// Formatea una cantidad de línea de conteo respetando el empaque (`bulto > 1`) si la línea lo trae (`cantLinea` de la web),
/// o con [cantConteo] cuando se cuenta por unidades.
String cantLineaConteo(num? n, Map<String, dynamic> l) {
  if (n == null) return '—';
  final b = aNum(l['bulto']) > 1 ? aNum(l['bulto']).round() : 0;
  if (b <= 1) return cantConteo(n);
  final r = n.toDouble();
  final uds = (r.abs() * b).round();
  if (uds == 0) return '0';
  final c = uds ~/ b;
  final s = uds % b;
  final String txt;
  if (c > 0 && s > 0) {
    txt = '${_miles('$c')} ${c == 1 ? 'caja' : 'cajas'} y $s ${s == 1 ? 'suelta' : 'sueltas'}';
  } else if (c > 0) {
    txt = '${_miles('$c')} ${c == 1 ? 'caja' : 'cajas'}';
  } else {
    txt = '$s ${s == 1 ? 'suelta' : 'sueltas'}';
  }
  return '${r < -0.00005 ? '−' : ''}$txt';
}

/// «$1.234,50» o «−$12,00» (`dinero` de la web y `AvisoConteo::dinero`): siempre con sus dos decimales.
String dineroConteo(num n) {
  final r = (n * 100).round() / 100;
  final partes = r.abs().toStringAsFixed(2).split('.');
  return '${r < 0 ? '−' : ''}\$${_miles(partes[0])},${partes[1]}';
}

/// La cantidad que se escribe (`leerCantidad` de la web): coma decimal (o punto, si es uno solo), sin signos y hasta
/// cuatro decimales. Null si está vacía; NaN si no es un número así.
double? leerCantidadConteo(String s) {
  var t = s.replaceAll(RegExp(r'\s+'), '');
  if (t.isEmpty) return null;
  if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceFirst(',', '.');
  } else if ('.'.allMatches(t).length > 1) {
    t = t.replaceAll('.', '');
  }
  if (!RegExp(r'^\d+(\.\d{1,4})?$').hasMatch(t)) return double.nan;
  return double.parse(t);
}

/// Una cantidad para el recuadro: «2,5», sin puntos de miles (`cantidadParaEscribir` de la web).
String cantidadParaEscribir(num? n) {
  // Sin contar: la casilla en blanco, como la web (`enCaja`).
  if (n == null) return '';
  final r = r4(n);
  final s = r == r.roundToDouble() ? r.toInt().toString() : r.toString();
  return s.replaceFirst('.', ',');
}

/// La foto de una línea, por su ruta (`inventory_count/….jpg`): la sirve el servidor con el token
/// (`inventory-counts/photo`). Las direcciones que trae el detalle son las de la web, con sesión: aquí no sirven.
String urlFotoConteo(String path, {bool miniatura = false}) =>
    '$apiBase/inventory-counts/photo?p=${Uri.encodeQueryComponent(path)}${miniatura ? '&thumb=1' : ''}';

/// Una dirección del reporte que trae el detalle (relativa, de la web) en la de la app, que la baja con el token: los
/// PDF (`/formatos/conteo/N/pdf…`) y el CSV (`/chat/mi-panel/conteos/N?formato=csv`). Null si es otra cosa (esa se abre
/// en el sistema).
String? urlDeLaAppConteo(String relativa) {
  final r = relativa.trim();
  if (r.startsWith('/formatos/conteo/')) return '$apiBase$r';
  if (r.startsWith('/chat/mi-panel/conteos/')) return '$apiBase${r.substring('/chat'.length)}';
  return null;
}

const _tonoCian = Tono(Color(0xFFCFFAFE), Color(0xFF0E7490), Color(0xFF67E8F9));
const _tonoMorado = Tono(Color(0xFFEDE9FE), Color(0xFF6D28D9), Color(0xFFC4B5FD));

/// El color de la fase o del estado con los nombres del chat (`AvisoConteo::color`): `teal` es la revisión de
/// Operaciones, cian como en la web.
Tono tonoDeConteo(String color) => switch (color) {
      'teal' => _tonoCian,
      'primary' => _tonoMorado,
      _ => tonoDeInventario(color),
    };

/// Los nombres cortos de las fases para la barra del detalle (`CORTO` de la web), por el NOMBRE: una fase que cambie de
/// nombre en el servidor sale con el suyo entero.
const cortoDeFase = {
  'Revisión de la tienda': 'Tienda',
  'Revisión de Operaciones': 'Operaciones',
  'Aprobación administrativa': 'Aprobación',
  'Ajuste de stock': 'Ajuste',
};

/// Lo que no es el botón de una tarjeta: devolver, rechazar y descartar se deciden mirando el detalle. Los de la anulación
/// (12 nov 2026) solo van en la hoja: el servidor no los manda en la tarjeta, y si llegaran, tampoco.
const noEnTarjeta = {
  'devolver',
  'devolver_operaciones',
  'rechazar_tienda',
  'rechazar_admin',
  'descartar',
  'anular',
  'aprobar_anulacion',
  'rechazar_anulacion',
  'solicitar_anulacion',
};

/// Los estados que ya no siguen ningún paso (la fase «Cerrado»): aplicado, descartado y, desde el 12 nov 2026, anulado por
/// Dirección (`cerrado` de la web).
const estadosCerradosConteo = {'aplicado', 'descartado', 'anulado'};

bool conteoCerrado(String clave) => estadosCerradosConteo.contains(clave);

/// Lo de la tienda con stock que el conteo ni tiene («Por contar», `porContarDe` de la web): con algo así no se termina.
int porContarDeConteo(Map<String, dynamic> d) {
  final pc = d['por_contar'];
  return pc is Map ? aInt(pc['mas']) + aInt(pc['menos']) : 0;
}

/// Los pasos del analista sobre SU conteo: en el de otro no son el botón de la tarjeta (se cuenta encima de lo suyo).
const delAnalista = {'continuar', 'finalizar', 'reabrir'};

/// El botón de una tarjeta: el primero de los pasos de quien mira que se decide sin mirar el detalle (`tarjeta` de la web).
Map<String, dynamic>? pasoDeLaTarjeta(Map<String, dynamic> it) {
  final ajeno = it['es_mio'] == false;
  for (final a in aListaDeMapas(it['acciones'])) {
    final c = aTexto(a['clave']);
    if (noEnTarjeta.contains(c) || (ajeno && delAnalista.contains(c))) continue;
    return a;
  }
  return null;
}

/// El color de un botón por lo que hace (`TONO` de la web): verde avanza, azul es trabajo, naranja devuelve, rojo rechaza.
Color colorDelPaso(Map<String, dynamic> a) {
  const verde = Color(0xFF15803D);
  const azul = Color(0xFF1D4ED8);
  const naranja = Color(0xFFC2410C);
  const rojo = Color(0xFFB91C1C);
  return switch (aTexto(a['clave'])) {
    'continuar' || 'reabrir' => azul,
    'analizar' || 'aceptar' || 'aprobar' || 'aplicar' || 'finalizar' => verde,
    'devolver' || 'devolver_operaciones' => naranja,
    'rechazar_tienda' || 'rechazar_admin' || 'descartar' => rojo,
    // La anulación (12 nov 2026): anular y aprobarla cierran el conteo; pedirla y rechazarla, naranja.
    'anular' || 'aprobar_anulacion' => rojo,
    'rechazar_anulacion' || 'solicitar_anulacion' => naranja,
    _ => switch (aTexto(a['estilo'])) {
        'peligro' => rojo,
        'principal' => verde,
        'aviso' => naranja,
        _ => azul,
      },
  };
}

/// Ayudar a contar el conteo abierto de otro (16 nov 2026, `App\Conteos\Ayuda` del servidor). La tarjeta lleva
/// `ayudo` (quien mira ya ayuda) y `puede_ayudar` (puede empezar): su botón es «Seguir ayudando» o «Ayudar a contar» en vez
/// del paso, que en el conteo de otro no es suyo. Null si no se ayuda en éste.
({bool sigo})? ayudaDeLaTarjeta(Map<String, dynamic> it) {
  if (aTexto(aMapa(it['estado'])['clave']) != 'abierto') return null;
  if (aBool(it['ayudo'])) return (sigo: true);
  if (aBool(it['puede_ayudar'])) return (sigo: false);
  return null;
}

/// Quiénes cuentan un conteo (`contando`: `[{id, nombre, productos, dueno}]`).
List<Map<String, dynamic>> quienesCuentan(Map<String, dynamic> d) => aListaDeMapas(d['contando']);

/// «Contó Zoar Rollings», o «Cuentan Zoar Rollings, Pedro Pérez» si alguien ayuda (`quienCuenta` de la web).
String quienCuentaConteo(Map<String, dynamic> it) {
  final q = quienesCuentan(it);
  if (q.length < 2) return 'Contó ${aTexto(it['supervisor']).isEmpty ? '—' : aTexto(it['supervisor'])}';
  return 'Cuentan ${q.map((p) => aTexto(p['nombre'])).join(', ')}';
}

/// «Zoar Rollings (40), Pedro Pérez (3)»: quién contó y cuántos productos cada uno, cuando son más de uno; vacío si no.
String loContaronConteo(Map<String, dynamic> d) {
  final q = quienesCuentan(d);
  if (q.length < 2) return '';
  return q.map((p) => '${aTexto(p['nombre'])} (${aInt(p['productos'])})').join(', ');
}

/// El número del conteo que abre «Continuar» (`/chat/mi-panel/conteos/contar/N`), o 0.
int conteoDelEnlace(String enlace) => aInt(RegExp(r'/contar/(\d+)').firstMatch(enlace)?.group(1));

/// La última devolución o el rechazo de administración como los firma el servidor en `obs_aprobacion` (`leerMotivo` de
/// la web): el título, quién, cuándo y el motivo. Lo que no tenga esa forma se enseña tal cual.
({String titulo, String quien, String cuando, String nota}) leerMotivoConteo(String t) {
  final s = t;
  var m = RegExp(r'^DEVUELTO A OPERACIONES (\d{2}/\d{2}/\d{4} \d{2}:\d{2}) por (.*?): ([\s\S]*)$').firstMatch(s);
  if (m != null) return (titulo: 'Devuelto a Operaciones', quien: m.group(2)!, cuando: m.group(1)!, nota: m.group(3)!);
  m = RegExp(r'^RECHAZADO (\d{2}/\d{2}/\d{4} \d{2}:\d{2}) por (.*?): ([\s\S]*)$').firstMatch(s);
  if (m != null) return (titulo: 'Rechazado por administración', quien: m.group(2)!, cuando: m.group(1)!, nota: m.group(3)!);
  m = RegExp(r'^Devuelto de "[^"]*" a "[^"]*" por (.*?): ([\s\S]*)$').firstMatch(s);
  if (m != null) return (titulo: 'Devuelto un paso', quien: m.group(1)!, cuando: '', nota: m.group(2)!);
  return (titulo: '', quien: '', cuando: '', nota: s);
}

/// Quién tiene el conteo ahora, en una frase (`quienSigue` de la web).
String quienSigueConteo(Map<String, dynamic> d) {
  final f = aMapa(d['flujo']);
  final analista = aTexto(d['supervisor']).isEmpty ? 'el analista' : aTexto(d['supervisor']);
  final responsable = aTexto(f['responsable']);
  return switch (aTexto(aMapa(d['estado'])['clave'])) {
    'abierto' => 'Lo está contando $analista.',
    'rechazado' => 'Le toca a $analista: reabrirlo y corregirlo.',
    'pendiente_aprobacion' => 'Le toca al líder de tienda${responsable.isEmpty ? '' : ' ($responsable)'}: revisarlo y aceptarlo o rechazarlo.',
    'informado' || 'aceptado' => 'Le toca a Operaciones: revisarlo, corregir si hace falta y enviarlo a aprobación.',
    'analizado' => 'Le toca a administración: aprobarlo, devolverlo a Operaciones o rechazarlo al analista.',
    'aprobado' => 'Le toca a Operaciones: aplicar el ajuste de stock o descartarlo.',
    'aplicado' => 'Cerrado: el stock quedó ajustado.',
    'descartado' => 'Cerrado sin tocar el stock.',
    'anulado' => 'Cerrado: lo anuló Dirección.',
    _ => '',
  };
}

/// «falta 2» / «faltan 3,5» y «sobra 1» / «sobran 4» (`faltan` y `sobran` de la web).
String faltanConteo(num n) => '${r4(n) == 1 ? 'falta' : 'faltan'} ${cantConteo(n)}';

String sobranConteo(num n) => '${r4(n) == 1 ? 'sobra' : 'sobran'} ${cantConteo(n)}';
