import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import '../ui/flujo_caja_ui.dart';
import 'ubicaciones_panel_hojas.dart';

/// Tarjeta «Ubicaciones» en la cuadrícula de Mi panel (`#db_ubicaciones_usuarios`).
/// Pide `GET /mi-panel/ubicaciones-usuarios/resumen` con caché offline para no demorar el panel.
class BotonUbicacionesPanel extends StatefulWidget {
  const BotonUbicacionesPanel({
    super.key,
    required this.api,
    required this.alTocar,
    this.vez,
  });

  final Api api;
  final VoidCallback alTocar;
  final Object? vez;

  @override
  State<BotonUbicacionesPanel> createState() => _BotonUbicacionesPanelState();
}

class _BotonUbicacionesPanelState extends State<BotonUbicacionesPanel> {
  Map<String, dynamic>? _resumen;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void didUpdateWidget(covariant BotonUbicacionesPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.vez != widget.vez) _cargar();
  }

  Future<void> _cargar() async {
    if (_resumen == null) {
      final cache = await widget.api.leerCache('/mi-panel/ubicaciones-usuarios/resumen');
      if (cache != null && mounted && _resumen == null) {
        setState(() => _resumen = cache);
      }
    }
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/ubicaciones-usuarios/resumen'));
      if (mounted) setState(() => _resumen = r);
    } catch (_) {
      // Conserva caché o texto genérico sin afectar Mi panel.
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _resumen;
    final sedes = r == null ? null : aInt(r['ubicaciones_total']);
    final fijas = r == null ? 0 : aInt(r['usuarios_con_ubicacion_fija']);
    final todas = r == null ? 0 : aInt(r['usuarios_todas_ubicaciones']);
    final sin = r == null ? 0 : aInt(r['usuarios_sin_ubicacion']);
    final sub = r == null
        ? 'Sedes y usuarios'
        : '${fijas + todas} con sede${sin > 0 ? ' · $sin sin sede' : ''}';

    return Material(
      color: pal.tarjeta,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: widget.alTocar,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: pal.claro(const Color(0xFFE7E9EC))),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: pal.claro(const Color(0xFFE0E7FF)),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text('🏢', style: TextStyle(fontSize: 20)),
                  ),
                  const Spacer(),
                  if (sedes != null)
                    Text(
                      '$sedes',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: pal.tinta,
                        fontFeatures: fcTabular,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Ubicaciones de colaboradores',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.18),
              ),
              const SizedBox(height: 2),
              Text(
                sub,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: pal.gris, fontFeatures: fcTabular, height: 1.25),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dashboard nativo «Ubicaciones» en Mi panel (`UbicacionesUsuariosChatController`).
/// Diseñado con Apple HIG + Liquid Glass: barra superior translúcida, tarjetas opacas
/// Inset Grouped, control segmentado de texto + conteo y hojas modales enfocadas.
class UbicacionesPanelPantalla extends StatefulWidget {
  const UbicacionesPanelPantalla({super.key, required this.api, this.selectorLogo});

  final Api api;

  /// Permite inyectar un selector de archivo determinístico en pruebas de widget.
  final Future<File?> Function()? selectorLogo;

  @override
  State<UbicacionesPanelPantalla> createState() => _UbicacionesPanelPantallaState();
}

enum _TabUbic { ubicaciones, colaboradores }

class _UbicacionesPanelPantallaState extends State<UbicacionesPanelPantalla> {
  final _scrollCtrl = ScrollController();
  final _buscCtrl = TextEditingController();
  final _datosNotifier = ValueNotifier<Map<String, dynamic>>({});

