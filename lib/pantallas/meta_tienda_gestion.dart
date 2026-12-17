import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../estado/cashea_estado.dart' show czNumero, czPlural, czUsd;
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import 'meta_tienda.dart' show metaCantidad, metaFaltaTxt, metaNombreMes, metaPct, metaUsd0;

// Edición de metas y vista consolidada «Todas las tiendas» en Mi panel (`1f2abfcb`, 4 dic 2026).
// Usa los mismos endpoints que la web (`mi-panel/meta-tienda/gestion` y `mi-panel/meta-tienda/guardar`).

Color get _gPapel => pal.tarjeta;
Color get _gHueco => pal.claro(const Color(0xFFF1F5F9));
Color get _gTinta => pal.tinta;
Color get _gGris => pal.gris;
Color get _gLinea => pal.claro(const Color(0xFFE2E8F0));
Color get _gRaya => pal.nocturno ? pal.gris2 : const Color(0xFF64748B);
Color get _gVerde => pal.oscuro(const Color(0xFF15803D));
Color get _gVerdeVivo => pal.oscuro(const Color(0xFF16A34A));
Color get _gVerdeVelo => pal.claro(const Color(0xFFDCFCE7));
Color get _gRojo => pal.oscuro(const Color(0xFFB91C1C));
Color get _gRojoVelo => pal.claro(const Color(0xFFFEE2E2));
Color get _gAzul => pal.oscuro(const Color(0xFF1D4ED8));
Color get _gAzulVelo => pal.claro(const Color(0xFFDBEAFE));
Color get _gAmbar => pal.oscuro(const Color(0xFFB45309));
Color get _gAmbarVelo => pal.claro(const Color(0xFFFEF3C7));

List<(Color, Color)> get _gMedallas => [
      (pal.claro(const Color(0xFFFDE68A)), pal.oscuro(const Color(0xFF78350F))),
      (pal.claro(const Color(0xFFE2E8F0)), pal.oscuro(const Color(0xFF334155))),
      (pal.claro(const Color(0xFFFED7AA)), pal.oscuro(const Color(0xFF7C2D12))),
    ];

const _tabular = [FontFeature.tabularFigures()];

const _topeMeta = 999999999.0;

/// Parsea un monto escrito por el usuario con los separadores del negocio (igual que `leerMonto` en web y `Util::num_uf`).
/// Devuelve `(valido: true, monto: null)` si está vacío (significa quitar la meta).
({bool valido, double? monto}) metaLeerMonto(String raw, {String miles = '.', String decimal = ','}) {
  final t = raw.replaceAll(RegExp(r'[\s$]'), '');
  if (t.isEmpty) return (valido: true, monto: null);
  if (!RegExp(r'^[\d.,]+$').hasMatch(t)) return (valido: false, monto: null);
  double? n;
  if (decimal == ',' && !t.contains(',') && RegExp(r'^\d+\.\d{1,2}$').hasMatch(t)) {
    n = double.tryParse(t);
  } else {
    var limpio = t;
    if (miles.isNotEmpty) limpio = limpio.replaceAll(miles, '');
    if (decimal.isNotEmpty && decimal != '.') limpio = limpio.replaceAll(decimal, '.');
    n = double.tryParse(limpio);
  }
  if (n == null || !n.isFinite || n < 0 || n > _topeMeta) return (valido: false, monto: null);
  return (valido: true, monto: n);
}

/// Formatea un monto de meta para mostrarlo en un campo editable (`20000` -> `20.000`).
String metaEscribirMonto(double? v) => v == null ? '' : metaCantidad(v);

/// Arma el mapa de campos form-urlencoded para `POST /mi-panel/meta-tienda/guardar`.
Map<String, String> metaPayloadGuardar(String mes, Map<int, double?> cambios) {
  final campos = <String, String>{'mes': mes};
  for (final e in cambios.entries) {
    final v = e.value;
    campos['metas[${e.key}]'] = (v == null || v <= 0) ? '' : v.toStringAsFixed(2);
  }
  return campos;
}

/// Botón compacto de cabecera para abrir la configuración de metas (solo si `gestionar == true`).
class BotonEditarMetasCabecera extends StatelessWidget {
  const BotonEditarMetasCabecera({super.key, required this.soloIcono, required this.alTocar});

