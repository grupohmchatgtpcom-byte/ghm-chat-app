import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../api/api.dart';
import '../estado/observaciones_estado.dart';
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/observaciones.dart';
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart' show FotoDeRed, LineaDePasos, avisoCorto;
import '../ui/selector_buscable.dart';
import '../ui/tareas_comun.dart';
import 'auditoria_previa.dart';
import 'comentarios.dart';
import 'observacion_nueva.dart';
import 'visor_imagenes.dart';

// Vista nativa Jira de «Sugerencias y Desarrollo» para Mi panel (27 nov 2026):
//  - Pestañas por perfil:
//      * Dirección (`puedeAprobar`): Aprobación | Tablero | Sugerencias | Historial
//      * Desarrollador (`puedeVerTablero && !puedeAprobar`): Tablero | Sugerencias | Historial
//      * Usuario normal: Mis sugerencias | Historial
//  - Tablero Kanban con 4 columnas: Hacer, En proceso, En revisión y Finalizado.
//  - Evidencia opcional de hasta 4 fotos al enviar a revisión (cámara o galería).
//  - Historial Diario / Semanal / Mensual con KPIs, desempeño por desarrollador y detalle de fases.

Color get _morado => pal.oscuro(const Color(0xFF6D28D9));
Color get _moradoVelo => pal.claro(const Color(0xFFEDE9FE));
Color get _teal => pal.oscuro(const Color(0xFF0F766E));
Color get _tealVelo => pal.claro(const Color(0xFFCCFBF1));
Color get _indigo => pal.oscuro(const Color(0xFF4338CA));
Color get _indigoVelo => pal.claro(const Color(0xFFE0E7FF));

({Color tono, Color velo}) _tonoFase(String f) => switch (f) {
      'pendiente_aprobacion' => (tono: tAmbar, velo: tAmbarVelo),
      'por_hacer' => (tono: tAzul, velo: tAzulVelo),
      'en_discusion' => (tono: pal.oscuro(const Color(0xFF0E7490)), velo: pal.claro(const Color(0xFFCFFAFE))),
      'en_proceso' => (tono: _indigo, velo: _indigoVelo),
      'en_revision' => (tono: _morado, velo: _moradoVelo),
      'finalizado' => (tono: tVerde, velo: tVerdeVelo),
      'rechazada' => (tono: tRojo, velo: tRojoVelo),
      'obs_pendiente' => (tono: tAmbar, velo: tAmbarVelo),
      'obs_vista' => (tono: tAzul, velo: tAzulVelo),
      'obs_atendida' => (tono: tVerde, velo: tVerdeVelo),
      _ => (tono: tGris, velo: tLinea),
    };

({Color tono, Color velo}) _tonoPrio(String p) => switch (p) {
      'alta' => (tono: tRojo, velo: tRojoVelo),
      'media' => (tono: tAmbar, velo: tAmbarVelo),
      _ => (tono: tAzul, velo: tAzulVelo),
    };

Color _colorHex(String hex) {
  final limpio = hex.replaceAll('#', '').trim();
  final val = int.tryParse(limpio.length == 6 ? 'FF$limpio' : limpio, radix: 16);
  return val != null ? Color(val) : tAzul;
}

const Color _rojoPdf = Color(0xFFDC2626);
const Color _verdeExcel = Color(0xFF15803D);

/// Callback opcional para pruebas de exportación Excel / PDF del historial.
typedef ExportarHistorialObs = Future<String?> Function(Uri url, String nombreArchivo, {required bool excel});

class ObservacionesJiraVista extends StatefulWidget {
  const ObservacionesJiraVista({
    super.key,
    required this.api,
    required this.estado,
    this.tomarFotos,
    this.exportarArchivo,
  });

  final Api api;
  final ObservacionesEstado estado;
  final TomarFotosObservacion? tomarFotos;
  final ExportarHistorialObs? exportarArchivo;

  @override
  State<ObservacionesJiraVista> createState() => _ObservacionesJiraVistaState();
}

class _ObservacionesJiraVistaState extends State<ObservacionesJiraVista> {
  final _buscar = TextEditingController();
  Timer? _esperaBuscar;
  String? _exportando;

  ObservacionesEstado get _e => widget.estado;

  @override
  void initState() {
    super.initState();
    _buscar.text = _e.q;
    _e.addListener(_alCambiar);
  }

  @override
  void dispose() {
    _esperaBuscar?.cancel();
    _e.removeListener(_alCambiar);
    _buscar.dispose();
    super.dispose();
  }

  void _buscarConDebounce(String v) {
    _esperaBuscar?.cancel();
    if (v.trim().isEmpty) {
      _e.buscar('');
      return;
    }
    _esperaBuscar = Timer(const Duration(milliseconds: 120), () {
      if (mounted) _e.buscar(v);
    });
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  Future<void> _exportarHistorial({required bool excel}) async {
    final h = _e.historial;
    if (_exportando != null || h == null) return;
    final mensajero = ScaffoldMessenger.of(context);
    final url = _e.urlExportarHistorial(excel: excel);
    final slug = '${h.periodo}_${h.inicio}'.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final nombre = 'historial_sugerencias_$slug.${excel ? 'xlsx' : 'pdf'}';
    final mime = excel ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' : 'application/pdf';
    final etiqueta = excel ? 'Excel' : 'reporte PDF';

    setState(() => _exportando = excel ? 'excel' : 'pdf');
    try {
      final personalizado = widget.exportarArchivo;
      if (personalizado != null) {
        final err = await personalizado(url, nombre, excel: excel);
        if (mounted && err != null) avisoCorto(context, err, mal: true);
        return;
      }
      final dir = await getTemporaryDirectory();
      final f = await widget.api.descargar(url.toString(), File('${dir.path}/$nombre'));
      final r = await OpenFilex.open(f.path, type: mime);
      if (!mounted) return;
      if (r.type == ResultType.noAppToOpen) {
        await SharePlus.instance.share(ShareParams(
          files: [XFile(f.path, mimeType: mime)],
          text: 'Historial ${h.periodo} de Sugerencias (${h.etiqueta})',
          subject: 'Historial de Sugerencias y Desarrollo',
        ));
      } else if (r.type == ResultType.done) {
        mensajero.showSnackBar(SnackBar(
          content: Text('${excel ? 'Excel' : 'PDF'} listo: $nombre'),
          action: SnackBarAction(
            label: 'Compartir',
            onPressed: () => SharePlus.instance.share(ShareParams(
              files: [XFile(f.path, mimeType: mime)],
              text: 'Historial ${h.periodo} de Sugerencias (${h.etiqueta})',
              subject: 'Historial de Sugerencias y Desarrollo',
            )),
          ),
        ));
      } else {
        avisoCorto(context, r.message.isEmpty ? 'No se pudo abrir el $etiqueta.' : r.message, mal: true);
      }
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? '${e.avisoCorto}: no se pudo bajar el $etiqueta.' : e.mensaje, mal: true);
    } catch (_) {
      if (mounted) avisoCorto(context, 'No se pudo generar el $etiqueta.', mal: true);
    } finally {
      if (mounted) setState(() => _exportando = null);
    }
  }

  Future<void> _crear({required bool directa}) async {
    final d = _e.datos;
    final msg = await abrirObservacionNueva(
      context,
      api: widget.api,
      conv: 0,
      desdeChat: false,
      directa: directa,
      mostrarTitulo: false,
      desarrolladores: d?.responsablesDeSeccion(_e.seccionId > 0 ? _e.seccionId : null) ?? const [],
      secciones: d?.seccionesCrear ?? const [],
      seccionInicial: _e.seccionId > 0 ? _e.seccionId : null,
      claseInicial: _e.tabJira == 'observaciones' ? 'observacion' : 'solicitud',
      tomarFotos: widget.tomarFotos,
    );
    if (msg == null || !mounted) return;
    avisoCorto(context, msg);
    _e.historial = null;
    await _e.cargar(silencio: true);
  }

  Future<void> _abrirDetalle(Observacion o, {String? accionInicial}) async {
    final msg = await abrirDetalleJira(
      context,
      _e,
      o.id,
      accionInicial: accionInicial,
      tomarFotos: widget.tomarFotos,
    );
    if (msg != null && mounted) avisoCorto(context, msg);
  }

  Future<void> _accionRapida(Observacion o, String acc) async {
    if (acc == 'iniciar' || acc == 'reanudar' || acc == 'obs_vista') {
      try {
        final String msg;
        if (acc == 'obs_vista') {
          msg = await _e.marcarVista(o.id);
        } else if (acc == 'reanudar') {
          msg = await _e.reanudar(o.id);
        } else {
          msg = await _e.iniciar(o.id);
        }
        if (mounted) avisoCorto(context, msg);
      } on ApiError catch (err) {
        if (mounted) avisoCorto(context, err.mensaje, mal: true);
      }
      return;
    }
    await _abrirDetalle(o, accionInicial: acc);
  }

