import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../api/cache_offline.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/checkin_piezas.dart';
import '../ui/ficha_comun.dart';
import '../ui/ficha_sugerencia.dart';
import 'revision_gratis.dart';
import 'visor_imagenes.dart';

part 'revision_panel_vistas.dart';

// «Revisión gratis» en Mi panel — rediseño nativo Apple HIG + Liquid Glass + Ley de Pareto 80/20,
// alineado 1:1 con `resources/views/chat/revision_panel.blade.php` y `/api/chat/v1/mi-panel/revision-gratis/*`.

const _base = '/mi-panel/revision-gratis';

/// Clave histórica (`?tab=sugerencias` en la web) usada desde las fichas del chat para abrir directo en Buzón › Sugerencias.
const pestanaSugerencias = 'sugerencias';

const _verdeTaller = Color(0xFF15803D);
const _azulPortal = Color(0xFF1D4ED8);
const _ambarFondo = Color(0xFFFEF3C7);
const _ambarLetra = Color(0xFF92400E);
const _ambarNumero = Color(0xFFB45309);
const _rojoFondo = Color(0xFFFEE2E2);
const _rojoLetra = Color(0xFF991B1B);
const _verdeFondo = Color(0xFFDCFCE7);
const _verdeLetra = Color(0xFF166534);

const _cifrasTabulares = [FontFeature.tabularFigures()];

String _textoDe(ApiError e) => e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;

Widget _fotoCarroPanel(String url, {double ancho = 64, double alto = 48, double radio = 10}) => ClipRRect(
      borderRadius: BorderRadius.circular(radio),
      child: url.isEmpty
          ? Container(
              width: ancho,
              height: alto,
              color: pal.superficie,
              child: Icon(Icons.directions_car_rounded, size: 22, color: pal.gris),
            )
          : FotoDeRed(urlDelSitio(url), ancho: ancho, alto: alto),
    );

/// «Ver en el panel» de la ficha de una sugerencia: abre directamente la pestaña Buzón en la sub-vista Sugerencias.
Future<void> abrirSugerenciasDelPanel(BuildContext context, Api api) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => RevisionPanelPantalla(api: api, pestana: pestanaSugerencias)));

class RevisionPanelPantalla extends StatefulWidget {
  const RevisionPanelPantalla({super.key, required this.api, this.pestana = ''});

  final Api api;

  /// Pestaña inicial solicitada ([pestanaSugerencias] abre Buzón › Sugerencias); vacía abre la primera disponible.
  final String pestana;

  @override
  State<RevisionPanelPantalla> createState() => _RevisionPanelPantallaState();
}

class _RevisionPanelPantallaState extends State<RevisionPanelPantalla> {
  Map<String, dynamic>? _inicio;
  String? _error;
  bool _sinAcceso = false;

  /// Tienda filtrada; 0 = todas las tiendas permitidas.
  int _ubicacion = 0;

  /// Navegación principal en cápsula Liquid Glass: `resumen` | `actividad` | `buzon` | `tiendas`.
  String _tabActiva = 'resumen';
  final Set<String> _visitadas = <String>{};

  /// Sub-vista activa en «Actividad» (`carros` | `ingresos` | `revisiones` | `clientes`).
  String _subActividad = 'carros';
  String _periodoActividad = 'todos';
  int _pulsoActividad = 0;

  /// Sub-vista activa en «Buzón» (`sugerencias` | `pedidos`).
  String _subBuzon = 'sugerencias';
  int _pulsoBuzon = 0;

  /// Contadores del badge de Buzón (sugerencias sin leer + pedidos pendientes).
  int? _nuevasSug;
  int? _nuevasSugResumen;
  int? _pendientesPed;
  int? _pendientesPedResumen;
  int _seqPedidosResumen = 0;

