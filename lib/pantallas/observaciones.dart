import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../estado/observaciones_estado.dart';
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/observaciones.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart' show FotoDeRed, avisoCorto;
import '../ui/tareas_comun.dart';
import 'comentarios.dart';
import 'observacion_nueva.dart';
import 'observaciones_jira.dart';
import 'visor_imagenes.dart';

// «Observaciones» de Mi panel (app 0.9.45, 20 nov 2026, Jesús: «un dashboard en Mi panel para ver las observaciones; ver
// todas o solo las suyas; los admins marcan que resolvieron ese problema; y crear una nueva desde ahí»). Es la página del
// teléfono de la web (`chat/observaciones.blade.php`) en nativo, con su orden y sus textos, y el mundo de Tareas:
//  - Dos vistas, «Pendientes» y «Resueltas». Arriba de las pendientes, cuántas son y cómo se reparten por prioridad: una
//    barra y sus chips, que también filtran. Debajo, el buscador, los tipos y las filas por prioridad.
//  - El color hace UN trabajo, la prioridad: rojo alta, ámbar media, gris baja; lo resuelto, verde.
//  - Todo lo que se hace con una pasa en la hoja de abajo: verla, abrir su conversación, marcarla resuelta con su nota
//    (le llega al autor como comentario) y reabrirla. Escribir una nueva es el formulario de la herramienta del chat.

({Color tono, Color velo}) tonoDePrioridad(String p) => switch (p) {
      'alta' => (tono: tRojo, velo: tRojoVelo),
      'media' => (tono: tAmbar, velo: tAmbarVelo),
      'resuelta' => (tono: tVerde, velo: tVerdeVelo),
      _ => (tono: tGris, velo: tLinea),
    };

IconData _iconoDe(String p) => switch (p) {
      'alta' => Icons.warning_amber_rounded,
      'media' => Icons.sticky_note_2_outlined,
      'resuelta' => Icons.check_rounded,
      _ => Icons.remove_circle_outline_rounded,
    };

class ObservacionesPantalla extends StatefulWidget {
  const ObservacionesPantalla({super.key, required this.api, this.estado, this.tomarFotos, this.exportarArchivo});

  final Api api;

  /// Solo para las pruebas: el estado ya armado.
  final ObservacionesEstado? estado;

  /// Solo para las pruebas: la cámara del formulario de una nueva.
  final TomarFotosObservacion? tomarFotos;

  /// Solo para las pruebas: intercepta la descarga/apertura del Excel o PDF del historial.
  final ExportarHistorialObs? exportarArchivo;

  @override
  State<ObservacionesPantalla> createState() => _ObservacionesPantallaState();
}

class _ObservacionesPantallaState extends State<ObservacionesPantalla> {
  late final ObservacionesEstado _e = widget.estado ?? ObservacionesEstado(widget.api);
  final _buscar = TextEditingController();