  @override
  Widget build(BuildContext context) {
    final d = _e.datos!;
    final ancho = MediaQuery.sizeOf(context).width;
    final lado = math.max(14.0, (ancho - 680) / 2 + 14);
    final porAprobar = d.conteoFase('pendiente_aprobacion', seccionId: _e.seccionId);
    final enRev = d.conteoFase('en_revision', seccionId: _e.seccionId);
    final secAct = _e.seccionId > 0 ? d.seccionPorId(_e.seccionId) : null;
    final subPartes = <String>[
      if (secAct != null) secAct.nombre else if (d.propias) 'Mis observaciones' else if (d.soloDesarrollo) 'Tablero de equipo' else 'Todas las secciones',
      if (d.puedeAprobar && porAprobar > 0) '$porAprobar por aprobar',
      if (d.puedeVerTablero && enRev > 0) '$enRev en revisión',
    ];

    return Scaffold(
      backgroundColor: tSuelo,
      appBar: AppBar(
        backgroundColor: tSuelo,
        foregroundColor: tTinta,
        surfaceTintColor: Colors.transparent,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Observaciones', style: TextStyle(fontWeight: FontWeight.w800)),
            Text(subPartes.join(' · '), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: tGris)),
          ],
        ),
        actions: [
          IconButton(
            key: const ValueKey('jr_btn_refrescar'),
            tooltip: 'Actualizar',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              _e.historial = null;
              _e.cargar(silencio: true);
              if (_e.tabJira == 'historial') _e.cargarHistorial();
            },
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(54),
          child: Column(
            children: [
              _BarraTabsJira(d: d, e: _e, lado: lado),
              SizedBox(height: 2, child: (_e.cargando || _e.cargandoHistorial) ? const LinearProgressIndicator(minHeight: 2) : null),
            ],
          ),
        ),
      ),
      floatingActionButton: (_e.puedeEscribir || d.creaDirecto) && _e.tabJira != 'historial' && _e.tabJira != 'auditoria'
          ? FloatingActionButton.extended(
              key: const ValueKey('jr_btn_nueva'),
              onPressed: () => _crear(directa: d.creaDirecto),
              backgroundColor: d.creaDirecto ? _teal : tAzul,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Nueva observación', style: TextStyle(fontWeight: FontWeight.w800)),
            )
          : null,
      body: _e.tabJira == 'auditoria'
          ? AuditoriaPreviaVista(api: widget.api)
          : RefreshIndicator(
        onRefresh: () async {
          _e.historial = null;
          await _e.cargar(silencio: true);
          if (_e.tabJira == 'historial') await _e.cargarHistorial();
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (d.secciones.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(lado, 10, lado, 10),
                sliver: SliverToBoxAdapter(child: _BarraSeccionesJira(d: d, e: _e)),
              )
            else
              const SliverToBoxAdapter(child: SizedBox(height: 10)),
            ...switch (_e.tabJira) {
              'observaciones' => _vistaObservaciones(d, lado),
              'aprobacion' => _vistaAprobacion(d, lado),
              'tablero' => _vistaTablero(d, lado),
              'historial' => _vistaHistorial(d, lado),
              _ => _vistaUsuarios(d, lado),
            },
            SliverToBoxAdapter(child: SizedBox(height: 100 + MediaQuery.paddingOf(context).bottom)),
          ],
        ),
      ),
    );
  }

  List<TipoObs> _tiposParaFiltro(DatosObservaciones d) {
    if (_e.seccionId > 0) {
      return d.seccionPorId(_e.seccionId)?.tipos ?? const <TipoObs>[];
    }
    final vistos = <int, TipoObs>{};
    for (final s in d.secciones) {
      for (final t in s.tipos) {
        vistos.putIfAbsent(t.id, () => t);
      }
    }
    final lista = vistos.values.toList()..sort((a, b) => normalObs(a.nombre).compareTo(normalObs(b.nombre)));
    return lista;
  }

  Widget _filtros(DatosObservaciones d, {bool conDev = false}) {
    final resps = d.responsablesDeSeccion(_e.seccionId > 0 ? _e.seccionId : null);
    final tiposFiltro = _tiposParaFiltro(d);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('jr_buscar'),
          controller: _buscar,
          onChanged: _buscarConDebounce,
          textInputAction: TextInputAction.search,
          style: TextStyle(fontSize: 15, color: tTinta),
          decoration: campoTarea(pista: 'Buscar por #ID, título, sección, texto o persona…', prefijo: Icon(Icons.search_rounded, color: tGris2)).copyWith(
            suffixIcon: (_buscar.text.isEmpty && _e.q.isEmpty)
                ? null
                : IconButton(
                    icon: Icon(Icons.close_rounded, color: tGris2),
                    onPressed: () {
                      _esperaBuscar?.cancel();
                      _buscar.clear();
                      _e.buscar('');
                    },
                  ),
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _ChipFiltro(
                texto: 'Todas',
                activo: _e.prioridad.isEmpty,
                alTocar: () {
                  if (_e.prioridad.isNotEmpty) _e.filtrarPrioridad(_e.prioridad);
                },
              ),
              for (final p in prioridadesObs)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: _ChipFiltro(
                    llave: ValueKey('jr_prio_$p'),
                    texto: nombrePrioridadObs[p]!,
                    activo: _e.prioridad == p,
                    alTocar: () => _e.filtrarPrioridad(p),
                  ),
                ),
              if (tiposFiltro.isNotEmpty) ...[
                const SizedBox(width: 8),
                SelectorBuscable<int>(
                  llave: const ValueKey('jr_filtro_tipo'),
                  compacto: true,
                  tituloHoja: 'Filtrar por tipo',
                  placeholderBusqueda: 'Buscar tipo…',
                  valor: tiposFiltro.any((t) => t.id == _e.filtroCatId) ? _e.filtroCatId : 0,
                  opciones: [
                    const (0, 'Todos los tipos'),
                    for (final tp in tiposFiltro) (tp.id, tp.nombre),
                  ],
                  alElegir: _e.filtrarCategoria,
                ),
              ],
              if (conDev) ...[
                const SizedBox(width: 8),
                SelectorBuscable<String>(
                  llave: const ValueKey('jr_filtro_dev'),
                  compacto: true,
                  tituloHoja: 'Filtrar por responsable',
                  placeholderBusqueda: 'Buscar responsable…',
                  valor: (_e.filtroDev == '' ||
                          _e.filtroDev == 'mias' ||
                          _e.filtroDev == 'sin' ||
                          resps.any((dv) => '${dv.id}' == _e.filtroDev))
                      ? _e.filtroDev
                      : '',
                  opciones: [
                    const ('', 'Todos los responsables'),
                    const ('mias', 'Asignadas a mí'),
                    const ('sin', 'Sin asignar'),
                    for (final dv in resps) ('${dv.id}', dv.nombre),
                  ],
                  alElegir: _e.filtrarDev,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _vistaObservaciones(DatosObservaciones d, double lado) {
    final todasObs = filtrarObservaciones(
      d,
      [
        for (final o in d.observaciones)
          if (o.esObservacion && (_e.seccionId <= 0 || o.seccionId == _e.seccionId || (!d.veTodasSecciones && o.seccionId == null))) o,
      ],
      seccionId: 0,
      prioridad: _e.prioridad,
      categoriaId: _e.filtroCatId,
      q: _e.q,
    );
    final trasSub = todasObs.where((o) {
      if (_e.filtroObsSub == 'para_mi') return o.destinatarioUserId == d.yo;
      if (_e.filtroObsSub == 'depto') return o.destinatarioUserId == null && o.seccionId != null;
      if (_e.filtroObsSub == 'enviadas') return o.autor == d.yo;
      return true;
    }).toList();
    final lista = trasSub.where((o) {
      if (_e.filtroObsEst == 'todas') return true;
      if (_e.filtroObsEst == 'abiertas') return o.flujoEstado != 'obs_atendida';
      return o.flujoEstado == _e.filtroObsEst;
    }).toList();

    return [
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: lado),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _filtros(d),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (k, lbl) in const [('todas', 'Todas'), ('para_mi', '👤 Para mí'), ('depto', '🗂 Departamentos'), ('enviadas', 'Enviadas')])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: _ChipFiltro(
                          llave: ValueKey('jr_obs_sub_$k'),
                          texto: lbl,
                          conteo: switch (k) {
                            'para_mi' => todasObs.where((o) => o.destinatarioUserId == d.yo).length,
                            'depto' => todasObs.where((o) => o.destinatarioUserId == null && o.seccionId != null).length,
                            'enviadas' => todasObs.where((o) => o.autor == d.yo).length,
                            _ => todasObs.length,
                          },
                          activo: _e.filtroObsSub == k,
                          alTocar: () => _e.filtrarObsSub(k),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (k, lbl) in const [('abiertas', 'Abiertas'), ('obs_pendiente', 'Pendientes'), ('obs_vista', 'Vistas'), ('obs_atendida', 'Atendidas'), ('todas', 'Todo')])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: _ChipFiltro(
                          llave: ValueKey('jr_obs_est_$k'),
                          texto: lbl,
                          activo: _e.filtroObsEst == k,
                          alTocar: () => _e.filtrarObsEst(k),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
      if (lista.isEmpty)
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: lado),
          sliver: const SliverToBoxAdapter(
            child: _CajaVacia('Sin observaciones en esta bandeja', 'Toca «Nueva observación» para enviar una sugerencia o detalle directo.'),
          ),
        )
      else
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: lado),
          sliver: SliverList.builder(
            itemCount: lista.length,
            itemBuilder: (_, idx) {
              final o = lista[idx];
              return _TarjetaObservacionLigera(
                o: o,
                d: d,
                alVer: () => _abrirDetalle(o),
                alAccion: (a) => _accionRapida(o, a),
              );
            },
          ),
        ),
    ];
  }

  List<Widget> _vistaAprobacion(DatosObservaciones d, double lado) {
    final todas = filtrarObservaciones(
      d,
      [for (final o in d.observaciones) if (!o.esObservacion) o],
      seccionId: _e.seccionId,
      prioridad: _e.prioridad,
      categoriaId: _e.filtroCatId,
      q: _e.q,
    );
    final porAprobar = todas.where((o) => o.flujoEstado == 'pendiente_aprobacion' && (o.puedeAprobar ?? d.puedeAprobar)).toList();
    final enRev = todas.where((o) => o.flujoEstado == 'en_revision' && (o.puedeAprobar ?? d.puedeAprobar)).toList();
    return [
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: lado),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _filtros(d),
              const SizedBox(height: 14),
              _EncabezadoSeccion('⏳ Pendientes de aprobación (${porAprobar.length})'),
            ],
          ),
        ),
      ),
      if (porAprobar.isEmpty)
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: lado),
          sliver: const SliverToBoxAdapter(
            child: _CajaVacia('Sin observaciones por aprobar', 'Todas las solicitudes de esta vista ya fueron revisadas.'),
          ),
        )
      else
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: lado),
          sliver: SliverList.builder(
            itemCount: porAprobar.length,
            itemBuilder: (_, idx) {
              final o = porAprobar[idx];
              return _TarjetaJira(o: o, d: d, ahora: _e.ahora, modo: 'aprobacion', mostrarSeccion: _e.seccionId == 0, alVer: () => _abrirDetalle(o), alAccion: (a) => _accionRapida(o, a));
            },
          ),
        ),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(lado, 16, lado, 0),
        sliver: SliverToBoxAdapter(
          child: _EncabezadoSeccion('🔍 En revisión — listas para finalizar (${enRev.length})'),
        ),
      ),
      if (enRev.isEmpty)
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: lado),
          sliver: const SliverToBoxAdapter(
            child: _CajaVacia('Nada en revisión ahora', 'Cuando un responsable envíe una tarea a revisión, aparecerá aquí.'),
          ),
        )
      else
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: lado),
          sliver: SliverList.builder(
            itemCount: enRev.length,
            itemBuilder: (_, idx) {
              final o = enRev[idx];
              return _TarjetaJira(o: o, d: d, ahora: _e.ahora, modo: 'aprobacion', mostrarSeccion: _e.seccionId == 0, alVer: () => _abrirDetalle(o), alAccion: (a) => _accionRapida(o, a));
            },
          ),
        ),
    ];
  }

  List<Widget> _vistaTablero(DatosObservaciones d, double lado) {
    final todas = filtrarObservaciones(
      d,
      [for (final o in d.observaciones) if (!o.esObservacion) o],
      seccionId: _e.seccionId,
      prioridad: _e.prioridad,
      categoriaId: _e.filtroCatId,
      dev: _e.filtroDev,
      q: _e.q,
    );
    final peso = {'alta': 0, 'media': 1, 'baja': 2};
    final porCol = <String, List<Observacion>>{for (final f in fasesTableroObs) f: []};
    for (final o in todas) {
      porCol[o.flujoEstado]?.add(o);
    }
    for (final k in porCol.keys) {
      porCol[k]!.sort((a, b) {
        if (k == 'finalizado') {
          return (b.fases.finalizadaEn ?? DateTime(0)).compareTo(a.fases.finalizadaEn ?? DateTime(0));
        }
        final c = (peso[a.prioridad] ?? 1).compareTo(peso[b.prioridad] ?? 1);
        return c != 0 ? c : b.id.compareTo(a.id);
      });
    }
    final items = porCol[_e.colTablero] ?? const [];
    return [
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: lado),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _filtros(d, conDev: true),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final col in fasesTableroObs)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: _ChipFiltro(
                          llave: ValueKey('jr_col_$col'),
                          texto: etiquetasFaseObs[col] ?? col,
                          conteo: porCol[col]!.length,
                          activo: _e.colTablero == col,
                          alTocar: () => _e.verColumnaTablero(col),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
      if (items.isEmpty)
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: lado),
          sliver: SliverToBoxAdapter(
            child: _CajaVacia('Sin tareas en ${etiquetasFaseObs[_e.colTablero] ?? _e.colTablero}', 'No hay tareas en esta columna con los filtros actuales.'),
          ),
        )
      else
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: lado),
          sliver: SliverList.builder(
            itemCount: items.length,
            itemBuilder: (_, idx) {
              final o = items[idx];
              return _TarjetaJira(o: o, d: d, ahora: _e.ahora, modo: 'kanban', mostrarSeccion: _e.seccionId == 0, alVer: () => _abrirDetalle(o), alAccion: (a) => _accionRapida(o, a));
            },
          ),
        ),
    ];
  }

  List<Widget> _vistaUsuarios(DatosObservaciones d, double lado) {
    final ops = const [
      ('activas', 'Activas'),
      ('pendiente_aprobacion', 'Por aprobar'),
      ('por_hacer', 'Hacer'),
      ('en_discusion', 'Discutir'),
      ('en_proceso', 'En proceso'),
      ('en_revision', 'En revisión'),
      ('finalizado', 'Finalizadas'),
      ('rechazada', 'Rechazadas'),
      ('todas', 'Todas'),
    ];
    final lista = filtrarObservaciones(
      d,
      [for (final o in d.observaciones) if (!o.esObservacion) o],
      seccionId: _e.seccionId,
      prioridad: _e.prioridad,
      categoriaId: _e.filtroCatId,
      q: _e.q,
    ).where((o) {
      if (_e.faseUsr == 'todas') return true;
      if (_e.faseUsr == 'activas') return o.activa;
      return o.flujoEstado == _e.faseUsr;
    }).toList();
    return [
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: lado),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _filtros(d),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (k, lbl) in ops)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: _ChipFiltro(
                          llave: ValueKey('jr_fase_$k'),
                          texto: lbl,
                          activo: _e.faseUsr == k,
                          alTocar: () => _e.filtrarFaseUsr(k),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
      if (lista.isEmpty)
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: lado),
          sliver: const SliverToBoxAdapter(
            child: _CajaVacia('No hay observaciones en esta vista', 'Usa «+ Nueva observación» para enviar una nueva o cambia los filtros.'),
          ),
        )
      else
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: lado),
          sliver: SliverList.builder(
            itemCount: lista.length,
            itemBuilder: (_, idx) {
              final o = lista[idx];
              return _TarjetaJira(o: o, d: d, ahora: _e.ahora, modo: 'usuarios', mostrarSeccion: true, alVer: () => _abrirDetalle(o), alAccion: (a) => _accionRapida(o, a));
            },
          ),
        ),
    ];
  }

  List<Widget> _vistaHistorial(DatosObservaciones d, double lado) {
    final h = _e.historial;
    return [
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: lado),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
      // Selector Diario | Semanal | Mensual
      Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: tPapel, borderRadius: BorderRadius.circular(14), border: Border.all(color: tLinea)),
        child: Row(
          children: [
            for (final (k, lbl) in const [('diario', 'Diario'), ('semanal', 'Semanal'), ('mensual', 'Mensual')])
              Expanded(
                child: GestureDetector(
                  key: ValueKey('jr_h_$k'),
                  onTap: () => _e.cargarHistorial(periodo: k, fecha: ''),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    decoration: BoxDecoration(
                      color: _e.histPeriodo == k ? tAzul : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Text(lbl, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _e.histPeriodo == k ? Colors.white : tGris)),
                  ),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      if (h != null) ...[
        Row(
          children: [
            IconButton.outlined(
              key: const ValueKey('jr_h_ant'),
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: () => _e.cargarHistorial(fecha: h.anterior),
            ),
            Expanded(
              child: Column(
                children: [
                  Text(h.etiqueta, textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: tTinta)),
                  Text('${h.inicio} al ${h.fin}', style: TextStyle(fontSize: 11.5, color: tGris)),
                ],
              ),
            ),
            TextButton(
              onPressed: () => _e.cargarHistorial(fecha: ''),
              child: const Text('Actual', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
            IconButton.outlined(
              key: const ValueKey('jr_h_sig'),
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: () => _e.cargarHistorial(fecha: h.siguiente),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                key: const ValueKey('jr_h_excel'),
                style: FilledButton.styleFrom(
                  backgroundColor: _verdeExcel,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                ),
                onPressed: _exportando == null ? () => _exportarHistorial(excel: true) : null,
                icon: _exportando == 'excel'
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.table_chart_outlined, size: 18),
                label: Text(_exportando == 'excel' ? 'Descargando…' : 'Excel', style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                key: const ValueKey('jr_h_pdf'),
                style: FilledButton.styleFrom(
                  backgroundColor: _rojoPdf,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                ),
                onPressed: _exportando == null ? () => _exportarHistorial(excel: false) : null,
                icon: _exportando == 'pdf'
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.picture_as_pdf_rounded, size: 18),
                label: Text(_exportando == 'pdf' ? 'Generando…' : 'Reporte PDF', style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: 10),
      if (_e.errorHistorial != null)
        _CajaVacia('No se pudo cargar el historial', _e.errorHistorial!)
      else if (h == null)
        const _CajaVacia('Cargando historial…', 'Calculando tiempos y fases del período.')
      else ...[
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 2.15,
          children: [
            _KpiCard('Creadas', '${h.kpis.creadas}', sub: '${h.kpis.directas} directas'),
            _KpiCard('Aprobadas (Hacer)', '${h.kpis.aprobadas}'),
            _KpiCard('Iniciadas', '${h.kpis.iniciadas}'),
            _KpiCard('En revisión', '${h.kpis.enRevision}'),
            _KpiCard('Finalizadas', '${h.kpis.finalizadas}', color: tVerde),
            _KpiCard('Promedio proceso', h.kpis.duracionPromedioTexto, sub: 'Total: ${h.kpis.duracionTotalTexto}', color: _indigo),
          ],
        ),
        if (h.porDesarrollador.isNotEmpty) ...[
          const SizedBox(height: 16),
          const _EncabezadoSeccion('👥 Desempeño por responsable'),
          for (final dv in h.porDesarrollador)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: tPapel, borderRadius: BorderRadius.circular(14), border: Border.all(color: tLinea)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CaraTarea(dv.persona, lado: 26),
                      const SizedBox(width: 8),
                      Expanded(child: Text(dv.persona.nombre, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: tTinta))),
                      Text('⏱ ${dv.tiempoProcesoTexto}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _indigo, fontFeatures: tTabular)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      _MiniDato('Hacer', '${dv.porHacer}'),
                      _MiniDato('Proceso', '${dv.enProceso}'),
                      _MiniDato('Revisión', '${dv.enRevision}'),
                      _MiniDato('Fin', '${dv.finalizadas}', color: tVerde),
                      _MiniDato('Prom', dv.tiempoPromedioTexto),
                    ],
                  ),
                ],
              ),
            ),
        ],
        const SizedBox(height: 14),
        _EncabezadoSeccion('📜 Tareas del período (${h.tareas.length})'),
        if (h.tareas.isEmpty)
          _CajaVacia('Sin actividad en este período', 'No hubo tareas creadas, movidas ni finalizadas entre ${h.inicio} y ${h.fin}.')
        else
          for (final t in h.tareas)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(color: tPapel, borderRadius: BorderRadius.circular(14), border: Border.all(color: tLinea)),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _abrirDetalle(t),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text('#${t.id} · ${t.titulo}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: tTinta))),
                          _Badge(t.flujoLabel, _tonoFase(t.flujoEstado)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        children: [
                          if (t.asignadoA != null) Text('👤 ${h.persona(t.asignadoA!).nombre}', style: TextStyle(fontSize: 12, color: tGris)),
                          Text('⏱ ${t.duracionProcesoTexto}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _indigo, fontFeatures: tTabular)),
                          if (t.fases.enProcesoEn != null) Text('Inicio: ${fechaCortaObs(t.fases.enProcesoEn)}', style: TextStyle(fontSize: 11.5, color: tGris2)),
                          if (t.fases.finalizadaEn != null) Text('Fin: ${fechaCortaObs(t.fases.finalizadaEn)}', style: TextStyle(fontSize: 11.5, color: tVerde)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ],
            ],
          ),
        ),
      ),
    ];
  }
}

