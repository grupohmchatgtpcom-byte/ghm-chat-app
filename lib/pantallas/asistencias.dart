import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../api/ritmo.dart';
import '../config.dart';
import '../estado/asistencias_estado.dart';
import '../modelos/util.dart';
import '../ui/ficha_comun.dart';
import '../ui/tema.dart';
import 'asistencias_hojas.dart';
import 'asistencias_ranking.dart';
import 'visor_imagenes.dart';
import '../ui/apariencia.dart';

/// Abre «Asistencias» de RRHH. Con [persona] (y su [fecha]), como el enlace de la ficha de un aviso
/// (`/chat/mi-panel/asistencias?fecha=…&persona=…`): ese día, con su hoja abierta.
Future<void> abrirAsistencias(BuildContext context, Api api, {String fecha = '', int persona = 0, Map<String, dynamic>? inicio}) {
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AsistenciasPantalla(api: api, fecha: fecha, persona: persona, inicio: inicio)));
}

/// «Asistencias» (fase 7, 22 oct 2026): las dos pestañas de la web, «Por revisar» (lo que espera una decisión de
/// RRHH, de cualquier día) y «El día» (todos, con sus marcas y sus fotos), la hoja de cada persona y el ranking.
class AsistenciasPantalla extends StatefulWidget {
  const AsistenciasPantalla({super.key, required this.api, this.fecha = '', this.persona = 0, this.inicio});

  final Api api;
  final String fecha;
  final int persona;
  final Map<String, dynamic>? inicio;

  @override
  State<AsistenciasPantalla> createState() => _AsistenciasPantallaState();
}