  @override
  void initState() {
    super.initState();
    _buscar.text = _e.q;
    _e.addListener(_alCambiar);
    if (_e.datos == null) _e.cargar();
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    if (widget.estado == null) _e.dispose();
    _buscar.dispose();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  Future<void> _nueva() async {
    final msg = await abrirObservacionNueva(context, api: widget.api, conv: 0, desdeChat: false, tomarFotos: widget.tomarFotos);
    if (msg == null || !mounted) return;
    avisoCorto(context, msg);
    _e.verVista('pendientes');
    await _e.cargar(silencio: true);
  }

  Future<void> _ver(Observacion o) async {
    final msg = await abrirObservacion(context, _e, o.id);
    if (msg != null && mounted) avisoCorto(context, msg);
  }

  void _limpiar() {
    _buscar.clear();
    _e.limpiarFiltros();
  }

  @override
  Widget build(BuildContext context) {
    final d = _e.datos;
    if (d != null && d.flujoJira) {
      return ObservacionesJiraVista(
        api: widget.api,
        estado: _e,
        tomarFotos: widget.tomarFotos,
        exportarArchivo: widget.exportarArchivo,
      );
    }
    final ancho = MediaQuery.sizeOf(context).width;
    final lado = math.max(16.0, (ancho - 640) / 2 + 16);
    return Scaffold(
      backgroundColor: tSuelo,
      appBar: AppBar(
        backgroundColor: tSuelo,
        foregroundColor: tTinta,
        surfaceTintColor: Colors.transparent,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Observaciones'),
            if (d?.propias ?? false) Text('Las que escribiste', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: tGris)),
          ],
        ),
        bottom: d == null
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(60),
                child: Column(
                  children: [
                    Padding(padding: EdgeInsets.fromLTRB(lado, 2, lado, 10), child: _Segmento(e: _e)),
                    SizedBox(height: 2, child: _e.cargando ? const LinearProgressIndicator(minHeight: 2) : null),
                  ],
                ),
              ),
      ),
      floatingActionButton: d != null && _e.puedeEscribir
          ? FloatingActionButton.extended(
              key: const ValueKey('obs_nueva'),
              onPressed: _nueva,
              backgroundColor: tBoton,
              foregroundColor: tSobreBoton,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Nueva observación', style: TextStyle(fontWeight: FontWeight.w800)),
            )
          : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      body: RefreshIndicator(
        onRefresh: () => _e.cargar(silencio: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(lado, 6, lado, 110 + MediaQuery.paddingOf(context).bottom),
          children: d == null
              ? [
                  if (_e.error != null)
                    VacioTareas(
                      key: const ValueKey('obs_error'),
                      icono: Icons.cloud_off_rounded,
                      azul: true,
                      titulo: 'No se pudo cargar',
                      texto: _e.error!,
                      accion: BotonTarea(texto: 'Reintentar', icono: Icons.refresh_rounded, estilo: EstiloBoton.claro, alTocar: _e.cargar),
                    )
                  else
                    const _Esqueleto(),
                ]
              : (_e.vista == 'resueltas' ? _resueltas(d) : _pendientes(d)),
        ),
      ),
    );
  }

  List<Widget> _pendientes(DatosObservaciones d) {
    final todas = d.deLaVista('pendientes');
    if (todas.isEmpty) {
      return [
        VacioTareas(
          key: const ValueKey('obs_vacio'),
          titulo: 'Nada pendiente',
          texto: [
            d.propias ? 'Cuando escribas una observación, aquí ves si ya la resolvieron.' : 'Cuando alguien escriba una observación, aparece aquí hasta que la resuelvan.',
            if (d.resueltas30 > 0) '${d.resueltas30} ${d.resueltas30 == 1 ? 'resuelta' : 'resueltas'} en los últimos 30 días.',
          ].join('\n'),
          accion: _e.puedeEscribir ? BotonTarea(texto: 'Nueva observación', icono: Icons.add_rounded, alTocar: _nueva) : null,
        ),
      ];
    }
    final base = filtrarObservaciones(d, todas, tipo: _e.tipo, q: _e.q, sinPrioridad: true);
    final lista = filtrarObservaciones(d, todas, prioridad: _e.prioridad, tipo: _e.tipo, q: _e.q)..sort(_porFecha);
    return [
      _Pulso(d: d, base: base, prioridad: _e.prioridad, alElegir: _e.filtrarPrioridad),
      const SizedBox(height: 16),
      _buscador(),
      ..._tipos(todas),
      const SizedBox(height: 16),
      if (lista.isEmpty)
        _vacioDeFiltro()
      else
        for (final p in prioridadesObs) _Grupo(prioridad: p, lista: [for (final o in lista) if (o.prioridad == p) o], d: d, ahora: _e.ahora, alTocar: _ver),
      if (d.pendientes > todas.length) _Tope('Se ven las ${todas.length} más recientes de ${d.pendientes}.'),
    ];
  }

  List<Widget> _resueltas(DatosObservaciones d) {
    final todas = d.deLaVista('resueltas');
    if (todas.isEmpty) {
      return [
        const VacioTareas(
          key: ValueKey('obs_vacio'),
          icono: Icons.check_rounded,
          azul: true,
          titulo: 'Todavía ninguna resuelta',
          texto: 'Las que se marquen resueltas, con la nota de cómo se resolvieron, se ven aquí.',
        ),
      ];
    }
    final lista = filtrarObservaciones(d, todas, tipo: _e.tipo, q: _e.q)
      ..sort((a, b) => (b.resuelta?.en ?? DateTime(0)).compareTo(a.resuelta?.en ?? DateTime(0)));
    return [
      _buscador(),
      ..._tipos(todas),
      const SizedBox(height: 16),
      if (lista.isEmpty) _vacioDeFiltro() else CajaLista(filas: [for (final o in lista) _Fila(o: o, d: d, ahora: _e.ahora, alTocar: () => _ver(o))]),
      if (d.resueltas > todas.length) _Tope('Se ven las ${todas.length} resueltas más recientes de ${d.resueltas}.'),
    ];
  }

  static int _porFecha(Observacion a, Observacion b) => (b.creadaEn ?? DateTime(0)).compareTo(a.creadaEn ?? DateTime(0));

  Widget _buscador() {
    return TextField(
      key: const ValueKey('obs_buscar'),
      controller: _buscar,
      onChanged: _e.buscar,
      textInputAction: TextInputAction.search,
      style: TextStyle(fontSize: 16, color: tTinta),
      decoration: campoTarea(pista: 'Texto, tipo, origen o quién', prefijo: Icon(Icons.search_rounded, color: tGris2)).copyWith(
        suffixIcon: _e.q.isEmpty
            ? null
            : IconButton(
                tooltip: 'Borrar búsqueda',
                icon: Icon(Icons.close_rounded, color: tGris2),
                onPressed: () {
                  _buscar.clear();
                  _e.buscar('');
                },
              ),
      ),
    );
  }

  /// Los chips de tipo, solo si hay dos o más en la vista.
  List<Widget> _tipos(List<Observacion> todas) {
    final tipos = tiposDe(todas);
    if (tipos.length < 2) return const [];
    return [
      const SizedBox(height: 12),
      _FilaDeChips(
        etiqueta: 'Filtrar por tipo',
        chips: [
          _Chip(llave: const ValueKey('obs_tipo_0'), texto: 'Todos los tipos', elegido: _e.tipo == 0, alTocar: () => _e.filtrarTipo(0)),
          for (final t in tipos)
            _Chip(llave: ValueKey('obs_tipo_${t.id}'), texto: t.nombre, n: t.n, elegido: _e.tipo == t.id, alTocar: () => _e.filtrarTipo(t.id)),
        ],
      ),
    ];
  }

  Widget _vacioDeFiltro() {
    return VacioTareas(
      key: const ValueKey('obs_sin_resultado'),
      icono: Icons.search_rounded,
      azul: true,
      titulo: 'Nada con ese filtro',
      texto: 'Prueba con otra palabra o quita los filtros.',
      accion: BotonTarea(texto: 'Quitar filtros', estilo: EstiloBoton.claro, alTocar: _limpiar),
    );
  }
}

