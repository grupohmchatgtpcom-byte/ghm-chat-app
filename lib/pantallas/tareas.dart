import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../estado/tareas_estado.dart';
import '../modelos/tareas.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart' show avisoCorto;
import '../ui/tareas_comun.dart';
import 'tareas_hojas.dart';

// «Tareas» de Mi panel (app 0.9.38, 13 nov 2026, Marcos: «asignarle tareas a colaboradores, cuánto tiempo tiene para marcar
// que la hizo, y al colaborador le salen las que le asignaron y el tiempo que tiene»). Es la página del teléfono de la web
// (`chat/tareas.blade.php`) en nativo, con su orden y sus textos:
//  - «Mis tareas»: arriba, en grande, la que vence antes con su cuenta regresiva y la barra del tiempo que se gasta; debajo,
//    el resto por urgencia (vencidas, por vencer, a tiempo) y lo hecho plegado al final.
//  - «Mi equipo» (si coordina, si asignó algo o si crea equipos): las prórrogas por responder, la gente con tareas (cada una
//    abre su vista) y «Agregar»; con los equipos de Planificación para quien los gestiona.
// Todo lo que se hace con una tarea pasa en la hoja de abajo (`tareas_hojas.dart`). La cuenta corre sola cada 30 s, con la
// hora del servidor.

/// Abre la página de Tareas.
class TareasPantalla extends StatefulWidget {
  const TareasPantalla({super.key, required this.api, this.estado});

  final Api api;

  /// Solo para las pruebas: el estado ya armado (con su reloj).
  final TareasEstado? estado;

  @override
  State<TareasPantalla> createState() => _TareasPantallaState();
}

