import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../estado/planificacion_estado.dart';
import '../modelos/util.dart';
import '../ui/ficha_comun.dart';
import '../ui/avatar.dart';
import '../ui/apariencia.dart';

Future<void> abrirPlanificacion(BuildContext context, Api api, {bool equipo = false}) {
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PlanificacionPantalla(api: api, equipo: equipo)));
}

const _indigo = Color(0xFF4F46E5);
const _violeta = Color(0xFF7C3AED);
const _teal = Color(0xFF0F766E);
const _cian = Color(0xFF0E7490);
const _verde = Color(0xFF16A34A);
const _ambar = Color(0xFFD97706);
const _rojo = Color(0xFFDC2626);
const _azul = Color(0xFF2563EB);

const _diasCortos = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
const _meses = ['Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'];

/// «mié 22 oct».
String fechaCorta(DateTime d) => '${_diasCortos[d.weekday - 1]} ${d.day} ${_meses[d.month - 1].substring(0, 3).toLowerCase()}';

/// «hoy», «mañana», «ayer» o «mié 22 oct», contra el hoy del servidor.
String relativa(String ymd, DateTime hoy) {
  final d = fechaPlan(ymd);
  if (d == null) return ymd;
  final dif = d.difference(DateTime.utc(hoy.year, hoy.month, hoy.day, 12)).inDays;
  return switch (dif) { 0 => 'hoy', 1 => 'mañana', -1 => 'ayer', _ => fechaCorta(d) };
}

Color colorAvance(num pct) => pct >= 80 ? _verde : (pct >= 50 ? _ambar : _rojo);

/// «Mi planificación» y «Panel del equipo» (`planificacion/chat.blade.php`, 22 oct 2026): las tareas del día, de la
/// semana o del mes por temas, con su avance y su puntuación; y, a quien coordina, su equipo.
class PlanificacionPantalla extends StatefulWidget {
  const PlanificacionPantalla({super.key, required this.api, this.equipo = false});

  final Api api;
  final bool equipo;

  @override
  State<PlanificacionPantalla> createState() => _PlanificacionPantallaState();
}

class _PlanificacionPantallaState extends State<PlanificacionPantalla> {
  late final PlanificacionEstado _e = PlanificacionEstado(widget.api);
  final _abiertos = <int>{};
  bool _buscando = false;
  final _buscar = TextEditingController();
  Timer? _espera;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _e.iniciar(equipoPrimero: widget.equipo);
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    _e.dispose();
    _buscar.dispose();
    _espera?.cancel();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  /// Hace una escritura: el aviso con el texto del servidor y el tablero al día. Dice si salió.
  Future<bool> _hacer(Future<String> Function() accion) async {
    try {
      final msg = await accion();
      if (mounted) avisoCorto(context, msg);
      await _e.cargar();
      return true;
    } on ApiError catch (err) {
      if (mounted) avisoCorto(context, err.sinRed ? 'Sin conexión: no se guardó.' : err.mensaje, mal: true);
      return false;
    }
  }

  /// Lo recién guardado tiene que verse. Buscando puede no coincidir con lo escrito en el buscador y desaparecer, que se
  /// lee como «no se guardó»: entonces se quita la búsqueda. Si sale, se deja, que se pueden estar agregando varias.
  Future<void> _mostrarLoGuardado(String descripcion) async {
    if (_e.q.trim().isEmpty || _temas.any((t) => aListaDeMapas(t['subtareas']).any((s) => aTexto(s['descripcion']) == descripcion))) return;
    _buscar.clear();
    setState(() => _buscando = false);
    _e.buscar('');
  }

  bool get _equipo => _e.vista == 'equipo';

  @override
  Widget build(BuildContext context) {
    final e = _e;
    if (e.inicio == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Mi planificación')),
        body: CargandoFicha(error: e.error, alReintentar: e.error == null ? null : () => e.iniciar(equipoPrimero: widget.equipo)),
      );
    }
    final puedeCrear = e.puede('crear');
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      body: Column(
        children: [
          _cabecera(),
          if (e.viendoAOtro && !_equipo)
            Container(
              width: double.infinity,
              color: pal.claro(Color(0xFFEEF2FF)),
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
              child: Row(
                children: [
                  Expanded(child: Text('👤 Viendo la planificación de ${e.nombreViendo}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.oscuro(_indigo)))),
                  TextButton(onPressed: () => e.ponerVista('equipo'), child: const Text('← Equipo')),
                ],
              ),
            ),
          if (e.cargando) const LinearProgressIndicator(minHeight: 2),
          if (e.error != null) Container(width: double.infinity, color: pal.claro(Color(0xFFFFF4E2)), padding: const EdgeInsets.all(10), child: Text(e.error!, style: TextStyle(color: pal.oscuro(Color(0xFF93540A))))),
          Expanded(child: _equipo ? _panelEquipo() : _miTablero()),
        ],
      ),
      floatingActionButton: !puedeCrear
          ? null
          : FloatingActionButton.extended(
              backgroundColor: _equipo ? _teal : _indigo,
              foregroundColor: Colors.white,
              onPressed: e.enviando
                  ? null
                  : () {
                      if (_equipo) {
                        avisoCorto(context, 'Elige a alguien del equipo para asignarle un tema.');
                      } else if (e.modo == 'mes') {
                        _hojaNuevoTema();
                      } else {
                        _hojaTareaDelDia();
                      }
                    },
              icon: const Icon(Icons.add_rounded),
              label: Text(e.modo == 'mes' || _equipo ? (e.viendoAOtro ? 'Asignar tema' : 'Nuevo tema') : (e.viendoAOtro ? 'Asignar tarea' : 'Nueva tarea')),
            ),
    );
  }