// ── La cabecera ──

/// «Pendientes» / «Resueltas», con sus números: el de pendientes en rojo si hay alguna de prioridad alta.
class _Segmento extends StatelessWidget {
  const _Segmento({required this.e});

  final ObservacionesEstado e;

  @override
  Widget build(BuildContext context) {
    final d = e.datos!;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: tLinea, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Expanded(
            child: _BotonSegmento(
              llave: const ValueKey('obs_seg_pendientes'),
              texto: 'Pendientes',
              n: d.pendientes,
              rojo: d.alta > 0,
              elegido: e.vista == 'pendientes',
              alTocar: () => e.verVista('pendientes'),
            ),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: _BotonSegmento(
              llave: const ValueKey('obs_seg_resueltas'),
              texto: 'Resueltas',
              n: d.resueltas,
              rojo: false,
              elegido: e.vista == 'resueltas',
              alTocar: () => e.verVista('resueltas'),
            ),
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

// ── El pulso de lo pendiente ──

/// Cuántas están pendientes, cuántas de prioridad alta y cuántas se resolvieron en 30 días; la barra con su reparto por
/// prioridad y los chips que filtran. Los números de la barra y de los chips son de lo que deja el buscador y el tipo.
class _Pulso extends StatelessWidget {
  const _Pulso({required this.d, required this.base, required this.prioridad, required this.alElegir});

  final DatosObservaciones d;
  final List<Observacion> base;
  final String prioridad;
  final ValueChanged<String> alElegir;

  @override
  Widget build(BuildContext context) {
    final n = porPrioridad(base);
    final hay = [for (final p in prioridadesObs) if ((n[p] ?? 0) > 0) p];
    Widget lado(Widget w) => Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: w);
    return Container(
      key: const ValueKey('obs_pulso'),
      padding: const EdgeInsets.fromLTRB(0, 18, 0, 14),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: tPapel, borderRadius: BorderRadius.circular(24), boxShadow: tSombra, border: tBordeDeNoche),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          lado(Semantics(
            label: '${d.pendientes} ${d.pendientes == 1 ? 'pendiente' : 'pendientes'}',
            excludeSemantics: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('${d.pendientes}',
                    style: TextStyle(fontSize: 46, fontWeight: FontWeight.w800, height: 1.05, letterSpacing: -1.5, color: tTinta, fontFeatures: tTabular)),
                const SizedBox(width: 10),
                Text(d.pendientes == 1 ? 'pendiente' : 'pendientes', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: tTinta2)),
              ],
            ),
          )),
          const SizedBox(height: 4),
          lado(Text.rich(
            TextSpan(children: [
              if (d.alta > 0) TextSpan(text: '${d.alta} de prioridad alta', style: TextStyle(fontWeight: FontWeight.w800, color: tRojo)),
              if (d.alta > 0) const TextSpan(text: ' · '),
              TextSpan(text: '${d.resueltas30}', style: TextStyle(fontWeight: FontWeight.w800, color: tVerde, fontFeatures: tTabular)),
              TextSpan(text: ' ${d.resueltas30 == 1 ? 'resuelta' : 'resueltas'} en 30 días'),
            ]),
            style: TextStyle(fontSize: 14, color: tGris),
          )),
          const SizedBox(height: 14),
          // La barra: un tramo por prioridad, del ancho de cuántas tiene.
          lado(Semantics(
            label: 'Alta ${n['alta']}, media ${n['media']}, baja ${n['baja']}',
            excludeSemantics: true,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 10,
                child: hay.isEmpty
                    ? ColoredBox(color: tLinea)
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < hay.length; i++) ...[
                            if (i > 0) const SizedBox(width: 3),
                            Expanded(flex: n[hay[i]]!, child: ColoredBox(key: ValueKey('obs_pila_${hay[i]}'), color: tonoDePrioridad(hay[i]).tono)),
                          ],
                        ],
                      ),
              ),
            ),
          )),
          const SizedBox(height: 12),
          _FilaDeChips(
            etiqueta: 'Filtrar por prioridad',
            relleno: 16,
            chips: [
              _Chip(llave: const ValueKey('obs_prio_todas'), texto: 'Todas', n: base.length, elegido: prioridad.isEmpty, alTocar: () => alElegir('')),
              for (final p in prioridadesObs)
                _Chip(
                  llave: ValueKey('obs_prio_$p'),
                  texto: nombrePrioridadObs[p]!,
                  n: n[p] ?? 0,
                  punto: tonoDePrioridad(p).tono,
                  elegido: prioridad == p,
                  alTocar: () => alElegir(p),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Una fila de chips que se desliza de lado, hasta el borde de la pantalla.
class _FilaDeChips extends StatelessWidget {
  const _FilaDeChips({required this.etiqueta, required this.chips, this.relleno = 0});

  final String etiqueta;
  final List<Widget> chips;

  /// Dentro de una tarjeta: el margen de su borde, que la lista recorre al deslizarse (la tarjeta la recorta).
  final double relleno;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: etiqueta,
      container: true,
      child: SizedBox(
        height: 40,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: relleno),
          clipBehavior: relleno > 0 ? Clip.hardEdge : Clip.none,
          itemCount: chips.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) => chips[i],
        ),
      ),
    );
  }
}