  final bool soloIcono;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final forma = BorderRadius.circular(999);
    return Tooltip(
      message: 'Editar metas',
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: 'Editar metas',
        excludeSemantics: true,
        child: Material(
          color: _gPapel,
          borderRadius: forma,
          elevation: 0,
          child: InkWell(
            key: const ValueKey('mt_editar'),
            borderRadius: forma,
            onTap: alTocar,
            child: Container(
              height: 40,
              width: soloIcono ? 40 : null,
              padding: soloIcono ? null : const EdgeInsets.fromLTRB(11, 0, 14, 0),
              decoration: BoxDecoration(
                borderRadius: forma,
                border: Border.all(color: pal.nocturno ? _gLinea : const Color(0x0F0F172A)),
                boxShadow: const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 3, offset: Offset(0, 1))],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.edit_outlined, size: 19, color: _gAzul),
                  if (!soloIcono) ...[
                    const SizedBox(width: 6),
                    Text('Metas', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _gTinta)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Panel «Detalle por tienda» cuando el usuario mira el consolidado «Todas las tiendas».
class PanelDetalleTiendas extends StatefulWidget {
  const PanelDetalleTiendas({
    super.key,
    required this.datos,
    required this.gestiona,
    required this.alVerTienda,
    required this.alEditarUna,
    required this.alEditarTodas,
  });

  final Map<String, dynamic> datos;
  final bool gestiona;
  final void Function(int id) alVerTienda;
  final void Function(int id) alEditarUna;
  final VoidCallback alEditarTodas;

  @override
  State<PanelDetalleTiendas> createState() => _PanelDetalleTiendasState();
}

class _PanelDetalleTiendasState extends State<PanelDetalleTiendas> {
  String _orden = 'pct';
  bool _verSinMeta = false;

  List<Map<String, dynamic>> _ordenadas(List<Map<String, dynamic>> src) {
    double cmDe(Map<String, dynamic> x) => aNum(aMapa(aMapa(x['cmcx'])['CM'])['monto']);
    double cxDe(Map<String, dynamic> x) => aNum(aMapa(aMapa(x['cmcx'])['CX'])['monto']);
    final copia = List<Map<String, dynamic>>.from(src);
    copia.sort((a, b) {
      switch (_orden) {
        case 'nombre':
          return txt(a, 'nombre').toLowerCase().compareTo(txt(b, 'nombre').toLowerCase());
        case 'neto':
          final c = aNum(b['neto']).compareTo(aNum(a['neto']));
          return c != 0 ? c : aInt(a['posicion']).compareTo(aInt(b['posicion']));
        case 'cm':
          final c = cmDe(b).compareTo(cmDe(a));
          return c != 0 ? c : aInt(a['posicion']).compareTo(aInt(b['posicion']));
        case 'cx':
          final c = cxDe(b).compareTo(cxDe(a));
          return c != 0 ? c : aInt(a['posicion']).compareTo(aInt(b['posicion']));
        case 'falta':
          return aNum(b['falta']).compareTo(aNum(a['falta']));
        default:
          return aInt(a['posicion']).compareTo(aInt(b['posicion']));
      }
    });
    return copia;
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.datos;
    final lista = _ordenadas(aListaDeMapas(d['detalle_tiendas']));
    if (lista.isEmpty) return const SizedBox.shrink();
    final sinMeta = widget.gestiona ? aListaDeMapas(d['sin_meta']) : const <Map<String, dynamic>>[];
    final rk = d['ranking'] is Map ? aMapa(d['ranking']) : null;
    final esp = rk != null && txt(rk, 'estado') == 'en_curso' ? aNumONulo(rk['esperado']) : null;
    final diasQuedan = aInt(aMapa(aMapa(d['tablero'])['dias'])['quedan']);
    final sub = '${czPlural(lista.length, 'tienda con meta', 'tiendas con meta')}'
        '${sinMeta.isNotEmpty ? ' · ${sinMeta.length} sin meta' : ''} · toca una para abrir su tablero';

    return Container(
      key: const ValueKey('mt_panel_tiendas'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: _gPapel,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _gLinea),
        boxShadow: const [BoxShadow(color: Color(0x0A0F172A), blurRadius: 3, offset: Offset(0, 1))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(header: true, child: Text('Detalle por tienda', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _gTinta, letterSpacing: -0.2))),
                    const SizedBox(height: 2),
                    Text(sub, style: TextStyle(fontSize: 12.5, color: _gGris, fontFeatures: _tabular)),
                  ],
                ),
              ),
              if (widget.gestiona)
                TextButton.icon(
                  key: const ValueKey('mt_td_editar'),
                  onPressed: widget.alEditarTodas,
                  icon: Icon(Icons.edit_outlined, size: 17, color: _gAzul),
                  label: Text('Editar metas', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _gAzul)),
                  style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final op in const [
                  ('pct', '% Meta'),
                  ('neto', 'Vendido'),
                  ('cm', 'CM \$'),
                  ('cx', 'CX \$'),
                  ('falta', 'Falta'),
                  ('nombre', 'A–Z'),
                ]) ...[
                  _ChipOrden(
                    key: ValueKey('mt_td_ord_${op.$1}'),
                    texto: op.$2,
                    activo: _orden == op.$1,
                    alTocar: () => setState(() => _orden = op.$1),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < lista.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _TarjetaDetalleTienda(
              t: lista[i],
              esperado: esp,
              mostrarMedalla: _orden == 'pct',
              diasQuedan: diasQuedan,
              esDia: txt(d, 'periodo') == 'dia',
              gestiona: widget.gestiona,
              alVer: () => widget.alVerTienda(aInt(lista[i]['id'])),
              alEditar: () => widget.alEditarUna(aInt(lista[i]['id'])),
            ),
          ],
          if (sinMeta.isNotEmpty) ...[
            const SizedBox(height: 12),
            Material(
              color: _gHueco,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                key: const ValueKey('mt_sin_meta_toggle'),
                borderRadius: BorderRadius.circular(14),
                onTap: () => setState(() => _verSinMeta = !_verSinMeta),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      Icon(Icons.store_mall_directory_outlined, size: 18, color: _gGris),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Ver ${czPlural(sinMeta.length, 'tienda sin meta', 'tiendas sin meta')} en ${txt(d, 'nombre_mes')}',
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _gTinta),
                        ),
                      ),
                      Icon(_verSinMeta ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: _gGris),
                    ],
                  ),
                ),
              ),
            ),
            if (_verSinMeta) ...[
              const SizedBox(height: 8),
              for (final s in sinMeta)
                Container(
                  key: ValueKey('mt_sin_meta_${aInt(s['id'])}'),
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                  decoration: BoxDecoration(
                    color: _gPapel,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _gLinea),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(txt(s, 'nombre'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _gTinta)),
                            const SizedBox(height: 2),
                            Text(
                              'Lleva ${czUsd(s['neto'])} · ${czPlural(aInt(s['facturas']), 'factura', 'facturas')}'
                              '${aNumONulo(s['meta_anterior']) != null ? ' · ant.: ${metaUsd0(aNum(s['meta_anterior']))}' : ''}',
                              style: TextStyle(fontSize: 12, color: _gGris, fontFeatures: _tabular),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        key: ValueKey('mt_poner_meta_${aInt(s['id'])}'),
                        onPressed: () => widget.alEditarUna(aInt(s['id'])),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          minimumSize: const Size(0, 36),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: const Text('Poner meta', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ChipOrden extends StatelessWidget {
  const _ChipOrden({super.key, required this.texto, required this.activo, required this.alTocar});

  final String texto;
  final bool activo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: activo ? _gTinta : _gHueco,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Text(
            texto,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: activo ? pal.fondo : _gGris,
            ),
          ),
        ),
      ),
    );
  }
}