class _AsistenciasPantallaState extends State<AsistenciasPantalla> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final AsistenciasEstado _e = AsistenciasEstado(widget.api, inicio: widget.inicio);
  late final TabController _tabs = TabController(length: 2, vsync: this);
  Timer? _sondeo;
  DateTime _ultima = DateTime.now();
  bool _primera = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _e.addListener(_alCambiar);
    _iniciar();
    // Cada 60 s (9 nov 2026; antes 30), mientras la pantalla está a la vista y la app en primer plano.
    _sondeo = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted && Ritmo.instancia.puedePedir && (ModalRoute.of(context)?.isCurrent ?? true)) _refrescar();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sondeo?.cancel();
    _e.removeListener(_alCambiar);
    _e.dispose();
    _tabs.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (estado == AppLifecycleState.resumed && DateTime.now().difference(_ultima) > const Duration(seconds: 5)) _refrescar();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  Future<void> _refrescar() async {
    _ultima = DateTime.now();
    await _e.cargar(silencioso: true);
  }

  Future<void> _iniciar() async {
    await _e.cargar(fecha: widget.fecha);
    if (!mounted || !_primera) return;
    _primera = false;
    // Qué pestaña abre: «El día» si se pidió una persona o un día; si no, «Por revisar» si hay algo.
    if (widget.persona > 0 || widget.fecha.isNotEmpty || _e.porRevisar == 0 || _e.soloLectura) _tabs.index = 1;
    if (widget.persona > 0) {
      final p = aListaDeMapas(_e.datos?['personas']).where((x) => aInt(x['colaborador_id']) == widget.persona).firstOrNull;
      if (p != null) await abrirPersona(context, _e, p);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _e.datos;
    final n = _e.porRevisar;
    final soloLectura = _e.soloLectura;
    final puedeAvisar = !soloLectura && aBool(_e.permisos['ausencias']) && d != null && !aBool(d['domingo']) && !aBool(aMapa(d['feriado'])['marcado']);
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.fondo,
        surfaceTintColor: Colors.white,
        foregroundColor: pal.tinta,
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Flexible(
                  child: Text('Asistencias', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                ),
                if (soloLectura) ...[
                  const SizedBox(width: 8),
                  const Pastilla(
                    'Solo lectura',
                    key: ValueKey('asist_chip_solo_lectura'),
                    fondo: Color(0xFFE9EFF9),
                    letra: Color(0xFF1D4ED8),
                  ),
                ],
              ],
            ),
            if (d != null)
              Text(
                '${aTexto(d['hoy']) == aTexto(d['fecha']) ? 'Hoy · ' : ''}${aTexto(d['dia_largo'])}${_e.horaAhora.isEmpty ? '' : ' · ${horaTxt(_e.horaAhora)}'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: pal.gris),
              ),
          ],
        ),
        actions: [
          IconButton(tooltip: 'Ranking', onPressed: d == null ? null : () => abrirRanking(context, _e), icon: const Icon(Icons.leaderboard_rounded)),
          IconButton(tooltip: 'Actualizar', onPressed: _e.cargando ? null : _e.actualizar, icon: const Icon(Icons.refresh_rounded)),
        ],
        bottom: TabBar(
          controller: _tabs,
          labelColor: pal.oscuro(azulGhm),
          indicatorColor: azulGhm,
          unselectedLabelColor: pal.gris,
          tabs: [
            Tab(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Por revisar'),
                  if (n > 0) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                      decoration: BoxDecoration(color: const Color(0xFF6B3FD4), borderRadius: BorderRadius.circular(10)),
                      child: Text(n > 99 ? '99+' : '$n', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white)),
                    ),
                  ],
                ],
              ),
            ),
            const Tab(text: 'El día'),
          ],
        ),
      ),
      body: d == null
          ? CargandoFicha(error: _e.error, alReintentar: _e.error == null ? null : () => _e.cargar(fecha: widget.fecha))
          : Column(
              children: [
                if (soloLectura)
                  _Banda(
                    texto: _e.soloLecturaAlcance == 'equipo' ? 'Mi equipo · vista de solo lectura.' : 'Vista de solo lectura.',
                    tono: 'azul',
                  ),
                if (_e.error != null) _Banda(texto: _e.error!, tono: 'ambar'),
                if (_e.cargando) const LinearProgressIndicator(minHeight: 2),
                Expanded(
                  child: TabBarView(
                    controller: _tabs,
                    children: [
                      _PorRevisar(e: _e),
                      _ElDia(e: _e),
                    ],
                  ),
                ),
              ],
            ),
      bottomNavigationBar: puedeAvisar
          ? SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
                child: FilledButton.icon(
                  onPressed: () async {
                    final r = await abrirRegistrarAviso(context, _e);
                    if (r != null && context.mounted) {
                      _mostrarRecibo(context, r);
                      _e.cargar(silencioso: true);
                    }
                  },
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 48), backgroundColor: azulGhm),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Registrar aviso', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            )
          : null,
    );
  }

  void _mostrarRecibo(BuildContext context, ResultadoGestion r) {
    final token = r.puedeDeshacer ? r.deshacer : null;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(r.mensaje),
        duration: Duration(seconds: token != null ? 8 : 5),
        action: token == null
            ? null
            : SnackBarAction(
                label: 'Deshacer',
                onPressed: () async {
                  final d = await _e.deshacer(token);
                  if (context.mounted) avisoCorto(context, d.ok ? 'Deshecho.' : d.mensaje, mal: !d.ok);
                  _e.cargar(silencioso: true);
                },
              ),
      ));
  }
}

class _Banda extends StatelessWidget {
  const _Banda({required this.texto, this.tono = 'gris'});

  final String texto;
  final String tono;

  @override
  Widget build(BuildContext context) {
    final (fondo, letra) = tonoSello(tono);
    return Container(
      width: double.infinity,
      color: pal.claro(fondo),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Text(texto, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.oscuro(letra))),
    );
  }
}

// ── «Por revisar» ──

const _gruposCola = ['llegadas', 'no_vienen', 'faltaron', 'sin_salida'];

class _PorRevisar extends StatefulWidget {
  const _PorRevisar({required this.e});

  final AsistenciasEstado e;

  @override
  State<_PorRevisar> createState() => _PorRevisarState();
}