/// Un chip de filtro: con su número y, en los de prioridad, su punto de color. Elegido, se rellena de tinta.
class _Chip extends StatelessWidget {
  const _Chip({required this.llave, required this.texto, required this.elegido, required this.alTocar, this.n, this.punto});

  final Key llave;
  final String texto;
  final int? n;
  final Color? punto;
  final bool elegido;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: elegido,
      child: Material(
        color: elegido ? tBoton : tPapel,
        shape: StadiumBorder(side: elegido ? BorderSide.none : BorderSide(color: tLinea, width: 1.5)),
        child: InkWell(
          key: llave,
          customBorder: const StadiumBorder(),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (punto != null) ...[
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(color: punto, shape: BoxShape.circle, border: elegido ? Border.all(color: tSobreBoton, width: 1.5) : null),
                  ),
                  const SizedBox(width: 7),
                ],
                Text(texto, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: elegido ? tSobreBoton : tTinta2)),
                if (n != null) ...[
                  const SizedBox(width: 6),
                  Text('$n', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: elegido ? tLinea2 : tGris2, fontFeatures: tTabular)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Las filas ──

/// Un grupo de una prioridad: su título con el punto y cuántas, y su lista. Vacío, no sale.
class _Grupo extends StatelessWidget {
  const _Grupo({required this.prioridad, required this.lista, required this.d, required this.ahora, required this.alTocar});

  final String prioridad;
  final List<Observacion> lista;
  final DatosObservaciones d;
  final DateTime ahora;
  final void Function(Observacion o) alTocar;

  @override
  Widget build(BuildContext context) {
    if (lista.isEmpty) return const SizedBox.shrink();
    return Padding(
      key: ValueKey('obs_grupo_$prioridad'),
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Semantics(
              header: true,
              child: Row(
                children: [
                  Container(width: 9, height: 9, decoration: BoxDecoration(color: tonoDePrioridad(prioridad).tono, shape: BoxShape.circle)),
                  const SizedBox(width: 8),
                  Text('Prioridad ${nombrePrioridadObs[prioridad]!.toLowerCase()}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: tTinta2)),
                  const SizedBox(width: 6),
                  Text('${lista.length}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: tGris2, fontFeatures: tTabular)),
                ],
              ),
            ),
          ),
          CajaLista(filas: [for (final o in lista) _Fila(o: o, d: d, ahora: ahora, alTocar: () => alTocar(o))]),
        ],
      ),
    );
  }
}

/// Una observación en la lista: el icono de su prioridad (o de resuelta), el texto, el tipo y su origen, quién y cuándo,
/// sus fotos y comentarios y, si está resuelta, quién la resolvió y su nota.
class _Fila extends StatelessWidget {
  const _Fila({required this.o, required this.d, required this.ahora, required this.alTocar});