class _BarraSeccionesJira extends StatelessWidget {
  const _BarraSeccionesJira({required this.d, required this.e});

  final DatosObservaciones d;
  final ObservacionesEstado e;

  int _contar(int sid) {
    return d.observaciones.where((o) {
      if (e.tabJira == 'observaciones') {
        if (!o.esObservacion || o.flujoEstado == 'obs_atendida') return false;
        return sid <= 0 || o.seccionId == sid || (!d.veTodasSecciones && o.seccionId == null);
      }
      if (sid > 0 && o.seccionId != sid) return false;
      if (o.esObservacion) return false;
      if (e.tabJira == 'aprobacion') {
        return o.flujoEstado == 'pendiente_aprobacion' || o.flujoEstado == 'en_revision';
      }
      return o.flujoEstado == 'por_hacer' || o.flujoEstado == 'en_discusion' || o.flujoEstado == 'en_proceso' || o.flujoEstado == 'en_revision';
    }).length;
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          if (d.veTodasSecciones)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: _PillSeccion(
                llave: const ValueKey('jr_sec_0'),
                nombre: 'Todas',
                color: tTinta,
                conteo: _contar(0),
                activo: e.seccionId == 0,
                alTocar: () => e.filtrarSeccion(0),
              ),
            ),
          for (final s in d.secciones)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: _PillSeccion(
                llave: ValueKey('jr_sec_${s.id}'),
                nombre: s.nombre,
                color: _colorHex(s.color),
                conteo: _contar(s.id),
                activo: e.seccionId == s.id,
                alTocar: () => e.filtrarSeccion(s.id),
              ),
            ),
        ],
      ),
    );
  }
}