class _PorRevisarState extends State<_PorRevisar> with AutomaticKeepAliveClientMixin {
  final _abiertos = <String>{};

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = widget.e;
    final cola = e.cola;
    final grupos = aMapa(cola['grupos']);
    final titulos = aMapa(cola['titulos']);
    final secciones = <Widget>[];
    for (final g in _gruposCola) {
      final items = aListaDeMapas(grupos[g]);
      final keys = {for (final x in items) aTexto(x['key'])};
      // Lo que se resolvió y ya no está en la cola: su recibo se queda donde estaba un rato.
      final idos = e.recibos.entries.where((r) => r.value.grupo == g && !keys.contains(r.key)).toList();
      if (items.isEmpty && idos.isEmpty) continue;
      final abierto = _abiertos.contains(g);
      final visibles = abierto ? items : items.take(5).toList();
      secciones.add(_TituloGrupo(
        texto: aTexto(titulos[g]).isEmpty ? g : aTexto(titulos[g]),
        n: items.length,
        nota: g == 'faltaron' && items.isNotEmpty ? aTexto(cola['faltaron_desde']) : '',
      ));
      for (final r in idos) {
        secciones.add(_Recibo(e: e, clave: r.key, r: r.value));
      }
      for (final it in visibles) {
        secciones.add(_Tarjeta(key: ValueKey(aTexto(it['key'])), e: e, item: it));
      }
      if (items.length > 5) {
        secciones.add(Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => setState(() => abierto ? _abiertos.remove(g) : _abiertos.add(g)),
            child: Text(abierto ? 'Ver menos' : 'Ver las ${items.length}'),
          ),
        ));
      }
    }
    final camino = aListaDeMapas(grupos['en_camino']);
    return RefreshIndicator(
      onRefresh: e.actualizar,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
        children: [
          if (secciones.isEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(16, 50, 16, 24),
              child: Column(
                children: [
                  Icon(Icons.task_alt_rounded, size: 48, color: pal.oscuro(Color(0xFF13753C))),
                  SizedBox(height: 10),
                  Text('Nada por revisar.', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
                  SizedBox(height: 6),
                  Text(
                    e.soloLectura
                        ? 'Consulta en «El día» o en «Ranking» las marcas y fotos de asistencia.'
                        : 'Aquí salen las llegadas tarde con aviso, las entradas después de las 9:00 y, de días anteriores, las faltas y las salidas que no se marcaron.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13.5, color: pal.gris, height: 1.4),
                  ),
                ],
              ),
            ),
          ...secciones,
          if (camino.isNotEmpty) ...[
            Padding(
              padding: EdgeInsets.fromLTRB(4, 22, 4, 8),
              child: Row(
                children: [
                  Expanded(child: Divider(color: pal.borde)),
                  Padding(padding: EdgeInsets.symmetric(horizontal: 10), child: Text('No piden nada todavía', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.gris))),
                  Expanded(child: Divider(color: pal.borde)),
                ],
              ),
            ),
            _TituloGrupo(texto: aTexto(titulos['en_camino']).isEmpty ? 'En camino' : aTexto(titulos['en_camino']), n: camino.length),
            for (final it in camino) _Tarjeta(key: ValueKey(aTexto(it['key'])), e: e, item: it),
          ],
        ],
      ),
    );
  }
}

class _TituloGrupo extends StatelessWidget {
  const _TituloGrupo({required this.texto, required this.n, this.nota = ''});

  final String texto;
  final int n;
  final String nota;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Text.rich(TextSpan(
        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta),
        children: [
          TextSpan(text: texto),
          if (n > 0) TextSpan(text: ' · $n', style: TextStyle(color: pal.gris)),
          if (nota.isNotEmpty) TextSpan(text: '  $nota', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: pal.gris)),
        ],
      )),
    );
  }
}

/// Una tarjeta de la cola. Lo que se decide de un toque se resuelve aquí mismo y la tarjeta se vuelve su recibo.
class _Tarjeta extends StatefulWidget {
  const _Tarjeta({super.key, required this.e, required this.item});