  final Observacion o;
  final DatosObservaciones d;
  final DateTime ahora;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final cls = o.pendiente ? o.prioridad : 'resuelta';
    final t = tonoDePrioridad(cls);
    final autor = d.persona(o.autor);
    final r = o.resuelta;
    final quien = TextStyle(fontSize: 13, height: 1.3, color: tGris);
    return Semantics(
      button: true,
      label: '${o.pendiente ? 'Prioridad ${nombrePrioridadObs[o.prioridad]!.toLowerCase()}' : 'Resuelta'}: ${o.descripcion}',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('obs_fila_${o.id}'),
        borderRadius: BorderRadius.circular(18),
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: t.velo, borderRadius: BorderRadius.circular(13)),
                child: Icon(_iconoDe(cls), size: 21, color: t.tono),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(o.descripcion,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, height: 1.3, color: o.pendiente ? tTinta : tTinta2)),
                    if (o.meta.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(o.meta, style: TextStyle(fontSize: 13, height: 1.35, color: tGris)),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        CaraTarea(autor, lado: 20),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text('${autor.nombre} · ${cuandoObs(o.creadaEn, ahora)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: quien),
                        ),
                        if (o.fotos.isNotEmpty) _Cuenta(icono: Icons.photo_camera_outlined, n: o.fotos.length),
                        if (o.comentarios > 0) _Cuenta(icono: Icons.chat_bubble_outline_rounded, n: o.comentarios),
                      ],
                    ),
                    if (r != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(padding: const EdgeInsets.only(top: 1), child: Icon(Icons.check_rounded, size: 15, color: tVerde)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              [primerNombreObs(d.persona(r.por)), cuandoObs(r.en, ahora), if (r.nota.isNotEmpty) r.nota].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, height: 1.3, fontWeight: FontWeight.w700, color: tVerde),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Cuenta extends StatelessWidget {
  const _Cuenta({required this.icono, required this.n});

  final IconData icono;
  final int n;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icono, size: 15, color: tGris2),
          const SizedBox(width: 3),
          Text('$n', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: tGris2, fontFeatures: tTabular)),
        ],
      ),
    );
  }
}