class _PillSeccion extends StatelessWidget {
  const _PillSeccion({
    this.llave,
    required this.nombre,
    required this.color,
    required this.conteo,
    required this.activo,
    required this.alTocar,
  });

  final Key? llave;
  final String nombre;
  final Color color;
  final int conteo;
  final bool activo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: llave,
      onTap: alTocar,
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: activo ? color.withValues(alpha: 0.12) : tPapel,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: activo ? color : tLinea, width: activo ? 1.4 : 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Text(nombre, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: activo ? tTinta : tGris)),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: activo ? color : tHueco,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$conteo',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: activo ? Colors.white : tGris, fontFeatures: tTabular),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChipSeccionBadge extends StatelessWidget {
  const _ChipSeccionBadge({required this.nombre, required this.colorHex});

  final String nombre;
  final String colorHex;

  @override
  Widget build(BuildContext context) {
    final c = _colorHex(colorHex);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.withValues(alpha: 0.32)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 4),
          Text(nombre, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: tTinta2)),
        ],
      ),
    );
  }
}

class _BarraTabsJira extends StatelessWidget {
  const _BarraTabsJira({required this.d, required this.e, required this.lado});

  final DatosObservaciones d;
  final ObservacionesEstado e;
  final double lado;

  @override
  Widget build(BuildContext context) {
    final sid = e.seccionId;
    final obsSec = sid > 0 ? d.observaciones.where((o) => o.seccionId == sid).toList() : d.observaciones;
    final solicitudesSec = [for (final o in obsSec) if (!o.esObservacion) o];
    final obsLigerasAbiertas = d.observaciones.where((o) =>
        o.esObservacion &&
        o.flujoEstado != 'obs_atendida' &&
        (sid <= 0 || o.seccionId == sid || (!d.veTodasSecciones && o.seccionId == null))).length;
    final paraMiAbiertas = d.observaciones.where((o) =>
        o.esObservacion &&
        o.flujoEstado != 'obs_atendida' &&
        o.destinatarioUserId == d.yo &&
        (sid <= 0 || o.seccionId == sid || (!d.veTodasSecciones && o.seccionId == null))).length;
    final porAprobar = solicitudesSec.where((o) => o.flujoEstado == 'pendiente_aprobacion' && (o.puedeAprobar ?? d.puedeAprobar)).length;
    final enRevAprob = solicitudesSec.where((o) => o.flujoEstado == 'en_revision' && (o.puedeAprobar ?? d.puedeAprobar)).length;
    final enTablero = solicitudesSec.where((o) => o.flujoEstado == 'por_hacer' || o.flujoEstado == 'en_discusion' || o.flujoEstado == 'en_proceso' || o.flujoEstado == 'en_revision').length;
    final activas = solicitudesSec.where((o) => o.activa).length;

    final tabs = <(String, String, int?, bool)>[
      ('observaciones', 'Observaciones', obsLigerasAbiertas, paraMiAbiertas > 0),
      if (d.puedeAprobar) ('aprobacion', 'Aprobación', porAprobar + enRevAprob, (porAprobar + enRevAprob) > 0),
      if (d.puedeVerTablero) ('tablero', 'Tablero', enTablero, false),
      ('usuarios', d.propias ? 'Mis solicitudes' : 'Solicitudes', activas, false),
      if (d.puedeVerAuditoriaPrevia)
        ('auditoria', 'Auditoría previa', d.auditoriaPreviaPendientes, d.auditoriaPreviaPendientes > 0),
      ('historial', 'Historial', null, false),
    ];

    return SizedBox(
      height: 50,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: lado, vertical: 6),
        child: Row(
          children: [
            for (var i = 0; i < tabs.length; i++)
              Padding(
                padding: EdgeInsets.only(right: i == tabs.length - 1 ? 0 : 6),
                child: Builder(builder: (_) {
                  final (k, lbl, cnt, alerta) = tabs[i];
                  final on = e.tabJira == k;
                  return GestureDetector(
                    key: ValueKey('jr_tab_$k'),
                    onTap: () => e.verTabJira(k),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: on ? tAzul : tPapel,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: on ? tAzul : tLinea),
                      ),
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(lbl, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: on ? Colors.white : tGris)),
                          if (cnt != null) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(
                                color: on ? Colors.white.withValues(alpha: 0.22) : (alerta ? tAmbar : tLinea),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '$cnt',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: on || alerta ? Colors.white : tTinta, fontFeatures: tTabular),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
              ),
          ],
        ),
      ),
    );
  }
}

class _TarjetaJira extends StatelessWidget {
  const _TarjetaJira({
    required this.o,
    required this.d,
    required this.ahora,
    required this.modo,
    this.mostrarSeccion = false,
    required this.alVer,
    required this.alAccion,
  });

  final Observacion o;
  final DatosObservaciones d;
  final DateTime ahora;
  final String modo;
  final bool mostrarSeccion;
  final VoidCallback alVer;
  final ValueChanged<String> alAccion;

