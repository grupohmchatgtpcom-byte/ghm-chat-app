import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/ficha_comun.dart';
import '../ui/tema.dart';
import '../ui/apariencia.dart';
import 'mis_clientes.dart' show diaRelativo, fechaRuta, verHistorialCliente, whatsappDe;

/// «Planificar rutas» (`rutas/chat?vista=planificar`, fase 6): las rutas del equipo por rango, cada una con su
/// detalle, y el asistente de cuatro pasos para crear o editar una (equipo, datos, clientes y confirmar). Contra los
/// MISMOS endpoints de la web: `rutas/chat/planificar`, `rutas/search-contacto` y `rutas/planificadas`.
Future<void> abrirPlanificarRutas(BuildContext context, Api api) {
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PlanificarRutasPantalla(api: api)));
}

const _verde = Color(0xFF13753C);
const _ambar = Color(0xFF93540A);
const _rojo = Color(0xFFB42318);
const _azul = Color(0xFF1D4ED8);

const _resultados = {'cobro': '💵 Cobró', 'no_estaba': '🚫 No estaba', 'reagendar': '📅 Reagendar', 'otro': '📌 Otro'};

String _ymd(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

String _plural(int n, String uno, String varios) => n == 1 ? uno : varios;

class PlanificarRutasPantalla extends StatefulWidget {
  const PlanificarRutasPantalla({super.key, required this.api});

  final Api api;

  @override
  State<PlanificarRutasPantalla> createState() => _PlanificarRutasPantallaState();
}

class _PlanificarRutasPantallaState extends State<PlanificarRutasPantalla> {
  String _rango = 'mes';
  Map<String, dynamic>? _d;
  String? _error;
  final _cambiando = <int>{};

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  /// El rango de cada chip (`rangoPlan`): la semana va de lunes a domingo.
  Map<String, String> _rangoPlan() {
    final hoy = DateTime.now();
    final h = _ymd(hoy);
    return switch (_rango) {
      'hoy' => {'desde': h, 'hasta': h},
      'semana' => {'desde': _ymd(hoy.subtract(Duration(days: hoy.weekday - 1))), 'hasta': _ymd(hoy.add(Duration(days: 7 - hoy.weekday)))},
      'mes' => {'desde': '${h.substring(0, 8)}01'},
      _ => {'desde': '2000-01-01'},
    };
  }

  Future<void> _cargar() async {
    try {
      final r = exigirExito(await widget.api.get('/rutas/chat/planificar', query: _rangoPlan()));
      if (mounted) {
        setState(() {
          _d = r;
          _error = null;
        });
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.status == 403 ? 'Tu rol no puede planificar rutas.' : (e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje));
    }
  }

  Future<void> _activa(Map<String, dynamic> r) async {
    final cerrar = aBool(r['activa']);
    if (cerrar) {
      final si = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('¿Cerrar esta asignación?'),
          content: const Text('El vendedor dejará de ver esta ruta asignada.\n\nNo se borra: las visitas registradas se conservan y puedes volver a activarla.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancelar')),
            TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Cerrarla')),
          ],
        ),
      );
      if (si != true || !mounted) return;
    }
    setState(() => _cambiando.add(aInt(r['id'])));
    try {
      final d = exigirExito(await widget.api.post('/rutas/planificadas/${aInt(r['id'])}/activa', {'activa': cerrar ? '0' : '1'}));
      if (mounted) avisoCorto(context, aTexto(d['msg']).isEmpty ? 'Listo.' : aTexto(d['msg']));
      await _cargar();
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? 'Sin conexión.' : e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _cambiando.remove(aInt(r['id'])));
    }
  }

  Future<void> _editar(int id) async {
    final guardada = await Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => EditorRutaPantalla(api: widget.api, id: id)));
    if (guardada == true) _cargar();
  }

  Future<void> _ver(int id) async {
    final editar = await Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => RutaDetallePantalla(api: widget.api, id: id)));
    if (editar == true && mounted) await _editar(id);
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final rutas = aListaDeMapas(d?['rutas']);
    final hoy = aTexto(d?['hoy']).isEmpty ? _ymd(DateTime.now()) : aTexto(d?['hoy']);
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(backgroundColor: pal.fondo, surfaceTintColor: Colors.white, foregroundColor: pal.tinta, title: const Text('Planificar rutas')),
      floatingActionButton: d == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _editar(0),
              backgroundColor: azulGhm,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_road_rounded),
              label: const Text('Nueva ruta'),
            ),
      body: d == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : RefreshIndicator(
              onRefresh: _cargar,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 96),
                children: [
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final c in const [('hoy', 'Hoy'), ('semana', 'Esta semana'), ('mes', 'Este mes'), ('todas', 'Todas')])
                        ChoiceChip(
                          label: Text(c.$2),
                          selected: _rango == c.$1,
                          onSelected: (_) {
                            setState(() => _rango = c.$1);
                            _cargar();
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (rutas.isEmpty)
                    Padding(
                      padding: EdgeInsets.fromLTRB(20, 40, 20, 20),
                      child: Column(
                        children: [
                          Text('🧭', style: TextStyle(fontSize: 40)),
                          SizedBox(height: 8),
                          Text('Sin rutas en este rango', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
                          SizedBox(height: 4),
                          Text('Toca «Nueva ruta» para armar la de un vendedor.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: pal.gris)),
                        ],
                      ),
                    ),
                  for (final r in rutas) _tarjeta(r, hoy),
                ],
              ),
            ),
    );
  }

  Widget _tarjeta(Map<String, dynamic> r, String hoy) {
    final total = aInt(r['total']);
    final visitados = aInt(r['visitados']);
    final pct = total == 0 ? 0.0 : visitados / total;
    final asignada = aTexto(r['origen']) == 'asignada';
    final estado = aTexto(r['estado']);
    final activa = aBool(r['activa']);
    final cambiando = _cambiando.contains(aInt(r['id']));
    final aviso = asignada ? _avisoCiclo(r) : null;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            onTap: () => _ver(aInt(r['id'])),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(aTexto(r['nombre']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta))),
                      Pastilla(
                        aTexto(r['estado_label']),
                        fondo: estado == 'completada' ? const Color(0xFFE7F6ED) : (estado == 'en_progreso' ? const Color(0xFFFFF4E2) : const Color(0xFFF1F5F9)),
                        letra: estado == 'completada' ? _verde : (estado == 'en_progreso' ? _ambar : pal.gris),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '📅 ${diaRelativo(aTexto(r['fecha']), hoy)} · 👤 ${aTexto(r['vendedor'])}${aTexto(r['gerente']).isEmpty ? '' : ' · 🧑‍💼 ${aTexto(r['gerente'])}'}',
                    style: TextStyle(fontSize: 12.5, color: pal.gris),
                  ),
                  Text('$visitados/$total visitados${asignada ? ' · cada ${aInt(r['intervalo_dias'])} días' : ''}', style: TextStyle(fontSize: 12.5, color: pal.tinta2)),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(value: pct, minHeight: 6, color: _verde, backgroundColor: pal.claro(Color(0xFFEEF1F5))),
                  ),
                  if (aviso != null) aviso,
                ],
              ),
            ),
          ),
          if (asignada)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Row(
                children: [
                  Pastilla(activa ? '📌 Asignada · activa' : '📦 Cerrada', fondo: activa ? const Color(0xFFE7F6ED) : const Color(0xFFF1F5F9), letra: activa ? _verde : pal.gris),
                  const Spacer(),
                  OutlinedButton(
                    onPressed: cambiando ? null : () => _activa(r),
                    child: Text(cambiando ? '…' : (activa ? '📦 Cerrar esta asignación' : '↩️ Volver a activarla')),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Cuánto lleva esperando la parada MÁS atrasada de una ruta asignada (`avisoCicloRuta`): la peor, no el promedio.
  Widget? _avisoCiclo(Map<String, dynamic> r) {
    if (r['dias_sin_visitar'] == null) return null;
    final dias = aInt(r['dias_sin_visitar']);
    final intervalo = aInt(r['intervalo_dias']) > 0 ? aInt(r['intervalo_dias']) : 7;
    final tarde = dias > intervalo;
    final vencidas = aInt(r['vencidas']);
    final cuantas = vencidas > 0 ? ' · $vencidas de ${aInt(r['total'])} ${vencidas == 1 ? 'pasó' : 'pasaron'} de fecha' : '';
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Pastilla(
          '${tarde ? '🔴' : '🕒'} $dias ${_plural(dias, 'día', 'días')} sin visitar$cuantas',
          fondo: tarde ? const Color(0xFFFDEEED) : const Color(0xFFFFF4E2),
          letra: tarde ? _rojo : _ambar,
        ),
      ),
    );
  }
}