class _Tope extends StatelessWidget {
  const _Tope(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
      child: Text(texto, key: const ValueKey('obs_tope'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: tGris2)),
    );
  }
}

class _Esqueleto extends StatelessWidget {
  const _Esqueleto();

  @override
  Widget build(BuildContext context) {
    Widget hueso(double alto, double radio) => Container(height: alto, decoration: BoxDecoration(color: tLinea, borderRadius: BorderRadius.circular(radio)));
    return ExcludeSemantics(
      child: Column(
        key: const ValueKey('obs_cargando'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [hueso(176, 24), const SizedBox(height: 16), hueso(46, 14), const SizedBox(height: 16), hueso(240, 22)],
      ),
    );
  }
}

// ── La hoja de una observación ──

/// Abre la hoja de la observación [id]: verla, su conversación, marcarla resuelta o reabrirla. Devuelve el aviso de lo
/// que se hizo (para la pantalla de debajo), o null.
Future<String?> abrirObservacion(BuildContext context, ObservacionesEstado e, int id) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    backgroundColor: tPapel,
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.94),
    builder: (_) => _HojaObservacion(e: e, id: id),
  );
}

class _HojaObservacion extends StatefulWidget {
  const _HojaObservacion({required this.e, required this.id});

  final ObservacionesEstado e;
  final int id;

  @override
  State<_HojaObservacion> createState() => _HojaObservacionState();
}