  Widget _cabecera() {
    final e = _e;
    final usuario = aMapa(e.datos?['usuario']);
    final nombre = _equipo ? aTexto(e.yo['nombre']) : (aTexto(usuario['nombre']).isNotEmpty ? aTexto(usuario['nombre']) : aTexto(e.yo['nombre']));
    final cargo = _equipo ? aTexto(e.yo['cargo']) : (usuario['es_yo'] == true || usuario.isEmpty ? 'Mi planificación' : aTexto(usuario['cargo']));
    final (titulo, sub) = _tituloPeriodo();
    return Container(
      decoration: BoxDecoration(gradient: LinearGradient(colors: _equipo ? const [_teal, _cian] : const [_indigo, _violeta])),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 12, 12),
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_back_rounded, color: Colors.white)),
                  Avatar(
                    id: aInt(usuario['id']) > 0 ? aInt(usuario['id']) : aInt(e.yo['id']),
                    titulo: nombre,
                    foto: aTexto(usuario['foto']).isNotEmpty ? aTexto(usuario['foto']) : aTexto(e.yo['foto']),
                    radio: 19,
                    color: pal.tarjeta.withValues(alpha: 0.22),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                        Text((cargo.isEmpty ? 'Planificación' : cargo).toUpperCase(),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.4)),
                      ],
                    ),
                  ),
                ],
              ),
              if (e.coordina)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 0, 0),
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(color: pal.tarjeta.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(12)),
                    child: Row(
                      children: [
                        for (final v in const [('mi', '📅 Mi planificación'), ('equipo', '👥 Panel del equipo')])
                          Expanded(
                            child: GestureDetector(
                              onTap: () {
                                if (v.$1 == 'mi') {
                                  e.usuarioId = null;
                                  e.nombreViendo = '';
                                }
                                e.ponerVista(v.$1);
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                height: 36,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(color: e.vista == v.$1 ? pal.tarjeta : Colors.transparent, borderRadius: BorderRadius.circular(9)),
                                child: Text(v.$2, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(e.vista == v.$1 ? (_equipo ? _teal : _indigo) : Colors.white))),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 0, 0),
                child: Row(
                  children: [
                    IconButton(onPressed: () => e.mover(-1), icon: const Icon(Icons.chevron_left_rounded, color: Colors.white)),
                    Expanded(
                      child: GestureDetector(
                        onTap: e.irAHoy,
                        child: Column(
                          children: [
                            Text(titulo, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                            Text(sub, textAlign: TextAlign.center, style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 11.5)),
                          ],
                        ),
                      ),
                    ),
                    IconButton(onPressed: () => e.mover(1), icon: const Icon(Icons.chevron_right_rounded, color: Colors.white)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// El título del período y su línea de debajo (§3 del mapa).
  (String, String) _tituloPeriodo() {
    final e = _e;
    final hoy = e.hoyFecha;
    final mismoMes = e.foco.year == hoy.year && e.foco.month == hoy.month;
    final mes = '${_meses[e.foco.month - 1]} ${e.foco.year}';
    if (_equipo) return (mes, 'equipo · toca para volver al mes actual');
    if (e.modo == 'hoy') {
      final r = relativa(ymdPlan(e.foco), hoy);
      final t = switch (r) { 'hoy' => 'Hoy', 'mañana' => 'Mañana', 'ayer' => 'Ayer', _ => r };
      return (t, '${fechaCorta(e.foco)} · toca para ir a hoy');
    }
    if (e.modo == 'semana') {
      final l = e.lunes;
      return ('${fechaCorta(l)} – ${fechaCorta(l.add(const Duration(days: 6)))}', 'semana · toca para ir a la actual');
    }
    return (mes, mismoMes ? 'mes actual' : 'toca para volver al mes actual');
  }

  // ── Mi planificación ──

  List<Map<String, dynamic>> get _temas => aListaDeMapas(_e.datos?['tareas']);

  Widget _miTablero() {
    final e = _e;
    final d = e.datos;
    if (d == null) return CargandoFicha(error: e.error, alReintentar: e.error == null ? null : e.cargar);
    final visible = aMapa(aMapa(d['contadores'])['visible']);
    final total = aInt(visible['total']);
    final avance = aNum(visible['avance']);
    final vencidas = _temas.fold<int>(0, (a, t) => a + aListaDeMapas(t['subtareas']).where((s) => s['vencida'] == true).length);
    final punt = aMapa(d['contadores'])['puntuacion'] == null ? 100 : aInt(aMapa(d['contadores'])['puntuacion']);
    return RefreshIndicator(
      onRefresh: e.cargar,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 96),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(18), border: Border.all(color: pal.borde)),
            child: Row(
              children: [
                SizedBox(
                  width: 78,
                  height: 78,
                  child: CustomPaint(
                    painter: _Anillo(valor: total == 0 ? 0 : (avance / 100).clamp(0.0, 1.0).toDouble(), color: total == 0 ? pal.gris2 : colorAvance(avance)),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${avance.round()}%', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
                          Text('AVANCE', style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, color: pal.gris, letterSpacing: 0.6)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _Cifra(valor: '${aInt(visible['cumplidas'])}', titulo: 'Cumplidas', color: _verde),
                      _Cifra(valor: '${aInt(visible['pendientes']) + aInt(visible['en_proceso'])}', titulo: 'Pendientes', color: _azul),
                      _Cifra(valor: '$vencidas', titulo: 'Vencidas', color: vencidas > 0 ? _rojo : pal.gris),
                      _Cifra(valor: '$punt', titulo: 'Puntuación', color: _violeta),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final m in const [('hoy', 'Hoy'), ('semana', 'Semana'), ('mes', 'Mes')]) ...[
                ChoiceChip(label: Text(m.$2), selected: e.modo == m.$1, onSelected: (_) => e.ponerModo(m.$1)),
                const SizedBox(width: 6),
              ],
              const Spacer(),
              IconButton(
                tooltip: 'Buscar',
                onPressed: () => setState(() {
                  _buscando = !_buscando;
                  if (!_buscando && _buscar.text.isNotEmpty) {
                    _buscar.clear();
                    e.buscar('');
                  }
                }),
                icon: Icon(_buscando ? Icons.close_rounded : Icons.search_rounded),
              ),
            ],
          ),
          if (_buscando)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextField(
                controller: _buscar,
                autofocus: true,
                onChanged: (t) {
                  _espera?.cancel();
                  _espera = Timer(const Duration(milliseconds: 350), () => e.buscar(t));
                },
                decoration: InputDecoration(
                  hintText: 'Buscar en las tareas…',
                  isDense: true,
                  filled: true,
                  fillColor: pal.tarjeta,
                  prefixIcon: const Icon(Icons.search_rounded),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                ),
              ),
            ),
          ...(e.modo == 'mes' ? _porTemas() : _porDias()),
        ],
      ),
    );
  }

  List<Widget> _porTemas() {
    final temas = _temas;
    if (temas.isEmpty) {
      return const [_Vacio(icono: '📭', titulo: 'Nada planificado este mes', texto: 'Pulsa + para crear el primer tema.')];
    }
    return [for (final t in temas) _tarjetaTema(t)];
  }

  List<Widget> _porDias() {
    final filas = <({Map<String, dynamic> s, Map<String, dynamic> t})>[
      for (final t in _temas)
        for (final s in aListaDeMapas(t['subtareas'])) (s: s, t: t),
    ];
    if (filas.isEmpty) {
      return [
        _Vacio(
          icono: '🌤️',
          titulo: _e.modo == 'hoy' ? 'Nada para este día' : 'Nada para esta semana',
          texto: 'Lo que venza en el rango aparece aquí. Pulsa + para agregar.',
        ),
      ];
    }
    filas.sort((a, b) {
      final fa = aTexto(a.s['fecha']);
      final fb = aTexto(b.s['fecha']);
      if (fa.isEmpty != fb.isEmpty) return fa.isEmpty ? 1 : -1;
      final c = fa.compareTo(fb);
      return c != 0 ? c : aInt(a.s['id']).compareTo(aInt(b.s['id']));
    });
    final out = <Widget>[];
    String? dia;
    var n = 0;
    final porDia = <String, int>{};
    for (final f in filas) {
      final k = aTexto(f.s['fecha']);
      porDia[k] = (porDia[k] ?? 0) + 1;
    }
    for (final f in filas) {
      final k = aTexto(f.s['fecha']);
      if (k != dia) {
        dia = k;
        n = porDia[k] ?? 0;
        final d = fechaPlan(k);
        out.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
          child: Text(
            k.isEmpty ? 'Sin fecha ($n)' : '${relativa(k, _e.hoyFecha)} · ${d == null ? k : fechaCorta(d)} ($n)',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta2),
          ),
        ));
      }
      out.add(_Caja(child: _filaSubtarea(f.s, f.t, conTema: f.t['es_diaria'] != true)));
    }
    return out;
  }

  Widget _tarjetaTema(Map<String, dynamic> t) {
    final e = _e;
    final id = aInt(t['id']);
    final abierto = _abiertos.contains(id);
    final subs = aListaDeMapas(t['subtareas']);
    final hechas = subs.where((s) => aTexto(s['estado']) == 'completada').length;
    final vencidas = subs.where((s) => s['vencida'] == true && aTexto(s['estado']) != 'completada').length;
    final fijada = t['fijada'] == true;
    final diaria = t['es_diaria'] == true;
    final completo = aTexto(t['estado']) == 'completada';
    final borde0 = fijada ? _ambar : (diaria ? _azul : (completo ? _verde : _indigo));
    final icono = fijada ? '⭐' : (diaria ? '☀️' : (completo ? '✅' : '📁'));
    final fecha = aTexto(t['fecha']);
    final observaciones = aListaDeMapas(t['observaciones']);
    final programadas = aListaDeMapas(t['programadas']);
    final ritmo = e.recurrencias[aTexto(t['recurrencia'])];
    // La raya de color va aparte: un borde de colores distintos no admite esquinas redondeadas.
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
      child: Stack(
        children: [
          Positioned(left: 0, top: 0, bottom: 0, child: Container(width: 4, color: borde0)),
          Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => abierto ? _abiertos.remove(id) : _abiertos.add(id)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(icono, style: const TextStyle(fontSize: 18)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(aTexto(t['titulo']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta, decoration: completo ? TextDecoration.lineThrough : null)),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (fecha.isNotEmpty)
                              t['vencida'] == true
                                  ? Pastilla('⚠ venció ${relativa(fecha, e.hoyFecha)}', fondo: const Color(0xFFFEE2E2), letra: _rojo)
                                  : Pastilla('📅 ${relativa(fecha, e.hoyFecha)}', fondo: const Color(0xFFEEF2FF), letra: _indigo),
                            if (fijada) const Pastilla('fijada', fondo: Color(0xFFFEF3C7), letra: Color(0xFF92400E)),
                            if (ritmo != null) Pastilla('🔁 $ritmo', fondo: const Color(0xFFEEF2FF), letra: _indigo),
                            if (aInt(t['veces_pospuesta']) > 0) Pastilla('📌 ${aInt(t['veces_pospuesta'])}x', fondo: const Color(0xFFF1F5F9), letra: pal.gris),
                            if (subs.isNotEmpty)
                              Pastilla('$hechas/${subs.length}', fondo: hechas == subs.length ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9), letra: hechas == subs.length ? _verde : pal.gris),
                            if (vencidas > 0) Pastilla('⚠ $vencidas vencida${vencidas == 1 ? '' : 's'}', fondo: const Color(0xFFFEE2E2), letra: _rojo),
                          ],
                        ),
                        if (!abierto)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(subs.isEmpty ? 'Sin tareas todavía · toca para agregar' : '${subs.length} tarea${subs.length == 1 ? '' : 's'} · toca para ver',
                                style: TextStyle(fontSize: 12, color: pal.gris)),
                          ),
                      ],
                    ),
                  ),
                  if (e.puede('editar') || e.puede('eliminar') || e.puede('crear'))
                    IconButton(onPressed: e.enviando ? null : () => _menuTema(t), icon: Icon(Icons.more_horiz_rounded, color: pal.gris)),
                ],
              ),
            ),
          ),
          if (aTexto(t['descripcion']).isNotEmpty && abierto)
            Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 8), child: Text(aTexto(t['descripcion']), style: TextStyle(fontSize: 13.5, color: pal.tinta2))),
          for (final o in observaciones.take(abierto ? 10 : 1))
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
              child: Text('📝 ${aTexto(o['texto'])} — ${aTexto(o['autor'])}', maxLines: abierto ? null : 1, overflow: abierto ? null : TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
            ),
          if (abierto) ...[
            Divider(height: 1, color: pal.borde),
            for (final s in subs) _filaSubtarea(s, t, conTema: false),
            for (final p in programadas)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
                child: Row(
                  children: [
                    Expanded(child: Text('🔁 ${aTexto(p['titulo'])} · ${relativa(aTexto(p['fecha']), e.hoyFecha)}', style: TextStyle(fontSize: 13, color: pal.gris))),
                    if (e.puede('crear') || e.puede('editar'))
                      TextButton(
                        onPressed: e.enviando ? null : () => _hacer(() => e.materializar(aInt(p['plantilla_id']), aTexto(p['fecha']))),
                        child: const Text('Agregar'),
                      ),
                    if (e.puede('eliminar'))
                      IconButton(
                        key: ValueKey('quitar-serie-${aInt(p['plantilla_id'])}'),
                        tooltip: 'Dejar de repetir',
                        visualDensity: VisualDensity.compact,
                        onPressed: e.enviando
                            ? null
                            : () => _confirmarEliminar('¿Dejar de repetir «${aTexto(p['titulo'])}»? Lo ya hecho se conserva.', () => e.dejarDeRepetir(aInt(p['plantilla_id'])), boton: 'Dejar de repetir'),
                        icon: Icon(Icons.close_rounded, size: 20, color: pal.gris),
                      ),
                  ],
                ),
              ),
            if (e.puede('crear'))
              TextButton.icon(
                onPressed: e.enviando ? null : () => _hojaSubtarea(t),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Agregar tarea a este tema'),
              ),
          ],
        ],
          ),
        ],
      ),
    );
  }

  Widget _filaSubtarea(Map<String, dynamic> s, Map<String, dynamic> t, {required bool conTema}) {
    final e = _e;
    final estado = aTexto(s['estado']);
    final hecha = estado == 'completada';
    final proceso = estado == 'en_proceso';
    final fecha = aTexto(s['fecha']);
    final obs = aListaDeMapas(s['observaciones']);
    final meta = <InlineSpan>[
      if (fecha.isNotEmpty)
        TextSpan(
          text: s['vencida'] == true ? '⚠ venció ${relativa(fecha, e.hoyFecha)}' : '📅 ${relativa(fecha, e.hoyFecha)}',
          style: TextStyle(color: pal.oscuro(s['vencida'] == true ? _rojo : pal.gris), fontWeight: s['vencida'] == true ? FontWeight.w700 : null),
        ),
      TextSpan(text: '★ ${aInt(s['puntos'])} pts'),
      if (s['serie'] == true) const TextSpan(text: '🔁 serie'),
      if (aInt(s['veces_pospuesta']) > 0) TextSpan(text: '📌 pospuesta ${aInt(s['veces_pospuesta'])}x'),
      if (aTexto(s['completada_en']).length >= 16) TextSpan(text: '✓ ${aTexto(s['completada_en']).substring(5, 16)}'),
    ];
    final metaConPuntos = <InlineSpan>[];
    for (var i = 0; i < meta.length; i++) {
      if (i > 0) metaConPuntos.add(const TextSpan(text: '  ·  '));
      metaConPuntos.add(meta[i]);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            key: ValueKey('estado-${aInt(s['id'])}'),
            customBorder: const CircleBorder(),
            onTap: !e.puede('editar') || e.enviando ? null : () => _hacer(() => e.estadoSubtarea(aInt(s['id']), hecha ? 'pendiente' : 'completada')),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: hecha ? _verde : (proceso ? _azul : pal.tarjeta),
                  shape: BoxShape.circle,
                  border: Border.all(color: hecha ? _verde : (proceso ? _azul : grisClaro), width: 2),
                ),
                child: hecha
                    ? const Icon(Icons.check_rounded, size: 15, color: Colors.white)
                    : (proceso ? const Text('⏳', style: TextStyle(fontSize: 10)) : null),
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Opacity(
                opacity: hecha ? 0.62 : 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (conTema) Text(aTexto(t['titulo']), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(_indigo))),
                    Text(
                      aTexto(s['descripcion']).isNotEmpty ? aTexto(s['descripcion']) : aTexto(s['titulo']),
                      style: TextStyle(fontSize: 14.5, color: pal.tinta, decoration: hecha ? TextDecoration.lineThrough : null),
                    ),
                    const SizedBox(height: 3),
                    Text.rich(TextSpan(style: TextStyle(fontSize: 12, color: pal.gris), children: metaConPuntos)),
                    for (final o in obs.take(3))
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text('${aTexto(o['tipo']) == 'posponer' ? '⏰' : '📝'} ${aTexto(o['texto'])} — ${aTexto(o['autor'])}', style: TextStyle(fontSize: 12, color: pal.gris)),
                      ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(onPressed: e.enviando ? null : () => _menuSubtarea(s, t), icon: Icon(Icons.more_horiz_rounded, color: pal.gris)),
        ],
      ),
    );
  }

  // ── Menús ──

  Future<void> _menu(String titulo, List<(String, VoidCallback?)> opciones) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (h) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(titulo, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
              ),
              for (final o in opciones)
                if (o.$2 != null)
                  ListTile(
                    title: Text(o.$1, style: TextStyle(color: pal.oscuro(o.$1.startsWith('🗑') ? _rojo : pal.tinta))),
                    onTap: () {
                      Navigator.of(h).pop();
                      o.$2!();
                    },
                  ),
              ListTile(title: Text('Cancelar', style: TextStyle(color: pal.gris)), onTap: () => Navigator.of(h).pop()),
            ],
          ),
        ),
      ),
    );
  }

  void _menuSubtarea(Map<String, dynamic> s, Map<String, dynamic> t) {
    final e = _e;
    final id = aInt(s['id']);
    final hecha = aTexto(s['estado']) == 'completada';
    final editar = e.puede('editar');
    final texto = aTexto(s['descripcion']).isNotEmpty ? aTexto(s['descripcion']) : aTexto(s['titulo']);
    _menu(texto, [
      if (hecha) ('↩️ Reabrir (la penalización no se devuelve)', editar ? () => _hacer(() => e.estadoSubtarea(id, 'pendiente')) : null),
      if (!hecha) ...[
        ('✅ Marcar cumplida', editar ? () => _hacer(() => e.estadoSubtarea(id, 'completada')) : null),
        ('⏳ En proceso', editar && aTexto(s['estado']) != 'en_proceso' ? () => _hacer(() => e.estadoSubtarea(id, 'en_proceso')) : null),
        ('📅 Posponer (−10 pts)', editar ? () => _hojaPosponer(s, esTema: false) : null),
      ],
      ('💬 Observación', editar ? () => _hojaObservacion(s, esTema: false) : null),
      ('✏️ Editar', editar ? () => _hojaEditarSubtarea(s) : null),
      if (aInt(s['plantilla_id']) > 0) ...[
        ('🗑 Eliminar solo esta', e.puede('eliminar') ? () => _confirmarEliminar('¿Eliminar «$texto»? La serie sigue.', () => e.eliminarSubtarea(id)) : null),
        ('🗑 Eliminar y dejar de repetir', e.puede('eliminar') ? () => _confirmarEliminar('¿Eliminar «$texto» y dejar de repetirla? Lo ya hecho se conserva.', () => e.eliminarSubtarea(id, serie: true)) : null),
      ] else
        ('🗑 Eliminar', e.puede('eliminar') ? () => _confirmarEliminar('¿Eliminar «$texto»?', () => e.eliminarSubtarea(id)) : null),
    ]);
  }

  void _menuTema(Map<String, dynamic> t) {
    final e = _e;
    final id = aInt(t['id']);
    final completo = aTexto(t['estado']) == 'completada';
    final editar = e.puede('editar');
    _menu(aTexto(t['titulo']), [
      ('➕ Agregar tarea a este tema', e.puede('crear') ? () => _hojaSubtarea(t) : null),
      (completo ? '↩️ Reabrir el plan' : '✅ Marcar el plan cumplido', editar ? () => _hacer(() => e.estadoTema(id, completo ? 'pendiente' : 'completada')) : null),
      (t['fijada'] == true ? '📌 Desfijar (solo este mes)' : '⭐ Fijar (se ve todos los meses)', editar ? () => _hacer(() => e.fijar(id)) : null),
      ('📅 Posponer el plan', editar && !completo ? () => _hojaPosponer(t, esTema: true) : null),
      ('💬 Observación al plan', editar ? () => _hojaObservacion(t, esTema: true) : null),
      ('✏️ Editar el plan', editar ? () => _hojaEditarTema(t) : null),
      // La «Planificación Diaria» no se borra desde aquí (la web tampoco lo ofrece).
      ('🗑 Eliminar el plan', e.puede('eliminar') && t['es_diaria'] != true
          ? () => _confirmarEliminar('¿Eliminar «${aTexto(t['titulo'])}»? Se van también sus subtareas y observaciones.', () => e.eliminarTema(id))
          : null),
    ]);
  }

  Future<void> _confirmarEliminar(String pregunta, Future<String> Function() accion, {String boton = 'Eliminar'}) async {
    final si = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        content: Text(pregunta),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.of(d).pop(true), style: FilledButton.styleFrom(backgroundColor: _rojo), child: Text(boton)),
        ],
      ),
    );
    if (si == true) await _hacer(accion);
  }

  // ── Hojas ──

  /// La fecha por defecto de una tarea nueva: el día que se mira (en Semana, hoy si cae en ella; si no, el lunes).
  String get _fechaPorDefecto {
    final e = _e;
    if (e.modo == 'hoy') return ymdPlan(e.foco);
    if (e.modo == 'semana') {
      final l = e.lunes;
      final h = e.hoyFecha;
      return !h.isBefore(l) && h.isBefore(l.add(const Duration(days: 7))) ? ymdPlan(h) : ymdPlan(l);
    }
    final h = e.hoyFecha;
    return h.year == e.foco.year && h.month == e.foco.month ? ymdPlan(h) : ymdPlan(DateTime.utc(e.foco.year, e.foco.month, 1, 12));
  }

  Future<void> _hojaTareaDelDia() async {
    final e = _e;
    final r = await _hojaTexto(
      titulo: e.viendoAOtro ? 'Asignar tarea a ${e.nombreViendo}' : 'Nueva tarea del día',
      sub: e.viendoAOtro ? 'Le llega al instante a su chat personal.' : 'Va a tu Planificación Diaria y aparece en el día que le pongas.',
      etiqueta: '¿Qué hay que hacer?',
      ayuda: 'Ej.: Llamar a los clientes de la ruta 3',
      max: 1000,
      fecha: _fechaPorDefecto,
      faltaTexto: 'Escribe qué hay que hacer.',
      boton: 'Agregar tarea',
    );
    if (r == null) return;
    final salio = await _hacer(() => e.crearTareaDelDia(r.texto, r.fecha));
    // En «Hoy», si la puso en otro día, se va a ese día.
    if (e.modo == 'hoy' && r.fecha != ymdPlan(e.foco)) {
      final d = fechaPlan(r.fecha);
      if (d != null) {
        e.foco = d;
        await e.cargar();
      }
    }
    if (salio) await _mostrarLoGuardado(r.texto);
  }

  Future<void> _hojaNuevoTema() async {
    final e = _e;
    final r = await _hojaTexto(
      titulo: e.viendoAOtro ? 'Asignar tema a ${e.nombreViendo}' : 'Nuevo tema',
      sub: e.viendoAOtro ? 'Le llega al instante a su chat personal.' : 'Un tema agrupa tareas. Si se repite, sus tareas vuelven a salir solas.',
      etiqueta: '¿De qué es el tema?',
      max: 200,
      detalle: true,
      ritmos: e.recurrencias,
      faltaTexto: 'Escribe de qué es el tema.',
      boton: 'Crear tema',
    );
    if (r == null) return;
    await _hacer(() => e.crearTema(r.texto, r.detalle, r.repite));
  }

  Future<void> _hojaSubtarea(Map<String, dynamic> t) async {
    final e = _e;
    final ritmo = e.recurrencias[aTexto(t['recurrencia'])];
    final r = await _hojaTexto(
      titulo: 'Nueva tarea',
      sub: 'En el tema «${aTexto(t['titulo'])}»${ritmo == null ? '' : ' · se repite: $ritmo'}',
      etiqueta: '¿Qué hay que hacer?',
      max: 1000,
      faltaTexto: 'Escribe qué hay que hacer.',
      boton: 'Agregar tarea',
    );
    if (r == null) return;
    _abiertos.add(aInt(t['id']));
    if (await _hacer(() => e.crearSubtarea(aInt(t['id']), r.texto))) await _mostrarLoGuardado(r.texto);
  }

  Future<void> _hojaPosponer(Map<String, dynamic> x, {required bool esTema}) async {
    final e = _e;
    final base = fechaPlan(aTexto(x['fecha'])) ?? e.hoyFecha;
    final r = await _hojaTexto(
      titulo: 'Posponer',
      sub: '«${esTema ? aTexto(x['titulo']) : (aTexto(x['descripcion']).isNotEmpty ? aTexto(x['descripcion']) : aTexto(x['titulo']))}» · cuesta 10 puntos y queda anotado.',
      etiqueta: 'Motivo',
      ayuda: '¿Por qué se mueve?',
      max: 300,
      fecha: ymdPlan(base.add(const Duration(days: 1))),
      textoOpcional: true,
      boton: 'Posponer',
    );
    if (r == null) return;
    await _hacer(() => esTema ? e.posponerTema(aInt(x['id']), r.fecha, r.texto) : e.posponerSubtarea(aInt(x['id']), r.fecha, r.texto));
  }

  Future<void> _hojaObservacion(Map<String, dynamic> x, {required bool esTema}) async {
    final e = _e;
    final nombre = esTema ? aTexto(x['titulo']) : (aTexto(x['descripcion']).isNotEmpty ? aTexto(x['descripcion']) : aTexto(x['titulo']));
    final r = await _hojaTexto(
      titulo: 'Observación',
      sub: 'Sobre «$nombre»${e.viendoAOtro ? ' · le llega a ${e.nombreViendo} por el chat' : ''}',
      etiqueta: 'Texto',
      max: esTema ? 2000 : 500,
      faltaTexto: 'Escribe la observación.',
      boton: 'Guardar observación',
    );
    if (r == null) return;
    await _hacer(() => esTema ? e.comentarTema(aInt(x['id']), r.texto) : e.comentarSubtarea(aInt(x['id']), r.texto));
  }

  Future<void> _hojaEditarSubtarea(Map<String, dynamic> s) async {
    final e = _e;
    final r = await _hojaTexto(
      titulo: 'Editar tarea',
      etiqueta: '¿Qué hay que hacer?',
      max: 1000,
      inicial: aTexto(s['descripcion']).isNotEmpty ? aTexto(s['descripcion']) : aTexto(s['titulo']),
      fecha: aTexto(s['fecha']),
      fechaOpcional: true,
      faltaTexto: 'Escribe qué hay que hacer.',
      boton: 'Guardar',
    );
    if (r == null) return;
    await _hacer(() => e.editarSubtarea(s, r.texto, r.fecha));
  }

  Future<void> _hojaEditarTema(Map<String, dynamic> t) async {
    final e = _e;
    final r = await _hojaTexto(
      titulo: 'Editar el plan',
      etiqueta: 'Título',
      max: 200,
      inicial: aTexto(t['titulo']),
      detalle: true,
      detalleInicial: aTexto(t['descripcion']),
      fecha: aTexto(t['fecha']),
      fechaOpcional: true,
      faltaTexto: 'El título es obligatorio.',
      boton: 'Guardar',
    );
    if (r == null) return;
    await _hacer(() => e.editarTema(t, r.texto, r.detalle, r.fecha));
  }

  /// Una hoja de texto (y, si se pide, detalle, fecha y si se repite). Devuelve lo escrito, o null si se cerró.
  Future<({String texto, String detalle, String fecha, String repite})?> _hojaTexto({
    required String titulo,
    String sub = '',
    required String etiqueta,
    String ayuda = '',
    required int max,
    String inicial = '',
    bool detalle = false,
    String detalleInicial = '',
    String? fecha,
    bool fechaOpcional = false,
    Map<String, String> ritmos = const {},
    String faltaTexto = '',
    bool textoOpcional = false,
    required String boton,
  }) {
    return showModalBottomSheet<({String texto, String detalle, String fecha, String repite})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (_) => _HojaTexto(
        titulo: titulo,
        sub: sub,
        etiqueta: etiqueta,
        ayuda: ayuda,
        max: max,
        inicial: inicial,
        detalle: detalle,
        detalleInicial: detalleInicial,
        fecha: fecha,
        fechaOpcional: fechaOpcional,
        ritmos: ritmos,
        faltaTexto: faltaTexto,
        textoOpcional: textoOpcional,
        boton: boton,
        hoy: _e.hoyFecha,
      ),
    );
  }

  // ── Panel del equipo ──

  Widget _panelEquipo() {
    final e = _e;
    final d = e.equipo;
    if (d == null) return CargandoFicha(error: e.error, alReintentar: e.error == null ? null : e.cargar);
    final cifras = aMapa(d['cifras']);
    final total = aMapa(d['total']);
    final miembros = aListaDeMapas(d['miembros']);
    final pct = aNum(total['porcentaje']);
    return RefreshIndicator(
      onRefresh: e.cargar,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 96),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _Cifra(valor: '${aInt(cifras['colaboradores'])}', titulo: 'Personas', color: _teal, ancho: true),
              _Cifra(valor: '${_formatoPct(pct)}%', titulo: 'Avance', color: colorAvance(pct), ancho: true),
              _Cifra(valor: '${aInt(cifras['sin_postergadas'])}', titulo: 'Al día', color: _verde, ancho: true),
              _Cifra(valor: '${aInt(cifras['puntuacion'])}', titulo: 'Puntuación', color: _violeta, ancho: true),
            ],
          ),
          const SizedBox(height: 14),
          if (miembros.isEmpty) const _Vacio(icono: '👥', titulo: 'Sin equipo asignado', texto: 'Coordinadores → asígnate a quién supervisas.'),
          for (var i = 0; i < miembros.length; i++) _tarjetaMiembro(miembros[i], i),
        ],
      ),
    );
  }

  static String _formatoPct(num p) {
    final t = p.toStringAsFixed(1);
    return t.endsWith('.0') ? t.substring(0, t.length - 2) : t.replaceFirst('.', ',');
  }

  Widget _tarjetaMiembro(Map<String, dynamic> m, int i) {
    final e = _e;
    final rend = aMapa(m['rendimiento']);
    final pct = aNum(rend['porcentaje']);
    final id = aInt(m['id']);
    final medalla = i < 3 ? const ['🥇', '🥈', '🥉'][i] : '';
    final color = HSLColor.fromAHSL(1, ((id * 47) % 360).toDouble(), 0.55, 0.45).toColor();
    final vencidas = aInt(m['vencidas']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => e.verA(id, aTexto(m['nombre'])),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Avatar(id: id, titulo: aTexto(m['nombre']), foto: aTexto(m['foto']), radio: 20, color: color),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (medalla.isNotEmpty) Padding(padding: const EdgeInsets.only(right: 4), child: Text(medalla)),
                          Flexible(child: Text(aTexto(m['nombre']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta))),
                          if (m['es_yo'] == true) const Padding(padding: EdgeInsets.only(left: 6), child: Pastilla('tú', fondo: Color(0xFFCCFBF1), letra: _teal)),
                        ],
                      ),
                      if (aTexto(m['cargo']).isNotEmpty) Text(aTexto(m['cargo']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: pal.gris)),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(value: (pct / 100).clamp(0.0, 1.0).toDouble(), minHeight: 6, color: colorAvance(pct), backgroundColor: pal.claro(Color(0xFFEEF1F5))),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          Pastilla('${aInt(m['tareas'])} plan${aInt(m['tareas']) == 1 ? '' : 'es'}', fondo: const Color(0xFFF1F5F9), letra: pal.gris),
                          Pastilla('${aInt(m['pendientes'])} pend.', fondo: const Color(0xFFF1F5F9), letra: pal.gris),
                          vencidas > 0
                              ? Pastilla('$vencidas vencida${vencidas == 1 ? '' : 's'}', fondo: const Color(0xFFFEE2E2), letra: _rojo)
                              : const Pastilla('al día', fondo: Color(0xFFDCFCE7), letra: _verde),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text('${_formatoPct(pct)}%', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: colorAvance(pct))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HojaTexto extends StatefulWidget {
  const _HojaTexto({
    required this.titulo,
    required this.sub,
    required this.etiqueta,
    required this.ayuda,
    required this.max,
    required this.inicial,
    required this.detalle,
    required this.detalleInicial,
    required this.fecha,
    required this.fechaOpcional,
    required this.ritmos,
    required this.faltaTexto,
    required this.textoOpcional,
    required this.boton,
    required this.hoy,
  });

  final String titulo;
  final String sub;
  final String etiqueta;
  final String ayuda;
  final int max;
  final String inicial;
  final bool detalle;
  final String detalleInicial;
  final String? fecha;
  final bool fechaOpcional;
  final Map<String, String> ritmos;
  final String faltaTexto;
  final bool textoOpcional;
  final String boton;
  final DateTime hoy;

  @override
  State<_HojaTexto> createState() => _HojaTextoState();
}