  final AsistenciasEstado e;
  final Map<String, dynamic> item;

  @override
  State<_Tarjeta> createState() => _TarjetaState();
}

class _TarjetaState extends State<_Tarjeta> {
  String? _enCurso;
  String? _error;
  String? _ultima;

  String get _key => aTexto(widget.item['key']);
  Map<String, dynamic> get _p => aMapa(widget.item['persona']);

  Future<void> _hacer(String accion) async {
    if (_enCurso != null) return;
    final e = widget.e;
    final conHoja = accionesConHoja.contains(accion);
    setState(() {
      _enCurso = conHoja || accion == 'llamar' ? null : accion;
      _error = null;
      _ultima = accion;
    });
    final inicio = DateTime.now();
    final r = await ejecutarAccion(context, e, accion, _p, item: widget.item, key: _key);
    // Como la web: el resultado se sostiene un momento, para que un segundo toque no caiga en «Deshacer».
    final espera = const Duration(milliseconds: 450) - DateTime.now().difference(inicio);
    if (!conHoja && espera > Duration.zero) await Future<void>.delayed(espera);
    if (!mounted) return;
    setState(() => _enCurso = null);
    if (r == null) return;
    if (r.ok || r.conflicto) {
      e.anotarRecibo(_key, aTexto(widget.item['grupo']), r);
      e.cargar(silencioso: true);
    } else {
      setState(() => _error = r.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.e;
    final recibo = e.recibos[_key];
    if (recibo != null) return _Recibo(e: e, clave: _key, r: recibo);
    final it = widget.item;
    final p = _p;
    final sello = aMapa(it['sello']);
    final cita = aTexto(it['cita']);
    final corte = cita.indexOf(' · «');
    final intentos = intentosDe(e, p, item: it, key: _key);
    final botones = aListaDeMapas(it['botones']).where((b) => !e.soloLectura || aTexto(b['accion']) == 'llamar').toList();
    final secundarios = botones.where((b) => b['principal'] != true).toList();
    final principales = botones.where((b) => b['principal'] == true).toList();
    final esquina = aTexto(it['esquina']);
    final esHora = RegExp(r'\d').hasMatch(esquina) && (esquina.contains(':') || esquina.startsWith('≈'));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => abrirPersona(context, e, p, item: it),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FotoColaborador(
                      e: e,
                      foto: aTexto(it['foto']).isNotEmpty ? aTexto(it['foto']) : aTexto(p['foto']),
                      iniciales: aTexto(it['iniciales']).isNotEmpty ? aTexto(it['iniciales']) : aTexto(p['iniciales']),
                      radio: 17,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(aTexto(it['nombre']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                    ),
                    const SizedBox(width: 8),
                    Text(esquina, style: TextStyle(fontSize: 13, fontWeight: esHora ? FontWeight.w800 : FontWeight.w500, color: esHora ? pal.tinta : pal.gris)),
                  ],
                ),
                if (aTexto(it['sub']).isNotEmpty)
                  Text(aTexto(it['sub']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                const SizedBox(height: 8),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (sello.isNotEmpty) selloAsistencia(sello),
                    Text(aTexto(it['hecho']), style: TextStyle(fontSize: 13.5, color: pal.tinta2)),
                  ],
                ),
                if (cita.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.borde)),
                    child: Text.rich(
                      TextSpan(
                        style: TextStyle(fontSize: 13.5, color: pal.tinta2),
                        children: corte > 0
                            ? [TextSpan(text: cita.substring(0, corte), style: const TextStyle(fontWeight: FontWeight.w700)), TextSpan(text: cita.substring(corte))]
                            : [TextSpan(text: cita)],
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (aTexto(it['cita_origen']).isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 4), child: Text(aTexto(it['cita_origen']), style: TextStyle(fontSize: 12, color: pal.gris))),
                if (intentos.lista.isNotEmpty && it['intentos'] is List) ...[
                  const SizedBox(height: 8),
                  TiraDeIntentos(
                    e: e,
                    it: intentos,
                    nombre: aTexto(it['nombre']),
                    alElegir: e.soloLectura ? null : (id) => setState(() => e.elegidas[_key] = id),
                  ),
                ],
                if (aTexto(it['nota']).isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 6), child: Text(aTexto(it['nota']), style: TextStyle(fontSize: 12.5, fontStyle: FontStyle.italic, color: pal.gris))),
                if (botones.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (final b in secundarios) ...[
                        Expanded(child: _botonDe(b, false, intentos)),
                        const SizedBox(width: 8),
                      ],
                      for (final b in principales) Expanded(flex: 2, child: _botonDe(b, true, intentos)),
                    ],
                  ),
                ],
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        Expanded(child: Text(_error!, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.oscuro(Color(0xFFB42318))))),
                        if (_ultima != null) TextButton(onPressed: () => _hacer(_ultima!), child: const Text('Reintentar')),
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

  Widget _botonDe(Map<String, dynamic> b, bool principal, IntentosDeMarca intentos) {
    final accion = aTexto(b['accion']);
    final texto = _enCurso == accion ? (enCursoAccion[accion] ?? 'Guardando…') : textoBotonIntentos(accion, aTexto(b['texto']), intentos);
    final alTocar = _enCurso == null ? () => _hacer(accion) : null;
    if (accion == 'llamar') {
      return OutlinedButton.icon(
        onPressed: alTocar,
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44), foregroundColor: pal.oscuro(azulGhm), side: BorderSide(color: pal.borde, width: 1.5)),
        icon: const Icon(Icons.call_rounded, size: 18),
        label: Text(texto),
      );
    }
    return principal
        ? FilledButton(
            onPressed: alTocar,
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44), backgroundColor: const Color(0xFF0F766E)),
            child: Text(texto, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontWeight: FontWeight.w700)),
          )
        : OutlinedButton(
            onPressed: alTocar,
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44), foregroundColor: pal.tinta2, side: BorderSide(color: pal.borde, width: 1.5)),
            child: Text(texto, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontWeight: FontWeight.w700)),
          );
  }
}