class _TareasPantallaState extends State<TareasPantalla> with WidgetsBindingObserver {
  late final TareasEstado _e = widget.estado ?? TareasEstado(widget.api);
  Timer? _reloj;
  bool _enPrimerPlano = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _e.alAvisar = (t) {
      if (mounted) avisoCorto(context, t, mal: true);
    };
    _e.addListener(_alCambiar);
    // La cuenta corre: cada 30 s se rehacen los tiempos (las listas son cortas). Con la app de fondo, no.
    _reloj = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_enPrimerPlano && _e.datos != null) _e.latir();
    });
    if (_e.datos == null) _e.cargar();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reloj?.cancel();
    _e.removeListener(_alCambiar);
    _e.alAvisar = null;
    if (widget.estado == null) _e.dispose();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  /// Al volver a la app: la cuenta se rehace ya y, si pasó más de un minuto, se pide otra vez sin vaciar nada.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    _enPrimerPlano = s == AppLifecycleState.resumed;
    if (!_enPrimerPlano || !mounted || _e.datos == null) return;
    _e.latir();
    if (_e.cargaVieja()) _e.cargar(silencio: true);
  }

  @override
  Widget build(BuildContext context) {
    final d = _e.datos;
    final equipo = d?.veEquipo ?? false;
    final ancho = MediaQuery.sizeOf(context).width;
    final lado = math.max(16.0, (ancho - 640) / 2 + 16);
    return Scaffold(
      backgroundColor: tSuelo,
      appBar: AppBar(
        title: const Text('Tareas'),
        backgroundColor: tSuelo,
        surfaceTintColor: Colors.transparent,
        bottom: equipo
            ? PreferredSize(
                preferredSize: const Size.fromHeight(58),
                child: Padding(padding: EdgeInsets.fromLTRB(lado, 2, lado, 10), child: _Segmento(e: _e)),
              )
            : (_e.cargando && d != null ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null),
      ),
      floatingActionButton: d != null && _e.vista == 'equipo' && d.puedeAsignar
          ? FloatingActionButton.extended(
              key: const ValueKey('t_asignar'),
              onPressed: () => abrirAsignar(context, _e),
              backgroundColor: tBoton,
              foregroundColor: tSobreBoton,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Asignar tarea', style: TextStyle(fontWeight: FontWeight.w800)),
            )
          : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      body: RefreshIndicator(
        onRefresh: () => _e.cargar(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(lado, 6, lado, 110 + MediaQuery.paddingOf(context).bottom),
          children: d == null
              ? [if (_e.error != null) _ErrorTareas(texto: _e.error!, alReintentar: _e.cargar) else const _Esqueleto()]
              : (_e.vista == 'equipo' && equipo ? _vistaEquipo(context, d) : _vistaMias(context, d)),
        ),
      ),
    );
  }

  // ── Mis tareas ──

  List<Widget> _vistaMias(BuildContext context, DatosTareas d) {
    final ahora = _e.ahora;
    final g = gruposDeMias(d.mias, ahora);
    void ver(TareaAsignada t) => abrirTarea(context, _e, t.id);
    final p = g.proxima;
    return [
      if (p == null)
        const VacioTareas(titulo: 'Todo al día', texto: 'Cuando te asignen una tarea, aparece aquí con el tiempo que tienes para hacerla.')
      else
        _TarjetaProxima(t: p, ahora: ahora, alMarcar: () => abrirTarea(context, _e, p.id, modo: ModoHojaTarea.hecha), alVer: () => ver(p)),
      GrupoTareas(titulo: 'Vencidas', urgencia: urgVencida, tareas: g.vencidas, ahora: ahora, como: ComoFila.mia, alTocar: ver),
      GrupoTareas(titulo: 'Por vencer', urgencia: urgPorVencer, tareas: g.porVencer, ahora: ahora, como: ComoFila.mia, alTocar: ver),
      GrupoTareas(titulo: 'A tiempo', urgencia: urgATiempo, tareas: g.aTiempo, ahora: ahora, como: ComoFila.mia, alTocar: ver),
      HechasPlegadas(tareas: g.cerradas, ahora: ahora, como: ComoFila.mia, alTocar: ver),
    ];
  }

  // ── Mi equipo ──

  List<Widget> _vistaEquipo(BuildContext context, DatosTareas d) {
    final ahora = _e.ahora;
    final sel = d.equipoDe(_e.coord);
    final filas = filasDelEquipo(d, _e.coord, ahora);
    final resto = restoDelEquipo(d, _e.coord);
    final prorr = prorrogasDelEquipo(d, _e.coord);
    return [
      if (d.gestionaEquipos) _BarraEquipos(e: _e, d: d),
      if (sel != null) _EquipoElegido(e: _e, d: d, equipo: sel),
      if (prorr.isNotEmpty) ProrrogasPorResponder(e: _e, tareas: prorr),
      if (filas.isEmpty)
        VacioTareas(
          azul: true,
          icono: Icons.groups_rounded,
          titulo: sel != null ? 'Su equipo no tiene tareas' : 'Aún no asignas tareas',
          texto: d.puedeAsignar
              ? 'Toca «Agregar» y elige a quién asignarle la primera: le llega al chat y la sigues aquí.'
              : (d.gestionaEquipos ? 'Crea un equipo y elige a su coordinador.' : 'No coordinas a nadie todavía.'),
        ),
      TituloGrupo(titulo: sel != null || d.esAdmin ? 'Con tareas' : 'Tu equipo', cuantas: filas.length),
      CajaLista(
        sangria: 68,
        filas: [
          for (final f in filas)
            FilaPersonaTarea(
              llave: ValueKey('t_persona_${f.persona.id}'),
              p: f.persona,
              debajoRico: resumenRico(f.resumen),
              derecha: Row(mainAxisSize: MainAxisSize.min, children: [NumeroPersona(f.resumen), const SizedBox(width: 4), Icon(Icons.chevron_right_rounded, color: tFlecha)]),
              alTocar: () => abrirPersona(context, _e, f.persona.id),
            ),
          _FilaAgregar(texto: textoDeAgregar(d, _e.coord, resto.length), alTocar: () => abrirAgregar(context, _e)),
        ],
      ),
    ];
  }
}

/// «Mis tareas» / «Mi equipo», con sus números: lo mío por hacer (rojo si algo venció) y, del equipo, las prórrogas o lo
/// pendiente (rojo si hay prórrogas o algo vencido).
class _Segmento extends StatelessWidget {
  const _Segmento({required this.e});

  final TareasEstado e;

