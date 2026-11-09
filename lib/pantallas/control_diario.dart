import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../estado/control_diario_estado.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';

// «Control diario de vehículo» (app 0.9.31, 9 nov 2026), las pestañas nuevas del panel de Mi panel, como la web
// (`chat/checkin_diario_panel.blade.php`): «El día» (cada carro con su estado, de un día que se elige), «Avisos» (los
// de «no se le pudo hacer», que aprueba quien tiene el permiso) y «Ranking». Y la pantalla del aviso, que usa también
// la herramienta del ⊞.

Color get _papel => pal.tarjeta;
Color get _suelo => pal.pantalla(pal.superficie);
Color get _tinta => pal.tinta;
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _suave => pal.oscuro(const Color(0xFF334155));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));
Color get _acento => pal.oscuro(const Color(0xFF1D4ED8));
Color get _acentoVelo => pal.claro(const Color(0xFFDBEAFE));
Color get _rojo => pal.oscuro(const Color(0xFFB91C1C));
Color get _rojoVelo => pal.claro(const Color(0xFFFEE2E2));
Color get _verde => pal.oscuro(const Color(0xFF15803D));
Color get _verdeVelo => pal.claro(const Color(0xFFDCFCE7));
Color get _ambar => pal.oscuro(const Color(0xFFB45309));
Color get _ambarVelo => pal.claro(const Color(0xFFFEF3C7));

const _meses = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
const _dias = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];

/// «lunes 9 nov», de una fecha AAAA-MM-DD.
String fechaLarga(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return '${_dias[d.weekday - 1]} ${d.day} ${_meses[d.month - 1]}';
}

/// «9 nov», corta.
String fechaCorta(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : '${d.day} ${_meses[d.month - 1]}';
}

/// El estado de un carro en un día: su texto y sus colores (`ControlDiario`).
(String, Color, Color) estadoDelDia(String estado) => switch (estado) {
      'hecho' => ('Hecho', _verdeVelo, _verde),
      'pendiente' => ('Pendiente', _suelo, _suave),
      'falta' => ('No se le hizo', _rojoVelo, _rojo),
      'aviso_pendiente' => ('Aviso por aprobar', _ambarVelo, _ambar),
      'justificado' => ('Justificado', _acentoVelo, _acento),
      'libre' => ('Domingo', _suelo, _gris),
      _ => ('Sin control', _suelo, _gris),
    };

Widget _pastilla(String t, Color fondo, Color letra, {Key? key}) => Container(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(20)),
      child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: letra)),
    );

Widget _caja({required Widget child, Key? key, EdgeInsets margen = const EdgeInsets.only(bottom: 10)}) => Container(
      key: key,
      margin: margen,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(14), border: Border.all(color: _linea)),
      child: child,
    );

Widget _errorTocable(String texto, VoidCallback alTocar) => GestureDetector(
      onTap: alTocar,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: _rojoVelo, borderRadius: BorderRadius.circular(14)),
        child: Text(texto, style: TextStyle(color: _rojo, fontWeight: FontWeight.w700)),
      ),
    );

/// Los motivos de un toque si el servidor no los manda.
const motivosDeAvisoDeLaApp = motivosDeAviso;

String _nombreYPlaca(Map<String, dynamic> v) => '${aTexto(v['nombre'])}${aTexto(v['placa']).isEmpty ? '' : ' · ${aTexto(v['placa'])}'}';

// ── El día ───────────────────────────────────────────────────

class VistaDiaControl extends StatelessWidget {
  const VistaDiaControl({super.key, required this.e, required this.alVerCheckin, required this.alAvisar});

  final ControlDiarioEstado e;

  /// Tocar un carro hecho abre el chequeo de ese día.
  final void Function(int checkin) alVerCheckin;

  /// «⚠ Poner aviso» de un carro, con la fecha del día que se mira.
  final void Function(Map<String, dynamic> vehiculo, String fecha) alAvisar;