/// El recibo en el sitio de la tarjeta: «✓ Aprobada la llegada de X · Deshacer» (o neutro, si ya lo había resuelto
/// otra persona).
class _Recibo extends StatefulWidget {
  const _Recibo({required this.e, required this.clave, required this.r});

  final AsistenciasEstado e;
  final String clave;
  final ReciboAsistencia r;

  @override
  State<_Recibo> createState() => _ReciboState();
}

class _ReciboState extends State<_Recibo> {
  Timer? _fin;
  bool _deshaciendo = false;

  @override
  void initState() {
    super.initState();
    final hasta = widget.r.hasta;
    if (widget.r.puedeDeshacer && hasta != null) {
      // Al vencer, el «Deshacer» se va solo.
      _fin = Timer(hasta.difference(DateTime.now()), () {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _fin?.cancel();
    super.dispose();
  }

  Future<void> _deshacer() async {
    final token = widget.r.token;
    if (token == null) return;
    setState(() => _deshaciendo = true);
    final r = await widget.e.deshacer(token);
    if (!mounted) return;
    setState(() => _deshaciendo = false);
    if (r.ok) {
      widget.e.recibos.remove(widget.clave);
      avisoCorto(context, 'Deshecho.');
    } else {
      widget.r.token = null;
      avisoCorto(context, r.mensaje, mal: true);
    }
    widget.e.cargar(silencioso: true);
  }

  @override
  Widget build(BuildContext context) {
    final bien = widget.r.bien;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: bien ? pal.claro(Color(0xFFE7F6ED)) : pal.claro(Color(0xFFEEF1F5)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(bien ? Icons.check_circle_rounded : Icons.info_outline_rounded, color: bien ? pal.oscuro(Color(0xFF13753C)) : pal.gris),
          const SizedBox(width: 10),
          Expanded(
            child: Text(widget.r.mensaje, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: bien ? pal.oscuro(Color(0xFF13753C)) : pal.tinta2)),
          ),
          if (widget.r.puedeDeshacer) TextButton(onPressed: _deshaciendo ? null : _deshacer, child: Text(_deshaciendo ? 'Deshaciendo…' : 'Deshacer')),
        ],
      ),
    );
  }
}