  @override
  Widget build(BuildContext context) {
    final d = e.datos!;
    final ahora = e.ahora;
    final misPend = [for (final t in d.mias) if (t.pendiente) t];
    final eqPend = [for (final t in d.delEquipo) if (t.pendiente) t];
    final nMias = misPend.length;
    final rojoMias = misPend.any((t) => urgenciaDe(t, ahora) == urgVencida);
    final nEquipo = d.prorrogas.isNotEmpty ? d.prorrogas.length : eqPend.length;
    final rojoEquipo = d.prorrogas.isNotEmpty || eqPend.any((t) => urgenciaDe(t, ahora) == urgVencida);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: tLinea, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Expanded(child: _BotonSegmento(llave: const ValueKey('t_seg_mias'), texto: 'Mis tareas', n: nMias, rojo: rojoMias, elegido: e.vista == 'mias', alTocar: () => e.verVista('mias'))),
          const SizedBox(width: 2),
          Expanded(
            child: _BotonSegmento(llave: const ValueKey('t_seg_equipo'), texto: 'Mi equipo', n: nEquipo, rojo: rojoEquipo, elegido: e.vista == 'equipo', alTocar: () => e.verVista('equipo')),
          ),
        ],
      ),
    );
  }
}

class _BotonSegmento extends StatelessWidget {
  const _BotonSegmento({required this.llave, required this.texto, required this.n, required this.rojo, required this.elegido, required this.alTocar});

  final Key llave;
  final String texto;
  final int n;
  final bool rojo;
  final bool elegido;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final (fondoN, letraN) = rojo
        ? (pal.nocturno ? tRojo : const Color(0xFFB91C1C), pal.nocturno ? pal.fondo : Colors.white)
        : (elegido ? (tBoton, tSobreBoton) : (tLinea2, tTinta));
    return Semantics(
      selected: elegido,
      button: true,
      label: n > 0 ? '$texto, $n' : texto,
      excludeSemantics: true,
      child: Material(
        color: elegido ? tPapel : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        elevation: elegido && !pal.nocturno ? 0.6 : 0,
        shadowColor: const Color(0x330F172A),
        child: InkWell(
          key: llave,
          borderRadius: BorderRadius.circular(12),
          onTap: alTocar,
          child: SizedBox(
            height: 42,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: elegido ? tTinta : tGris)),
                ),
                if (n > 0) ...[
                  const SizedBox(width: 7),
                  Container(
                    constraints: const BoxConstraints(minWidth: 22),
                    height: 22,
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: fondoN, borderRadius: BorderRadius.circular(999)),
                    child: Text('$n', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: letraN, fontFeatures: tTabular)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// La próxima que vence, en grande: su estado, de quién, el título, la cuenta, la barra y los dos botones.
class _TarjetaProxima extends StatelessWidget {
  const _TarjetaProxima({required this.t, required this.ahora, required this.alMarcar, required this.alVer});

  final TareaAsignada t;
  final DateTime ahora;
  final VoidCallback alMarcar;
  final VoidCallback alVer;

  @override
  Widget build(BuildContext context) {
    final u = urgenciaDe(t, ahora);
    final tono = tonoDeUrgencia(u);
    return Container(
      key: const ValueKey('t_proxima'),
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: tSombra,
        border: tBordeDeNoche,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [tono.velo, Color.lerp(tono.velo, tPapel, 0.7)!, tPapel],
          stops: const [0, 0.32, 0.62],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              PastillaUrgencia(u),
              const SizedBox(width: 10),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    CaraTarea(t.de, lado: 24),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text('De ${t.de.primerNombre}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: tGris)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Semantics(
            header: true,
            child: Text(t.titulo, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.3, height: 1.25, color: tTinta)),
          ),
          const SizedBox(height: 14),
          RelojTarea(t: t, ahora: ahora),
          if (t.prorroga != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: tAmbarVelo, borderRadius: BorderRadius.circular(14)),
              child: Row(
                children: [
                  Icon(Icons.hourglass_top_rounded, size: 18, color: tAmbarTexto),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Pediste más tiempo hasta ${t.prorroga!.vencePedidoTexto}. Esperando respuesta.',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.35, color: tAmbarTexto),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                flex: 14,
                child: BotonTarea(key: ValueKey('t_marcar_${t.id}'), texto: 'Marcar hecha', icono: Icons.check_rounded, alTocar: t.puede.hecha ? alMarcar : null),
              ),
              const SizedBox(width: 10),
              Expanded(flex: 10, child: BotonTarea(key: ValueKey('t_detalle_${t.id}'), texto: 'Ver detalle', estilo: EstiloBoton.claro, alTocar: alVer)),
            ],
          ),
        ],
      ),
    );
  }
}