class _HojaTextoState extends State<_HojaTexto> {
  late final _texto = TextEditingController(text: widget.inicial);
  late final _detalle = TextEditingController(text: widget.detalleInicial);
  late String _fecha = widget.fecha ?? '';
  String _repite = 'ninguna';
  String? _error;

  @override
  void dispose() {
    _texto.dispose();
    _detalle.dispose();
    super.dispose();
  }

  Future<void> _elegirFecha() async {
    final actual = fechaPlan(_fecha) ?? widget.hoy;
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime(widget.hoy.year - 2),
      lastDate: DateTime(widget.hoy.year + 3),
      initialDate: DateTime(actual.year, actual.month, actual.day),
    );
    if (d != null) setState(() => _fecha = ymdPlan(d));
  }

  void _listo() {
    final t = _texto.text.trim();
    if (t.isEmpty && !widget.textoOpcional) {
      setState(() => _error = widget.faltaTexto);
      return;
    }
    // Lo que valida el servidor, en puntos de código como `mb_strlen`.
    if (t.runes.length > widget.max) {
      setState(() => _error = 'Como mucho ${widget.max} letras.');
      return;
    }
    if (widget.fecha != null && !widget.fechaOpcional && _fecha.isEmpty) {
      setState(() => _error = 'Elige la fecha.');
      return;
    }
    Navigator.of(context).pop((texto: t, detalle: _detalle.text.trim(), fecha: _fecha, repite: _repite));
  }

  @override
  Widget build(BuildContext context) {
    final f = fechaPlan(_fecha);
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 0, 18, 18 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.titulo, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
            if (widget.sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(widget.sub, style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35))),
            const SizedBox(height: 14),
            TextField(
              controller: _texto,
              autofocus: true,
              minLines: 2,
              maxLines: 5,
              inputFormatters: [LengthLimitingTextInputFormatter(widget.max)],
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: widget.etiqueta,
                hintText: widget.ayuda.isEmpty ? null : widget.ayuda,
                filled: true,
                fillColor: pal.superficie,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            if (widget.detalle) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _detalle,
                minLines: 2,
                maxLines: 6,
                inputFormatters: [LengthLimitingTextInputFormatter(5000)],
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: 'Detalle (opcional)', filled: true, fillColor: pal.superficie, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
              ),
            ],
            if (widget.fecha != null) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _elegirFecha,
                      icon: const Icon(Icons.event_rounded),
                      label: Text(f == null ? (widget.fechaOpcional ? 'Sin fecha · elegir' : 'Elegir fecha') : '${relativa(_fecha, widget.hoy)} · ${fechaCorta(f)}'),
                    ),
                  ),
                  if (widget.fechaOpcional && _fecha.isNotEmpty)
                    IconButton(tooltip: 'Quitar la fecha', onPressed: () => setState(() => _fecha = ''), icon: const Icon(Icons.close_rounded)),
                ],
              ),
            ],
            if (widget.ritmos.isNotEmpty) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                key: const ValueKey('hoja-repite'),
                value: _repite,
                isExpanded: true,
                decoration: InputDecoration(labelText: '¿Se repite?', filled: true, fillColor: pal.superficie, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                items: [
                  const DropdownMenuItem(value: 'ninguna', child: Text('No se repite')),
                  for (final r in widget.ritmos.entries) DropdownMenuItem(value: r.key, child: Text(r.value)),
                ],
                onChanged: (v) => setState(() => _repite = v ?? 'ninguna'),
              ),
            ],
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: pal.oscuro(_rojo), fontWeight: FontWeight.w600))),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _listo,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 50), backgroundColor: _indigo),
              child: Text(widget.boton, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }
}