  int get _totalBuzon => (_nuevasSug ?? _nuevasSugResumen ?? 0) + (_pendientesPed ?? _pendientesPedResumen ?? 0);

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  void _aplicarInicio(Map<String, dynamic> r, {bool notificarSinAcceso = true}) {
    final ver = aBool(r['ver']);
    final gestionar = aBool(r['gestionar']);
    var inicial = ver ? 'resumen' : (gestionar ? 'tiendas' : '');
    var subBuzon = 'sugerencias';
    if (widget.pestana == pestanaSugerencias) {
      if (ver) {
        inicial = 'buzon';
        subBuzon = 'sugerencias';
      } else if (notificarSinAcceso) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) avisoCorto(context, 'No tienes acceso a las sugerencias de los clientes.');
        });
      }
    } else if (widget.pestana == 'buzon' && ver) {
      inicial = 'buzon';
    } else if (widget.pestana == 'actividad' && ver) {
      inicial = 'actividad';
    } else if (widget.pestana == 'tiendas' && gestionar) {
      inicial = 'tiendas';
    }
    _inicio = r;
    _tabActiva = inicial;
    _subBuzon = subBuzon;
    _visitadas.clear();
    if (inicial.isNotEmpty) _visitadas.add(inicial);
    if (r.containsKey('sugerencias_nuevas')) _nuevasSugResumen = aInt(r['sugerencias_nuevas']);
    if (r.containsKey('pedidos_pendientes')) _pendientesPedResumen = aInt(r['pedidos_pendientes']);
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    if (_inicio == null) {
      final cache = await widget.api.leerCache('$_base/inicio');
      if (cache != null && mounted && _inicio == null) {
        setState(() => _aplicarInicio(cache, notificarSinAcceso: false));
      }
    }
    try {
      final r = exigirExito(await widget.api.get('$_base/inicio'));
      if (!mounted) return;
      final ver = aBool(r['ver']);
      setState(() => _aplicarInicio(r));
      if (ver) _cargarResumenPedidos();
    } on ApiError catch (e) {
      if (!mounted) return;
      if (_inicio != null && e.sinRed) return;
      setState(() {
        if (e.status == 403 && !e.sinRed) {
          _sinAcceso = true;
        } else {
          _error = _textoDe(e);
        }
      });
    }
  }

  /// Trae en segundo plano el contador de pedidos pendientes para que el badge de Buzón sume sugerencias + pedidos desde la portada.
  Future<void> _cargarResumenPedidos() async {
    final mio = ++_seqPedidosResumen;
    try {
      final q = <String, String>{if (_ubicacion != 0) 'ubicacion': '$_ubicacion', 'desde': '0'};
      final r = exigirExito(await widget.api.get('$_base/pedidos', query: q));
      if (!mounted || mio != _seqPedidosResumen) return;
      if (r.containsKey('pendientes')) {
        setState(() => _pendientesPedResumen = aInt(r['pendientes']));
      }
    } catch (_) {
      // Silencioso: si falla o un mock devuelve vacío, conserva 0 sin interrumpir la vista actual.
    }
  }

  void _cambiarTab(String clave) {
    if (_tabActiva == clave) return;
    HapticFeedback.selectionClick();
    setState(() {
      _tabActiva = clave;
      _visitadas.add(clave);
    });
  }

  void _irAActividad(String sub, {String periodo = 'todos'}) {
    HapticFeedback.selectionClick();
    setState(() {
      _tabActiva = 'actividad';
      _subActividad = sub;
      _periodoActividad = periodo;
      _pulsoActividad++;
      _visitadas.add('actividad');
    });
  }

  void _irABuzon([String sub = 'sugerencias']) {
    HapticFeedback.selectionClick();
    setState(() {
      _tabActiva = 'buzon';
      _subBuzon = sub;
      _pulsoBuzon++;
      _visitadas.add('buzon');
    });
  }

  void _cambiarUbicacion(int nueva) {
    if (_ubicacion == nueva) return;
    setState(() {
      _ubicacion = nueva;
      _nuevasSug = null;
      _nuevasSugResumen = null;
      _pendientesPed = null;
      _pendientesPedResumen = null;
      _visitadas
        ..clear()
        ..add(_tabActiva);
    });
    if (aBool(_inicio?['ver'])) _cargarResumenPedidos();
  }

  Widget _filtroTienda(List<Map<String, dynamic>> ubicaciones) {
    if (ubicaciones.length < 2) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      decoration: BoxDecoration(
        color: pal.barra,
        border: Border(bottom: BorderSide(color: pal.rayaSuave)),
      ),
      child: DropdownButtonFormField<int>(
        key: const ValueKey('rp_tienda'),
        initialValue: _ubicacion,
        isExpanded: true,
        decoration: decoracionCheckin('Tienda', icono: Icons.storefront_rounded),
        items: [
          const DropdownMenuItem(value: 0, child: Text('Todas las tiendas')),
          for (final u in ubicaciones)
            DropdownMenuItem(
              value: aInt(u['id']),
              child: Text(txt(u, 'nombre'), overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (t) => _cambiarUbicacion(t ?? 0),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final i = _inicio;
    if (_sinAcceso) {
      return Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          title: const Text('🔧 Revisión gratis'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Center(child: BotonObservacionCheckin(api: widget.api)),
            ),
          ],
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline_rounded, size: 34, color: pal.gris),
                const SizedBox(height: 12),
                Text(
                  'No tienes acceso al panel',
                  key: const ValueKey('rp_sin_acceso'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta),
                ),
                const SizedBox(height: 4),
                Text(
                  'Pídele a quien administra los roles el permiso de Revisión gratis.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, height: 1.35, color: pal.gris),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (i == null) {
      return Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          title: const Text('🔧 Revisión gratis'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Center(child: BotonObservacionCheckin(api: widget.api)),
            ),
          ],
        ),
        body: CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar),
      );
    }

    final ver = aBool(i['ver']);
    final gestionar = aBool(i['gestionar']);
    final hacer = aBool(i['hacer']);
    final tienePlantilla = aBool(i['plantilla']);
    final ubicaciones = aListaDeMapas(i['ubicaciones']);
    final api = widget.api;

    void abrirPreguntas() => Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => PlantillaRevisionPantalla(api: api, ubicaciones: ubicaciones, tienda: _ubicacion)),
        );

    final botonPreguntas = tienePlantilla
        ? TextButton.icon(
            key: const ValueKey('rp_plantilla'),
            onPressed: abrirPreguntas,
            icon: const Icon(Icons.edit_note_rounded, size: 19),
            label: const Text('Preguntas'),
          )
        : null;

    final q = <String, String>{if (_ubicacion != 0) 'ubicacion': '$_ubicacion'};

    final itemsDock = <_ItemCapsula>[
      if (ver) ...[
        const _ItemCapsula(
          clave: 'resumen',
          etiqueta: 'Resumen',
          icono: Icons.space_dashboard_outlined,
          iconoActivo: Icons.space_dashboard_rounded,
        ),
        const _ItemCapsula(
          clave: 'actividad',
          etiqueta: 'Actividad',
          icono: Icons.directions_car_outlined,
          iconoActivo: Icons.directions_car_filled_rounded,
        ),
        _ItemCapsula(
          clave: 'buzon',
          etiqueta: 'Buzón',
          icono: Icons.inbox_outlined,
          iconoActivo: Icons.inbox_rounded,
          badge: _totalBuzon,
        ),
      ],
      if (gestionar)
        const _ItemCapsula(
          clave: 'tiendas',
          etiqueta: 'Tiendas',
          icono: Icons.qr_code_2_rounded,
          iconoActivo: Icons.qr_code_2_rounded,
        ),
    ];

    if (itemsDock.isEmpty) {
      return Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          title: const Text('🔧 Revisión gratis'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Center(child: BotonObservacionCheckin(api: api)),
            ),
          ],
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: botonPreguntas == null
                ? Text('No tienes permiso para ver Revisión gratis.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: pal.gris))
                : FilledButton.icon(
                    key: const ValueKey('rp_plantilla'),
                    onPressed: abrirPreguntas,
                    icon: const Icon(Icons.edit_note_rounded),
                    label: const Text('Preguntas de la revisión'),
                  ),
          ),
        ),
        floatingActionButton: hacer
            ? FloatingActionButton(
                key: const ValueKey('rp_nueva'),
                tooltip: 'Nueva revisión',
                backgroundColor: _verdeTaller,
                foregroundColor: Colors.white,
                onPressed: () => abrirRevisionGratis(context, api: api),
                child: const Icon(Icons.add_rounded, size: 28),
              )
            : null,
      );
    }

    var idxActivo = itemsDock.indexWhere((x) => x.clave == _tabActiva);
    if (idxActivo < 0) idxActivo = 0;
    final claveActiva = itemsDock[idxActivo].clave;

    Widget construirVista(String clave) {
      if (!_visitadas.contains(clave) && clave != claveActiva) {
        return const SizedBox.shrink();
      }
      return switch (clave) {
        'resumen' => _Resumen(
            key: ValueKey('rp_resumen_$_ubicacion'),
            api: api,
            query: q,
            ubicacion: _ubicacion,
            buzonPendientes: _totalBuzon,
            alDatos: (d) {
              setState(() {
                if (d.containsKey('sugerencias_nuevas')) _nuevasSugResumen = aInt(d['sugerencias_nuevas']);
                if (d.containsKey('pedidos_pendientes')) _pendientesPedResumen = aInt(d['pedidos_pendientes']);
              });
            },
            alIrActividad: _irAActividad,
            alIrBuzon: _irABuzon,
            alElegirTienda: ubicaciones.length >= 2 ? _cambiarUbicacion : null,
          ),
        'actividad' => _ActividadVista(
            key: ValueKey('rp_actividad_$_ubicacion'),
            api: api,
            query: q,
            subInicial: _subActividad,
            periodoInicial: _periodoActividad,
            pulso: _pulsoActividad,
          ),
        'buzon' => _BuzonVista(
            key: ValueKey('rp_buzon_$_ubicacion'),
            api: api,
            query: q,
            subInicial: _subBuzon,
            pulso: _pulsoBuzon,
            sugerenciasSinLeer: _nuevasSug ?? _nuevasSugResumen ?? 0,
            pedidosPendientes: _pendientesPed ?? _pendientesPedResumen ?? 0,
            alNuevasSugerencias: (n) => setState(() => _nuevasSug = n),
            alPendientesPedidos: (n) => setState(() => _pendientesPed = n),
          ),
        'tiendas' => _Tiendas(
            key: const ValueKey('rp_tiendas_vista'),
            api: api,
            alAbrirPlantilla: tienePlantilla ? abrirPreguntas : null,
          ),
        _ => const SizedBox.shrink(),
      };
    }

    final fondoPantalla = pal.pantalla(pal.superficie);

    return Scaffold(
      backgroundColor: fondoPantalla,
      appBar: AppBar(
        title: const Text('🔧 Revisión gratis'),
        actions: [
          Padding(
            padding: EdgeInsets.only(right: botonPreguntas != null ? 4 : 10),
            child: Center(child: BotonObservacionCheckin(api: api, soloIcono: botonPreguntas != null)),
          ),
          if (botonPreguntas != null) botonPreguntas,
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              if (ver && claveActiva != 'tiendas') _filtroTienda(ubicaciones),
              Expanded(
                child: IndexedStack(
                  index: idxActivo,
                  children: [for (final item in itemsDock) construirVista(item.clave)],
                ),
              ),
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _BarraFlotanteLiquidGlass(
              items: itemsDock,
              activa: claveActiva,
              fondoPantalla: fondoPantalla,
              alSeleccionar: _cambiarTab,
              alNuevaRevision: hacer ? () => abrirRevisionGratis(context, api: api) : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _ItemCapsula {
  const _ItemCapsula({
    required this.clave,
    required this.etiqueta,
    required this.icono,
    required this.iconoActivo,
    this.badge = 0,
  });

  final String clave;
  final String etiqueta;
  final IconData icono;
  final IconData iconoActivo;
  final int badge;
}

/// Barra flotante inferior tipo cápsula (Apple HIG Liquid Glass) + FAB independiente a la derecha.
/// Solo aplica translucidez/blur a la capa funcional flotante, con fallback opaco en alto contraste.
class _BarraFlotanteLiquidGlass extends StatelessWidget {
  const _BarraFlotanteLiquidGlass({
    required this.items,
    required this.activa,
    required this.fondoPantalla,
    required this.alSeleccionar,
    this.alNuevaRevision,
  });

  final List<_ItemCapsula> items;
  final String activa;
  final Color fondoPantalla;
  final ValueChanged<String> alSeleccionar;
  final VoidCallback? alNuevaRevision;

  @override
  Widget build(BuildContext context) {
    final altoContraste = MediaQuery.maybeHighContrastOf(context) ?? false;
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final noche = pal.nocturno;

    final rellenoCapsula = altoContraste
        ? pal.tarjeta
        : (noche ? pal.tarjeta.withValues(alpha: 0.78) : Colors.white.withValues(alpha: 0.82));
    final bordeCapsula = altoContraste
        ? pal.tinta.withValues(alpha: 0.45)
        : (noche ? Colors.white.withValues(alpha: 0.14) : const Color(0x180F172A));
    final pastillaActiva = noche ? Colors.white.withValues(alpha: 0.13) : const Color(0x120F172A);
    final colorActivo = pal.oscuro(_verdeTaller);

    Widget contenidoCapsula = DecoratedBox(
      decoration: BoxDecoration(
        color: rellenoCapsula,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: bordeCapsula, width: altoContraste ? 1.5 : 1),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
        child: Row(
          children: [
            for (final item in items)
              Expanded(
                child: _BotonTabCapsula(
                  item: item,
                  activo: item.clave == activa,
                  pastillaActiva: pastillaActiva,
                  colorActivo: colorActivo,
                  quieto: quieto,
                  alTocar: () => alSeleccionar(item.clave),
                ),
              ),
          ],
        ),
      ),
    );

    if (!altoContraste) {
      contenidoCapsula = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: contenidoCapsula,
      );
    }

    return Stack(
      alignment: Alignment.bottomCenter,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    fondoPantalla.withValues(alpha: 0),
                    fondoPantalla.withValues(alpha: 0.76),
                    fondoPantalla,
                  ],
                  stops: const [0, 0.52, 1],
                ),
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Row(
              children: [
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: noche ? 0.34 : 0.10),
                          blurRadius: 24,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: contenidoCapsula,
                    ),
                  ),
                ),
                if (alNuevaRevision != null) ...[
                  const SizedBox(width: 10),
                  Semantics(
                    button: true,
                    label: 'Nueva revisión',
                    child: Tooltip(
                      message: 'Nueva revisión',
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: _verdeTaller.withValues(alpha: noche ? 0.42 : 0.32),
                              blurRadius: 18,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Material(
                          color: _verdeTaller,
                          shape: const CircleBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            key: const ValueKey('rp_nueva'),
                            onTap: alNuevaRevision,
                            child: const SizedBox(
                              width: 56,
                              height: 56,
                              child: Icon(Icons.add_rounded, color: Colors.white, size: 28),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _BotonTabCapsula extends StatelessWidget {
  const _BotonTabCapsula({
    required this.item,
    required this.activo,
    required this.pastillaActiva,
    required this.colorActivo,
    required this.quieto,
    required this.alTocar,
  });

  final _ItemCapsula item;
  final bool activo;
  final Color pastillaActiva;
  final Color colorActivo;
  final bool quieto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final colorTexto = activo ? colorActivo : pal.gris;
    return Semantics(
      button: true,
      selected: activo,
      label: item.badge > 0 ? '${item.etiqueta}, ${item.badge} pendientes' : item.etiqueta,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('rp_tab_${item.clave}'),
          borderRadius: BorderRadius.circular(999),
          onTap: alTocar,
          child: AnimatedContainer(
            duration: quieto ? Duration.zero : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: BoxDecoration(
              color: activo ? pastillaActiva : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(activo ? item.iconoActivo : item.icono, size: 21, color: colorTexto),
                    if (item.badge > 0)
                      Positioned(
                        right: -13,
                        top: -5,
                        child: _NumeroDePestana(item.badge, key: item.clave == 'buzon' ? const ValueKey('rp_sug_nuevas') : null),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  item.etiqueta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: activo ? FontWeight.w800 : FontWeight.w600,
                    color: colorTexto,
                    height: 1.15,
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

/// Control segmentado estilo iOS (pista agrupada + pastilla elevada en la opción seleccionada, objetivos >= 44 dp).
class _SegmentoIos<T> extends StatelessWidget {
  const _SegmentoIos({
    super.key,
    required this.opciones,
    required this.valor,
    required this.alCambiar,
    this.llaveDe,
  });

  final List<({T valor, String texto, int? conteo})> opciones;
  final T valor;
  final ValueChanged<T> alCambiar;
  final Key Function(T valor)? llaveDe;

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final pista = pal.nocturno ? pal.superficie : const Color(0xFFE2E8F0);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: pista,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: [
          for (final o in opciones)
            Expanded(
              child: _SegmentoIosBoton(
                key: llaveDe?.call(o.valor),
                texto: o.texto,
                conteo: o.conteo,
                activo: o.valor == valor,
                quieto: quieto,
                alTocar: () {
                  if (o.valor != valor) {
                    HapticFeedback.selectionClick();
                    alCambiar(o.valor);
                  }
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _SegmentoIosBoton extends StatelessWidget {
  const _SegmentoIosBoton({
    super.key,
    required this.texto,
    required this.activo,
    required this.quieto,
    required this.alTocar,
    this.conteo,
  });

  final String texto;
  final int? conteo;
  final bool activo;
  final bool quieto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: activo,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: alTocar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: AnimatedContainer(
            duration: quieto ? Duration.zero : const Duration(milliseconds: 170),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            decoration: BoxDecoration(
              color: activo ? pal.tarjeta : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              boxShadow: activo
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: pal.nocturno ? 0.25 : 0.08),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      texto,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: activo ? FontWeight.w800 : FontWeight.w600,
                        color: activo ? pal.tinta : pal.gris,
                      ),
                    ),
                    if (conteo != null && conteo! > 0) ...[
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1),
                        decoration: BoxDecoration(
                          color: _ambarNumero,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          conteo! > 99 ? '99+' : '$conteo',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            fontFeatures: _cifrasTabulares,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Badge numérico de alta legibilidad (>= 5:1 blanco sobre #B45309).
class _NumeroDePestana extends StatelessWidget {
  const _NumeroDePestana(this.n, {super.key});

  final int n;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: n == 1 ? '1 pendiente' : '$n pendientes',
      child: ExcludeSemantics(
        child: Container(
          constraints: const BoxConstraints(minWidth: 19),
          padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1),
          decoration: BoxDecoration(color: _ambarNumero, borderRadius: BorderRadius.circular(10)),
          child: Text(
            n > 99 ? '99+' : '$n',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              height: 1.25,
              color: Colors.white,
              fontFeatures: _cifrasTabulares,
            ),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// PESTAÑA 1: RESUMEN (Ley de Pareto 80/20, cero espacio muerto)
// ═══════════════════════════════════════════════════════════════════════════

class _Resumen extends StatefulWidget {
  const _Resumen({
    super.key,
    required this.api,
    required this.query,
    required this.ubicacion,
    required this.buzonPendientes,
    required this.alIrActividad,
    required this.alIrBuzon,
    this.alDatos,
    this.alElegirTienda,
  });

  final Api api;
  final Map<String, String> query;
  final int ubicacion;
  final int buzonPendientes;
  final ValueChanged<Map<String, dynamic>>? alDatos;
  final void Function(String sub, {String periodo}) alIrActividad;
  final void Function([String sub]) alIrBuzon;
  final ValueChanged<int>? alElegirTienda;

  @override
  State<_Resumen> createState() => _ResumenState();
}

class _ResumenState extends State<_Resumen> with AutomaticKeepAliveClientMixin {
  static const _periodos = [
    (valor: 'hoy', texto: 'Hoy', conteo: null),
    (valor: 'semana', texto: 'Semana', conteo: null),
    (valor: 'mes', texto: 'Mes', conteo: null),
    (valor: 'anio', texto: 'Año', conteo: null),
  ];

  final _llaveContactar = GlobalKey();
  String _periodo = 'mes';
  Map<String, dynamic>? _d;
  String? _error;

  /// Seguimiento «Por contactar» incrustado en Resumen cuando `por_contactar > 0`.
  final _contactar = <Map<String, dynamic>>[];
  bool _cargandoContactar = false;
  bool _masContactar = false;
  int _porContactarTotal = 0;
  int _seqDatos = 0;
  int _seqContactar = 0;

  /// Divulgación progresiva de barras analíticas (hallazgos y aceites), colapsadas por defecto.
  bool _verAnalitica = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  void _aplicarDatosResumen(Map<String, dynamic> r) {
    final nContactar = aInt(r['por_contactar']);
    _d = r;
    _porContactarTotal = nContactar;
    if (nContactar <= 0) {
      _contactar.clear();
      _masContactar = false;
      _cargandoContactar = false;
    }
  }

  Future<void> _cargar() async {
    final mio = ++_seqDatos;
    final qDatos = <String, String>{...widget.query, 'periodo': _periodo};
    setState(() => _error = null);
    final cache = await widget.api.leerCache('$_base/datos', query: qDatos);
    if (cache != null && mounted && mio == _seqDatos && _d == null) {
      setState(() => _aplicarDatosResumen(cache));
      if (aInt(cache['por_contactar']) > 0 && _contactar.isEmpty) {
        unawaited(_prePintarPorContactarCache());
      }
    }
    try {
      final r = exigirExito(await widget.api.get('$_base/datos', query: qDatos));
      if (!mounted || mio != _seqDatos) return;
      final nContactar = aInt(r['por_contactar']);
      setState(() => _aplicarDatosResumen(r));
      widget.alDatos?.call(r);
      if (nContactar > 0) {
        _cargarPorContactar();
      }
    } on ApiError catch (e) {
      if (mounted && mio == _seqDatos && _d == null) setState(() => _error = _textoDe(e));
    }
  }

  Future<void> _prePintarPorContactarCache() async {
    final cache = await widget.api.leerCache('$_base/por-contactar', query: {...widget.query, 'desde': '0'});
    if (cache == null || !mounted || _contactar.isNotEmpty) return;
    final filas = aListaDeMapas(cache['filas']);
    setState(() {
      _contactar
        ..clear()
        ..addAll(filas);
      _masContactar = aBool(cache['mas']);
    });
  }

  Future<void> _cargarPorContactar({bool mas = false}) async {
    final mio = ++_seqContactar;
    setState(() => _cargandoContactar = true);
    try {
      final r = exigirExito(await widget.api.get('$_base/por-contactar', query: {...widget.query, 'desde': '${mas ? _contactar.length : 0}'}));
      if (!mounted || mio != _seqContactar) return;
      final filas = aListaDeMapas(r['filas']);
      setState(() {
        if (!mas) _contactar.clear();
        _contactar.addAll(filas);
        _masContactar = aBool(r['mas']);
        if (!mas && r.containsKey('total')) {
          _porContactarTotal = aInt(r['total']) > 0 || filas.isEmpty ? aInt(r['total']) : filas.length;
        }
        _cargandoContactar = false;
      });
    } on ApiError catch (_) {
      if (mounted && mio == _seqContactar) setState(() => _cargandoContactar = false);
    }
  }

  void _alContactarFila(Map<String, dynamic> f) {
    setState(() {
      _contactar.remove(f);
      if (_porContactarTotal > 0) _porContactarTotal--;
    });
    if (_contactar.isEmpty && _masContactar) {
      _cargarPorContactar();
    }
  }

  void _irASeguimiento() {
    final ctx = _llaveContactar.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ? Duration.zero : const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final d = _d;
    if (d == null) return CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar);

    final pa = aMapa(d['portal_actividad']);
    final ant = aMapa(d['anterior']);
    final tieneBitacora = aBool(pa['tiene_bitacora']) || aBool(pa['tiene_eventos']);
    final entradasQr = tieneBitacora ? aInt(pa['entradas_periodo']) : aInt(d['entradas']);
    final escaneosQr = tieneBitacora ? aInt(pa['escaneos_periodo']) : aInt(d['escaneos']);
    final convPct = escaneosQr > 0 ? ((entradasQr / escaneosQr) * 100).clamp(0, 100).round() : null;
    final antEntradas = tieneBitacora && pa.containsKey('anterior_entradas')
        ? aInt(pa['anterior_entradas'])
        : (ant.containsKey('entradas') ? aInt(ant['entradas']) : null);

    final carrosNuevos = aInt(d['carros_nuevos']);
    final carrosTotal = aInt(d['carros_total']);
    final antCarros = ant.containsKey('carros_nuevos') ? aInt(ant['carros_nuevos']) : null;

    final visitas = aInt(d['visitas']);
    final cambios = aInt(d['cambios']);
    final antVisitas = ant.containsKey('visitas') ? aInt(ant['visitas']) : null;

    final carrosRecientes = aListaDeMapas(d['carros_recientes']);
    final ingresosRecientes = aListaDeMapas(d['ingresos_recientes']);
    final porTienda = aListaDeMapas(d['por_tienda']);
    final puntos = aListaDeMapas(d['puntos']);
    final aceites = aListaDeMapas(d['aceites']);

    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 116),
        children: [
          if (esRespuestaOffline(d))
            BannerDatosOffline(
              guardadoEn: fechaRespuestaOffline(d),
              alReintentar: _cargar,
            ),
          _SegmentoIos<String>(
            opciones: _periodos,
            valor: _periodo,
            llaveDe: (k) => ValueKey('rp_periodo_$k'),
            alCambiar: (p) {
              setState(() => _periodo = p);
              _cargar();
            },
          ),
          const SizedBox(height: 12),

          // Bento Grid 2x2 adaptable a escalas grandes de fuente sin recortes
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _TarjetaKpiBento(
                    key: const ValueKey('rp_kpi_ingresos'),
                    titulo: 'Ingresos QR',
                    valor: entradasQr,
                    anterior: antEntradas,
                    icono: Icons.qr_code_scanner_rounded,
                    acento: _azulPortal,
                    subtitulo: convPct != null ? '$escaneosQr escaneos · $convPct% conv.' : '$escaneosQr escaneos QR',
                    alTocar: () => widget.alIrActividad('ingresos', periodo: _periodo),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _TarjetaKpiBento(
                    key: const ValueKey('rp_kpi_carros'),
                    titulo: 'Carros nuevos',
                    valor: carrosNuevos,
                    anterior: antCarros,
                    icono: Icons.directions_car_filled_rounded,
                    acento: _verdeTaller,
                    subtitulo: carrosTotal > 0 ? '$carrosTotal en garaje' : 'Creados en período',
                    alTocar: () => widget.alIrActividad('carros', periodo: _periodo),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _TarjetaKpiBento(
                    key: const ValueKey('rp_kpi_revisiones'),
                    titulo: 'Revisiones',
                    valor: visitas,
                    anterior: antVisitas,
                    icono: Icons.build_circle_outlined,
                    acento: const Color(0xFF0F766E),
                    subtitulo: '$cambios ${cambios == 1 ? 'cambio' : 'cambios'} de aceite',
                    alTocar: () => widget.alIrActividad('revisiones', periodo: _periodo),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _TarjetaKpiBento(
                    key: const ValueKey('rp_kpi_contactar'),
                    titulo: 'Por contactar',
                    valor: _porContactarTotal,
                    icono: _porContactarTotal == 0 ? Icons.verified_rounded : Icons.notifications_active_rounded,
                    acento: _porContactarTotal == 0 ? _verdeTaller : _ambarNumero,
                    selloFijo: _porContactarTotal == 0
                        ? (texto: 'Al día', fondo: _verdeFondo, letra: _verdeLetra)
                        : (texto: 'Pendiente', fondo: _ambarFondo, letra: _ambarLetra),
                    subtitulo: _porContactarTotal == 0 ? 'Sin vencidos hoy' : 'Vencidos o a ≤ 7 días',
                    alTocar: _irASeguimiento,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Bloque inteligente «Por contactar»
          KeyedSubtree(
            key: _llaveContactar,
            child: _porContactarTotal == 0 && _contactar.isEmpty
                ? _FranjaSeguimientoAlDia(
                    buzonPendientes: widget.buzonPendientes,
                    alAbrirBuzon: () => widget.alIrBuzon('sugerencias'),
                  )
                : _SeccionPorContactarResumen(
                    api: widget.api,
                    total: _porContactarTotal,
                    filas: _contactar,
                    cargando: _cargandoContactar,
                    mas: _masContactar,
                    alContactar: _alContactarFila,
                    alVerMas: () => _cargarPorContactar(mas: true),
                  ),
          ),

          // Tarjeta en vivo: Carros nuevos creados
          _SeccionResumenEnVivo(
            key: const ValueKey('rp_resumen_carros'),
            titulo: 'Carros nuevos creados',
            subtitulo: carrosTotal > 0 ? '$carrosNuevos en el período · $carrosTotal en garaje' : '',
            llaveVerTodos: const ValueKey('rp_ver_todos_carros'),
            alVerTodos: () => widget.alIrActividad('carros', periodo: 'todos'),
            child: carrosRecientes.isEmpty
                ? Text(
                    'Sin vehículos recién creados en este corte. Toca «Ver todos» para explorar el garaje.',
                    style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35),
                  )
                : Column(
                    children: [
                      for (var idx = 0; idx < carrosRecientes.length; idx++) ...[
                        if (idx > 0) Divider(height: 16, color: pal.rayaSuave),
                        _FilaCarroResumen(api: widget.api, c: carrosRecientes[idx]),
                      ],
                    ],
                  ),
          ),

          // Tarjeta en vivo: Ingresos a la plataforma
          _SeccionResumenEnVivo(
            key: const ValueKey('rp_resumen_ingresos'),
            titulo: 'Ingresos a la plataforma',
            llaveVerTodos: const ValueKey('rp_ver_todos_ingresos'),
            alVerTodos: () => widget.alIrActividad('ingresos', periodo: _periodo),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _EmbudoQrBarra(escaneos: escaneosQr, entradas: entradasQr, conversionPct: convPct),
                if (ingresosRecientes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  for (var idx = 0; idx < ingresosRecientes.length; idx++) ...[
                    if (idx > 0) Divider(height: 14, color: pal.rayaSuave),
                    _FilaIngresoPortal(api: widget.api, f: ingresosRecientes[idx]),
                  ],
                ] else if (escaneosQr == 0 && entradasQr == 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Sin accesos registrados en este período.',
                    style: TextStyle(fontSize: 12.5, color: pal.gris),
                  ),
                ],
              ],
            ),
          ),

          // Comparativa por tienda (solo cuando vienen > 1 tiendas y no hay filtro único activo)
          if (porTienda.length > 1 && widget.ubicacion == 0)
            _ComparativaPorTienda(
              tiendas: porTienda,
              tieneBitacora: tieneBitacora,
              alElegirTienda: widget.alElegirTienda,
            ),

          // Desplegable progresivo: hallazgos frecuentes y aceites aplicados
          _DesplegableAnalitica(
            abierto: _verAnalitica,
            alAlternar: () => setState(() => _verAnalitica = !_verAnalitica),
            puntos: puntos,
            aceites: aceites,
          ),
        ],
      ),
    );
  }
}

class _TarjetaKpiBento extends StatelessWidget {
  const _TarjetaKpiBento({
    super.key,
    required this.titulo,
    required this.valor,
    required this.icono,
    required this.acento,
    required this.subtitulo,
    required this.alTocar,
    this.anterior,
    this.selloFijo,
  });

  final String titulo;
  final int valor;
  final int? anterior;
  final IconData icono;
  final Color acento;
  final String subtitulo;
  final VoidCallback alTocar;
  final ({String texto, Color fondo, Color letra})? selloFijo;

  Widget _construirDelta() {
    if (selloFijo != null) {
      return Pastilla(selloFijo!.texto, fondo: selloFijo!.fondo, letra: selloFijo!.letra);
    }
    if (anterior == null) return const SizedBox.shrink();
    final dif = valor - anterior!;
    if (dif == 0) {
      return Pastilla('= 0', fondo: const Color(0xFFF1F5F9), letra: const Color(0xFF475569));
    }
    if (dif > 0) {
      return Pastilla('+$dif', fondo: _verdeFondo, letra: _verdeLetra);
    }
    return Pastilla('$dif', fondo: _rojoFondo, letra: _rojoLetra);
  }

  @override
  Widget build(BuildContext context) {
    final colorAcento = pal.oscuro(acento);
    return Semantics(
      button: true,
      label: '$titulo: $valor. $subtitulo',
      child: Material(
        color: pal.tarjeta,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: pal.borde),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 12, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: acento.withValues(alpha: pal.nocturno ? 0.22 : 0.11),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Icon(icono, size: 17, color: colorAcento),
                    ),
                    const Spacer(),
                    _construirDelta(),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '$valor',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    height: 1.05,
                    color: pal.tinta,
                    fontFeatures: _cifrasTabulares,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        titulo,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta),
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, size: 16, color: pal.gris),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  subtitulo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: pal.gris, fontFeatures: _cifrasTabulares),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FranjaSeguimientoAlDia extends StatelessWidget {
  const _FranjaSeguimientoAlDia({required this.buzonPendientes, required this.alAbrirBuzon});

  final int buzonPendientes;
  final VoidCallback alAbrirBuzon;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('rp_contactar_aldia'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: BoxDecoration(
        color: pal.claro(_verdeFondo),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.claro(const Color(0xFFBBF7D0))),
      ),
      child: Row(
        children: [
          Icon(Icons.check_circle_rounded, size: 18, color: pal.oscuro(_verdeTaller)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Seguimiento al día · ningún carro vencido o próximo a 7 días',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(_verdeLetra)),
            ),
          ),
          if (buzonPendientes > 0) ...[
            const SizedBox(width: 8),
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: alAbrirBuzon,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: _ambarNumero,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Buzón ($buzonPendientes) ›',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.white, fontFeatures: _cifrasTabulares),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SeccionPorContactarResumen extends StatelessWidget {
  const _SeccionPorContactarResumen({
    required this.api,
    required this.total,
    required this.filas,
    required this.cargando,
    required this.mas,
    required this.alContactar,
    required this.alVerMas,
  });

  final Api api;
  final int total;
  final List<Map<String, dynamic>> filas;
  final bool cargando;
  final bool mas;
  final ValueChanged<Map<String, dynamic>> alContactar;
  final VoidCallback alVerMas;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.claro(const Color(0xFFFCD34D)), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.phone_callback_rounded, size: 18, color: pal.oscuro(_ambarNumero)),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Por contactar ahora',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta),
                ),
              ),
              Pastilla('$total', fondo: _ambarFondo, letra: _ambarLetra, grande: true),
            ],
          ),
          const SizedBox(height: 10),
          if (cargando && filas.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2))),
            )
          else
            for (var idx = 0; idx < filas.length; idx++) ...[
              if (idx > 0) Divider(height: 18, color: pal.rayaSuave),
              _FilaContactar(
                api: api,
                f: filas[idx],
                compacta: true,
                alContactar: () => alContactar(filas[idx]),
              ),
            ],
          if (mas)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: OutlinedButton(
                onPressed: cargando ? null : alVerMas,
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                child: Text(cargando ? 'Cargando…' : 'Ver más por contactar'),
              ),
            ),
        ],
      ),
    );
  }
}

class _FilaContactar extends StatelessWidget {
  const _FilaContactar({
    required this.api,
    required this.f,
    required this.alContactar,
    this.compacta = false,
  });

  final Api api;
  final Map<String, dynamic> f;
  final VoidCallback alContactar;
  final bool compacta;

  Future<void> _marcar(BuildContext context) async {
    final nota = TextEditingController();
    final si = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Ya lo contactaste?'),
        content: TextField(
          controller: nota,
          maxLength: 200,
          decoration: const InputDecoration(hintText: 'Nota (opcional)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Todavía no')),
          FilledButton(
            key: const ValueKey('rp_contactado_si'),
            onPressed: () => Navigator.of(d).pop(true),
            child: const Text('Sí'),
          ),
        ],
      ),
    );
    final texto = nota.text.trim();
    nota.dispose();
    if (si != true || !context.mounted) return;
    try {
      exigirExito(await api.post('$_base/contactar/${aInt(f['id'])}', {'nota': texto}));
      HapticFeedback.lightImpact();
      alContactar();
    } on ApiError catch (e) {
      if (context.mounted) avisoCorto(context, _textoDe(e), mal: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = aMapa(f['proximo']);
    final telefono = txt(f, 'telefono');
    final whatsapp = txt(f, 'whatsapp');
    final tituloCarro = '${txt(f, 'carro')} ${aInt(f['anio']) == 0 ? '' : aInt(f['anio'])}'.trim();
    final estadoProx = txt(p, 'estado');
    final colorProx = colorDeProximo(estadoProx);

    final contenido = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                tituloCarro,
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta),
              ),
            ),
            if (txt(p, 'texto').isNotEmpty) ...[
              const SizedBox(width: 8),
              Text(
                txt(p, 'texto'),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(colorProx)),
              ),
            ],
          ],
        ),
        const SizedBox(height: 2),
        Text(txt(f, 'cliente'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta)),
        Text(
          [txt(f, 'tienda'), if (txt(f, 'ultimo').isNotEmpty) 'último cambio ${txt(f, 'ultimo')}'].where((s) => s.isNotEmpty).join(' · '),
          style: TextStyle(fontSize: 12.5, color: pal.gris),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (whatsapp.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => abrirEnlace(context, 'https://wa.me/$whatsapp'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44)),
                icon: Icon(Icons.chat_rounded, size: 17, color: pal.oscuro(_verdeTaller)),
                label: const Text('WhatsApp'),
              ),
            if (telefono.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => abrirEnlace(context, 'tel:$telefono'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44)),
                icon: const Icon(Icons.call_rounded, size: 17),
                label: const Text('Llamar'),
              ),
            FilledButton.icon(
              key: ValueKey('rp_contactar_${aInt(f['id'])}'),
              onPressed: () => _marcar(context),
              style: FilledButton.styleFrom(
                backgroundColor: _verdeTaller,
                foregroundColor: Colors.white,
                minimumSize: const Size(44, 44),
              ),
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Contactado'),
            ),
          ],
        ),
      ],
    );

    if (compacta) return contenido;
    return BloqueCheckin(child: contenido);
  }
}