class _HojaObservacionState extends State<_HojaObservacion> {
  final _nota = TextEditingController();
  bool _resolviendo = false;
  bool _seguroDeReabrir = false;
  bool _enviando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nota.addListener(_alCambiar);
    // Lo que cambie la lista (un comentario más, otra carga) se ve en la hoja abierta.
    widget.e.addListener(_alCambiar);
  }

  @override
  void dispose() {
    widget.e.removeListener(_alCambiar);
    _nota.dispose();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  Future<void> _resolver(Observacion o, DatosObservaciones d) async {
    final nota = _nota.text.trim();
    if (nota.length < d.notaMin) {
      setState(() => _error = 'Escribe en pocas palabras cómo se resolvió.');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final msg = await widget.e.resolver(o.id, nota);
      if (mounted) Navigator.of(context).pop(msg);
    } on ApiError catch (err) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = err.sinRed ? 'Sin conexión: no se guardó. Inténtalo otra vez.' : err.mensaje;
      });
    }
  }

  Future<void> _reabrir(Observacion o) async {
    if (!_seguroDeReabrir) {
      setState(() => _seguroDeReabrir = true);
      return;
    }
    setState(() => _enviando = true);
    try {
      final msg = await widget.e.reabrir(o.id);
      widget.e.verVista('pendientes');
      if (mounted) Navigator.of(context).pop(msg);
    } on ApiError catch (err) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _seguroDeReabrir = false;
        _error = err.sinRed ? 'Sin conexión: no se reabrió. Inténtalo otra vez.' : err.mensaje;
      });
    }
  }

  Future<void> _comentarios(Observacion o) async {
    await abrirComentarios(context, widget.e.api, tipo: 'observacion', id: o.id, titulo: 'Observación #${o.id}');
    // Lo comentado cambia el número de la fila.
    await widget.e.cargar(silencio: true);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.e.datos;
    final o = widget.e.porId(widget.id);
    if (d == null || o == null) {
      return const Padding(padding: EdgeInsets.all(24), child: Text('Esta observación ya no está en la lista.'));
    }
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: _resolviendo ? _formResolver(o, d) : _ver(o, d),
      ),
    );
  }

  Widget _titulo(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Semantics(header: true, child: Text(t, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.2, color: tTinta))),
      );

  Widget _ver(Observacion o, DatosObservaciones d) {
    final autor = d.persona(o.autor);
    final r = o.resuelta;
    return Column(
      key: ValueKey('obs_hoja_${o.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _titulo(o.tipo),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            o.pendiente ? _Sello(texto: 'Pendiente', tono: tGris, velo: tSuelo) : _Sello(texto: 'Resuelta', tono: tVerde, velo: tVerdeVelo),
            _Sello(texto: 'Prioridad ${nombrePrioridadObs[o.prioridad]!.toLowerCase()}', tono: tonoDePrioridad(o.prioridad).tono, velo: tonoDePrioridad(o.prioridad).velo),
          ],
        ),
        const SizedBox(height: 14),
        SelectableText(o.descripcion, style: TextStyle(fontSize: 16, height: 1.45, color: tTinta)),
        if (o.fotos.isNotEmpty) ...[
          const SizedBox(height: 14),
          SizedBox(
            height: 92,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: o.fotos.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, i) => Semantics(
                button: true,
                label: 'Foto ${i + 1} de ${o.fotos.length}',
                child: GestureDetector(
                  onTap: () => verImagenes(context, [for (final f in o.fotos) NetworkImage(urlDelSitio(f))], inicial: i, titulo: o.tipo),
                  child: ClipRRect(borderRadius: BorderRadius.circular(12), child: FotoDeRed(urlDelSitio(o.fotos[i]), ancho: 92, alto: 92)),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(color: tHueco, borderRadius: BorderRadius.circular(16), border: Border.all(color: tLinea)),
          child: Column(
            children: [
              _Dato(
                rotulo: 'Escrita por',
                valor: Row(
                  children: [
                    CaraTarea(autor, lado: 22),
                    const SizedBox(width: 8),
                    Flexible(child: Text(autor.nombre, style: _Dato.estilo)),
                  ],
                ),
              ),
              _Dato(rotulo: 'Cuándo', valor: Text(fechaLargaObs(o.creadaEn), style: _Dato.estilo.copyWith(fontFeatures: tTabular))),
              if (o.origen.isNotEmpty) _Dato(rotulo: 'Origen', valor: Text(o.origen, style: _Dato.estilo)),
              if (o.categoria.isNotEmpty) _Dato(rotulo: 'Categoría', valor: Text(o.categoria, style: _Dato.estilo)),
            ],
          ),
        ),
        if (r != null) ...[
          const SizedBox(height: 14),
          Container(
            key: const ValueKey('obs_resuelta'),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(color: tVerdeVelo, borderRadius: BorderRadius.circular(16)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.check_rounded, size: 18, color: tVerde),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text('Resuelta por ${d.persona(r.por).nombre}', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: tVerde)),
                    ),
                  ],
                ),
                if (r.nota.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(r.nota, style: TextStyle(fontSize: 15, height: 1.4, color: tTinta)),
                ],
                const SizedBox(height: 6),
                Text(fechaLargaObs(r.en), style: TextStyle(fontSize: 12.5, color: tGris, fontFeatures: tTabular)),
              ],
            ),
          ),
        ],
        if (_error != null) ...[const SizedBox(height: 14), ErrorTarea(_error!)],
        const SizedBox(height: 18),
        if (o.conversacion) ...[
          BotonTarea(
            key: const ValueKey('obs_comentarios'),
            texto: o.comentarios > 0 ? 'Comentarios (${o.comentarios})' : 'Comentar',
            icono: Icons.chat_bubble_outline_rounded,
            estilo: EstiloBoton.claro,
            alTocar: _enviando ? null : () => _comentarios(o),
          ),
          const SizedBox(height: 10),
        ],
        if (d.puedeResolver && o.pendiente)
          _BotonVerde(
            llave: const ValueKey('obs_marcar_resuelta'),
            texto: 'Marcar resuelta',
            alTocar: () => setState(() {
              _resolviendo = true;
              _error = null;
            }),
          ),
        if (d.puedeResolver && !o.pendiente)
          _seguroDeReabrir
              ? Container(
                  key: const ValueKey('obs_reabrir_confirma'),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: tHueco, borderRadius: BorderRadius.circular(16), border: Border.all(color: tLinea)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('¿Vuelve a pendientes? Se dirá en su conversación.', style: TextStyle(fontSize: 14.5, height: 1.4, color: tTinta2)),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(child: BotonTarea(texto: 'Cancelar', estilo: EstiloBoton.claro, alTocar: _enviando ? null : () => setState(() => _seguroDeReabrir = false))),
                          const SizedBox(width: 10),
                          Expanded(
                            child: BotonTarea(
                              key: const ValueKey('obs_reabrir_si'),
                              texto: 'Reabrir',
                              icono: Icons.undo_rounded,
                              estilo: EstiloBoton.peligro,
                              cargando: _enviando,
                              alTocar: () => _reabrir(o),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              : Align(
                  alignment: Alignment.centerLeft,
                  child: EnlaceTarea(
                    key: const ValueKey('obs_reabrir'),
                    texto: 'Reabrir: vuelve a pendientes',
                    icono: Icons.undo_rounded,
                    rojo: true,
                    alTocar: () => _reabrir(o),
                  ),
                ),
      ],
    );
  }

  Widget _formResolver(Observacion o, DatosObservaciones d) {
    final autor = d.persona(o.autor);
    final n = _nota.text.trim().length;
    return Column(
      key: const ValueKey('obs_form_resolver'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _titulo('Marcar resuelta'),
        Container(
          constraints: const BoxConstraints(maxHeight: 132),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: tHueco, borderRadius: BorderRadius.circular(14), border: Border.all(color: tLinea)),
          child: SingleChildScrollView(child: Text(o.descripcion, style: TextStyle(fontSize: 14.5, height: 1.45, color: tTinta2))),
        ),
        const SizedBox(height: 16),
        const RotuloTarea('¿Cómo se resolvió?'),
        TextField(
          key: const ValueKey('obs_nota'),
          controller: _nota,
          autofocus: true,
          minLines: 3,
          maxLines: 6,
          maxLength: d.notaMax,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(fontSize: 16, height: 1.45, color: tTinta),
          decoration: campoTarea(pista: 'Ej.: Se cambió la bombilla del pasillo y quedó probada.'),
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text('Le llega a ${autor.nombre} como comentario en la conversación de la observación.',
                  style: TextStyle(fontSize: 13, height: 1.35, color: tGris)),
            ),
            const SizedBox(width: 12),
            Text('$n / ${d.notaMax}', style: TextStyle(fontSize: 12.5, color: tGris2, fontFeatures: tTabular)),
          ],
        ),
        if (_error != null) ...[const SizedBox(height: 12), ErrorTarea(_error!)],
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: BotonTarea(
                texto: 'Cancelar',
                estilo: EstiloBoton.claro,
                alTocar: _enviando
                    ? null
                    : () => setState(() {
                          _resolviendo = false;
                          _error = null;
                        }),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _BotonVerde(llave: const ValueKey('obs_resolver_ok'), texto: 'Resuelta', cargando: _enviando, alTocar: () => _resolver(o, d)),
            ),
          ],
        ),
      ],
    );
  }
}