  _TabUbic _tab = _TabUbic.ubicaciones;
  String _filtroUbic = 'todas'; // 'todas' | 'con' | 'sin' | 'ciudad:<Nombre>'
  String _filtroUsr = 'todos'; // 'todos' | 'fijas' | 'todas_sedes' | 'sin'
  bool _puedeGestionar = false;
  bool _cargando = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _datosNotifier.addListener(_alCambiarDatos);
    _cargarInicio();
  }

  @override
  void dispose() {
    _datosNotifier.removeListener(_alCambiarDatos);
    _datosNotifier.dispose();
    _scrollCtrl.dispose();
    _buscCtrl.dispose();
    super.dispose();
  }

  void _alCambiarDatos() {
    if (mounted) setState(() {});
  }

  Future<void> _cargarInicio() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    final cache = await widget.api.leerCache('/mi-panel/ubicaciones-usuarios/inicio');
    if (cache != null && mounted && _datosNotifier.value.isEmpty) {
      _aplicarInicio(cache);
    }
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/ubicaciones-usuarios/inicio', query: {'con_datos': '1'}));
      if (!mounted) return;
      _aplicarInicio(r);
      setState(() => _cargando = false);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        if (_datosNotifier.value.isEmpty) {
          _error = e.sinRed ? '${e.avisoCorto}. Desliza para reintentar.' : e.mensaje;
        }
      });
    }
  }

  void _aplicarInicio(Map<String, dynamic> r) {
    final cfg = aMapa(r['config']);
    final ini = aMapa(r['datos_iniciales']);
    if (cfg.containsKey('puede_gestionar')) {
      _puedeGestionar = aBool(cfg['puede_gestionar']);
    } else if (ini.containsKey('puede_gestionar')) {
      _puedeGestionar = aBool(ini['puede_gestionar']);
    }
    if (ini.isNotEmpty) {
      _datosNotifier.value = ini;
    }
  }

  Future<void> _refrescar() async {
    setState(() => _cargando = true);
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/ubicaciones-usuarios/datos'));
      if (!mounted) return;
      if (r.containsKey('puede_gestionar')) {
        _puedeGestionar = aBool(r['puede_gestionar']);
      }
      _datosNotifier.value = r;
      setState(() {
        _cargando = false;
        _error = null;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _cargando = false);
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.sinRed ? e.avisoCorto : e.mensaje)));
    }
  }

  void _abrirDetalle(int locId) {
    if (locId <= 0) return;
    mostrarHojaDetalleUbicacion(
      context,
      api: widget.api,
      datosNotifier: _datosNotifier,
      locationId: locId,
      puedeGestionar: _puedeGestionar,
      selectorLogo: widget.selectorLogo,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final datos = _datosNotifier.value;
    final res = aMapa(datos['resumen']);
    final totU = aInt(res['ubicaciones_total']);
    final totUsr = aInt(res['usuarios_total']);
    final fijas = aInt(res['usuarios_con_ubicacion_fija']);
    final todas = aInt(res['usuarios_todas_ubicaciones']);
    final sinU = aInt(res['usuarios_sin_ubicacion']);
    final subtitulo = datos.isEmpty ? 'Cargando ubicaciones y usuarios...' : '$totU ubicaciones · $totUsr usuarios activos';

    return Scaffold(
      backgroundColor: p.bg,
      body: Stack(
        children: [
          Column(
            children: [
              // Capa funcional Liquid Glass (Apple HIG): barra de navegación + control segmentado
              FcBarraCristal(
                bordeInferior: true,
                padding: EdgeInsets.fromLTRB(8, MediaQuery.paddingOf(context).top + 6, 12, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Semantics(
                          button: true,
                          label: 'Volver a Mi panel',
                          child: FcToque(
                            alTocar: () => Navigator.of(context).pop(),
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              child: Icon(Icons.arrow_back_ios_new_rounded, size: 20, color: p.label),
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Ubicaciones de colaboradores',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: p.label, letterSpacing: -0.3),
                              ),
                              Text(
                                subtitulo,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.label2, fontFeatures: fcTabular),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: FcControlSegmentado<_TabUbic>(
                        valor: _tab,
                        alto: 36,
                        tamanoLetra: 13,
                        opciones: [
                          (valor: _TabUbic.ubicaciones, etiqueta: 'Ubicaciones', badge: totU),
                          (valor: _TabUbic.colaboradores, etiqueta: 'Colaboradores', badge: totUsr),
                        ],
                        alCambiar: (v) {
                          if (_tab == v) return;
                          HapticFeedback.selectionClick();
                          setState(() => _tab = v);
                          if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
                        },
                      ),
                    ),
                    if (_cargando)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: LinearProgressIndicator(minHeight: 2),
                      ),
                  ],
                ),
              ),

              // Capa de contenido opaca (iOS Inset Grouped)
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _refrescar,
                  child: _error != null && datos.isEmpty
                      ? ListView(
                          padding: const EdgeInsets.all(24),
                          children: [
                            const SizedBox(height: 48),
                            Icon(Icons.cloud_off_rounded, size: 42, color: p.label3),
                            const SizedBox(height: 12),
                            Text(_error!, textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, color: p.label2)),
                            const SizedBox(height: 16),
                            Center(
                              child: FcToque(
                                alTocar: _cargarInicio,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                                  decoration: BoxDecoration(color: p.tint, borderRadius: BorderRadius.circular(999)),
                                  child: const Text('Reintentar', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                                ),
                              ),
                            ),
                          ],
                        )
                      : ListView(
                          controller: _scrollCtrl,
                          padding: EdgeInsets.fromLTRB(14, 12, 14, MediaQuery.paddingOf(context).bottom + (_puedeGestionar ? 92 : 28)),
                          children: [
                            // Tarjeta de resumen, buscador y chips de alcance
                            FcGrupo(
                              padding: const EdgeInsets.all(15),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    alignment: WrapAlignment.spaceBetween,
                                    children: [
                                      RichText(
                                        text: TextSpan(
                                          children: [
                                            TextSpan(
                                              text: datos.isEmpty ? '— ' : '${_tab == _TabUbic.ubicaciones ? totU : totUsr} ',
                                              style: TextStyle(
                                                fontSize: 28,
                                                fontWeight: FontWeight.w800,
                                                color: p.label,
                                                fontFeatures: fcTabular,
                                                letterSpacing: -0.6,
                                              ),
                                            ),
                                            TextSpan(
                                              text: _tab == _TabUbic.ubicaciones ? 'ubicaciones activas' : 'usuarios activos',
                                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.label2),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (datos.isNotEmpty)
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: [
                                            UbicSello('$fijas con sede fija', fondo: p.tintSoft, color: p.tint),
                                            UbicSello('$todas en todas', fondo: ubicPurpuraSoft(p), color: ubicPurpuraInk(p)),
                                            if (sinU > 0)
                                              UbicSello(
                                                '$sinU ${_tab == _TabUbic.ubicaciones ? 'sin sede' : 'sin ubicación'}',
                                                fondo: p.orangeSoft,
                                                color: p.orangeInk,
                                              ),
                                          ],
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: _buscCtrl,
                                    onChanged: (_) => setState(() {}),
                                    style: TextStyle(fontSize: 14.5, color: p.label),
                                    decoration: InputDecoration(
                                      hintText: 'Buscar ubicación, ciudad, colaborador o usuario...',
                                      hintStyle: TextStyle(fontSize: 13.5, color: p.label3),
                                      prefixIcon: Icon(Icons.search_rounded, size: 19, color: p.label2),
                                      suffixIcon: _buscCtrl.text.isNotEmpty
                                          ? IconButton(
                                              tooltip: 'Limpiar búsqueda',
                                              icon: Icon(Icons.close_rounded, size: 18, color: p.label2),
                                              onPressed: () {
                                                _buscCtrl.clear();
                                                setState(() {});
                                              },
                                            )
                                          : null,
                                      isDense: true,
                                      filled: true,
                                      fillColor: p.card2,
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide.none),
                                    ),
                                  ),
                                  if (datos.isNotEmpty) ...[
                                    const SizedBox(height: 10),
                                    _construirChips(p, res),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),

                            if (datos.isEmpty)
                              _EsqueletoUbicaciones(p: p)
                            else if (_tab == _TabUbic.ubicaciones)
                              _construirVistaUbicaciones(p, datos)
                            else
                              _construirVistaColaboradores(p, datos),
                          ],
                        ),
                ),
              ),
            ],
          ),

          // Único botón primario prominente flotante (Apple HIG: color budget = 1 acción primaria)
          if (_puedeGestionar && datos.isNotEmpty)
            Positioned(
              left: 16,
              right: 16,
              bottom: MediaQuery.paddingOf(context).bottom + 14,
              child: Center(
                child: FcToque(
                  alTocar: () => mostrarHojaAgregarAUbicacion(
                    context,
                    api: widget.api,
                    datosNotifier: _datosNotifier,
                  ),
                  child: Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    decoration: BoxDecoration(
                      color: p.tint,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [BoxShadow(color: p.tint.withValues(alpha: 0.34), blurRadius: 16, offset: const Offset(0, 6))],
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add_rounded, size: 20, color: Colors.white),
                        SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Asignar a ubicación',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _construirChips(FcPaleta p, Map<String, dynamic> res) {
    if (_tab == _TabUbic.ubicaciones) {
      final ciudades = (res['ciudades'] is List ? res['ciudades'] as List : const []).map((e) => aMapa(e)).toList();
      final chips = <({String k, String t, int n, bool alerta})>[
        (k: 'todas', t: 'Todas', n: aInt(res['ubicaciones_total']), alerta: false),
        (k: 'con', t: 'Con personal', n: aInt(res['ubicaciones_con_asignados']), alerta: false),
        (k: 'sin', t: 'Sin personal', n: aInt(res['ubicaciones_sin_asignados']), alerta: false),
        for (final c in ciudades)
          if (txt(c, 'nombre').isNotEmpty)
            (k: 'ciudad:${txt(c, 'nombre')}', t: txt(c, 'nombre'), n: aInt(c['total']), alerta: false),
      ];
      return SizedBox(
        key: const Key('ubicaciones_chips'),
        height: 36,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: chips.length,
          separatorBuilder: (_, __) => const SizedBox(width: 6),
          itemBuilder: (_, i) {
            final c = chips[i];
            final on = _filtroUbic == c.k;
            return _ChipConteo(
              etiqueta: c.t,
              conteo: c.n,
              activo: on,
              alerta: c.alerta,
              p: p,
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _filtroUbic = c.k);
              },
            );
          },
        ),
      );
    }

    final sinU = aInt(res['usuarios_sin_ubicacion']);
    final chips = <({String k, String t, int n, bool alerta})>[
      (k: 'todos', t: 'Todos', n: aInt(res['usuarios_total']), alerta: false),
      (k: 'fijas', t: 'Con sede fija', n: aInt(res['usuarios_con_ubicacion_fija']), alerta: false),
      (k: 'todas_sedes', t: 'Todas las sedes', n: aInt(res['usuarios_todas_ubicaciones']), alerta: false),
      (k: 'sin', t: 'Sin ubicación', n: sinU, alerta: sinU > 0),
    ];
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: chips.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, i) {
          final c = chips[i];
          final on = _filtroUsr == c.k;
          return _ChipConteo(
            etiqueta: c.t,
            conteo: c.n,
            activo: on,
            alerta: c.alerta,
            p: p,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _filtroUsr = c.k);
            },
          );
        },
      ),
    );
  }

  Widget _construirVistaUbicaciones(FcPaleta p, Map<String, dynamic> datos) {
    final lista = (datos['ubicaciones'] is List ? datos['ubicaciones'] as List : const []).map((e) => aMapa(e)).toList();
    final qn = ubicNormalizar(_buscCtrl.text);

    final filtradas = lista.where((u) {
      final totA = aInt(u['total_asignados']);
      if (_filtroUbic == 'con' && totA == 0) return false;
      if (_filtroUbic == 'sin' && totA > 0) return false;
      if (_filtroUbic.startsWith('ciudad:') && txt(u, 'ciudad') != _filtroUbic.substring(7)) return false;
      if (qn.isNotEmpty) {
        final hay = ubicNormalizar('${txt(u, 'nombre')} ${txt(u, 'ciudad')} ${txt(u, 'codigo')} ${txt(u, 'lider_nombre')}');
        if (!hay.contains(qn)) {
          final asig = (u['asignados'] is List ? u['asignados'] as List : const []).map((e) => aMapa(e));
          final enGente = asig.any((per) {
            final t = ubicNormalizar(
              '${txt(per, 'nombre_completo')} ${txt(per, 'username')} ${txt(per, 'cedula')} ${txt(per, 'cargo')} ${txt(per, 'rol')}',
            );
            return t.contains(qn);
          });
          if (!enGente) return false;
        }
      }
      return true;
    }).toList();

    if (filtradas.isEmpty) {
      return FcGrupo(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
        child: Column(
          children: [
            Icon(Icons.storefront_outlined, size: 34, color: p.label3),
            const SizedBox(height: 8),
            Text('Sin ubicaciones', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.label)),
            const SizedBox(height: 4),
            Text('No hay ubicaciones que coincidan con este filtro.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: p.label2)),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (_, box) {
        final dosCols = box.maxWidth >= 620;
        if (!dosCols) {
          return Column(
            children: [
              for (var i = 0; i < filtradas.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _TarjetaUbicacion(
                  api: widget.api,
                  ubicacion: filtradas[i],
                  p: p,
                  onTap: () => _abrirDetalle(aInt(filtradas[i]['id'])),
                ),
              ],
            ],
          );
        }
        final filas = <Widget>[];
        for (var i = 0; i < filtradas.length; i += 2) {
          if (i > 0) filas.add(const SizedBox(height: 12));
          filas.add(
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _TarjetaUbicacion(
                    api: widget.api,
                    ubicacion: filtradas[i],
                    p: p,
                    onTap: () => _abrirDetalle(aInt(filtradas[i]['id'])),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: i + 1 < filtradas.length
                      ? _TarjetaUbicacion(
                          api: widget.api,
                          ubicacion: filtradas[i + 1],
                          p: p,
                          onTap: () => _abrirDetalle(aInt(filtradas[i + 1]['id'])),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          );
        }
        return Column(children: filas);
      },
    );
  }

  Widget _construirVistaColaboradores(FcPaleta p, Map<String, dynamic> datos) {
    final usuarios = (datos['usuarios'] is List ? datos['usuarios'] as List : const []).map((e) => aMapa(e)).toList();
    final qn = ubicNormalizar(_buscCtrl.text);

    final filtrados = usuarios.where((u) {
      final todas = aBool(u['acceso_todas']);
      final sedes = u['ubicaciones'] is List ? u['ubicaciones'] as List : const [];
      if (_filtroUsr == 'fijas' && (todas || sedes.isEmpty)) return false;
      if (_filtroUsr == 'todas_sedes' && !todas) return false;
      if (_filtroUsr == 'sin' && (todas || sedes.isNotEmpty)) return false;
      if (qn.isNotEmpty) {
        final nombresSedes = sedes.map((s) => txt(aMapa(s), 'nombre')).join(' ');
        final hay = ubicNormalizar(
          '${txt(u, 'nombre_completo')} ${txt(u, 'username')} ${txt(u, 'cedula')} ${txt(u, 'cargo')} ${txt(u, 'rol')} $nombresSedes',
        );
        if (!hay.contains(qn)) return false;
      }
      return true;
    }).toList();

    if (filtrados.isEmpty) {
      return FcGrupo(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
        child: Column(
          children: [
            Icon(Icons.group_off_outlined, size: 34, color: p.label3),
            const SizedBox(height: 8),
            Text('Sin resultados', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.label)),
            const SizedBox(height: 4),
            Text('No hay usuarios que coincidan con este filtro.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: p.label2)),
          ],
        ),
      );
    }

    return FcGrupo(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Column(
        children: [
          for (var i = 0; i < filtrados.length; i++) ...[
            if (i > 0) Divider(height: 1, color: p.sep.withValues(alpha: 0.35)),
            _FilaDirectorioColaborador(
              api: widget.api,
              usuario: filtrados[i],
              puedeGestionar: _puedeGestionar,
              p: p,
              alTocarUbicacion: _abrirDetalle,
              alEditarSedes: () => mostrarHojaEditarSedesUsuario(
                context,
                api: widget.api,
                datosNotifier: _datosNotifier,
                usuario: filtrados[i],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Piezas visuales de la pantalla principal ──

class _TarjetaUbicacion extends StatelessWidget {
  const _TarjetaUbicacion({
    required this.api,
    required this.ubicacion,
    required this.p,
    required this.onTap,
  });

  final Api api;
  final Map<String, dynamic> ubicacion;
  final FcPaleta p;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final nombre = txt(ubicacion, 'nombre');
    final ciudad = txt(ubicacion, 'ciudad');
    final codigo = txt(ubicacion, 'codigo');
    final lider = txt(ubicacion, 'lider_nombre');
    final asig = (ubicacion['asignados'] is List ? ubicacion['asignados'] as List : const []).map((e) => aMapa(e)).toList();
    final totA = aInt(ubicacion['total_asignados']);

    final subPartes = <String>[
      if (ciudad.isNotEmpty) ciudad,
      if (lider.isNotEmpty)
        'Líder: ${lider.split(' ').first}'
      else if (codigo.isNotEmpty && ubicNormalizar(codigo) != ubicNormalizar(nombre))
        codigo,
    ];

    String resumenNombres = '';
    if (asig.length == 1) {
      resumenNombres = txt(asig.first, 'nombre_completo');
    } else if (asig.length == 2) {
      resumenNombres = '${txt(asig[0], 'nombre_corto')} y ${txt(asig[1], 'nombre_corto')}';
    } else if (asig.length > 2) {
      resumenNombres = '${txt(asig[0], 'nombre_corto')}, ${txt(asig[1], 'nombre_corto')} y ${asig.length - 2} más';
    }

    final visibles = asig.take(4).toList();
    final sobran = asig.length > 4 ? asig.length - 4 : 0;

    return FcToque(
      alTocar: onTap,
      child: FcGrupo(
        padding: const EdgeInsets.all(14),
        radio: 20,
        child: Row(
          children: [
            UbicLogoCaja(
              api: api,
              logoUrl: txt(ubicacion, 'logo_url'),
              iniciales: txt(ubicacion, 'iniciales'),
              size: 52,
              radio: 14,
              conPersonal: totA > 0,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    nombre,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.label),
                  ),
                  if (subPartes.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subPartes.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.label2),
                    ),
                  ],
                  const SizedBox(height: 8),
                  if (asig.isEmpty)
                    Text('Sin usuarios asignados', style: TextStyle(fontSize: 12, color: p.label3))
                  else
                    Row(
                      children: [
                        SizedBox(
                          height: 26,
                          width: (visibles.length + (sobran > 0 ? 1 : 0)) * 18.0 + 8.0,
                          child: Stack(
                            children: [
                              for (var i = 0; i < visibles.length; i++)
                                Positioned(
                                  left: i * 18.0,
                                  child: UbicAvatarUsuario(
                                    api: api,
                                    fotoUrl: txt(visibles[i], 'foto_url'),
                                    iniciales: txt(visibles[i], 'iniciales'),
                                    size: 26,
                                    esAdmin: aBool(visibles[i]['es_admin']),
                                    borde: p.card,
                                  ),
                                ),
                              if (sobran > 0)
                                Positioned(
                                  left: visibles.length * 18.0,
                                  child: Container(
                                    width: 26,
                                    height: 26,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: p.label,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: p.card, width: 2),
                                    ),
                                    child: Text(
                                      '+$sobran',
                                      style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: p.bg, fontFeatures: fcTabular),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            resumenNombres,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.label2),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              constraints: const BoxConstraints(minWidth: 32, minHeight: 28),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: totA > 0 ? p.tintSoft : p.fill,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$totA',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: totA > 0 ? p.tint : p.label2,
                  fontFeatures: fcTabular,
                ),
              ),
            ),
            const SizedBox(width: 2),
            Icon(Icons.chevron_right_rounded, size: 19, color: p.label3),
          ],
        ),
      ),
    );
  }
}

class _FilaDirectorioColaborador extends StatelessWidget {
  const _FilaDirectorioColaborador({
    required this.api,
    required this.usuario,
    required this.puedeGestionar,
    required this.p,
    required this.alTocarUbicacion,
    required this.alEditarSedes,
  });

  final Api api;
  final Map<String, dynamic> usuario;
  final bool puedeGestionar;
  final FcPaleta p;
  final ValueChanged<int> alTocarUbicacion;
  final VoidCallback alEditarSedes;

  @override
  Widget build(BuildContext context) {
    final esAdmin = aBool(usuario['es_admin']);
    final todas = aBool(usuario['acceso_todas']);
    final sedes = (usuario['ubicaciones'] is List ? usuario['ubicaciones'] as List : const []).map((e) => aMapa(e)).toList();
    final meta = [
      if (txt(usuario, 'username').isNotEmpty) '@${txt(usuario, 'username')}',
      txt(usuario, 'cargo').isNotEmpty ? txt(usuario, 'cargo') : txt(usuario, 'rol'),
      if (txt(usuario, 'cedula').isNotEmpty) 'CI ${txt(usuario, 'cedula')}',
    ].where((s) => s.isNotEmpty).join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UbicAvatarUsuario(
            api: api,
            fotoUrl: txt(usuario, 'foto_url'),
            iniciales: txt(usuario, 'iniciales'),
            size: 42,
            esAdmin: esAdmin,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            txt(usuario, 'nombre_completo'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: p.label),
                          ),
                          if (meta.isNotEmpty)
                            Text(
                              meta,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: p.label2, fontFeatures: fcTabular),
                            ),
                        ],
                      ),
                    ),
                    if (puedeGestionar && !esAdmin) ...[
                      const SizedBox(width: 8),
                      FcToque(
                        alTocar: alEditarSedes,
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 34),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(999)),
                          child: Text('Editar sedes', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.label)),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                if (todas)
                  UbicSello(
                    esAdmin ? 'Admin · Todas las ubicaciones' : 'Todas las ubicaciones',
                    fondo: esAdmin ? ubicPurpuraSoft(p) : p.tintSoft,
                    color: esAdmin ? ubicPurpuraInk(p) : p.tint,
                  )
                else if (sedes.isNotEmpty)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final s in sedes)
                        FcToque(
                          alTocar: () => alTocarUbicacion(aInt(s['id'])),
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(4, 3, 9, 3),
                            decoration: BoxDecoration(
                              color: p.card2,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: p.sep.withValues(alpha: 0.35)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                UbicLogoCaja(
                                  api: api,
                                  logoUrl: txt(s, 'logo_url'),
                                  iniciales: txt(s, 'iniciales'),
                                  size: 20,
                                  radio: 999,
                                  conPersonal: true,
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    txt(s, 'nombre'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.label),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  )
                else
                  UbicSello('Sin ubicación asignada', fondo: p.orangeSoft, color: p.orangeInk),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChipConteo extends StatelessWidget {
  const _ChipConteo({
    required this.etiqueta,
    required this.conteo,
    required this.activo,
    required this.alerta,
    required this.p,
    required this.onTap,
  });

  final String etiqueta;
  final int conteo;
  final bool activo;
  final bool alerta;
  final FcPaleta p;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FcToque(
      alTocar: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: activo ? p.label : (alerta ? p.orangeSoft : p.card2),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              etiqueta,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: activo ? p.bg : (alerta ? p.orangeInk : p.label2),
              ),
            ),
            const SizedBox(width: 5),
            Text(
              '$conteo',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: activo ? p.bg.withValues(alpha: 0.85) : (alerta ? p.orangeInk : p.label),
                fontFeatures: fcTabular,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EsqueletoUbicaciones extends StatelessWidget {
  const _EsqueletoUbicaciones({required this.p});

  final FcPaleta p;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < 4; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          Container(
            height: 92,
            decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(20)),
          ),
        ],
      ],
    );
  }
}