class _TarjetaDetalleTienda extends StatelessWidget {
  const _TarjetaDetalleTienda({
    required this.t,
    required this.esperado,
    required this.mostrarMedalla,
    required this.diasQuedan,
    this.esDia = false,
    required this.gestiona,
    required this.alVer,
    required this.alEditar,
  });

  final Map<String, dynamic> t;
  final double? esperado;
  final bool mostrarMedalla;
  final int diasQuedan;
  final bool esDia;
  final bool gestiona;
  final VoidCallback alVer;
  final VoidCallback alEditar;

  @override
  Widget build(BuildContext context) {
    final id = aInt(t['id']);
    final pos = aInt(t['posicion']);
    final pct = math.max(0.0, aNumONulo(t['pct']) ?? 0).toDouble();
    final llego = aBool(t['llego']);
    final estado = txt(t, 'estado');
    final medalla = mostrarMedalla && pos >= 1 && pos <= 3 ? _gMedallas[pos - 1] : null;
    final esp = esperado;

    late final String estTxt;
    late final Color estFondo;
    late final Color estLetra;
    if (llego) {
      estTxt = 'Meta lograda';
      estFondo = _gVerdeVelo;
      estLetra = _gVerde;
    } else if (esp != null) {
      final bien = pct >= esp;
      estTxt = bien ? 'Al ritmo' : 'Bajo ritmo';
      estFondo = bien ? _gAzulVelo : _gAmbarVelo;
      estLetra = bien ? _gAzul : _gAmbar;
    } else if (estado == 'cerrado') {
      estTxt = 'Cerró en ${metaPct(pct)} %';
      estFondo = _gHueco;
      estLetra = _gGris;
    } else {
      estTxt = 'Por empezar';
      estFondo = _gHueco;
      estLetra = _gGris;
    }

    final metaSub = llego
        ? (aNum(t['superado']) > 0.5 ? '+${metaUsd0(aNum(t['superado']))} superado' : 'Justo en la meta')
        : (estado == 'futuro' ? 'Empieza el 1' : 'Faltan ${metaFaltaTxt(aNum(t['falta']))}');
    final metaSubColor = llego ? _gVerde : (estado == 'cerrado' ? _gRojo : _gGris);

    final hoy = aMapa(t['hoy']);
    final hoySub = estado == 'en_curso' && !esDia
        ? 'Hoy: ${czUsd(hoy['neto'])} (${aInt(hoy['facturas'])} fact.)'
        : czPlural(aInt(t['facturas']), 'factura', 'facturas');

    final porDiaVal = estado == 'en_curso' && !llego && aNum(t['por_dia']) > 0
        ? metaUsd0(aNum(t['por_dia']))
        : (llego ? 'Lograda' : '—');
    final porDiaSub = estado == 'en_curso' && !llego && aNum(t['por_dia']) > 0 && diasQuedan > 0
        ? 'en ${czPlural(diasQuedan, 'día', 'días')}'
        : '';

    final pr = t['proyeccion'] is Map ? aMapa(t['proyeccion']) : null;
    String proyVal = '—';
    String proySub = '';
    Color proySubColor = _gGris;
    if (pr != null) {
      proyVal = metaUsd0(aNum(pr['monto']));
      final llegaPr = aBool(pr['llega']);
      proySub = llegaPr ? 'Llega a la meta' : 'Faltarían ${metaUsd0(-aNum(pr['diferencia']))}';
      proySubColor = llegaPr ? _gVerde : _gRojo;
    } else if (estado == 'cerrado') {
      proyVal = llego ? 'Llegó' : 'Faltó ${metaFaltaTxt(aNum(t['falta']))}';
      proySubColor = llego ? _gVerde : _gRojo;
    }

    final pie = <String>[
      '${czNumero(aInt(t['facturas']), 0)} fact.${aInt(t['facturas']) > 0 ? ' (ticket ${czUsd(t['ticket'])})' : ''}',
    ];
    if (aNum(t['devuelto']) > 0.004) pie.add('Dev.: −${czUsd(t['devuelto'])}');
    final cmcx = t['cmcx'] is Map ? aMapa(t['cmcx']) : null;
    if (cmcx != null) {
      final cm = aMapa(cmcx['CM']);
      final cx = aMapa(cmcx['CX']);
      if (aNum(cm['monto']) > 0.004 || aNum(cx['monto']) > 0.004) {
        pie.add('CM ${metaUsd0(aNum(cm['monto']))} (${metaCantidad(aNum(cm['unidades']))}) · CX ${metaUsd0(aNum(cx['monto']))} (${metaCantidad(aNum(cx['unidades']))})');
      }
    }
    final comp = t['comparacion'] is Map ? aMapa(t['comparacion']) : null;
    final cp = comp != null ? aNumONulo(comp['pct']) : null;
    if (cp != null) {
      pie.add('vs ant.: ${cp > 0 ? '+' : (cp < 0 ? '−' : '')}${czNumero(cp.abs(), 1)} %');
    }

    return Container(
      key: ValueKey('mt_td_card_$id'),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: llego ? _gVerdeVelo.withValues(alpha: pal.nocturno ? 0.16 : 0.35) : _gHueco.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: llego ? _gVerdeVivo.withValues(alpha: 0.45) : _gLinea),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: medalla?.$1 ?? _gPapel,
                  shape: BoxShape.circle,
                  border: medalla == null ? Border.all(color: _gLinea) : null,
                ),
                child: Text('$pos', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: medalla?.$2 ?? _gGris, fontFeatures: _tabular)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: ValueKey('mt_td_ir_$id'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: alVer,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(txt(t, 'nombre'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _gTinta)),
                              ),
                              const SizedBox(width: 2),
                              Icon(Icons.chevron_right_rounded, size: 18, color: _gGris),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                            decoration: BoxDecoration(color: estFondo, borderRadius: BorderRadius.circular(999)),
                            child: Text(estTxt, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: estLetra)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: metaPct(pct), style: const TextStyle(fontSize: 19, letterSpacing: -0.3)),
                  const TextSpan(text: '%', style: TextStyle(fontSize: 12)),
                ]),
                style: TextStyle(fontWeight: FontWeight.w900, color: llego ? _gVerde : _gTinta, fontFeatures: _tabular),
              ),
              if (gestiona) ...[
                const SizedBox(width: 6),
                Material(
                  color: _gPapel,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    key: ValueKey('mt_td_edit_$id'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: alEditar,
                    child: Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: _gLinea)),
                      child: Icon(Icons.edit_outlined, size: 17, color: _gAzul),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 7,
            child: LayoutBuilder(
              builder: (_, caja) => Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(color: _gLinea, borderRadius: BorderRadius.circular(4)))),
                  Container(
                    width: caja.maxWidth * math.min(100, pct) / 100,
                    decoration: BoxDecoration(color: llego ? _gVerdeVivo : _gTinta, borderRadius: BorderRadius.circular(4)),
                  ),
                  if (esp != null)
                    Positioned(
                      left: caja.maxWidth * math.min(100, math.max(0, esp)) / 100 - 1,
                      top: -2,
                      bottom: -2,
                      child: Container(width: 2, decoration: BoxDecoration(color: _gRaya, borderRadius: BorderRadius.circular(1))),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _MiniDato('Vendido neto', czUsd(t['neto']), sub: hoySub)),
              const SizedBox(width: 10),
              Expanded(child: _MiniDato('Meta', metaUsd0(aNum(t['meta'])), sub: metaSub, subColor: metaSubColor)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _MiniDato('Por día', porDiaVal, sub: porDiaSub, valColor: llego ? _gVerde : null)),
              const SizedBox(width: 10),
              Expanded(child: _MiniDato('Cierre al ritmo', proyVal, sub: proySub, subColor: proySubColor)),
            ],
          ),
          const SizedBox(height: 8),
          Divider(height: 1, color: _gLinea),
          const SizedBox(height: 6),
          Text(pie.join(' · '), style: TextStyle(fontSize: 11.5, color: _gGris, height: 1.35, fontFeatures: _tabular)),
        ],
      ),
    );
  }
}