class _SeccionResumenEnVivo extends StatelessWidget {
  const _SeccionResumenEnVivo({
    super.key,
    required this.titulo,
    required this.alVerTodos,
    required this.child,
    this.subtitulo = '',
    this.llaveVerTodos,
  });

  final String titulo;
  final String subtitulo;
  final VoidCallback alVerTodos;
  final Widget child;
  final Key? llaveVerTodos;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borde),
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
                    Text(titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
                    if (subtitulo.isNotEmpty)
                      Text(subtitulo, style: TextStyle(fontSize: 12, color: pal.gris, fontFeatures: _cifrasTabulares)),
                  ],
                ),
              ),
              TextButton(
                key: llaveVerTodos,
                onPressed: alVerTodos,
                style: TextButton.styleFrom(minimumSize: const Size(44, 40)),
                child: const Text('Ver todos ›', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

class _FilaCarroResumen extends StatelessWidget {
  const _FilaCarroResumen({required this.api, required this.c});

  final Api api;
  final Map<String, dynamic> c;

  void _abrirDetalle(BuildContext context) {
    final visitaId = aInt(c['ultima_visita_id']);
    final clienteId = aInt(c['cliente_id']);
    if (visitaId > 0) {
      Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => RevisionVisitaPantalla(api: api, id: visitaId)));
    } else if (clienteId > 0) {
      Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => _ClientePantalla(api: api, id: clienteId)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final titulo = '${txt(c, 'carro')} ${aInt(c['anio']) == 0 ? '' : aInt(c['anio'])}'.trim();
    final proximo = aMapa(c['proximo']);
    final puedeAbrir = aInt(c['ultima_visita_id']) > 0 || aInt(c['cliente_id']) > 0;
    final meta = [
      if (txt(c, 'tienda').isNotEmpty) txt(c, 'tienda'),
      if (txt(c, 'fecha').isNotEmpty) '${txt(c, 'fecha')}${txt(c, 'hora').isEmpty ? '' : ' ${txt(c, 'hora')}'}',
    ].join(' · ');

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: puedeAbrir ? () => _abrirDetalle(context) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _fotoCarroPanel(txt(c, 'foto'), ancho: 60, alto: 46),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titulo.isEmpty ? 'Vehículo' : titulo, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                  Text(
                    [txt(c, 'cliente'), if (txt(c, 'cedula').isNotEmpty) 'C.I. ${txt(c, 'cedula')}'].where((s) => s.isNotEmpty).join(' · '),
                    style: TextStyle(fontSize: 12.5, color: pal.tinta2),
                  ),
                  if (meta.isNotEmpty) Text(meta, style: TextStyle(fontSize: 11.5, color: pal.gris)),
                  if (txt(c, 'aceite').isNotEmpty || txt(proximo, 'texto').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (txt(c, 'aceite').isNotEmpty)
                            Pastilla(txt(c, 'aceite'), fondo: const Color(0xFFF1F5F9), letra: const Color(0xFF334155)),
                          if (txt(proximo, 'texto').isNotEmpty)
                            Pastilla(
                              txt(proximo, 'texto'),
                              fondo: txt(proximo, 'estado') == 'vencido'
                                  ? _rojoFondo
                                  : (txt(proximo, 'estado') == 'pronto' ? _ambarFondo : _verdeFondo),
                              letra: colorDeProximo(txt(proximo, 'estado')),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (puedeAbrir) Padding(padding: const EdgeInsets.only(top: 10), child: Icon(Icons.chevron_right_rounded, size: 18, color: pal.gris)),
          ],
        ),
      ),
    );
  }
}