/// «Piden más tiempo»: cada tarea con su prórroga, «Dar el tiempo» o «No» (que pide la respuesta).
class ProrrogasPorResponder extends StatefulWidget {
  const ProrrogasPorResponder({super.key, required this.e, required this.tareas});

  final TareasEstado e;
  final List<TareaAsignada> tareas;

  @override
  State<ProrrogasPorResponder> createState() => _ProrrogasPorResponderState();
}

class _ProrrogasPorResponderState extends State<ProrrogasPorResponder> {
  final _dando = <int>{};

  Future<void> _dar(ProrrogaTarea p) async {
    if (_dando.contains(p.id)) return;
    final m = ScaffoldMessenger.maybeOf(context);
    setState(() => _dando.add(p.id));
    final r = await widget.e.resolverProrroga(p.id, acepta: true);
    // Dado el tiempo, la prórroga se va de la lista (y este bloque con ella, si era la última): el aviso va igual.
    avisoTarea(m, r.msg, mal: !r.ok);
    if (mounted) setState(() => _dando.remove(p.id));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: tPapel,
        borderRadius: BorderRadius.circular(22),
        boxShadow: tSombra,
        border: Border.all(color: pal.claro(const Color(0xFFFCD34D)), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Row(
              children: [
                Icon(Icons.hourglass_top_rounded, size: 20, color: tAmbar),
                const SizedBox(width: 8),
                Text('Piden más tiempo', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: tAmbar)),
              ],
            ),
          ),
          for (var i = 0; i < widget.tareas.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: tLinea),
            _ItemProrroga(
              t: widget.tareas[i],
              dando: _dando.contains(widget.tareas[i].prorroga!.id),
              alDar: () => _dar(widget.tareas[i].prorroga!),
              alNo: () => abrirTarea(context, widget.e, widget.tareas[i].id, modo: ModoHojaTarea.rechazo),
            ),
          ],
        ],
      ),
    );
  }
}

class _ItemProrroga extends StatelessWidget {
  const _ItemProrroga({required this.t, required this.dando, required this.alDar, required this.alNo});

  final TareaAsignada t;
  final bool dando;
  final VoidCallback alDar;
  final VoidCallback alNo;

  @override
  Widget build(BuildContext context) {
    final p = t.prorroga!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 10, 2, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Row(
              children: [
                CaraTarea(t.para, lado: 36),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 1.25, color: tTinta)),
                      Text(
                        '${t.para.primerNombre} pide hasta ${p.vencePedidoTexto} · vencía ${p.venceAntesTexto}',
                        style: TextStyle(fontSize: 13, height: 1.35, color: tGris, fontFeatures: tTabular),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (p.motivo.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(color: tAmbarVelo, borderRadius: BorderRadius.circular(12)),
              child: Text('«${p.motivo}»', style: TextStyle(fontSize: 14, height: 1.4, color: tAmbarTexto)),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: BotonTarea(key: ValueKey('t_dar_${p.id}'), texto: 'Dar el tiempo', icono: Icons.check_rounded, alTocar: alDar, cargando: dando, alto: 48)),
              const SizedBox(width: 8),
              Expanded(child: BotonTarea(key: ValueKey('t_no_${t.id}'), texto: 'No', estilo: EstiloBoton.claro, alTocar: dando ? null : alNo, alto: 48)),
            ],
          ),
        ],
      ),
    );
  }
}

/// «Ver equipos (n)» y «Crear equipo», para quien gestiona los equipos.
class _BarraEquipos extends StatelessWidget {
  const _BarraEquipos({required this.e, required this.d});

  final TareasEstado e;
  final DatosTareas d;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: BotonTarea(
              key: const ValueKey('t_ver_equipos'),
              texto: 'Ver equipos (${d.equipos.length})',
              icono: Icons.groups_rounded,
              estilo: EstiloBoton.claro,
              alto: 48,
              alTocar: () => abrirEquipos(context, e),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: BotonTarea(
              key: const ValueKey('t_crear_equipo'),
              texto: 'Crear equipo',
              icono: Icons.add_rounded,
              estilo: EstiloBoton.claro,
              alto: 48,
              alTocar: () => abrirEquipos(context, e, inicio: PasoEquipos.coordinador),
            ),
          ),
        ],
      ),
    );
  }
}