class _MiniDato extends StatelessWidget {
  const _MiniDato(this.etiqueta, this.valor, {this.sub = '', this.subColor, this.valColor});

  final String etiqueta;
  final String valor;
  final String sub;
  final Color? subColor;
  final Color? valColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: _gPapel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _gLinea),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(etiqueta, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _gGris)),
          const SizedBox(height: 2),
          Text(valor, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: valColor ?? _gTinta, fontFeatures: _tabular)),
          if (sub.isNotEmpty)
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: subColor ?? _gGris, fontFeatures: _tabular)),
        ],
      ),
    );
  }
}

/// Abre la hoja rápida para editar la meta de UNA tienda (`POST /mi-panel/meta-tienda/guardar`).
/// Devuelve `true` si se guardó o quitó la meta.
Future<bool> abrirHojaEditarUnaMeta(
  BuildContext context, {
  required Api api,
  required String mes,
  required String tituloMes,
  required String nombreMes,
  required int locId,
  required String nombreTienda,
  required double neto,
  required double? metaActual,
  required double? metaAnterior,
  required String estado,
  required int diasQuedan,
  required String sepMiles,
  required String sepDecimal,
  required VoidCallback alAbrirTodas,
}) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: _gPapel,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (c) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
      child: _HojaEditarUna(
        api: api,
        mes: mes,
        tituloMes: tituloMes,
        nombreMes: nombreMes,
        locId: locId,
        nombreTienda: nombreTienda,
        neto: neto,
        metaActual: metaActual,
        metaAnterior: metaAnterior,
        estado: estado,
        diasQuedan: diasQuedan,
        sepMiles: sepMiles,
        sepDecimal: sepDecimal,
        alAbrirTodas: () {
          Navigator.of(c).pop(false);
          alAbrirTodas();
        },
      ),
    ),
  );
  return ok == true;
}