  @override
  Widget build(BuildContext context) {
    final aut = d.persona(o.autor);
    final dev = o.asignadoA != null ? d.persona(o.asignadoA!) : null;
    final dur = formatearDuracionObs(o.duracionEnVivoSeg(ahora));
    final progreso = progresoFaseObs(o.flujoEstado, esDirecta: o.esDirecta);
    final puedeTrab = o.puedeTrabajar ?? d.puedeVerTablero;
    final puedeAprob = o.puedeAprobar ?? d.puedeAprobar;

    final acciones = <Widget>[];
    if (modo == 'aprobacion') {
      if (o.flujoEstado == 'pendiente_aprobacion' && puedeAprob) {
        acciones.add(_BtnMini(llave: ValueKey('jr_acc_aprobar_${o.id}'), texto: '✓ Aprobar', color: tVerde, alTocar: () => alAccion('aprobar')));
        acciones.add(_BtnMini(llave: ValueKey('jr_acc_rechazar_${o.id}'), texto: 'Rechazar', color: tRojo, claro: true, alTocar: () => alAccion('rechazar')));
      } else if (o.flujoEstado == 'en_revision' && puedeAprob) {
        acciones.add(_BtnMini(llave: ValueKey('jr_acc_finalizar_${o.id}'), texto: '🏁 Finalizar', color: tVerde, alTocar: () => alAccion('finalizar')));
        acciones.add(_BtnMini(llave: ValueKey('jr_acc_devolver_${o.id}'), texto: '↩ Devolver', color: tAmbar, alTocar: () => alAccion('devolver')));
      }
    } else if (modo == 'kanban') {
      if (o.flujoEstado == 'por_hacer' && puedeTrab) {
        acciones.add(_BtnMini(llave: ValueKey('jr_acc_iniciar_${o.id}'), texto: '▶ Iniciar', color: tAzul, alTocar: () => alAccion('iniciar')));
        acciones.add(_BtnMini(llave: ValueKey('jr_acc_discutir_${o.id}'), texto: 'Discutir', color: pal.oscuro(const Color(0xFF0E7490)), claro: true, alTocar: () => alAccion('discutir')));
      } else if (o.flujoEstado == 'en_discusion' && puedeTrab) {
        acciones.add(_BtnMini(llave: ValueKey('jr_acc_iniciar_${o.id}'), texto: '▶ Retomar', color: tAzul, alTocar: () => alAccion('iniciar')));
      } else if (o.flujoEstado == 'en_proceso' && puedeTrab) {
        if (o.enPausa) {
          acciones.add(_BtnMini(llave: ValueKey('jr_acc_reanudar_${o.id}'), texto: '▶ Reanudar', color: tVerde, alTocar: () => alAccion('reanudar')));
        } else {
          acciones.add(_BtnMini(llave: ValueKey('jr_acc_pausar_${o.id}'), texto: '⏸ Pausar', color: tAmbar, claro: true, alTocar: () => alAccion('pausar')));
          acciones.add(_BtnMini(llave: ValueKey('jr_acc_discutir_${o.id}'), texto: 'Discutir', color: pal.oscuro(const Color(0xFF0E7490)), claro: true, alTocar: () => alAccion('discutir')));
        }
        acciones.add(_BtnMini(llave: ValueKey('jr_acc_revision_${o.id}'), texto: '🔍 Revisión', color: _teal, alTocar: () => alAccion('revision')));
      } else if (o.flujoEstado == 'en_revision' && (puedeAprob || d.puedeResolver)) {
        if (puedeAprob) {
          acciones.add(_BtnMini(llave: ValueKey('jr_acc_finalizar_${o.id}'), texto: '🏁 Finalizar', color: tVerde, alTocar: () => alAccion('finalizar')));
        }
        acciones.add(_BtnMini(llave: ValueKey('jr_acc_devolver_${o.id}'), texto: '↩', color: tAmbar, alTocar: () => alAccion('devolver')));
      } else if (o.flujoEstado == 'finalizado' && (puedeAprob || d.puedeResolver)) {
        acciones.add(_BtnMini(llave: ValueKey('jr_acc_devolver_${o.id}'), texto: '↩ Devolver', color: tAmbar, claro: true, alTocar: () => alAccion('devolver')));
      }
    }

    return Container(
      key: ValueKey('jr_card_${o.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: tPapel, borderRadius: BorderRadius.circular(15), border: Border.all(color: tLinea), boxShadow: tSombra),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: alVer,
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text('#${o.id} · ${o.tipo}${(o.categoria.isNotEmpty && o.categoria != o.tipo) ? ' · ${o.categoria}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: tGris2))),
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: [
                      if (mostrarSeccion && o.seccion.isNotEmpty) _ChipSeccionBadge(nombre: o.seccion, colorHex: o.seccionColor),
                      if (o.esDirecta) _Badge('Directa', (tono: _teal, velo: _tealVelo)),
                      if (o.enPausa) _Badge('⏸ En pausa${o.motivoPausa.isEmpty ? '' : ' · ${o.motivoPausa}'}', (tono: tAmbar, velo: tAmbarVelo)),
                      _Badge(nombrePrioridadObs[o.prioridad] ?? 'Media', _tonoPrio(o.prioridad)),
                      if (modo != 'kanban') _Badge(o.flujoLabel, _tonoFase(o.flujoEstado)),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(o.titulo, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: tTinta, height: 1.28)),
              if (o.descripcion.isNotEmpty && o.descripcion != o.titulo)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(o.descripcion, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: tGris, height: 1.35)),
                ),
              if (o.fotos.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  key: ValueKey('jr_card_fotos_${o.id}'),
                  height: 54,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: math.min(o.fotos.length, 4),
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (ctx, i) {
                      final urls = [for (final f in o.fotos) urlDelSitio(f)];
                      return GestureDetector(
                        onTap: () => verImagenes(ctx, [for (final u in urls) NetworkImage(u)], inicial: i, titulo: 'Observación #${o.id}'),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: FotoDeRed(urls[i], ancho: 54, alto: 54),
                        ),
                      );
                    },
                  ),
                ),
              ],
              if (modo == 'usuarios') ...[
                const SizedBox(height: 6),
                LineaDePasos(
                  paso: progreso.paso,
                  denegado: progreso.rechazada,
                  compacta: true,
                  etiquetas: progreso.etiquetas,
                  textoDenegado: '⛔ Rechazada por Dirección',
                  textoFin: '✓ Finalizado',
                ),
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(mainAxisSize: MainAxisSize.min, children: [CaraTarea(aut, lado: 20), const SizedBox(width: 5), Text(aut.nombre, style: TextStyle(fontSize: 12, color: tGris))]),
                  if (dev != null)
                    Row(mainAxisSize: MainAxisSize.min, children: [Text('→ ', style: TextStyle(color: tGris2)), CaraTarea(dev, lado: 20), const SizedBox(width: 5), Text(dev.nombre, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: tTinta2))])
                  else if (o.flujoEstado != 'pendiente_aprobacion' && o.flujoEstado != 'rechazada')
                    Text('Sin asignar', style: TextStyle(fontSize: 12, color: tGris2)),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: o.flujoEstado == 'en_proceso' ? (o.enPausa ? tAmbarVelo : _indigoVelo) : tHueco,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${o.enPausa ? '⏸' : '⏱'} $dur',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: o.flujoEstado == 'en_proceso' ? (o.enPausa ? tAmbar : _indigo) : tGris, fontFeatures: tTabular),
                    ),
                  ),
                  if (o.fotos.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 8), child: Text('🖼 ${o.fotos.length}', style: TextStyle(fontSize: 12, color: tGris2))),
                  if (o.fotosRevision.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 8), child: Text('📸 ${o.fotosRevision.length}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _morado))),
                ],
              ),
              if (acciones.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  children: acciones,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ── Hoja de detalle y acciones Jira ──

Future<String?> abrirDetalleJira(
  BuildContext context,
  ObservacionesEstado e,
  int id, {
  String? accionInicial,
  TomarFotosObservacion? tomarFotos,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: tPapel,
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.94),
    builder: (_) => _HojaJira(e: e, id: id, accionInicial: accionInicial, tomarFotos: tomarFotos),
  );
}

class _HojaJira extends StatefulWidget {
  const _HojaJira({required this.e, required this.id, this.accionInicial, this.tomarFotos});

  final ObservacionesEstado e;
  final int id;
  final String? accionInicial;
  final TomarFotosObservacion? tomarFotos;

  @override
  State<_HojaJira> createState() => _HojaJiraState();
}

class _HojaJiraState extends State<_HojaJira> {
  final _nota = TextEditingController();
  final _picker = ImagePicker();
  String? _subAccion;
  int? _devSel;
  String _prioSel = 'media';
  String _destinoDevolver = 'en_proceso';
  int? _convSecId;
  int? _convCatId;
  final _fotosRev = <File>[];
  bool _enviando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _subAccion = widget.accionInicial;
    final o = widget.e.porId(widget.id);
    if (o != null) {
      _devSel = o.asignadoA;
      _prioSel = o.prioridad;
      final d = widget.e.datos;
      final secs = d?.seccionesCrear ?? const <SeccionObs>[];
      _convSecId = o.seccionId ?? (secs.isNotEmpty ? secs.first.id : null);
      _convCatId = o.categoriaId;
    }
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