/// Una ruta con sus paradas (`verRuta`): tocar la tarjeta VE la ruta, y editar es un botón dentro. Devuelve true si
/// se pidió editarla.
class RutaDetallePantalla extends StatefulWidget {
  const RutaDetallePantalla({super.key, required this.api, required this.id});

  final Api api;
  final int id;

  @override
  State<RutaDetallePantalla> createState() => _RutaDetallePantallaState();
}

class _RutaDetallePantallaState extends State<RutaDetallePantalla> {
  Map<String, dynamic>? _r;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final d = exigirExito(await widget.api.get('/rutas/chat/planificar', query: {'ruta': '${widget.id}', 'desde': '2000-01-01'}));
      if (!mounted) return;
      if (d['ruta'] is! Map) {
        setState(() => _error = 'No se encontró esa ruta.');
        return;
      }
      setState(() => _r = aMapa(d['ruta']));
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? 'Sin conexión.' : e.mensaje);
    }
  }

  /// El ciclo de cada cliente de una asignada (`etiquetaCicloCliente`).
  Widget? _ciclo(Map<String, dynamic> c, int intervalo) {
    if (c['dias_sin_visitar'] == null) return null;
    final d = aInt(c['dias_sin_visitar']);
    final tarde = d > intervalo;
    final fondo = tarde ? const Color(0xFFFDEEED) : const Color(0xFFF1F5F9);
    final letra = tarde ? _rojo : pal.gris;
    if (aBool(c['nunca_visitado'])) return Pastilla('${tarde ? '🔴' : '🕒'} Sin visitar desde que se asignó${d > 0 ? ' ($d d)' : ''}', fondo: fondo, letra: letra);
    if (d == 0) return Pastilla('Visitado hoy', fondo: Color(0xFFE7F6ED), letra: _verde);
    return Pastilla('${tarde ? '🔴 Se pasó · ' : '🕒 '}$d ${_plural(d, 'día', 'días')} sin visitar', fondo: fondo, letra: letra);
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final clientes = aListaDeMapas(r?['clientes']);
    final asignada = aTexto(r?['origen']) == 'asignada';
    final intervalo = aInt(r?['intervalo_dias']) > 0 ? aInt(r?['intervalo_dias']) : 7;
    final visitados = clientes.where((c) => aTexto(c['estado']) == 'visitado').length;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.fondo,
        surfaceTintColor: Colors.white,
        foregroundColor: pal.tinta,
        title: Text(r == null ? 'Ruta' : aTexto(r['nombre']), maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: r == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : ListView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: pal.claro(Color(0xFFE9EFF9)), borderRadius: BorderRadius.circular(14)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${asignada ? '📌' : '🛣️'} ${aTexto(r['nombre'])}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
                      Text(
                        '📅 ${fechaRuta(aTexto(r['fecha']))}${aTexto(r['vendedor']).isEmpty ? '' : ' · 👤 ${aTexto(r['vendedor'])}'}${asignada ? ' · cada ${aInt(r['intervalo_dias'])} días' : ''} · $visitados/${clientes.length} visitados',
                        style: TextStyle(fontSize: 12.5, color: pal.tinta2),
                      ),
                      if (aTexto(r['notas']).isNotEmpty) Text('📝 ${aTexto(r['notas'])}', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                      if (asignada && !aBool(r['activa'])) Text('📦 Cerrada', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.gris)),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                for (final c in clientes) _parada(c, asignada, intervalo),
                const SizedBox(height: 6),
                OutlinedButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('✏️ Editar esta ruta')),
              ],
            ),
    );
  }

  Widget _parada(Map<String, dynamic> c, bool asignada, int intervalo) {
    final ok = aTexto(c['estado']) == 'visitado';
    final res = _resultados[aTexto(c['resultado'])];
    final tel = aTexto(c['mobile']);
    final wa = whatsappDe(tel);
    final ciclo = asignada && !(ok && c['dias_sin_visitar'] == 0) ? _ciclo(c, intervalo) : null;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${aInt(c['orden'])}. ${aTexto(c['name'])}', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta)),
          if (aTexto(c['direccion']).isNotEmpty) Text('📍 ${aTexto(c['direccion'])}', style: TextStyle(fontSize: 12.5, color: pal.gris)),
          if (tel.isNotEmpty)
            Row(
              children: [
                GestureDetector(onTap: () => abrirEnlace(context, 'tel:$tel'), child: Text('📞 $tel', style: const TextStyle(fontSize: 12.5, color: pal.oscuro(_azul)))),
                if (wa != null) ...[
                  const SizedBox(width: 10),
                  GestureDetector(onTap: () => abrirEnlace(context, 'https://wa.me/$wa'), child: const Text('✆ WhatsApp', style: TextStyle(fontSize: 12.5, color: pal.oscuro(_verde), fontWeight: FontWeight.w700))),
                ],
              ],
            ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              ok
                  ? Pastilla('✅ Visitado${aTexto(c['hora_visita']).isEmpty ? '' : ' ${aTexto(c['hora_visita'])}'}', fondo: const Color(0xFFE7F6ED), letra: _verde)
                  : Pastilla('Pendiente', fondo: Color(0xFFF1F5F9), letra: pal.gris),
              if (res != null) Pastilla(res, fondo: const Color(0xFFFDEEED), letra: _rojo),
              if (ciclo != null) ciclo,
            ],
          ),
          if (aTexto(c['nota']).isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 4), child: Text('“${aTexto(c['nota'])}”', style: TextStyle(fontSize: 12.5, fontStyle: FontStyle.italic, color: pal.tinta2))),
          // Al que ya se visitó, su historial: fotos, pedidos y evaluaciones anteriores.
          if (ok || aTexto(c['ultima_visita']).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(onPressed: () => verHistorialCliente(context, widget.api, aInt(c['id']), aTexto(c['name'])), child: const Text('📋 Ver historial de visitas')),
            ),
        ],
      ),
    );
  }
}