class _HojaEditarUna extends StatefulWidget {
  const _HojaEditarUna({
    required this.api,
    required this.mes,
    required this.tituloMes,
    required this.nombreMes,
    required this.locId,
    required this.nombreTienda,
    required this.neto,
    required this.metaActual,
    required this.metaAnterior,
    required this.estado,
    required this.diasQuedan,
    required this.sepMiles,
    required this.sepDecimal,
    required this.alAbrirTodas,
  });

  final Api api;
  final String mes;
  final String tituloMes;
  final String nombreMes;
  final int locId;
  final String nombreTienda;
  final double neto;
  final double? metaActual;
  final double? metaAnterior;
  final String estado;
  final int diasQuedan;
  final String sepMiles;
  final String sepDecimal;
  final VoidCallback alAbrirTodas;

  @override
  State<_HojaEditarUna> createState() => _HojaEditarUnaState();
}

class _HojaEditarUnaState extends State<_HojaEditarUna> {
  late final TextEditingController _ctrl;
  bool _guardando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: metaEscribirMonto(widget.metaActual));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  ({bool valido, double? monto}) get _leido => metaLeerMonto(_ctrl.text, miles: widget.sepMiles, decimal: widget.sepDecimal);

  Future<void> _guardar(double? valor) async {
    if (_guardando) return;
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      final r = await widget.api.post('/mi-panel/meta-tienda/guardar', metaPayloadGuardar(widget.mes, {widget.locId: valor}));
      if (!mounted) return;
      if (!aBool(r['ok'])) {
        setState(() {
          _guardando = false;
          _error = txt(r, 'msg').isNotEmpty ? txt(r, 'msg') : 'No se pudo guardar la meta.';
        });
        return;
      }
      Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = e.sinRed ? 'Sin conexión: no se pudo guardar.' : e.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final leido = _leido;
    String prevTexto;
    Color prevColor = _gGris;
    if (!leido.valido) {
      prevTexto = 'Escribe un monto válido (ej. 25000).';
      prevColor = _gRojo;
    } else if (leido.monto == null || leido.monto! <= 0) {
      prevTexto = 'Vacío o 0 quita la meta de esta tienda en ${widget.nombreMes}.';
    } else {
      final v = leido.monto!;
      final pct = math.max(0, (widget.neto / v * 100).floor());
      final falta = math.max(0.0, v - widget.neto);
      if (falta > 0.004) {
        final porDia = widget.estado == 'en_curso' && widget.diasQuedan > 0 ? ' (${metaUsd0(falta / widget.diasQuedan)}/día)' : '';
        prevTexto = 'Con ${metaUsd0(v)}: llevaría ${czNumero(pct, 0)} % · faltarían ${metaFaltaTxt(falta)}$porDia';
      } else {
        prevTexto = 'Con ${metaUsd0(v)}: llevaría ${czNumero(pct, 0)} % · meta lograda';
        prevColor = _gVerde;
      }
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(header: true, child: Text('Cambiar meta', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: _gTinta))),
            const SizedBox(height: 6),
            Text(
              'Meta de ${widget.nombreTienda} en ${widget.tituloMes}. Lleva ${czUsd(widget.neto)}'
              '${widget.metaAnterior != null ? ' · mes anterior: ${metaUsd0(widget.metaAnterior!)}' : ''}.',
              style: TextStyle(fontSize: 13.5, color: _gGris, height: 1.4, fontFeatures: _tabular),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('mt_ed1_inp'),
              controller: _ctrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) {
                if (leido.valido) _guardar(leido.monto);
              },
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _gTinta, fontFeatures: _tabular),
              decoration: InputDecoration(
                prefixText: '\$ ',
                prefixStyle: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _gGris),
                hintText: widget.metaAnterior != null ? metaEscribirMonto(widget.metaAnterior) : '0',
                filled: true,
                fillColor: _gHueco,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _gLinea, width: 1.5)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _gLinea, width: 1.5)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _gAzul, width: 2)),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              _error ?? prevTexto,
              key: const ValueKey('mt_ed1_prev'),
              style: TextStyle(fontSize: 13, fontWeight: _error != null || !leido.valido ? FontWeight.w700 : FontWeight.w500, color: _error != null ? _gRojo : prevColor, fontFeatures: _tabular),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const ValueKey('mt_ed1_guardar'),
              onPressed: _guardando || !leido.valido ? null : () => _guardar(leido.monto),
              style: FilledButton.styleFrom(
                backgroundColor: _gTinta,
                foregroundColor: pal.fondo,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: Text(_guardando ? 'Guardando…' : 'Guardar meta', style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (widget.metaActual != null) ...[
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('mt_ed1_quitar'),
                      onPressed: _guardando ? null : () => _guardar(null),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _gRojo,
                        side: BorderSide(color: _gRojo.withValues(alpha: 0.4)),
                        minimumSize: const Size.fromHeight(44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Text('Quitar meta', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('mt_ed1_todas'),
                    onPressed: _guardando ? null : widget.alAbrirTodas,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Todas las tiendas', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Abre la hoja masiva para editar las metas de todas las tiendas del mes (`GET gestion` + `POST guardar`).
/// Devuelve `true` si se guardaron cambios.
Future<bool> abrirHojaEditarTodasMetas(
  BuildContext context, {
  required Api api,
  required String mes,
  required String tituloMes,
  required String sepMiles,
  required String sepDecimal,
}) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: _gPapel,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (c) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.88),
        child: _HojaEditarTodas(api: api, mes: mes, tituloMes: tituloMes, sepMiles: sepMiles, sepDecimal: sepDecimal),
      ),
    ),
  );
  return ok == true;
}