class _EmbudoQrBarra extends StatelessWidget {
  const _EmbudoQrBarra({required this.escaneos, required this.entradas, required this.conversionPct});

  final int escaneos;
  final int entradas;
  final int? conversionPct;

  @override
  Widget build(BuildContext context) {
    final progreso = escaneos > 0 ? (entradas / escaneos).clamp(0.0, 1.0) : (entradas > 0 ? 1.0 : 0.0);
    Widget celda(String et, String val, Color color) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(et, style: TextStyle(fontSize: 11.5, color: pal.gris)),
              const SizedBox(height: 1),
              Text(val, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: color, fontFeatures: _cifrasTabulares)),
            ],
          ),
        );

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: pal.nocturno ? pal.superficie : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.rayaSuave),
      ),
      child: Column(
        children: [
          Row(
            children: [
              celda('Escaneos QR', '$escaneos', pal.tinta),
              celda('Con cédula', '$entradas', pal.oscuro(_azulPortal)),
              celda('Conversión', conversionPct == null ? '—' : '$conversionPct%', pal.oscuro(_verdeTaller)),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              minHeight: 6,
              value: progreso,
              backgroundColor: pal.claro(const Color(0xFFE2E8F0)),
              color: pal.oscuro(_azulPortal),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilaIngresoPortal extends StatelessWidget {
  const _FilaIngresoPortal({required this.api, required this.f});

  final Api api;
  final Map<String, dynamic> f;

  @override
  Widget build(BuildContext context) {
    final esEntrada = txt(f, 'tipo') == 'entrada';
    final clienteId = aInt(f['cliente_id']);
    final carros = (f['carros'] is List) ? [for (final x in f['carros'] as List) aTexto(x).trim()].where((x) => x.isNotEmpty).toList() : const <String>[];
    final cuando = [txt(f, 'fecha'), txt(f, 'hora')].where((s) => s.isNotEmpty).join(' ');
    final sub = [
      if (txt(f, 'tienda').isNotEmpty) txt(f, 'tienda'),
      if (!esEntrada && txt(f, 'dispositivo').isNotEmpty) txt(f, 'dispositivo'),
      if (cuando.isNotEmpty) cuando,
    ].join(' · ');

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: clienteId > 0
          ? () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => _ClientePantalla(api: api, id: clienteId)))
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: esEntrada ? pal.claro(const Color(0xFFDBEAFE)) : pal.claro(const Color(0xFFF1F5F9)),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                esEntrada ? Icons.person_pin_circle_rounded : Icons.qr_code_2_rounded,
                size: 19,
                color: esEntrada ? pal.oscuro(_azulPortal) : pal.gris,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Pastilla(
                        esEntrada ? 'Entró con cédula' : 'Escaneó QR',
                        fondo: esEntrada ? const Color(0xFFDBEAFE) : const Color(0xFFF1F5F9),
                        letra: esEntrada ? _azulPortal : const Color(0xFF475569),
                      ),
                      if (esEntrada && txt(f, 'cliente').isNotEmpty)
                        Text(txt(f, 'cliente'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                    ],
                  ),
                  if (esEntrada && (txt(f, 'cedula').isNotEmpty || carros.isNotEmpty))
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        [
                          if (txt(f, 'cedula').isNotEmpty) 'C.I. ${txt(f, 'cedula')}',
                          if (carros.isNotEmpty) carros.join(', '),
                        ].join(' · '),
                        style: TextStyle(fontSize: 12, color: pal.tinta2),
                      ),
                    ),
                  if (sub.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(sub, style: TextStyle(fontSize: 11.5, color: pal.gris)),
                    ),
                ],
              ),
            ),
            if (clienteId > 0) Padding(padding: const EdgeInsets.only(top: 6), child: Icon(Icons.chevron_right_rounded, size: 18, color: pal.gris)),
          ],
        ),
      ),
    );
  }
}