// ── «El día» ──

/// El PDF de «El día» de una fecha (`AsistenciasChatController::pdf`, 30 oct 2026): quien marcó con la foto de su
/// entrada y de su salida, nombre, cargo y horas, y quien no marcó.
String urlPdfAsistencias(String fecha) => '$apiBase/mi-panel/asistencias/pdf?fecha=${Uri.encodeQueryComponent(fecha)}';

class _ElDia extends StatefulWidget {
  const _ElDia({required this.e});

  final AsistenciasEstado e;

  @override
  State<_ElDia> createState() => _ElDiaState();
}

class _ElDiaState extends State<_ElDia> with AutomaticKeepAliveClientMixin {
  final _buscar = TextEditingController();
  String _chip = 'todos';
  bool _bajandoPdf = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _buscar.dispose();
    super.dispose();
  }

  void _irA(String fecha) => widget.e.cargar(fecha: fecha);

  /// El PDF del día que se mira, con el token: se envía por WhatsApp o se descarga (20 nov 2026, como la web).
  Future<void> _pdf(String fecha) async {
    if (_bajandoPdf || fecha.isEmpty) return;
    setState(() => _bajandoPdf = true);
    await enviarODescargarPdf(
      context,
      widget.e.api,
      url: urlPdfAsistencias(fecha),
      archivo: 'Asistencia-$fecha.pdf',
      titulo: 'PDF del día',
      texto: textoPdfDelDia(fecha),
    );
    if (mounted) setState(() => _bajandoPdf = false);
  }

  String _mover(String ymd, int dias) {
    final d = DateTime.tryParse(ymd);
    if (d == null) return ymd;
    return ymdDe(DateTime.utc(d.year, d.month, d.day).add(Duration(days: dias)));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = widget.e;
    final d = e.datos ?? const <String, dynamic>{};
    final fecha = aTexto(d['fecha']);
    final hoy = aTexto(d['hoy']);
    final esHoy = fecha == hoy;
    final q = textoBusqueda(_buscar.text);
    final personas = aListaDeMapas(d['personas']).where((p) {
      final chips = (p['chips'] is List ? p['chips'] as List : const []).map(aTexto);
      if (_chip != 'todos' && !chips.contains(_chip)) return false;
      return q.isEmpty || q.every((t) => aTexto(p['busqueda']).contains(t));
    }).toList();
    final grupos = aMapa(d['grupos']);
    final chips = aListaDeMapas(d['chips']);
    final feriado = aMapa(d['feriado']);
    final pie = aMapa(d['pie']);
    final etiquetaDia = esHoy ? 'Hoy · ${aTexto(d['dia_corto'])}' : (fecha == _mover(hoy, -1) ? 'Ayer · ${aTexto(d['dia_corto'])}' : aTexto(d['dia_corto']));
    return RefreshIndicator(
      onRefresh: e.actualizar,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
        children: [
          Row(
            children: [
              IconButton(onPressed: () => _irA(_mover(fecha, -1)), icon: const Icon(Icons.chevron_left_rounded)),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () async {
                    final h = DateTime.tryParse(hoy) ?? DateTime.now();
                    final actual = DateTime.tryParse(fecha) ?? h;
                    final elegido = await showDatePicker(context: context, firstDate: h.subtract(const Duration(days: 400)), lastDate: h, initialDate: actual.isAfter(h) ? h : actual);
                    if (elegido != null) _irA(ymdDe(elegido));
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.calendar_today_rounded, size: 16, color: pal.oscuro(azulGhm)),
                        const SizedBox(width: 8),
                        Text(etiquetaDia, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
                      ],
                    ),
                  ),
                ),
              ),
              IconButton(onPressed: esHoy ? null : () => _irA(_mover(fecha, 1)), icon: const Icon(Icons.chevron_right_rounded)),
            ],
          ),
          if (!esHoy) Center(child: TextButton(onPressed: () => _irA(''), child: const Text('Volver a hoy'))),
          if (aBool(d['domingo'])) const _Aviso(texto: 'Domingo: no hay jornada. Si alguien marcó, sale aquí.'),
          if (aBool(feriado['marcado'])) const _Aviso(texto: 'Día feriado: todos cuentan como trabajado.'),
          if (aBool(feriado['calendario']) && !aBool(feriado['marcado']))
            const _Aviso(
              texto: 'Feriado del calendario: nadie sale como falta este día. No está marcado como feriado en asistencia: eso se hace en el escritorio (Asistencia › Feriado).',
              tono: 'azul',
            ),
          // El resumen y, a su lado, el PDF del día que se mira (30 oct 2026).
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 0, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(aTexto(aMapa(d['resumen'])['texto']), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tinta2)),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _bajandoPdf || fecha.isEmpty ? null : () => _pdf(fecha),
                  icon: _bajandoPdf
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  label: Text(_bajandoPdf ? 'Preparando…' : 'PDF del día'),
                ),
              ],
            ),
          ),
          TextField(
            controller: _buscar,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Buscar por nombre o cédula',
              prefixIcon: const Icon(Icons.search_rounded),
              isDense: true,
              filled: true,
              fillColor: pal.tarjeta,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final c in chips)
                  if (aTexto(c['clave']) == '|')
                    Container(width: 1, margin: const EdgeInsets.fromLTRB(2, 9, 8, 9), color: pal.borde)
                  else
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text('${aTexto(c['texto'])} ${aInt(c['n'])}'),
                        selected: _chip == aTexto(c['clave']),
                        onSelected: (_) => setState(() => _chip = aTexto(c['clave'])),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
              ],
            ),
          ),
          if (personas.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 40, 16, 24),
              child: Column(
                children: [
                  Text(
                    q.isNotEmpty
                        ? 'Nadie coincide con «${_buscar.text.trim()}».'
                        : (_chip != 'todos' ? 'Nadie con ese filtro ${esHoy ? 'hoy' : 'ese día'}.' : 'Nadie marca asistencia ${esHoy ? 'hoy' : 'ese día'}.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14.5, color: pal.gris),
                  ),
                  if (q.isNotEmpty) TextButton(onPressed: () => setState(_buscar.clear), child: const Text('Borrar búsqueda')),
                  if (q.isEmpty && _chip != 'todos') TextButton(onPressed: () => setState(() => _chip = 'todos'), child: const Text('Ver a todos')),
                ],
              ),
            ),
          for (final g in grupos.entries) ..._seccion(e, g.key, aTexto(g.value), personas.where((p) => aTexto(p['grupo']) == g.key).toList(), esHoy),
          if (aTexto(pie['texto_automaticos']).isNotEmpty || ((aBool(e.permisos['ausencias']) || e.soloLectura) && aTexto(pie['texto_avisar']).isNotEmpty))
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
              child: Text(
                [aTexto(pie['texto_automaticos']), if (aBool(e.permisos['ausencias']) || e.soloLectura) aTexto(pie['texto_avisar'])].where((x) => x.isNotEmpty).join(' '),
                style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.4),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _seccion(AsistenciasEstado e, String clave, String titulo, List<Map<String, dynamic>> lista, bool esHoy) {
    if (lista.isEmpty) return const [];
    final tarde = !e.soloLectura && esHoy && clave == 'sin_marcar' && e.minutosAhora >= 540;
    return [
      _TituloGrupo(texto: titulo, n: lista.length, nota: tarde ? '· su entrada ya necesita autorización' : ''),
      Container(
        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (var i = 0; i < lista.length; i++) ...[
              if (i > 0) Divider(height: 1, color: pal.borde, indent: 66),
              _FilaDia(e: e, p: lista[i]),
            ],
          ],
        ),
      ),
    ];
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({required this.texto, this.tono = 'gris'});

  final String texto;
  final String tono;

  @override
  Widget build(BuildContext context) {
    final (fondo, letra) = tonoSello(tono);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(12)),
      child: Text(texto, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.oscuro(letra), height: 1.35)),
    );
  }
}