class _HojaEditarTodas extends StatefulWidget {
  const _HojaEditarTodas({
    required this.api,
    required this.mes,
    required this.tituloMes,
    required this.sepMiles,
    required this.sepDecimal,
  });

  final Api api;
  final String mes;
  final String tituloMes;
  final String sepMiles;
  final String sepDecimal;

  @override
  State<_HojaEditarTodas> createState() => _HojaEditarTodasState();
}

class _HojaEditarTodasState extends State<_HojaEditarTodas> {
  Map<String, dynamic>? _g;
  String? _errorCarga;
  bool _cargando = true;
  bool _guardando = false;
  String? _mensajePie;
  bool _mensajeError = false;

  final Map<int, TextEditingController> _ctrls = {};
  final Map<int, ({bool valido, double? monto})> _borrador = {};

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _errorCarga = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/meta-tienda/gestion', query: {'mes': widget.mes}));
      if (!mounted) return;
      for (final c in _ctrls.values) {
        c.dispose();
      }
      _ctrls.clear();
      _borrador.clear();
      for (final f in aListaDeMapas(r['filas'])) {
        final id = aInt(f['id']);
        final m = aNumONulo(f['meta']);
        _ctrls[id] = TextEditingController(text: metaEscribirMonto(m));
      }
      setState(() {
        _g = r;
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _errorCarga = e.sinRed ? 'Sin conexión: revisa la señal y vuelve a intentar.' : e.mensaje;
      });
    }
  }

  ({bool valido, double? monto}) _actualDe(Map<String, dynamic> f) {
    final id = aInt(f['id']);
    if (_borrador.containsKey(id)) return _borrador[id]!;
    return (valido: true, monto: aNumONulo(f['meta']));
  }

  bool _cambioDe(Map<String, dynamic> f) {
    final id = aInt(f['id']);
    if (!_borrador.containsKey(id)) return false;
    final b = _borrador[id]!;
    if (!b.valido) return true;
    final orig = aNumONulo(f['meta']);
    final nuevo = (b.monto != null && b.monto! <= 0) ? null : b.monto;
    if (orig == null || nuevo == null) return orig != nuevo;
    return (nuevo - orig).abs() >= 0.005;
  }

  void _alEscribir(Map<String, dynamic> f, String texto) {
    final id = aInt(f['id']);
    final leido = metaLeerMonto(texto, miles: widget.sepMiles, decimal: widget.sepDecimal);
    setState(() {
      _borrador[id] = leido;
      if (!_cambioDe(f)) _borrador.remove(id);
      _mensajePie = null;
      _mensajeError = false;
    });
  }

  void _copiarAnterior() {
    final filas = aListaDeMapas(_g?['filas']);
    var n = 0;
    setState(() {
      for (final f in filas) {
        final id = aInt(f['id']);
        final orig = aNumONulo(f['meta']);
        final ant = aNumONulo(f['meta_anterior']);
        if (orig == null && !_borrador.containsKey(id) && ant != null) {
          _borrador[id] = (valido: true, monto: ant);
          _ctrls[id]?.text = metaEscribirMonto(ant);
          n++;
        }
      }
      _mensajeError = false;
      _mensajePie = n > 0 ? (n == 1 ? '1 meta copiada' : '$n metas copiadas') : 'No había vacías para copiar';
    });
  }

  Future<void> _guardar() async {
    final g = _g;
    if (g == null || _guardando) return;
    final filas = aListaDeMapas(g['filas']);
    final cambiadas = filas.where(_cambioDe).toList();
    if (cambiadas.isEmpty || cambiadas.any((f) => !_actualDe(f).valido)) return;
    final mapa = <int, double?>{};
    for (final f in cambiadas) {
      final id = aInt(f['id']);
      mapa[id] = _actualDe(f).monto;
    }
    setState(() {
      _guardando = true;
      _mensajePie = null;
      _mensajeError = false;
    });
    try {
      final r = await widget.api.post('/mi-panel/meta-tienda/guardar', metaPayloadGuardar(txt(g, 'mes').isEmpty ? widget.mes : txt(g, 'mes'), mapa));
      if (!mounted) return;
      if (!aBool(r['ok'])) {
        setState(() {
          _guardando = false;
          _mensajeError = true;
          _mensajePie = txt(r, 'msg').isNotEmpty ? txt(r, 'msg') : 'No se pudo guardar.';
        });
        return;
      }
      Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _mensajeError = true;
        _mensajePie = e.sinRed ? 'Sin conexión: no se guardó.' : e.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = _g;
    final titulo = g != null && txt(g, 'titulo').isNotEmpty ? 'Metas de ${txt(g, 'titulo')}' : 'Metas de ${widget.tituloMes.isNotEmpty ? widget.tituloMes : metaNombreMes(widget.mes)}';
    final filas = aListaDeMapas(g?['filas']);
    final tieneAnt = filas.any((f) => aNumONulo(f['meta_anterior']) != null);
    var conMeta = 0;
    var totalMeta = 0.0;
    for (final f in filas) {
      final a = _actualDe(f);
      if (a.valido && a.monto != null && a.monto! > 0) {
        conMeta++;
        totalMeta += a.monto!;
      }
    }
    final cambiadas = filas.where(_cambioDe).toList();
    final malas = cambiadas.where((f) => !_actualDe(f).valido).length;
    final pieTxt = _mensajePie ??
        (malas > 0
            ? (malas == 1 ? '1 monto no válido' : '$malas montos no válidos')
            : (cambiadas.isNotEmpty ? (cambiadas.length == 1 ? '1 cambio sin guardar' : '${cambiadas.length} cambios sin guardar') : 'Sin cambios'));
    final pieErr = _mensajeError || malas > 0;

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Semantics(header: true, child: Text(titulo, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _gTinta))),
          ),
          if (_cargando)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_errorCarga != null)
            Padding(padding: const EdgeInsets.all(16), child: CargandoFicha(error: _errorCarga, alReintentar: _cargar))
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '$conMeta con meta · ${metaUsd0(totalMeta)} total',
                      key: const ValueKey('mt_ed_tot'),
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _gTinta, fontFeatures: _tabular),
                    ),
                  ),
                  if (tieneAnt)
                    TextButton.icon(
                      key: const ValueKey('mt_ed_copiar'),
                      onPressed: _guardando ? null : _copiarAnterior,
                      icon: Icon(Icons.copy_rounded, size: 16, color: _gAzul),
                      label: Text('Copiar de ${txt(g!, 'nombre_anterior')}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _gAzul)),
                      style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
                    ),
                ],
              ),
            ),
            Divider(height: 1, color: _gLinea),
            Flexible(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                shrinkWrap: true,
                itemCount: filas.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  final f = filas[i];
                  final id = aInt(f['id']);
                  final act = _actualDe(f);
                  final cambio = _cambioDe(f);
                  final err = !act.valido;
                  final neto = aNum(f['neto']);
                  final ant = aNumONulo(f['meta_anterior']);
                  final partes = <String>['Lleva ${czUsd(neto)}'];
                  if (act.valido && act.monto != null && act.monto! > 0) {
                    partes.add('${metaPct(neto / act.monto! * 100)} %');
                  }
                  if (ant != null) partes.add('ant.: ${metaUsd0(ant)}');

                  return Container(
                    key: ValueKey('mt_ed_row_$id'),
                    padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                    decoration: BoxDecoration(
                      color: err
                          ? _gRojoVelo.withValues(alpha: pal.nocturno ? 0.2 : 0.6)
                          : (cambio ? _gAzulVelo.withValues(alpha: pal.nocturno ? 0.2 : 0.45) : _gHueco.withValues(alpha: 0.6)),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: err ? _gRojo : (cambio ? _gAzul.withValues(alpha: 0.5) : _gLinea)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${txt(f, 'nombre')}${!aBool(f['activa']) ? ' (Inactiva)' : ''}',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _gTinta),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                err ? 'Monto no válido' : partes.join(' · '),
                                style: TextStyle(fontSize: 12, fontWeight: err ? FontWeight.w700 : FontWeight.w500, color: err ? _gRojo : _gGris, fontFeatures: _tabular),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 124,
                          child: TextField(
                            key: ValueKey('mt_ed_inp_$id'),
                            controller: _ctrls[id],
                            enabled: !_guardando,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            textAlign: TextAlign.right,
                            onChanged: (v) => _alEscribir(f, v),
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _gTinta, fontFeatures: _tabular),
                            decoration: InputDecoration(
                              isDense: true,
                              prefixText: '\$ ',
                              prefixStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _gGris),
                              hintText: ant != null ? metaEscribirMonto(ant) : 'Sin meta',
                              filled: true,
                              fillColor: _gPapel,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: _gLinea)),
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: _gLinea)),
                              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: _gAzul, width: 1.8)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Divider(height: 1, color: _gLinea),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      pieTxt,
                      key: const ValueKey('mt_ed_msg'),
                      style: TextStyle(fontSize: 13, fontWeight: pieErr ? FontWeight.w700 : FontWeight.w600, color: pieErr ? _gRojo : _gGris),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    key: const ValueKey('mt_ed_guardar'),
                    onPressed: _guardando || malas > 0 || cambiadas.isEmpty ? null : _guardar,
                    style: FilledButton.styleFrom(
                      backgroundColor: _gTinta,
                      foregroundColor: pal.fondo,
                      minimumSize: const Size(132, 44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text(
                      _guardando ? 'Guardando…' : (cambiadas.isNotEmpty ? 'Guardar (${cambiadas.length})' : 'Guardar metas'),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