/// El equipo elegido: su coordinador, cuántos son, «Editar» y ✕ para volver a todos.
class _EquipoElegido extends StatelessWidget {
  const _EquipoElegido({required this.e, required this.d, required this.equipo});

  final TareasEstado e;
  final DatosTareas d;
  final EquipoTareas equipo;

  @override
  Widget build(BuildContext context) {
    final c = d.persona(equipo.coordinador);
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(color: tAzulVelo, borderRadius: BorderRadius.circular(18)),
      child: Row(
        children: [
          CaraTarea(c, lado: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Equipo de ${c.nombre}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 1.25, color: tTinta)),
                Text(nPersonas(equipo.miembros.length), style: TextStyle(fontSize: 13, color: tGris)),
              ],
            ),
          ),
          if (d.gestionaEquipos)
            EnlaceTarea(
              key: const ValueKey('t_editar_equipo'),
              texto: 'Editar',
              alTocar: () => abrirEquipos(context, e, inicio: PasoEquipos.miembros, coordinador: equipo.coordinador),
            ),
          IconButton(
            key: const ValueKey('t_quitar_equipo'),
            tooltip: 'Ver todos los equipos',
            onPressed: () => e.elegirEquipo(0),
            icon: Icon(Icons.close_rounded, color: tTinta),
          ),
        ],
      ),
    );
  }
}

/// La última fila de «Mi equipo»: el resto de la gente, sin tareas.
class _FilaAgregar extends StatelessWidget {
  const _FilaAgregar({required this.texto, required this.alTocar});

  final String texto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Agregar: $texto',
      excludeSemantics: true,
      child: InkWell(
        key: const ValueKey('t_agregar'),
        borderRadius: BorderRadius.circular(18),
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(width: 44, height: 44, decoration: BoxDecoration(color: tAzulVelo, shape: BoxShape.circle), child: Icon(Icons.add_rounded, size: 22, color: tAzul)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Agregar', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: tAzul)),
                    const SizedBox(height: 2),
                    Text(texto, style: TextStyle(fontSize: 13, height: 1.3, color: tGris)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: tFlecha),
            ],
          ),
        ),
      ),
    );
  }
}

// ── La vista de una persona ──

/// Abre la vista de una persona del equipo (el «atrás» vuelve a la lista).
Future<void> abrirPersona(BuildContext context, TareasEstado e, int id) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => PersonaTareasPantalla(e: e, id: id)));

/// Una persona de «Mi equipo»: su cara grande, cómo va, «Asignarle una tarea», sus prórrogas y sus tareas por urgencia.
class PersonaTareasPantalla extends StatefulWidget {
  const PersonaTareasPantalla({super.key, required this.e, required this.id});

  final TareasEstado e;
  final int id;

  @override
  State<PersonaTareasPantalla> createState() => _PersonaTareasPantallaState();
}

class _PersonaTareasPantallaState extends State<PersonaTareasPantalla> {
  @override
  void initState() {
    super.initState();
    widget.e.addListener(_alCambiar);
  }