  Future<void> _agregarFotosRev(ImageSource fuente) async {
    final libres = 4 - _fotosRev.length;
    if (libres <= 0) return;
    try {
      final List<String> rutas;
      final tomar = widget.tomarFotos;
      if (tomar != null) {
        rutas = await tomar(fuente, libres);
      } else if (fuente == ImageSource.gallery) {
        final xs = await _picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 70, limit: libres > 1 ? libres : null);
        rutas = [for (final x in xs) x.path];
      } else {
        final x = await pedirFoto(context, fuente, lado: 1600, calidad: 70);
        rutas = [if (x != null) x.path];
      }
      if (!mounted || rutas.isEmpty) return;
      setState(() {
        for (final r in rutas.take(libres)) {
          _fotosRev.add(File(r));
        }
      });
    } on PlatformException {
      if (mounted) avisoCorto(context, 'No se pudo abrir la cámara o galería.', mal: true);
    }
  }

  Future<void> _ejecutarSubAccion(Observacion o) async {
    final acc = _subAccion;
    if (acc == null) return;
    final texto = _nota.text.trim();
    if ((acc == 'rechazar' || acc == 'devolver' || acc == 'discutir') && texto.length < 3) {
      setState(() => _error = acc == 'rechazar'
          ? 'Escribe el motivo del rechazo (mínimo 3 letras).'
          : (acc == 'discutir' ? 'Explica qué está confuso o falta definir (mínimo 3 letras).' : 'Indica qué ajustes hacen falta (mínimo 3 letras).'));
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final String msg;
      switch (acc) {
        case 'aprobar':
          msg = await widget.e.aprobar(o.id, asignadoA: _devSel, prioridadNueva: _prioSel, nota: texto);
        case 'rechazar':
          msg = await widget.e.rechazar(o.id, texto);
        case 'discutir':
          msg = await widget.e.discutir(o.id, texto);
        case 'pausar':
          msg = await widget.e.pausar(o.id, motivo: texto);
        case 'revision':
          msg = await widget.e.enviarRevision(o.id, nota: texto, fotos: _fotosRev);
        case 'devolver':
          msg = await widget.e.devolverProceso(o.id, texto, destino: _destinoDevolver);
        case 'finalizar':
          msg = await widget.e.finalizar(o.id, nota: texto);
        case 'obs_atender':
          msg = await widget.e.atenderObservacion(o.id, nota: texto);
        case 'obs_convertir':
          if (_convSecId == null || _convSecId! <= 0 || _convCatId == null || _convCatId! <= 0) {
            setState(() => _error = 'Selecciona el departamento destino y el tipo de solicitud.');
            return;
          }
          msg = await widget.e.convertirASolicitud(o.id, seccionId: _convSecId!, categoriaId: _convCatId!, nota: texto);
        default:
          return;
      }
      if (mounted) Navigator.of(context).pop(msg);
    } on ApiError catch (err) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = err.sinRed ? 'Sin conexión: no se guardó.' : err.mensaje;
      });
    }
  }

  Future<void> _ejecutarDirecta(Future<String> Function() fn) async {
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final msg = await fn();
      if (mounted) Navigator.of(context).pop(msg);
    } on ApiError catch (err) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = err.sinRed ? 'Sin conexión: no se guardó.' : err.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.e.datos;
    final o = widget.e.porId(widget.id);
    if (d == null || o == null) {
      return const Padding(padding: EdgeInsets.all(24), child: Text('Esta tarea ya no está disponible.'));
    }
    final aut = d.persona(o.autor);
    final dev = o.asignadoA != null ? d.persona(o.asignadoA!) : null;
    final destUsr = o.destinatarioUserId != null ? d.persona(o.destinatarioUserId!) : null;
    final progreso = progresoFaseObs(o.flujoEstado, esDirecta: o.esDirecta, esObservacion: o.esObservacion);
    final dur = formatearDuracionObs(o.duracionEnVivoSeg(widget.e.ahora));

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        key: ValueKey('jr_hoja_${o.id}'),
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${o.esObservacion ? 'Observación' : 'Solicitud'} #${o.id}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: tGris2)),
            if (o.titulo.isNotEmpty && o.titulo != o.descripcion) ...[
              const SizedBox(height: 2),
              Text(o.titulo, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: tTinta, height: 1.2)),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (o.esObservacion) _Badge('📌 Observación', (tono: _teal, velo: _tealVelo)),
                if (destUsr != null) _Badge('👤 Para: ${destUsr.nombre}', (tono: _teal, velo: _tealVelo)),
                if (o.seccion.isNotEmpty) _ChipSeccionBadge(nombre: o.seccion, colorHex: o.seccionColor),
                _Badge(o.flujoLabel, _tonoFase(o.flujoEstado)),
                _Badge(nombrePrioridadObs[o.prioridad] ?? 'Media', _tonoPrio(o.prioridad)),
                if (!o.esObservacion && o.esDirecta) _Badge('Tarea directa', (tono: _teal, velo: _tealVelo)),
                if (!o.esObservacion) _Badge('⏱ En proceso: $dur', (tono: _indigo, velo: _indigoVelo)),
                if (!o.esObservacion && o.duracionTotalTexto != null) _Badge('Ciclo: ${o.duracionTotalTexto}', (tono: tGris, velo: tHueco)),
              ],
            ),
            if (_error != null) ...[const SizedBox(height: 12), ErrorTarea(_error!)],
            if (_subAccion != null) ...[const SizedBox(height: 12), _subform(o, d)],
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
              decoration: BoxDecoration(color: tHueco, borderRadius: BorderRadius.circular(14), border: Border.all(color: tLinea)),
              child: LineaDePasos(
                paso: progreso.paso,
                denegado: progreso.rechazada,
                compacta: false,
                etiquetas: progreso.etiquetas,
                textoDenegado: '⛔ Rechazada por Dirección',
                textoFin: o.esObservacion ? '✓ Atendida' : '✓ Finalizado',
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: tHueco, borderRadius: BorderRadius.circular(14), border: Border.all(color: tLinea)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(o.descripcion, style: TextStyle(fontSize: 15, height: 1.45, color: tTinta)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    children: [
                      Text('Solicitante: ${aut.nombre}', style: TextStyle(fontSize: 12.5, color: tGris, fontWeight: FontWeight.w600)),
                      if (o.categoria.isNotEmpty || o.tipo.isNotEmpty)
                        Text('🏷 ${o.categoria.isNotEmpty ? o.categoria : o.tipo}', style: TextStyle(fontSize: 12.5, color: tGris, fontWeight: FontWeight.w600)),
                      if (o.tipo.isNotEmpty && o.categoria.isNotEmpty && o.tipo != o.categoria)
                        Text('📁 ${o.tipo}', style: TextStyle(fontSize: 12.5, color: tGris, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ],
              ),
            ),
            if (o.fotos.isNotEmpty) ...[
              const SizedBox(height: 12),
              _EncabezadoSeccion('🖼 Fotos de la solicitud (${o.fotos.length})'),
              _TiraFotos(fotos: o.fotos, titulo: o.titulo),
            ],
            if (o.fotosRevision.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: _moradoVelo, borderRadius: BorderRadius.circular(14)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('📸 Evidencia enviada a revisión (${o.fotosRevision.length})', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _morado)),
                    const SizedBox(height: 8),
                    _TiraFotos(fotos: o.fotosRevision, titulo: 'Evidencia de revisión'),
                  ],
                ),
              ),
            ],
            if (o.flujoEstado == 'rechazada' && o.motivoRechazo.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: tRojoVelo, borderRadius: BorderRadius.circular(12)),
                child: Text('Motivo de rechazo: ${o.motivoRechazo}', style: TextStyle(fontSize: 13.5, color: tRojo, fontWeight: FontWeight.w600)),
              ),
            ],
            if (!o.esObservacion && o.flujoEstado != 'pendiente_aprobacion' && o.flujoEstado != 'rechazada') ...[
              const SizedBox(height: 12),
              Builder(builder: (_) {
                final respsSec = d.responsablesDeSeccion(o.seccionId);
                final puedeTrab = o.puedeTrabajar ?? d.puedeVerTablero;
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: tHueco,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: tLinea),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.person_outline_rounded, size: 16, color: tGris),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Responsable asignado',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: tGris),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (puedeTrab && o.flujoEstado != 'finalizado' && respsSec.isNotEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                          decoration: BoxDecoration(
                            color: tPapel,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: tLinea),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<int?>(
                              key: const ValueKey('jr_reasig_sel'),
                              value: respsSec.any((x) => x.id == _devSel) ? _devSel : null,
                              isExpanded: true,
                              dropdownColor: tPapel,
                              hint: Text('Sin asignar', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: tGris)),
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: tTinta),
                              items: [
                                DropdownMenuItem<int?>(
                                  value: null,
                                  child: Text('Sin asignar', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: tGris)),
                                ),
                                for (final dv in respsSec)
                                  DropdownMenuItem<int?>(
                                    value: dv.id,
                                    child: Text(dv.nombre, maxLines: 1, overflow: TextOverflow.ellipsis),
                                  ),
                              ],
                              onChanged: _enviando
                                  ? null
                                  : (v) {
                                      setState(() => _devSel = v);
                                      _ejecutarDirecta(() => widget.e.asignar(o.id, v));
                                    },
                            ),
                          ),
                        )
                      else
                        Text(
                          dev?.nombre ?? 'Sin asignar',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: tTinta),
                        ),
                    ],
                  ),
                );
              }),
            ],
            const SizedBox(height: 14),
            _EncabezadoSeccion(o.esObservacion ? 'Seguimiento' : 'Fechas de inicio de fases'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: o.esObservacion
                  ? [
                      _CajaFase('Recibida', fechaCortaObs(o.fases.creadaEn)),
                      _CajaFase('Vista', fechaCortaObs(o.vistaEn)),
                      _CajaFase('Atendida', fechaCortaObs(o.resuelta?.en)),
                    ]
                  : [
                      _CajaFase('Creada', fechaCortaObs(o.fases.creadaEn)),
                      _CajaFase('Hacer', fechaCortaObs(o.fases.toDoEn)),
                      _CajaFase('En proceso', fechaCortaObs(o.fases.enProcesoEn)),
                      _CajaFase('En revisión', fechaCortaObs(o.fases.enRevisionEn)),
                      _CajaFase('Finalizado', fechaCortaObs(o.fases.finalizadaEn)),
                    ],
            ),
            if (_subAccion == null) ...[
              const SizedBox(height: 14),
              _botonesAccion(o, d),
            ],
            if (o.historial.isNotEmpty) ...[
              const SizedBox(height: 18),
              _EncabezadoSeccion('Historial de proceso (${o.historial.length})'),
              for (final ev in o.historial)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: tHueco, borderRadius: BorderRadius.circular(12), border: Border.all(color: tLinea)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        children: [
                          Text(
                            ev.faseAnteriorLabel != null ? '${ev.faseAnteriorLabel} → ${ev.faseNuevaLabel}' : ev.faseNuevaLabel,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: tTinta),
                          ),
                          if (ev.duracionAnteriorTexto != null)
                            Text('duró ${ev.duracionAnteriorTexto}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _indigo)),
                        ],
                      ),
                      if (ev.nota.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(ev.nota, style: TextStyle(fontSize: 13, color: tTinta2))),
                      if (ev.fotos.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        _TiraFotos(fotos: ev.fotos, titulo: 'Evidencia', lado: 56),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        '${ev.userId != null ? d.persona(ev.userId!).nombre : 'Sistema'} · ${fechaCortaObs(ev.en)}',
                        style: TextStyle(fontSize: 11.5, color: tGris2),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _botonesAccion(Observacion o, DatosObservaciones d) {
    if (o.esObservacion) {
      final puedeGest = o.puedeGestionarObs;
      final esAutor = o.autor == d.yo;
      final btnsObs = <Widget>[];
      if (o.flujoEstado == 'obs_pendiente' && puedeGest) {
        btnsObs.add(OutlinedButton.icon(
          key: const ValueKey('jr_hoja_obs_vista'),
          onPressed: _enviando ? null : () => _ejecutarDirecta(() => widget.e.marcarVista(o.id)),
          icon: const Icon(Icons.visibility_outlined, size: 18),
          label: const Text('Marcar vista'),
        ));
      }
      if (o.flujoEstado != 'obs_atendida' && (puedeGest || esAutor)) {
        btnsObs.add(FilledButton.icon(
          key: const ValueKey('jr_hoja_obs_atender'),
          style: FilledButton.styleFrom(backgroundColor: tVerde, foregroundColor: Colors.white),
          onPressed: _enviando ? null : () => setState(() => _subAccion = 'obs_atender'),
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('Marcar atendida'),
        ));
        btnsObs.add(FilledButton.icon(
          key: const ValueKey('jr_hoja_obs_convertir'),
          style: FilledButton.styleFrom(backgroundColor: tAzul, foregroundColor: Colors.white),
          onPressed: _enviando ? null : () => setState(() => _subAccion = 'obs_convertir'),
          icon: const Icon(Icons.assignment_turned_in_outlined, size: 18),
          label: const Text('Convertir en Solicitud'),
        ));
      }
      return Wrap(spacing: 8, runSpacing: 8, children: btnsObs);
    }

    final puedeAprob = o.puedeAprobar ?? d.puedeAprobar;
    final puedeTrab = o.puedeTrabajar ?? d.puedeVerTablero;
    final btns = <Widget>[];
    if (puedeAprob && (o.flujoEstado == 'pendiente_aprobacion' || o.flujoEstado == 'rechazada')) {
      btns.add(FilledButton.icon(
        key: const ValueKey('jr_hoja_aprobar'),
        style: FilledButton.styleFrom(backgroundColor: tVerde, foregroundColor: Colors.white),
        onPressed: _enviando ? null : () => setState(() => _subAccion = 'aprobar'),
        icon: const Icon(Icons.check_rounded, size: 18),
        label: const Text('Aprobar → Hacer'),
      ));
      if (o.flujoEstado == 'pendiente_aprobacion') {
        btns.add(OutlinedButton.icon(
          key: const ValueKey('jr_hoja_rechazar'),
          style: OutlinedButton.styleFrom(foregroundColor: tRojo, side: BorderSide(color: tRojo)),
          onPressed: _enviando ? null : () => setState(() => _subAccion = 'rechazar'),
          icon: const Icon(Icons.close_rounded, size: 18),
          label: const Text('Rechazar'),
        ));
      }
    }
    if (puedeTrab && o.flujoEstado == 'por_hacer') {
      btns.add(FilledButton.icon(
        key: const ValueKey('jr_hoja_iniciar'),
        style: FilledButton.styleFrom(backgroundColor: tAzul, foregroundColor: Colors.white),
        onPressed: _enviando ? null : () => _ejecutarDirecta(() => widget.e.iniciar(o.id)),
        icon: const Icon(Icons.play_arrow_rounded, size: 18),
        label: const Text('Tomar e iniciar proceso'),
      ));
      btns.add(OutlinedButton.icon(
        key: const ValueKey('jr_hoja_discutir'),
        onPressed: _enviando ? null : () => setState(() => _subAccion = 'discutir'),
        icon: const Icon(Icons.forum_outlined, size: 18),
        label: const Text('Discutir'),
      ));
    }
    if (puedeTrab && o.flujoEstado == 'en_discusion') {
      btns.add(FilledButton.icon(
        key: const ValueKey('jr_hoja_iniciar'),
        style: FilledButton.styleFrom(backgroundColor: tAzul, foregroundColor: Colors.white),
        onPressed: _enviando ? null : () => _ejecutarDirecta(() => widget.e.iniciar(o.id)),
        icon: const Icon(Icons.play_arrow_rounded, size: 18),
        label: const Text('Retomar en proceso'),
      ));
    }
    if (puedeTrab && o.flujoEstado == 'en_proceso') {
      if (o.enPausa) {
        btns.add(FilledButton.icon(
          key: const ValueKey('jr_hoja_reanudar'),
          style: FilledButton.styleFrom(backgroundColor: tVerde, foregroundColor: Colors.white),
          onPressed: _enviando ? null : () => _ejecutarDirecta(() => widget.e.reanudar(o.id)),
          icon: const Icon(Icons.play_arrow_rounded, size: 18),
          label: const Text('Reanudar proceso'),
        ));
      } else {
        btns.add(OutlinedButton.icon(
          key: const ValueKey('jr_hoja_pausar'),
          style: OutlinedButton.styleFrom(foregroundColor: tAmbar, side: BorderSide(color: tAmbar)),
          onPressed: _enviando ? null : () => setState(() => _subAccion = 'pausar'),
          icon: const Icon(Icons.pause_rounded, size: 18),
          label: const Text('Pausar proceso'),
        ));
        btns.add(OutlinedButton.icon(
          key: const ValueKey('jr_hoja_discutir'),
          onPressed: _enviando ? null : () => setState(() => _subAccion = 'discutir'),
          icon: const Icon(Icons.forum_outlined, size: 18),
          label: const Text('Discutir'),
        ));
      }
      btns.add(FilledButton.icon(
        key: const ValueKey('jr_hoja_revision'),
        style: FilledButton.styleFrom(backgroundColor: _teal, foregroundColor: Colors.white),
        onPressed: _enviando ? null : () => setState(() => _subAccion = 'revision'),
        icon: const Icon(Icons.fact_check_outlined, size: 18),
        label: const Text('Enviar a revisión'),
      ));
    }
    if (puedeAprob && o.flujoEstado == 'en_revision') {
      btns.add(FilledButton.icon(
        key: const ValueKey('jr_hoja_finalizar'),
        style: FilledButton.styleFrom(backgroundColor: tVerde, foregroundColor: Colors.white),
        onPressed: _enviando ? null : () => setState(() => _subAccion = 'finalizar'),
        icon: const Icon(Icons.flag_rounded, size: 18),
        label: const Text('Aprobar y finalizar'),
      ));
    }
    if ((puedeAprob || d.puedeResolver) && (o.flujoEstado == 'en_revision' || o.flujoEstado == 'finalizado')) {
      btns.add(FilledButton.icon(
        key: const ValueKey('jr_hoja_devolver'),
        style: FilledButton.styleFrom(backgroundColor: tAmbar, foregroundColor: Colors.white),
        onPressed: _enviando
            ? null
            : () => setState(() {
                  _destinoDevolver = 'en_proceso';
                  _subAccion = 'devolver';
                }),
        icon: const Icon(Icons.undo_rounded, size: 18),
        label: Text(o.flujoEstado == 'finalizado' ? 'Devolver tarea' : 'Devolver'),
      ));
    }
    if (o.conversacion) {
      btns.add(OutlinedButton.icon(
        onPressed: _enviando
            ? null
            : () async {
                await abrirComentarios(context, widget.e.api, tipo: 'observacion', id: o.id, titulo: 'Sugerencia #${o.id}');
                await widget.e.cargar(silencio: true);
              },
        icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
        label: Text(o.comentarios > 0 ? 'Comentarios (${o.comentarios})' : 'Comentar'),
      ));
    }
    return Wrap(spacing: 8, runSpacing: 8, children: btns);
  }

  Widget _subform(Observacion o, DatosObservaciones d) {
    final acc = _subAccion!;
    final (titulo, btnTxt, color, pista) = switch (acc) {
      'aprobar' => ('Aprobar y pasar a Hacer', 'Confirmar aprobación', tVerde, 'Indicaciones para el responsable (opcional)…'),
      'rechazar' => ('Rechazar sugerencia', 'Confirmar rechazo', tRojo, 'Explica el motivo del rechazo…'),
      'discutir' => ('Pasar a Discutir', 'Confirmar Discutir', pal.oscuro(const Color(0xFF0E7490)), 'Qué está confuso o falta definir…'),
      'pausar' => ('Pausar proceso', 'Pausar ahora', tAmbar, 'Motivo (Almuerzo, Reunión, etc.)…'),
      'revision' => ('Enviar a En revisión', 'Confirmar envío a revisión', _teal, 'Qué se hizo o cómo probarlo (opcional)…'),
      'devolver' => ('Devolver tarea', 'Confirmar devolución', tAmbar, 'Indica qué hace falta corregir…'),
      'obs_atender' => ('Marcar observación como atendida', 'Confirmar atendida', tVerde, 'Nota breve de cierre (opcional)…'),
      'obs_convertir' => ('Convertir en Solicitud del tablero', 'Convertir a Solicitud', tAzul, 'Contexto adicional (opcional)…'),
      _ => ('Aprobar y finalizar tarea', 'Confirmar finalización', tVerde, 'Comentario de cierre (opcional)…'),
    };

    return Container(
      key: ValueKey('jr_subform_$acc'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: tHueco, borderRadius: BorderRadius.circular(14), border: Border.all(color: color.withValues(alpha: 0.45))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color)),
          const SizedBox(height: 10),
          if (acc == 'obs_convertir') ...[
            Builder(builder: (_) {
              final secs = d.seccionesCrear.isNotEmpty ? d.seccionesCrear : d.secciones;
              final secAct = secs.where((s) => s.id == _convSecId).firstOrNull ?? (secs.isNotEmpty ? secs.first : null);
              final secVal = secAct?.id;
              final tiposSec = secAct?.tipos ?? const <TipoObs>[];
              final catVal = tiposSec.any((c) => c.id == _convCatId) ? _convCatId : null;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Departamento destino *', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tGris)),
                  const SizedBox(height: 4),
                  SelectorBuscable<int>(
                    llave: const ValueKey('jr_conv_sec'),
                    tituloHoja: 'Departamento destino',
                    placeholderBusqueda: 'Buscar departamento…',
                    valor: secVal,
                    opciones: [for (final s in secs) (s.id, s.nombre)],
                    alElegir: (v) => setState(() {
                      _convSecId = v;
                      final sObj = secs.where((s) => s.id == v).firstOrNull;
                      if (sObj != null && !sObj.tipos.any((t) => t.id == _convCatId)) {
                        _convCatId = null;
                      }
                    }),
                  ),
                  const SizedBox(height: 10),
                  Text('Tipo *', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tGris)),
                  const SizedBox(height: 4),
                  SelectorBuscable<int>(
                    llave: const ValueKey('jr_conv_cat'),
                    tituloHoja: 'Elegir tipo',
                    placeholderBusqueda: 'Buscar tipo…',
                    valor: catVal,
                    hintTexto: tiposSec.isEmpty ? 'Sin tipos en este departamento' : 'Selecciona el tipo…',
                    habilitado: tiposSec.isNotEmpty,
                    opciones: [for (final c in tiposSec) (c.id, c.nombre)],
                    alElegir: (v) => setState(() => _convCatId = v),
                  ),
                  const SizedBox(height: 10),
                ],
              );
            }),
          ],
          if (acc == 'devolver') ...[
            Builder(builder: (_) {
              final opciones = <(String, String)>[
                ('en_proceso', 'En proceso'),
                ('por_hacer', 'Hacer'),
                ('en_discusion', 'Discutir'),
                if (o.flujoEstado == 'finalizado') ('en_revision', 'En revisión'),
              ];
              final valor = opciones.any((x) => x.$1 == _destinoDevolver) ? _destinoDevolver : 'en_proceso';
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Devolver a fase', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tGris)),
                  const SizedBox(height: 4),
                  DropdownButtonFormField<String>(
                    key: const ValueKey('jr_devolver_destino'),
                    initialValue: valor,
                    isExpanded: true,
                    decoration: InputDecoration(filled: true, fillColor: tPapel, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                    items: [for (final op in opciones) DropdownMenuItem<String>(value: op.$1, child: Text(op.$2))],
                    onChanged: (v) => setState(() => _destinoDevolver = v ?? 'en_proceso'),
                  ),
                  const SizedBox(height: 10),
                ],
              );
            }),
          ],
          if (acc == 'pausar') ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final mot in const ['Almuerzo', 'Reunión', 'Urgencia'])
                  ActionChip(
                    label: Text(mot),
                    onPressed: _enviando ? null : () => _ejecutarDirecta(() => widget.e.pausar(o.id, motivo: mot)),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          if (acc == 'aprobar') ...[
            Builder(builder: (_) {
              final respsSec = d.responsablesDeSeccion(o.seccionId);
              if (respsSec.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Responsable (opcional)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tGris)),
                  const SizedBox(height: 4),
                  DropdownButtonFormField<int?>(
                    initialValue: respsSec.any((x) => x.id == _devSel) ? _devSel : null,
                    isExpanded: true,
                    decoration: InputDecoration(filled: true, fillColor: tPapel, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                    items: [
                      const DropdownMenuItem<int?>(value: null, child: Text('Libre para el equipo', overflow: TextOverflow.ellipsis)),
                      for (final dv in respsSec) DropdownMenuItem<int?>(value: dv.id, child: Text(dv.nombre, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => setState(() => _devSel = v),
                  ),
                  const SizedBox(height: 10),
                ],
              );
            }),
            Text('Prioridad', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tGris)),
            const SizedBox(height: 4),
            DropdownButtonFormField<String>(
              initialValue: _prioSel,
              isExpanded: true,
              decoration: InputDecoration(filled: true, fillColor: tPapel, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
              items: [for (final p in prioridadesObs) DropdownMenuItem(value: p, child: Text(nombrePrioridadObs[p]!))],
              onChanged: (v) => setState(() => _prioSel = v ?? 'media'),
            ),
            const SizedBox(height: 10),
          ],
          TextField(
            key: const ValueKey('jr_subform_nota'),
            controller: _nota,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(
              hintText: pista,
              filled: true,
              fillColor: tPapel,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
          if (acc == 'revision') ...[
            const SizedBox(height: 10),
            Text('Evidencia opcional (hasta 4 fotos: ${_fotosRev.length}/4)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tGris)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < _fotosRev.length; i++)
                  Stack(
                    children: [
                      ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.file(_fotosRev[i], width: 64, height: 64, fit: BoxFit.cover)),
                      Positioned(
                        right: 2,
                        top: 2,
                        child: GestureDetector(
                          onTap: () => setState(() => _fotosRev.removeAt(i)),
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: const BoxDecoration(color: Color(0xCC0F172A), shape: BoxShape.circle),
                            child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                if (_fotosRev.length < 4) ...[
                  OutlinedButton.icon(
                    key: const ValueKey('jr_rev_camara'),
                    onPressed: _enviando ? null : () => _agregarFotosRev(ImageSource.camera),
                    icon: const Icon(Icons.photo_camera_rounded, size: 18),
                    label: const Text('Cámara'),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('jr_rev_galeria'),
                    onPressed: _enviando ? null : () => _agregarFotosRev(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library_rounded, size: 18),
                    label: const Text('Galería'),
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _enviando
                      ? null
                      : () => setState(() {
                            _subAccion = null;
                            _error = null;
                          }),
                  child: const Text('Cancelar'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: FilledButton(
                  key: const ValueKey('jr_subform_ok'),
                  style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white),
                  onPressed: _enviando ? null : () => _ejecutarSubAccion(o),
                  child: Text(_enviando ? 'Guardando…' : btnTxt, style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Pequeños widgets auxiliares limpios ──

class _TarjetaObservacionLigera extends StatelessWidget {
  const _TarjetaObservacionLigera({
    required this.o,
    required this.d,
    required this.alVer,
    required this.alAccion,
  });

  final Observacion o;
  final DatosObservaciones d;
  final VoidCallback alVer;
  final ValueChanged<String> alAccion;

  @override
  Widget build(BuildContext context) {
    final aut = d.persona(o.autor);
    final destUsr = o.destinatarioUserId != null ? d.persona(o.destinatarioUserId!) : null;
    final abierta = o.flujoEstado != 'obs_atendida';
    final puedeGest = o.puedeGestionarObs;
    final esAutor = o.autor == d.yo;

    return Container(
      key: ValueKey('jr_card_${o.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: tPapel, borderRadius: BorderRadius.circular(15), border: Border.all(color: tLinea), boxShadow: tSombra),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: alVer,
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 5,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('#${o.id}${o.categoria.isNotEmpty ? ' · ${o.categoria}' : ''}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: tGris2)),
                  _Badge('📌 Observación', (tono: _teal, velo: _tealVelo)),
                  if (destUsr != null) _Badge('👤 ${destUsr.nombre}', (tono: _teal, velo: _tealVelo)),
                  if (o.seccion.isNotEmpty) _ChipSeccionBadge(nombre: o.seccion, colorHex: o.seccionColor),
                  _Badge(nombrePrioridadObs[o.prioridad] ?? 'Media', _tonoPrio(o.prioridad)),
                  _Badge(o.flujoLabel, _tonoFase(o.flujoEstado)),
                ],
              ),
              const SizedBox(height: 6),
              Text(o.descripcion, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: tTinta, height: 1.3)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 4,
                children: [
                  Text('De ${aut.nombre}', style: TextStyle(fontSize: 12, color: tGris, fontWeight: FontWeight.w600)),
                  if (destUsr != null) Text('→ Para ${destUsr.nombre}', style: TextStyle(fontSize: 12, color: tTinta2, fontWeight: FontWeight.w700)),
                ],
              ),
              if (abierta && (puedeGest || esAutor)) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (o.flujoEstado == 'obs_pendiente' && puedeGest)
                      _BtnMini(llave: ValueKey('jr_acc_obs_vista_${o.id}'), texto: '👁 Vista', color: tAzul, claro: true, alTocar: () => alAccion('obs_vista')),
                    _BtnMini(llave: ValueKey('jr_acc_obs_atender_${o.id}'), texto: '✓ Atendida', color: tVerde, alTocar: () => alAccion('obs_atender')),
                    _BtnMini(llave: ValueKey('jr_acc_obs_convertir_${o.id}'), texto: '📋 A Solicitud', color: tAzul, alTocar: () => alAccion('obs_convertir')),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EncabezadoSeccion extends StatelessWidget {
  const _EncabezadoSeccion(this.texto);
  final String texto;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(texto, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: tTinta2)),
      );
}

class _CajaVacia extends StatelessWidget {
  const _CajaVacia(this.titulo, this.texto);
  final String titulo;
  final String texto;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        decoration: BoxDecoration(color: tPapel, borderRadius: BorderRadius.circular(14), border: Border.all(color: tLinea)),
        child: Column(
          children: [
            Text(titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: tTinta)),
            const SizedBox(height: 4),
            Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: tGris)),
          ],
        ),
      );
}

class _Badge extends StatelessWidget {
  const _Badge(this.texto, this.tono);
  final String texto;
  final ({Color tono, Color velo}) tono;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: tono.velo, borderRadius: BorderRadius.circular(999)),
        child: Text(texto, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: tono.tono)),
      );
}

class _ChipFiltro extends StatelessWidget {
  const _ChipFiltro({this.llave, required this.texto, this.conteo, required this.activo, required this.alTocar});
  final Key? llave;
  final String texto;
  final int? conteo;
  final bool activo;
  final VoidCallback alTocar;
  @override
  Widget build(BuildContext context) => GestureDetector(
        key: llave,
        onTap: alTocar,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: activo ? tAzul : tPapel,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: activo ? tAzul : tLinea),
          ),
          alignment: Alignment.center,
          child: Text(
            conteo == null ? texto : '$texto ($conteo)',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: activo ? Colors.white : tGris),
          ),
        ),
      );
}

class _BtnMini extends StatelessWidget {
  const _BtnMini({this.llave, required this.texto, required this.color, this.claro = false, required this.alTocar});
  final Key? llave;
  final String texto;
  final Color color;
  final bool claro;
  final VoidCallback alTocar;
  @override
  Widget build(BuildContext context) => GestureDetector(
        key: llave,
        onTap: alTocar,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: claro ? color.withValues(alpha: 0.12) : color,
            borderRadius: BorderRadius.circular(9),
            border: claro ? Border.all(color: color.withValues(alpha: 0.35)) : null,
          ),
          child: Text(texto, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: claro ? color : Colors.white)),
        ),
      );
}