  @override
  Widget build(BuildContext context) {
    final d = e.dia;
    final hijos = <Widget>[_navegacion()];
    if (d == null && e.cargandoDia) {
      hijos.add(const Padding(padding: EdgeInsets.only(top: 30), child: Center(child: CircularProgressIndicator())));
    } else if (e.errorDia != null && d == null) {
      hijos.add(_errorTocable(e.errorDia!, e.cargarDia));
    } else if (d != null) {
      if (!aBool(d['habil'])) {
        hijos.add(_caja(
          key: const ValueKey('cd_domingo'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Domingo: no lleva control', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _tinta)),
              Text(e.esHoy ? 'Los chequeos que se hagan hoy quedan igual.' : 'Se ven los chequeos que se hicieron.', style: TextStyle(fontSize: 13.5, color: _gris)),
            ],
          ),
        ));
      } else {
        hijos.add(_resumen(aMapa(d['resumen'])));
      }
      final lista = e.vehiculosDelDia;
      if (lista.isEmpty) {
        hijos.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text('No hay vehículos activos.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: _gris)),
        ));
      }
      for (final v in lista) {
        hijos.add(_carro(v, aTexto(d['fecha'])));
      }
    }
    return RefreshIndicator(
      onRefresh: e.cargarDia,
      child: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 28), children: hijos),
    );
  }

  Widget _navegacion() => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          children: [
            IconButton.outlined(
              key: const ValueKey('cd_dia_antes'),
              tooltip: 'Día anterior',
              onPressed: e.cargandoDia ? null : () => e.moverDia(-1),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: Column(
                children: [
                  Text(
                    e.fecha.isEmpty ? 'Hoy' : (e.esHoy ? 'Hoy, ${fechaLarga(e.fecha)}' : fechaLarga(e.fecha)),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _tinta),
                  ),
                  if (e.cargandoDia && e.dia != null) const Padding(padding: EdgeInsets.only(top: 4), child: SizedBox(width: 60, child: LinearProgressIndicator(minHeight: 2))),
                ],
              ),
            ),
            IconButton.outlined(
              key: const ValueKey('cd_dia_despues'),
              tooltip: 'Día siguiente',
              onPressed: e.cargandoDia || e.esHoy ? null : () => e.moverDia(1),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
      );

  Widget _resumen(Map<String, dynamic> r) {
    final total = aInt(r['total']), hechos = aInt(r['hechos']);
    final partes = [
      if (aInt(r['pendientes']) > 0) ('${aInt(r['pendientes'])} pendientes', _suave),
      if (aInt(r['faltas']) > 0) ('${aInt(r['faltas'])} sin hacer', _rojo),
      if (aInt(r['avisos']) > 0) ('${aInt(r['avisos'])} ${aInt(r['avisos']) == 1 ? 'aviso' : 'avisos'} por aprobar', _ambar),
      if (aInt(r['justificados']) > 0) ('${aInt(r['justificados'])} ${aInt(r['justificados']) == 1 ? 'justificado' : 'justificados'}', _acento),
    ];
    return _caja(
      key: const ValueKey('cd_resumen'),
      margen: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(hechos >= total && total > 0 ? 'Todos hechos' : 'Hechos', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _tinta))),
              Text('$hechos de $total', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _tinta, fontFeatures: const [FontFeature.tabularFigures()])),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: total > 0 ? hechos / total : 0),
                duration: const Duration(milliseconds: 300),
                curve: const Cubic(0.23, 1, 0.32, 1),
                builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 8, color: _verde, backgroundColor: _rojoVelo),
              ),
            ),
          ),
          if (partes.isNotEmpty)
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [for (final (t, c) in partes) Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c))],
            ),
        ],
      ),
    );
  }

  Widget _carro(Map<String, dynamic> v, String fecha) {
    final estado = aTexto(v['estado']);
    final (texto, fondo, letra) = estadoDelDia(estado);
    final c = v['checkin'] is Map ? aMapa(v['checkin']) : null;
    final aviso = v['aviso'] is Map ? aMapa(v['aviso']) : null;
    final alertas = aInt(c?['alertas']);
    final abre = c != null && aInt(c['id']) > 0;
    final detalle = <String>[
      if (c != null) [aTexto(c['hora']), aTexto(c['por']), if (aInt(c['cuantos']) > 1) '${aInt(c['cuantos'])} chequeos'].where((x) => x.isNotEmpty).join(' · '),
      if (aviso != null && aTexto(aviso['motivo']).isNotEmpty) '«${aTexto(aviso['motivo'])}»${aTexto(aviso['por']).isEmpty ? '' : ' · ${aTexto(aviso['por'])}'}',
    ].where((x) => x.isNotEmpty).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: _papel,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: ValueKey('cd_carro_${aInt(v['id'])}'),
          borderRadius: BorderRadius.circular(14),
          onTap: abre ? () => alVerCheckin(aInt(c['id'])) : null,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: _linea)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(_nombreYPlaca(v), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _tinta))),
                    const SizedBox(width: 8),
                    _pastilla(alertas > 0 ? '⚠ $alertas por revisar' : texto, alertas > 0 ? _rojoVelo : fondo, alertas > 0 ? _rojo : letra, key: ValueKey('cd_estado_${aInt(v['id'])}')),
                    if (abre) Icon(Icons.chevron_right_rounded, color: _gris),
                  ],
                ),
                for (final x in detalle) Padding(padding: const EdgeInsets.only(top: 3), child: Text(x, style: TextStyle(fontSize: 13, color: _gris))),
                if (e.sePuedeAvisar(v))
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: OutlinedButton(
                        key: ValueKey('cd_avisar_${aInt(v['id'])}'),
                        onPressed: () => alAvisar(v, fecha),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _ambar,
                          side: BorderSide(color: _ambarVelo, width: 1.5),
                          minimumSize: const Size(0, 40),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: const Text('⚠ Poner aviso', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Los avisos ───────────────────────────────────────────────

class VistaAvisosControl extends StatelessWidget {
  const VistaAvisosControl({super.key, required this.e, required this.alAprobar, required this.alRechazar});

  final ControlDiarioEstado e;
  final void Function(Map<String, dynamic> aviso) alAprobar;
  final void Function(Map<String, dynamic> aviso) alRechazar;

  @override
  Widget build(BuildContext context) {
    final hijos = <Widget>[
      Wrap(
        spacing: 6,
        children: [
          for (final (resueltos, nombre) in const [(false, 'Por aprobar'), (true, 'Resueltos')])
            ChoiceChip(
              key: ValueKey(resueltos ? 'cd_av_resueltos' : 'cd_av_pendientes'),
              label: Text(nombre),
              selected: e.verResueltos == resueltos,
              onSelected: (_) => e.cargarAvisos(resueltos: resueltos),
              showCheckmark: false,
              labelStyle: TextStyle(fontWeight: FontWeight.w700, color: e.verResueltos == resueltos ? Colors.white : _tinta),
              selectedColor: _acento,
              backgroundColor: _papel,
              side: BorderSide(color: e.verResueltos == resueltos ? _acento : _linea),
            ),
        ],
      ),
      const SizedBox(height: 12),
    ];
    if (e.cargandoAvisos && e.avisos.isEmpty) {
      hijos.add(const Padding(padding: EdgeInsets.only(top: 30), child: Center(child: CircularProgressIndicator())));
    } else if (e.errorAvisos != null) {
      hijos.add(_errorTocable(e.errorAvisos!, e.cargarAvisos));
    } else if (e.avisos.isEmpty) {
      hijos.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 30),
        child: Column(
          children: [
            Text(e.verResueltos ? 'Sin avisos resueltos' : 'Ningún aviso por aprobar', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _tinta)),
            const SizedBox(height: 4),
            Text('Los avisos se ponen cuando a un carro no se le pudo hacer el chequeo.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: _gris)),
          ],
        ),
      ));
    } else {
      for (final a in e.avisos) {
        hijos.add(_aviso(a));
      }
    }
    return RefreshIndicator(
      onRefresh: e.cargarAvisos,
      child: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 28), children: hijos),
    );
  }

  Widget _aviso(Map<String, dynamic> a) {
    final estado = aTexto(a['estado']);
    final (fondo, letra) = switch (estado) {
      'aprobado' => (_acentoVelo, _acento),
      'rechazado' => (_rojoVelo, _rojo),
      _ => (_ambarVelo, _ambar),
    };
    final resuelto = aTexto(a['resuelto_por']);
    return _caja(
      key: ValueKey('cd_aviso_${aInt(a['id'])}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(_nombreYPlaca(aMapa(a['vehiculo'])), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _tinta))),
              _pastilla(aTexto(a['estado_label']).isEmpty ? estado : aTexto(a['estado_label']), fondo, letra),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(fechaLarga(aTexto(a['fecha'])), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _suave)),
          ),
          Padding(padding: const EdgeInsets.only(top: 6), child: Text('«${aTexto(a['motivo'])}»', style: TextStyle(fontSize: 14, color: _tinta, height: 1.35))),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Lo puso ${aTexto(a['por']).isEmpty ? '—' : aTexto(a['por'])}${aTexto(a['cuando']).isEmpty ? '' : ' · ${aTexto(a['cuando'])}'}', style: TextStyle(fontSize: 12.5, color: _gris)),
          ),
          if (resuelto.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '${estado == 'rechazado' ? 'Lo rechazó' : 'Lo aprobó'} $resuelto${aTexto(a['resuelto_en']).isEmpty ? '' : ' · ${aTexto(a['resuelto_en'])}'}${aTexto(a['nota']).isEmpty ? '' : ': «${aTexto(a['nota'])}»'}',
                style: TextStyle(fontSize: 12.5, color: _gris),
              ),
            ),
          if (e.puedeAprobar && estado == 'pendiente')
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: ValueKey('cd_rechazar_${aInt(a['id'])}'),
                      onPressed: e.resolviendo ? null : () => alRechazar(a),
                      style: OutlinedButton.styleFrom(foregroundColor: _rojo, side: BorderSide(color: _rojoVelo, width: 1.5), minimumSize: const Size.fromHeight(44)),
                      child: const Text('Rechazar', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: ValueKey('cd_aprobar_${aInt(a['id'])}'),
                      onPressed: e.resolviendo ? null : () => alAprobar(a),
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF15803D), minimumSize: const Size.fromHeight(44)),
                      child: const Text('Aprobar', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ── El ranking ───────────────────────────────────────────────

class VistaRankingControl extends StatelessWidget {
  const VistaRankingControl({super.key, required this.e, required this.alElegirFechas});

  final ControlDiarioEstado e;

  /// «Elegir»: desde y hasta, con el calendario.
  final VoidCallback alElegirFechas;

  @override
  Widget build(BuildContext context) {
    final r = e.ranking;
    final hijos = <Widget>[
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (clave, nombre) in ControlDiarioEstado.rangos)
            ChoiceChip(
              key: ValueKey('cd_rango_$clave'),
              label: Text(clave == 'elegir' && e.rango == 'elegir' && e.desdeRanking.isNotEmpty ? '${fechaCorta(e.desdeRanking)} – ${fechaCorta(e.hastaRanking)}' : nombre),
              selected: e.rango == clave,
              onSelected: (_) => clave == 'elegir' ? alElegirFechas() : e.cargarRanking(clave: clave),
              showCheckmark: false,
              labelStyle: TextStyle(fontWeight: FontWeight.w700, color: e.rango == clave ? Colors.white : _tinta),
              selectedColor: _acento,
              backgroundColor: _papel,
              side: BorderSide(color: e.rango == clave ? _acento : _linea),
            ),
        ],
      ),
      const SizedBox(height: 12),
    ];
    if (r == null && e.cargandoRanking) {
      hijos.add(const Padding(padding: EdgeInsets.only(top: 30), child: Center(child: CircularProgressIndicator())));
    } else if (e.errorRanking != null) {
      hijos.add(_errorTocable(e.errorRanking!, e.cargarRanking));
    } else if (r != null) {
      hijos.add(Padding(
        padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
        child: Text('Del ${fechaCorta(aTexto(r['desde']))} al ${fechaCorta(aTexto(r['hasta']))}', style: TextStyle(fontSize: 13, color: _gris)),
      ));
      hijos.add(_titulo('Vehículos'));
      final vehiculos = aListaDeMapas(r['vehiculos']);
      if (vehiculos.isEmpty) hijos.add(_nada('Sin vehículos en este rango.'));
      for (final (i, v) in vehiculos.indexed) {
        hijos.add(_vehiculo(i + 1, v));
      }
      hijos.add(const SizedBox(height: 8));
      hijos.add(_titulo('Quién los hace'));
      final personas = aListaDeMapas(r['personas']);
      if (personas.isEmpty) hijos.add(_nada('Nadie hizo chequeos en este rango.'));
      for (final (i, p) in personas.indexed) {
        hijos.add(_persona(i + 1, p));
      }
    }
    return RefreshIndicator(
      onRefresh: e.cargarRanking,
      child: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 28), children: hijos),
    );
  }

  Widget _titulo(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
        child: Text(t, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _suave)),
      );

  Widget _nada(String t) => Padding(padding: const EdgeInsets.fromLTRB(2, 0, 2, 12), child: Text(t, style: TextStyle(fontSize: 13.5, color: _gris)));

  Widget _puesto(int n) => SizedBox(
        width: 26,
        child: Text('$n', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: _gris, fontFeatures: const [FontFeature.tabularFigures()])),
      );

  Widget _vehiculo(int n, Map<String, dynamic> v) {
    final pct = v['pct'] == null ? null : aNum(v['pct']);
    final color = pct == null ? _gris : (pct >= 90 ? _verde : (pct >= 70 ? _ambar : _rojo));
    final partes = [
      '${aInt(v['hechos'])} hechos',
      if (aInt(v['faltas']) > 0) '${aInt(v['faltas'])} sin hacer',
      if (aInt(v['justificados']) > 0) '${aInt(v['justificados'])} justificados',
    ].join(' · ');
    return _caja(
      key: ValueKey('cd_rank_v_${aInt(v['id'])}'),
      child: Row(
        children: [
          _puesto(n),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_nombreYPlaca(v), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _tinta)),
                Text(pct == null ? 'Sin días que contar todavía' : partes, style: TextStyle(fontSize: 12.5, color: _gris)),
                if (pct != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(value: (pct / 100).clamp(0.0, 1.0), minHeight: 6, color: color, backgroundColor: _linea),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(pct == null ? '—' : '${pct.round()} %', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: color, fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
  }

  Widget _persona(int n, Map<String, dynamic> p) {
    final alertas = aInt(p['alertas']);
    return _caja(
      key: ValueKey('cd_rank_p_${aInt(p['id'])}'),
      child: Row(
        children: [
          _puesto(n),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(aTexto(p['nombre']), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _tinta)),
                Text(
                  [
                    '${aInt(p['vehiculos'])} ${aInt(p['vehiculos']) == 1 ? 'vehículo' : 'vehículos'}',
                    '${aInt(p['dias'])} ${aInt(p['dias']) == 1 ? 'día' : 'días'}',
                    if (alertas > 0) '$alertas ${alertas == 1 ? 'alerta' : 'alertas'}',
                  ].join(' · '),
                  style: TextStyle(fontSize: 12.5, color: alertas > 0 ? _rojo : _gris),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('${aInt(p['chequeos'])}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: _tinta, fontFeatures: const [FontFeature.tabularFigures()])),
              Text(aInt(p['chequeos']) == 1 ? 'chequeo' : 'chequeos', style: TextStyle(fontSize: 11.5, color: _gris)),
            ],
          ),
        ],
      ),
    );
  }
}

// ── El aviso de «no se pudo hacer» ───────────────────────────

/// El aviso de que a un carro no se le pudo hacer el chequeo de [fecha]: de la herramienta (elige entre [vehiculos]) o
/// de «El día» (con el carro ya elegido, [fijo]). Devuelve el aviso del servidor si se envió, o null.
Future<String?> abrirAvisoNoSePudo(
  BuildContext context, {
  required Api api,
  required String fecha,
  required List<String> motivos,
  List<Map<String, dynamic>> vehiculos = const [],
  Map<String, dynamic>? fijo,
  bool esHoy = true,
  int conv = 0,
}) =>
    Navigator.of(context).push<String>(MaterialPageRoute<String>(
      fullscreenDialog: true,
      builder: (_) => AvisoNoSePudoPantalla(api: api, fecha: fecha, motivos: motivos, vehiculos: vehiculos, fijo: fijo, esHoy: esHoy, conv: conv),
    ));

class AvisoNoSePudoPantalla extends StatefulWidget {
  const AvisoNoSePudoPantalla({
    super.key,
    required this.api,
    required this.fecha,
    required this.motivos,
    this.vehiculos = const [],
    this.fijo,
    this.esHoy = true,
    this.conv = 0,
  });

  final Api api;
  final String fecha;
  final List<String> motivos;
  final List<Map<String, dynamic>> vehiculos;
  final Map<String, dynamic>? fijo;
  final bool esHoy;
  final int conv;

  @override
  State<AvisoNoSePudoPantalla> createState() => _AvisoNoSePudoPantallaState();
}

class _AvisoNoSePudoPantallaState extends State<AvisoNoSePudoPantalla> {
  late Map<String, dynamic>? _carro = widget.fijo ?? (widget.vehiculos.length == 1 ? widget.vehiculos.first : null);
  final _motivo = TextEditingController();
  bool _enviando = false;

  @override
  void dispose() {
    _motivo.dispose();
    super.dispose();
  }

  bool get _listo => _carro != null && _motivo.text.trim().length >= 4 && !_enviando;

  Future<void> _enviar() async {
    final c = _carro;
    if (c == null || !_listo) return;
    setState(() => _enviando = true);
    try {
      final msg = await enviarAvisoNoSePudo(widget.api, vehiculo: aInt(c['id']), fecha: widget.fecha, motivo: _motivo.text, conv: widget.conv);
      if (!mounted) return;
      HapticFeedback.lightImpact();
      Navigator.of(context).pop(msg);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _enviando = false);
      avisoCorto(context, e.sinRed ? '${e.avisoCorto}: no se envió. Inténtalo de nuevo.' : e.mensaje, mal: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fijo = widget.fijo;
    final titulo = fijo != null
        ? (widget.esHoy ? '¿Por qué no se le pudo hacer hoy?' : '¿Por qué no se le pudo hacer el ${fechaLarga(widget.fecha)}?')
        : '¿A qué carro no se le pudo hacer hoy?';
    return Scaffold(
      backgroundColor: _suelo,
      appBar: AppBar(title: const Text('No se pudo hacer'), backgroundColor: _suelo),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Text(titulo, style: TextStyle(fontSize: 20, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: _tinta)),
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 14),
            child: Text('El aviso queda por aprobar. Aprobado, ese día no cuenta como no hecho.', style: TextStyle(fontSize: 14, color: _gris, height: 1.35)),
          ),
          if (fijo != null)
            _caja(child: Text(_nombreYPlaca(fijo), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: _tinta)))
          else
            for (final v in widget.vehiculos)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: _papel,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    key: ValueKey('cd_aviso_carro_${aInt(v['id'])}'),
                    borderRadius: BorderRadius.circular(14),
                    onTap: _enviando ? null : () => setState(() => _carro = v),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: identical(_carro, v) ? _acento : _linea, width: identical(_carro, v) ? 2 : 1),
                      ),
                      child: Row(
                        children: [
                          Expanded(child: Text(_nombreYPlaca(v), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _tinta))),
                          Icon(identical(_carro, v) ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: identical(_carro, v) ? _acento : _gris),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          const SizedBox(height: 10),
          Text('Motivo', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _suave)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final m in widget.motivos)
                ChoiceChip(
                  key: ValueKey('cd_motivo_$m'),
                  label: Text(m),
                  selected: _motivo.text.trim() == m,
                  showCheckmark: false,
                  onSelected: _enviando
                      ? null
                      : (_) => setState(() {
                            _motivo.text = m;
                            _motivo.selection = TextSelection.collapsed(offset: m.length);
                          }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('cd_motivo_texto'),
            controller: _motivo,
            enabled: !_enviando,
            minLines: 2,
            maxLines: 4,
            maxLength: 500,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'O escribe el motivo',
              filled: true,
              fillColor: _papel,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _linea)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _linea)),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            key: const ValueKey('cd_enviar_aviso'),
            onPressed: _listo ? _enviar : null,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: const Color(0xFFB45309)),
            child: Text(_enviando ? 'Enviando…' : 'Enviar aviso', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
        ),
      ),
    );
  }
}