class _FilaDia extends StatelessWidget {
  const _FilaDia({required this.e, required this.p});

  final AsistenciasEstado e;
  final Map<String, dynamic> p;

  @override
  Widget build(BuildContext context) {
    final sellos = aListaDeMapas(p['sellos']);
    final fotoFila = aTexto(p['foto_fila']);
    final foto = fotoFila.isNotEmpty ? fotoFila : aTexto(p['foto']);
    final comoAyer = aMapa(p['como_ayer']);
    final acciones = (p['acciones'] is List ? p['acciones'] as List : const []).map(aTexto).toList();
    final ofrecerComoAyer = !e.soloLectura && comoAyer.isNotEmpty && aTexto(p['entrada']).isEmpty && acciones.contains('poner_entrada') && aTexto(comoAyer['tipo']) == 'entrada';
    return InkWell(
      onTap: () => abrirPersona(context, e, p),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: fotoFila.isEmpty
                  ? null
                  : () {
                      final conFoto = aListaDeMapas(p['marcas']).where((m) => aTexto(m['foto']).isNotEmpty).toList();
                      verImagenes(context, [for (final m in conFoto) fotoAsistencia(e, aTexto(m['foto']))], titulo: '${aTexto(p['nombre'])} · ${aTexto(conFoto.firstOrNull?['etiqueta'])}');
                    },
              child: ClipOval(
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: foto.isEmpty
                      ? Container(
                          color: pal.claro(Color(0xFFE9EFF9)),
                          alignment: Alignment.center,
                          child: Text(aTexto(p['iniciales']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.oscuro(azulGhm))),
                        )
                      : Image(
                          image: fotoAsistencia(e, foto),
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            color: pal.claro(Color(0xFFE9EFF9)),
                            alignment: Alignment.center,
                            child: Text(aTexto(p['iniciales']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.oscuro(azulGhm))),
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(aTexto(p['nombre']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                  Text([aTexto(p['cargo']), aTexto(p['empresa'])].where((x) => x.isNotEmpty).join(' · '),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: pal.gris)),
                  if (aTexto(p['pausa']).isNotEmpty) Text(aTexto(p['pausa']), style: TextStyle(fontSize: 12, color: pal.tinta2)),
                  if (sellos.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Wrap(spacing: 4, runSpacing: 4, children: [for (final s in sellos) selloAsistencia(s)]),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (ofrecerComoAyer)
              OutlinedButton(
                onPressed: () async {
                  final r = await ejecutarAccion(context, e, 'poner_entrada', p, desdeHoja: true);
                  if (r != null && context.mounted) {
                    avisoCorto(context, r.mensaje, mal: !r.ok);
                    e.cargar(silencioso: true);
                  }
                },
                style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: pal.oscuro(azulGhm)),
                child: Text('Como ayer · ${aTexto(comoAyer['hora_txt'])}', style: const TextStyle(fontSize: 12)),
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _Hora(texto: aTexto(p['entrada_txt']), manual: p['entrada_manual'] == true),
                  _Hora(texto: aTexto(p['salida_dia_txt']), manual: p['salida_dia_manual'] == true),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Hora extends StatelessWidget {
  const _Hora({required this.texto, required this.manual});

  final String texto;
  final bool manual;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (manual)
          Container(
            margin: const EdgeInsets.only(right: 4),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(color: pal.claro(Color(0xFFFFF4E2)), borderRadius: BorderRadius.circular(4)),
            child: Text('a mano', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: pal.oscuro(Color(0xFF93540A)))),
          ),
        Text(texto.isEmpty ? '—' : texto, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: texto == '—' || texto.isEmpty ? pal.gris2 : pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
      ],
    );
  }
}