/// El asistente de una ruta nueva o de editar una (`abrirRuta`): equipo, datos, clientes y confirmar. Devuelve true
/// si se guardó o se borró.
class EditorRutaPantalla extends StatefulWidget {
  const EditorRutaPantalla({super.key, required this.api, this.id = 0});

  final Api api;
  final int id;

  @override
  State<EditorRutaPantalla> createState() => _EditorRutaPantallaState();
}

class _EditorRutaPantallaState extends State<EditorRutaPantalla> {
  static const _pasos = ['Equipo', 'Datos', 'Clientes', 'Confirmar'];

  Map<String, dynamic>? _d;
  String? _error;
  int _paso = 0;
  bool _tocado = false;
  bool _modoGerente = false;
  int _gerenteId = 0;
  int _vendedorId = 0;
  final _nombre = TextEditingController();
  final _intervalo = TextEditingController(text: '30');
  final _notas = TextEditingController();
  final _busq = TextEditingController();
  String _fecha = _ymd(DateTime.now());
  final _clientes = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _resultadosBusq = [];
  int _mas = 0;
  String? _errorBusq;
  Timer? _espera;
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _nombre.dispose();
    _intervalo.dispose();
    _notas.dispose();
    _busq.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    try {
      final d = exigirExito(await widget.api.get('/rutas/chat/planificar', query: {if (widget.id > 0) 'ruta': '${widget.id}', 'desde': '2000-01-01'}));
      if (!mounted) return;
      final r = d['ruta'] is Map ? aMapa(d['ruta']) : null;
      final gerentes = aListaDeMapas(d['gerentes']);
      setState(() {
        _d = d;
        _gerenteId = r != null ? aInt(r['gerente_id']) : (gerentes.length == 1 ? aInt(gerentes.first['id']) : 0);
        _vendedorId = r != null ? aInt(r['vendedor_id']) : 0;
        _modoGerente = r != null && aInt(r['gerente_id']) == aInt(r['vendedor_id']);
        _nombre.text = r != null ? aTexto(r['nombre']) : 'Ruta ${fechaRuta(aTexto(d['hoy']).isEmpty ? _fecha : aTexto(d['hoy']))}';
        if (r != null) _fecha = aTexto(r['fecha']);
        if (r == null && aTexto(d['hoy']).isNotEmpty) _fecha = aTexto(d['hoy']);
        _intervalo.text = r != null ? '${aInt(r['intervalo_dias'])}' : '30';
        _notas.text = r != null ? aTexto(r['notas']) : '';
        _clientes
          ..clear()
          ..addAll([
            for (final c in aListaDeMapas(r?['clientes'])) {'id': aInt(c['id']), 'text': aTexto(c['text']), 'name': aTexto(c['name']), 'estado': aTexto(c['estado'])},
          ]);
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.status == 403 ? 'Tu rol no puede planificar rutas.' : (e.sinRed ? 'Sin conexión.' : e.mensaje));
    }
  }