class _Cifra extends StatelessWidget {
  const _Cifra({required this.valor, required this.titulo, required this.color, this.ancho = false});

  final String valor;
  final String titulo;
  final Color color;
  final bool ancho;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: ancho ? 150 : 96,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(valor, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.oscuro(color), fontFeatures: const [FontFeature.tabularFigures()])),
          Text(titulo, style: TextStyle(fontSize: 11.5, color: pal.gris, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _Caja extends StatelessWidget {
  const _Caja({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
      child: child,
    );
  }
}

class _Vacio extends StatelessWidget {
  const _Vacio({required this.icono, required this.titulo, required this.texto});

  final String icono;
  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 40, 20, 20),
      child: Column(
        children: [
          Text(icono, style: const TextStyle(fontSize: 40)),
          const SizedBox(height: 8),
          Text(titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
          const SizedBox(height: 4),
          Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: pal.gris, height: 1.4)),
        ],
      ),
    );
  }
}

class _Anillo extends CustomPainter {
  const _Anillo({required this.valor, required this.color});

  final double valor;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const ancho = 8.0;
    final r = Rect.fromLTWH(ancho / 2, ancho / 2, size.width - ancho, size.height - ancho);
    final fondo = Paint()
      ..color = const Color(0xFFEEF1F5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = ancho;
    canvas.drawArc(r, 0, 2 * math.pi, false, fondo);
    if (valor <= 0) return;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = ancho;
    canvas.drawArc(r, -math.pi / 2, 2 * math.pi * valor, false, p);
  }

  @override
  bool shouldRepaint(_Anillo old) => old.valor != valor || old.color != color;
}