  @override
  void dispose() {
    widget.e.removeListener(_alCambiar);
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.e;
    final d = e.datos;
    final ancho = MediaQuery.sizeOf(context).width;
    final lado = math.max(16.0, (ancho - 640) / 2 + 16);
    final hijos = <Widget>[];
    if (d != null) {
      final ahora = e.ahora;
      final p = d.persona(widget.id);
      final suyas = [for (final t in tareasDelEquipo(d, e.coord)) if (t.para.id == p.id) t];
      final r = ResumenPersona.de(suyas, ahora);
      final g = porUrgencia(suyas, ahora);
      final cerradas = cerradasDe(suyas);
      final puede = d.equipo.any((q) => q.id == p.id);
      final prorr = [for (final t in d.prorrogas) if (t.para.id == p.id && t.prorroga != null) t];
      void ver(TareaAsignada t) => abrirTarea(context, e, t.id);
      final yo = d.yo?.id ?? 0;
      final velo = r.pendientes == 0 ? tLinea : tonoDeUrgencia(r.urgencia).velo;
      hijos.addAll([
        Container(
          margin: const EdgeInsets.only(bottom: 18),
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            boxShadow: tSombra,
            border: tBordeDeNoche,
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [velo, tPapel], stops: const [0, 0.6]),
          ),
          child: Column(
            children: [
              CaraTarea(p, lado: 72, aro: tPapel),
              const SizedBox(height: 8),
              Semantics(
                header: true,
                child: Text(p.nombre, textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.3, height: 1.2, color: tTinta)),
              ),
              const SizedBox(height: 4),
              Text.rich(resumenRico(r), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: tGris)),
              if (puede) ...[
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: BotonTarea(
                    key: const ValueKey('t_asignarle'),
                    texto: 'Asignarle una tarea',
                    icono: Icons.add_rounded,
                    alTocar: () => abrirAsignar(context, e, preelegida: p.id),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (prorr.isNotEmpty) ProrrogasPorResponder(e: e, tareas: prorr),
        if (suyas.isEmpty)
          const VacioTareas(titulo: 'Sin tareas', texto: 'Asígnale una con su hora límite.', icono: Icons.inbox_rounded, azul: true)
        else ...[
          GrupoTareas(titulo: 'Vencidas', urgencia: urgVencida, tareas: g.vencidas, ahora: ahora, como: ComoFila.persona, yoId: yo, alTocar: ver),
          GrupoTareas(titulo: 'Por vencer', urgencia: urgPorVencer, tareas: g.porVencer, ahora: ahora, como: ComoFila.persona, yoId: yo, alTocar: ver),
          GrupoTareas(titulo: 'A tiempo', urgencia: urgATiempo, tareas: g.aTiempo, ahora: ahora, como: ComoFila.persona, yoId: yo, alTocar: ver),
          HechasPlegadas(tareas: cerradas, ahora: ahora, como: ComoFila.persona, yoId: yo, alTocar: ver),
        ],
      ]);
    }
    return Scaffold(
      backgroundColor: tSuelo,
      appBar: AppBar(title: const Text('Mi equipo'), backgroundColor: tSuelo, surfaceTintColor: Colors.transparent),
      body: RefreshIndicator(
        onRefresh: () => e.cargar(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(lado, 6, lado, 30 + MediaQuery.paddingOf(context).bottom),
          children: hijos,
        ),
      ),
    );
  }
}

// ── Cargando y error ──

/// Mientras llega lo primero: la forma de la tarjeta grande y de una lista, quieta.
class _Esqueleto extends StatelessWidget {
  const _Esqueleto();

  @override
  Widget build(BuildContext context) {
    Widget hueso(double ancho, double alto, [double radio = 10]) => FractionallySizedBox(
          widthFactor: ancho,
          alignment: Alignment.centerLeft,
          child: Container(height: alto, decoration: BoxDecoration(color: tLinea, borderRadius: BorderRadius.circular(radio))),
        );
    return ExcludeSemantics(
      child: Semantics(
        label: 'Cargando las tareas',
        child: Column(
          key: const ValueKey('t_cargando'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: tPapel, borderRadius: BorderRadius.circular(24), border: tBordeDeNoche),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  hueso(0.35, 26, 999),
                  const SizedBox(height: 16),
                  hueso(0.8, 20),
                  const SizedBox(height: 16),
                  hueso(0.5, 44),
                  const SizedBox(height: 14),
                  hueso(1, 8),
                  const SizedBox(height: 18),
                  hueso(1, 52, 16),
                ],
              ),
            ),
            const SizedBox(height: 22),
            hueso(0.3, 14),
            const SizedBox(height: 10),
            Container(height: 150, decoration: BoxDecoration(color: tPapel, borderRadius: BorderRadius.circular(22), border: tBordeDeNoche)),
          ],
        ),
      ),
    );
  }
}

class _ErrorTareas extends StatelessWidget {
  const _ErrorTareas({required this.texto, required this.alReintentar});

  final String texto;
  final Future<void> Function() alReintentar;

  @override
  Widget build(BuildContext context) {
    return VacioTareas(
      key: const ValueKey('t_error_carga'),
      icono: Icons.cloud_off_rounded,
      azul: true,
      titulo: 'No se pudo cargar',
      texto: texto,
      accion: BotonTarea(texto: 'Reintentar', icono: Icons.refresh_rounded, estilo: EstiloBoton.claro, alTocar: alReintentar),
    );
  }
}