class _Sello extends StatelessWidget {
  const _Sello({required this.texto, required this.tono, required this.velo});

  final String texto;
  final Color tono;
  final Color velo;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(color: velo, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: tono, shape: BoxShape.circle)),
          const SizedBox(width: 7),
          Text(texto, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: tono)),
        ],
      ),
    );
  }
}

class _Dato extends StatelessWidget {
  const _Dato({required this.rotulo, required this.valor});

  final String rotulo;
  final Widget valor;

  static TextStyle get estilo => TextStyle(fontSize: 14.5, height: 1.35, fontWeight: FontWeight.w600, color: tTinta);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(width: 96, child: Text(rotulo, style: TextStyle(fontSize: 13.5, color: tGris))),
          Expanded(child: valor),
        ],
      ),
    );
  }
}

/// El botón verde de «Marcar resuelta» y de «Resuelta»: lo resuelto es verde en toda la pantalla.
class _BotonVerde extends StatelessWidget {
  const _BotonVerde({required this.llave, required this.texto, required this.alTocar, this.cargando = false});

  final Key llave;
  final String texto;
  final VoidCallback alTocar;
  final bool cargando;

  @override
  Widget build(BuildContext context) {
    final fondo = pal.nocturno ? tVerde : const Color(0xFF15803D);
    final letra = pal.nocturno ? pal.fondo : Colors.white;
    return FilledButton.icon(
      key: llave,
      onPressed: cargando ? null : alTocar,
      style: FilledButton.styleFrom(
        backgroundColor: fondo,
        foregroundColor: letra,
        disabledBackgroundColor: fondo.withValues(alpha: 0.55),
        disabledForegroundColor: letra,
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.w700),
      ),
      icon: cargando
          ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: letra))
          : const Icon(Icons.check_rounded, size: 20),
      label: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}