class _KpiCard extends StatelessWidget {
  const _KpiCard(this.titulo, this.valor, {this.sub, this.color});
  final String titulo;
  final String valor;
  final String? sub;
  final Color? color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: tPapel, borderRadius: BorderRadius.circular(14), border: Border.all(color: tLinea)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: tGris)),
            Text(valor, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: color ?? tTinta, fontFeatures: tTabular)),
            if (sub != null) Text(sub!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: tGris2)),
          ],
        ),
      );
}

class _MiniDato extends StatelessWidget {
  const _MiniDato(this.lbl, this.val, {this.color});
  final String lbl;
  final String val;
  final Color? color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: tHueco, borderRadius: BorderRadius.circular(8)),
        child: Text('$lbl: $val', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color ?? tTinta2, fontFeatures: tTabular)),
      );
}

class _CajaFase extends StatelessWidget {
  const _CajaFase(this.lbl, this.fecha);
  final String lbl;
  final String fecha;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(color: tHueco, borderRadius: BorderRadius.circular(10), border: Border.all(color: tLinea)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(lbl, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: tGris2)),
            Text(fecha, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: tTinta, fontFeatures: tTabular)),
          ],
        ),
      );
}

class _TiraFotos extends StatelessWidget {
  const _TiraFotos({required this.fotos, required this.titulo, this.lado = 78});
  final List<String> fotos;
  final String titulo;
  final double lado;
  @override
  Widget build(BuildContext context) => SizedBox(
        height: lado,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: fotos.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (context, i) => GestureDetector(
            onTap: () => verImagenes(context, [for (final f in fotos) NetworkImage(urlDelSitio(f))], inicial: i, titulo: titulo),
            child: ClipRRect(borderRadius: BorderRadius.circular(10), child: FotoDeRed(urlDelSitio(fotos[i]), ancho: lado, alto: lado)),
          ),
        ),
      );
}