class _ComparativaPorTienda extends StatelessWidget {
  const _ComparativaPorTienda({
    required this.tiendas,
    required this.tieneBitacora,
    this.alElegirTienda,
  });

  final List<Map<String, dynamic>> tiendas;
  final bool tieneBitacora;
  final ValueChanged<int>? alElegirTienda;

  @override
  Widget build(BuildContext context) {
    return BloqueCheckin(
      titulo: 'Comparativa por tienda',
      lado: alElegirTienda != null ? Text('Toca para filtrar', style: TextStyle(fontSize: 11.5, color: pal.gris)) : null,
      child: Column(
        children: [
          for (var idx = 0; idx < tiendas.length; idx++) ...[
            if (idx > 0) Divider(height: 14, color: pal.rayaSuave),
            Builder(
              builder: (_) {
                final t = tiendas[idx];
                final id = aInt(t['id']);
                final entradas = tieneBitacora ? aInt(t['entradas_periodo']) : aInt(t['entradas_total']);
                final porCont = aInt(t['por_contactar']);
                final abierto = txt(t, 'portal') == 'abierto';
                return InkWell(
                  key: ValueKey('rp_comp_tienda_$id'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: alElegirTienda != null && id > 0 ? () => alElegirTienda!(id) : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: abierto ? _verdeTaller : pal.gris2,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(txt(t, 'nombre'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                              Text(
                                '${aInt(t['visitas'])} rev. · ${aInt(t['carros_nuevos'])} carros · $entradas QR',
                                style: TextStyle(fontSize: 12, color: pal.gris, fontFeatures: _cifrasTabulares),
                              ),
                            ],
                          ),
                        ),
                        if (porCont > 0)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Pastilla('$porCont venc.', fondo: _ambarFondo, letra: _ambarLetra),
                          ),
                        if (alElegirTienda != null && id > 0) Icon(Icons.chevron_right_rounded, size: 18, color: pal.gris),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _DesplegableAnalitica extends StatelessWidget {
  const _DesplegableAnalitica({
    required this.abierto,
    required this.alAlternar,
    required this.puntos,
    required this.aceites,
  });

  final bool abierto;
  final VoidCallback alAlternar;
  final List<Map<String, dynamic>> puntos;
  final List<Map<String, dynamic>> aceites;

  @override
  Widget build(BuildContext context) {
    final topePuntos = puntos.fold<int>(1, (m, f) {
      final v = aInt(f['atencion']) + aInt(f['cambiar']);
      return v > m ? v : m;
    });
    final topeAceites = aceites.fold<int>(1, (m, f) => aInt(f['n']) > m ? aInt(f['n']) : m);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borde),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: const ValueKey('rp_toggle_analitica'),
            onTap: alAlternar,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 50),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Icon(Icons.bar_chart_rounded, size: 19, color: pal.oscuro(_verdeTaller)),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'Ver hallazgos frecuentes y aceites aplicados',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta),
                      ),
                    ),
                    Icon(abierto ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: pal.gris),
                  ],
                ),
              ),
            ),
          ),
          if (abierto) ...[
            Divider(height: 1, color: pal.rayaSuave),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Hallazgos frecuentes', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                  const SizedBox(height: 6),
                  if (puntos.isEmpty)
                    Text('Sin hallazgos reportados en este período.', style: TextStyle(fontSize: 12.5, color: pal.gris))
                  else
                    for (final f in puntos)
                      Builder(
                        builder: (_) {
                          final camb = aInt(f['cambiar']);
                          final aten = aInt(f['atencion']);
                          final tot = camb + aten;
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(child: Text(txt(f, 'titulo'), style: TextStyle(fontSize: 12.5, color: pal.tinta))),
                                    if (camb > 0)
                                      Text('$camb camb. ', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(_rojoLetra), fontFeatures: _cifrasTabulares)),
                                    if (aten > 0)
                                      Text('$aten aten.', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(_ambarNumero), fontFeatures: _cifrasTabulares)),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    minHeight: 6,
                                    value: tot / topePuntos,
                                    backgroundColor: pal.claro(const Color(0xFFE2E8F0)),
                                    color: camb >= aten ? pal.oscuro(_rojoLetra) : pal.oscuro(_ambarNumero),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                  const SizedBox(height: 16),
                  Text('Aceites aplicados', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                  const SizedBox(height: 6),
                  if (aceites.isEmpty)
                    Text('Sin cambios de aceite en este período.', style: TextStyle(fontSize: 12.5, color: pal.gris))
                  else
                    for (final f in aceites)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(child: Text(txt(f, 'titulo'), style: TextStyle(fontSize: 12.5, color: pal.tinta))),
                                Text('${aInt(f['n'])}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: _cifrasTabulares)),
                              ],
                            ),
                            const SizedBox(height: 3),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                minHeight: 6,
                                value: aInt(f['n']) / topeAceites,
                                backgroundColor: pal.claro(const Color(0xFFE2E8F0)),
                                color: pal.oscuro(_verdeTaller),
                              ),
                            ),
                          ],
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