  List<Map<String, dynamic>> get _gerentes => aListaDeMapas(_d?['gerentes']);
  List<Map<String, dynamic>> get _asignables => aListaDeMapas(_d?['gerentes_asignables']);
  List<Map<String, dynamic>> _vendedoresDe(int g) => aListaDeMapas(aMapa(_d?['mapa'])['$g']);

  Future<void> _salir() async {
    if (!_tocado) {
      Navigator.of(context).pop(false);
      return;
    }
    final si = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Salir sin guardar la ruta?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Seguir')),
          TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Salir')),
        ],
      ),
    );
    if (si == true && mounted) Navigator.of(context).pop(false);
  }

  void _atras() {
    if (_paso == 0) {
      _salir();
    } else {
      setState(() => _paso--);
    }
  }

  void _siguiente() {
    String? falta;
    if (_paso == 0 && (_gerenteId == 0 || _vendedorId == 0)) falta = _modoGerente ? 'Elige el gerente.' : 'Elige gerente y vendedor.';
    if (_paso == 1) {
      final intervalo = int.tryParse(_intervalo.text.trim()) ?? 0;
      if (_nombre.text.trim().isEmpty) {
        falta = 'Ponle nombre a la ruta.';
      } else if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(_fecha)) {
        falta = 'Elige la fecha.';
      } else if (intervalo < 1 || intervalo > 365) {
        falta = 'El intervalo va de 1 a 365 días.';
      }
    }
    if (_paso == 2 && _clientes.isEmpty) falta = 'Añade al menos un cliente.';
    if (falta != null) {
      avisoCorto(context, falta, mal: true);
      return;
    }
    setState(() => _paso++);
    if (_paso == 2) _buscar();
  }

  Future<void> _buscar() async {
    try {
      final r = await widget.api.get('/rutas/search-contacto', query: {
        'term': _busq.text.trim(),
        'gerente_id': '${_modoGerente ? _vendedorId : _gerenteId}',
        for (var i = 0; i < _clientes.length; i++) 'excluir[$i]': '${_clientes[i]['id']}',
      });
      if (!mounted) return;
      // Lo que ya está en la ruta no se ofrece otra vez, ni aunque el servidor lo devuelva.
      final ya = _clientes.map((c) => aInt(c['id'])).toSet();
      setState(() {
        _resultadosBusq = aListaDeMapas(r['results']).where((c) => !ya.contains(aInt(c['id']))).toList();
        _mas = aInt(r['mas']);
        _errorBusq = null;
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _errorBusq = e.sinRed ? 'Sin conexión.' : e.mensaje);
    }
  }

  Future<void> _guardar() async {
    setState(() => _guardando = true);
    final campos = <String, String>{
      'nombre': _nombre.text.trim(),
      'fecha': _fecha,
      'intervalo_dias': _intervalo.text.trim(),
      'gerente_id': '$_gerenteId',
      'vendedor_id': '$_vendedorId',
      'notas': _notas.text,
      for (var i = 0; i < _clientes.length; i++) 'contactos[$i]': '${_clientes[i]['id']}',
      if (widget.id > 0) '_method': 'PUT',
    };
    try {
      final r = exigirExito(await widget.api.post(widget.id > 0 ? '/rutas/planificadas/${widget.id}' : '/rutas/planificadas', campos));
      if (!mounted) return;
      avisoCorto(context, '✅ ${aTexto(r['msg']).isEmpty ? 'Guardado.' : aTexto(r['msg'])}');
      Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _guardando = false);
      avisoCorto(context, e.sinRed ? 'Sin conexión: no se guardó.' : e.mensaje, mal: true);
    }
  }

  Future<void> _borrar() async {
    final si = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Eliminar la ruta?'),
        content: Text('¿Eliminar la ruta «${_nombre.text.trim()}»? No se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Eliminar')),
        ],
      ),
    );
    if (si != true || !mounted) return;
    try {
      final r = exigirExito(await widget.api.post('/rutas/planificadas/${widget.id}', {'_method': 'DELETE'}));
      if (!mounted) return;
      avisoCorto(context, aTexto(r['msg']).isEmpty ? 'Ruta eliminada.' : aTexto(r['msg']));
      Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? 'Sin conexión.' : e.mensaje, mal: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cargado = _d != null;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _atras();
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          backgroundColor: pal.fondo,
          surfaceTintColor: Colors.white,
          foregroundColor: pal.tinta,
          leading: IconButton(tooltip: 'Atrás', onPressed: _atras, icon: const Icon(Icons.arrow_back_rounded)),
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.id > 0 ? 'Editar ruta' : 'Nueva ruta', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              if (cargado) Text('Paso ${_paso + 1} de 4 · ${_pasos[_paso]}', style: TextStyle(fontSize: 12.5, color: pal.gris)),
            ],
          ),
          actions: [IconButton(tooltip: 'Cerrar', onPressed: _salir, icon: const Icon(Icons.close_rounded))],
        ),
        body: !cargado
            ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                children: switch (_paso) {
                  0 => _pasoEquipo(),
                  1 => _pasoDatos(),
                  2 => _pasoClientes(),
                  _ => _pasoConfirmar(),
                },
              ),
        bottomNavigationBar: !cargado
            ? null
            : SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
                  child: Row(
                    children: [
                      OutlinedButton(onPressed: _atras, child: Text(_paso == 0 ? 'Cancelar' : '‹ Atrás')),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _paso < 3
                            ? FilledButton(onPressed: _siguiente, style: FilledButton.styleFrom(backgroundColor: azulGhm, minimumSize: const Size.fromHeight(44)), child: const Text('Siguiente ›'))
                            : FilledButton(
                                onPressed: _guardando ? null : _guardar,
                                style: FilledButton.styleFrom(backgroundColor: _verde, minimumSize: const Size.fromHeight(44)),
                                child: Text(_guardando ? '⏳ Guardando…' : (widget.id > 0 ? '💾 Guardar cambios' : '💾 Crear ruta')),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _titulo(String t, String p) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta)),
            const SizedBox(height: 4),
            Text(p, style: TextStyle(fontSize: 13.5, color: pal.gris, height: 1.4)),
          ],
        ),
      );

  Widget _etiqueta(String t) => Padding(padding: const EdgeInsets.only(top: 12, bottom: 6), child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta2)));

  Widget _desplegable(int valor, List<Map<String, dynamic>> opciones, ValueChanged<int> alElegir) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: opciones.any((o) => aInt(o['id']) == valor) ? valor : null,
          hint: const Text('— Elegir —'),
          isExpanded: true,
          items: [for (final o in opciones) DropdownMenuItem(value: aInt(o['id']), child: Text(aTexto(o['nombre']), overflow: TextOverflow.ellipsis))],
          onChanged: (v) {
            if (v != null) alElegir(v);
          },
        ),
      ),
    );
  }

  Widget _opcion(String icono, String titulo, String? texto, bool on, VoidCallback alTocar) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: on ? pal.claro(Color(0xFFE9EFF9)) : pal.tarjeta,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: on ? azulGhm : pal.borde, width: on ? 2 : 1)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Text(icono, style: const TextStyle(fontSize: 22)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(titulo, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                      if (texto != null) Text(texto, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _pasoEquipo() {
    final d = _d!;
    final vs = _vendedoresDe(_gerenteId);
    return [
      _titulo('👥 ¿Para quién es la ruta?', 'Primero el gerente y de ahí su equipo. El equipo se arma en Roles → Gestión de rutas.'),
      if (aBool(d['puede_ruta_gerente'])) ...[
        _opcion('🧑‍💼', 'Para un vendedor del equipo', null, !_modoGerente, () => setState(() {
              _modoGerente = false;
              _vendedorId = 0;
              if (_gerentes.length == 1) _gerenteId = aInt(_gerentes.first['id']);
            })),
        _opcion('⭐', 'Para un gerente', 'La ruta del propio gerente (nunca la tuya).', _modoGerente, () => setState(() {
              _modoGerente = true;
              _vendedorId = 0;
              _gerenteId = 0;
            })),
      ],
      if (_modoGerente) ...[
        _etiqueta('Gerente'),
        _desplegable(_vendedorId, _asignables, (v) => setState(() {
              _vendedorId = v;
              _gerenteId = v;
              _tocado = true;
            })),
      ] else ...[
        _etiqueta('Gerente'),
        // Un gerente sin «Planificar ruta a vendedores» solo arma las de SU equipo: se enseña como dato, no como un
        // desplegable que invita a cambiarlo.
        if (_gerentes.length == 1)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
            child: Text('🧑‍💼 ${aTexto(_gerentes.first['nombre'])}', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: pal.tinta)),
          )
        else
          _desplegable(_gerenteId, _gerentes, (v) => setState(() {
                _gerenteId = v;
                _vendedorId = 0;
                _tocado = true;
              })),
        _etiqueta('Vendedor'),
        _desplegable(_vendedorId, vs, (v) => setState(() {
              _vendedorId = v;
              _tocado = true;
            })),
        if (_gerenteId > 0 && vs.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Este gerente no tiene vendedores en su equipo.', style: TextStyle(fontSize: 13, color: pal.oscuro(_ambar))),
          ),
      ],
    ];
  }

  List<Widget> _pasoDatos() {
    InputDecoration deco(String pista) => InputDecoration(
          hintText: pista,
          isDense: true,
          filled: true,
          fillColor: pal.tarjeta,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: pal.borde)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: pal.borde)),
        );
    return [
      _titulo('📝 Datos de la ruta', 'El nombre, el día y cada cuántos días toca volver a pasar por estos clientes.'),
      _etiqueta('Nombre'),
      TextField(controller: _nombre, maxLength: 255, decoration: deco('Nombre de la ruta').copyWith(counterText: ''), onChanged: (_) => _tocado = true),
      _etiqueta('Fecha'),
      OutlinedButton.icon(
        onPressed: () async {
          final actual = DateTime.tryParse(_fecha) ?? DateTime.now();
          final f = await showDatePicker(context: context, initialDate: actual, firstDate: DateTime(2020), lastDate: DateTime(2100));
          if (f != null) {
            setState(() {
              _fecha = _ymd(f);
              _tocado = true;
            });
          }
        },
        icon: const Icon(Icons.event_rounded),
        label: Text('${diaRelativo(_fecha, _ymd(DateTime.now()))} · ${fechaRuta(_fecha)}'),
      ),
      _etiqueta('Intervalo de visita (días)'),
      TextField(controller: _intervalo, keyboardType: TextInputType.number, decoration: deco('30'), onChanged: (_) => _tocado = true),
      _etiqueta('Notas (opcional)'),
      TextField(controller: _notas, minLines: 2, maxLines: 4, decoration: deco('Lo que tenga que saber el vendedor…'), onChanged: (_) => _tocado = true),
    ];
  }

  List<Widget> _pasoClientes() {
    return [
      _titulo('🏪 Clientes de la ruta', 'Busca y toca para añadir. El orden de la lista es el orden del recorrido.'),
      TextField(
        controller: _busq,
        decoration: InputDecoration(
          hintText: 'Buscar cliente por nombre, teléfono o código…',
          prefixIcon: const Icon(Icons.search_rounded),
          isDense: true,
          filled: true,
          fillColor: pal.tarjeta,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
        ),
        onChanged: (_) {
          _espera?.cancel();
          _espera = Timer(const Duration(milliseconds: 300), _buscar);
        },
      ),
      const SizedBox(height: 8),
      if (_errorBusq != null) Text(_errorBusq!, style: const TextStyle(fontSize: 13, color: pal.oscuro(_rojo))),
      for (final c in _resultadosBusq)
        ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          leading: const Icon(Icons.add_circle_outline_rounded, color: pal.oscuro(azulGhm)),
          title: Text(aTexto(c['text']), style: const TextStyle(fontSize: 14)),
          onTap: () {
            setState(() {
              _clientes.add({'id': aInt(c['id']), 'text': aTexto(c['text']), 'name': aTexto(c['name']), 'estado': 'pendiente'});
              _tocado = true;
            });
            _buscar();
          },
        ),
      if (_mas > 0) Text('y $_mas más: escribe para afinar.', style: TextStyle(fontSize: 12.5, color: pal.gris)),
      if (_resultadosBusq.isEmpty && _errorBusq == null) Text('Sin resultados.', style: TextStyle(fontSize: 12.5, color: pal.gris)),
      const SizedBox(height: 14),
      Row(
        children: [
          Text('Seleccionados ', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
          Pastilla('${_clientes.length}', fondo: const Color(0xFFE9EFF9), letra: _azul),
        ],
      ),
      const SizedBox(height: 6),
      if (_clientes.isEmpty) Text('Todavía no hay clientes en la ruta.', style: TextStyle(fontSize: 13, color: pal.gris)),
      for (var i = 0; i < _clientes.length; i++)
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
          child: Row(
            children: [
              SizedBox(width: 26, child: Text('${i + 1}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.gris))),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: aTexto(_clientes[i]['text'])),
                    if (aTexto(_clientes[i]['estado']).isNotEmpty && aTexto(_clientes[i]['estado']) != 'pendiente')
                      const TextSpan(text: '  · visitado', style: TextStyle(color: pal.oscuro(_verde), fontWeight: FontWeight.w700)),
                  ]),
                  style: TextStyle(fontSize: 13.5, color: pal.tinta),
                ),
              ),
              IconButton(
                tooltip: 'Subir',
                onPressed: i == 0
                    ? null
                    : () => setState(() {
                          final x = _clientes.removeAt(i);
                          _clientes.insert(i - 1, x);
                          _tocado = true;
                        }),
                icon: const Icon(Icons.arrow_upward_rounded, size: 20),
              ),
              IconButton(
                tooltip: 'Bajar',
                onPressed: i == _clientes.length - 1
                    ? null
                    : () => setState(() {
                          final x = _clientes.removeAt(i);
                          _clientes.insert(i + 1, x);
                          _tocado = true;
                        }),
                icon: const Icon(Icons.arrow_downward_rounded, size: 20),
              ),
              IconButton(
                tooltip: 'Quitar',
                onPressed: () {
                  setState(() {
                    _clientes.removeAt(i);
                    _tocado = true;
                  });
                  _buscar();
                },
                icon: const Icon(Icons.close_rounded, size: 20, color: pal.oscuro(_rojo)),
              ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _pasoConfirmar() {
    final g = (_modoGerente ? _asignables : _gerentes).where((x) => aInt(x['id']) == _gerenteId).firstOrNull;
    final v = _modoGerente ? g : _vendedoresDe(_gerenteId).where((x) => aInt(x['id']) == _vendedorId).firstOrNull;
    Widget fila(String k, String valor) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 96, child: Text(k, style: TextStyle(fontSize: 13, color: pal.gris))),
              Expanded(child: Text(valor, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.tinta))),
            ],
          ),
        );
    return [
      _titulo('✅ Confirmar', 'Revisa y guarda.${widget.id > 0 ? ' Los clientes ya visitados se conservan.' : ''}'),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
        child: Column(
          children: [
            fila('Ruta', _nombre.text.trim()),
            fila('Fecha', '${diaRelativo(_fecha, _ymd(DateTime.now()))} (${fechaRuta(_fecha)})'),
            fila(_modoGerente ? 'Gerente' : 'Vendedor', '${v == null ? '—' : aTexto(v['nombre'])}${!_modoGerente && g != null ? ' · equipo de ${aTexto(g['nombre'])}' : ''}'),
            fila('Intervalo', 'cada ${_intervalo.text.trim()} días'),
            if (_notas.text.trim().isNotEmpty) fila('Notas', _notas.text.trim()),
            fila('Clientes (${_clientes.length})', [for (var i = 0; i < _clientes.length; i++) '${i + 1}. ${aTexto(_clientes[i]['name'])}'].join('\n')),
          ],
        ),
      ),
      if (widget.id > 0)
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: OutlinedButton(
            onPressed: _borrar,
            style: OutlinedButton.styleFrom(foregroundColor: pal.oscuro(_rojo), side: BorderSide(color: pal.claro(Color(0xFFF5C2BE)))),
            child: const Text('🗑️ Eliminar esta ruta'),
          ),
        ),
    ];
  }
}
