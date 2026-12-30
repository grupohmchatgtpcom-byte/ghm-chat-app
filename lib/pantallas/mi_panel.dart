import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/gestor_colas_offline.dart';
import '../api/pos_offline.dart';
import '../api/sincronizador_offline.dart';
import '../config.dart';
import '../estado/app_estado.dart';
import '../estado/chats_estado.dart';
import '../estado/comentarios_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/mi_panel.dart';
import '../modelos/tecno_panel.dart';
import '../modelos/observaciones.dart' show pildoraDeObservaciones;
import '../modelos/tareas.dart' show pildoraDeTareas;
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/ficha_comun.dart';
import 'comentarios.dart';
import 'agenda.dart';
import 'ficha_pedido.dart';
import 'asistencias.dart';
import 'cashea.dart';
import 'conteo_panel.dart';
import 'inventario_panel.dart';
import 'egresos.dart';
import 'flujo_caja.dart';
import 'marketing.dart';
import 'metas.dart';
import 'mi_aviso.dart';
import 'observaciones.dart';
import 'proceso.dart';
import 'traslados_panel.dart';
import 'checkin_equipos_panel.dart';
import 'checkin_llaves_panel.dart';
import 'checkin_supervisor_tienda_panel.dart';
import 'bitacora_vehiculos.dart' show ControlDiarioEntrada;
import 'colaboradores.dart' show BotonColaboradoresPanel, ColaboradoresPantalla;
import 'prospectos.dart';
import 'revision_panel.dart';
import 'tareas.dart';
import 'codigos_barras_panel.dart';
import 'vehiculos_panel.dart';
import 'meta_tienda.dart';
import 'mis_clientes_panel.dart';
import 'ventas.dart';
import 'visitas_panel.dart';
import 'ubicaciones_panel.dart';
import 'planificacion_diaria_panel.dart';
import 'tecno_catalogo.dart';
import 'tecno_comisiones.dart';
import 'tecno_estadisticas.dart';
import 'tecno_panel.dart';
import 'tecno_ventas.dart';
import 'deudas_colaboradores.dart';
import 'entregas_ghm.dart';
import 'solicitudes_deuda.dart';
import 'verificacion_pagos_tienda.dart';
import '../ui/apariencia.dart';
import '../ui/flujo_caja_ui.dart';

/// Pide Mi panel (`mi-panel/datos`, los mismos datos de la página de la web), con los filtros de los pedidos.
Future<MiPanel> pedirMiPanel(Api api, [Map<String, String> filtros = const {}]) async {
  final r = exigirExito(await api.get('/mi-panel/datos', query: filtros.isEmpty ? null : filtros));
  return MiPanel.fromJson(r);
}

/// La pestaña «Dashboard» (Mi panel), como la de la PWA: «Hola, X», el aviso del trabajador si hoy le toca, y un
/// botón por cada cosa que su ROL deja ver (`MiDashboard::secciones`), con su número. Cada uno abre su lista.
class MiPanelPantalla extends StatefulWidget {
  const MiPanelPantalla({super.key, this.vez = 0});

  /// Sube cada vez que se vuelve a la pestaña: entonces se pone al día.
  final int vez;

  @override
  State<MiPanelPantalla> createState() => _MiPanelPantallaState();
}

class _MiPanelPantallaState extends State<MiPanelPantalla> {
  MiPanel? _panel;
  String? _error;
  bool _cargando = false;
  final TextEditingController _buscadorCtrl = TextEditingController();
  String _busqueda = '';
  bool _soloFavoritos = false;
  List<String> _favoritos = [];
  bool _favsInicializados = false;
  int _uidFavs = -1;

  @override
  void initState() {
    super.initState();
    _cargarFavoritosLocales();
    _cargar();
  }

  @override
  void dispose() {
    _buscadorCtrl.dispose();
    super.dispose();
  }

  String _claveStorageFavs() {
    final uid = context.read<AppEstado>().arranque?.usuarioId ?? 0;
    return 'u${uid}_mipanel_favoritos';
  }

  Future<List<String>?> _leerFavsLocal(AlmacenLocal? local, String clave) async {
    if (local == null) return null;
    try {
      final raw = await local.leer(clave);
      if (raw == null || raw.isEmpty) return null;
      final dec = jsonDecode(raw);
      if (dec is List) {
        return normalizarFavoritosMiPanel(dec);
      }
    } catch (_) {}
    return null;
  }

  Future<void> _guardarFavsLocal(AlmacenLocal? local, String clave, List<String> favs) async {
    if (local == null) return;
    try {
      await local.guardar(clave, jsonEncode(favs));
    } catch (_) {}
  }

  Future<void> _cargarFavoritosLocales() async {
    final app = context.read<AppEstado>();
    _uidFavs = app.arranque?.usuarioId ?? 0;
    final guardados = await _leerFavsLocal(app.local, _claveStorageFavs());
    if (guardados != null && mounted && !_favsInicializados) {
      setState(() => _favoritos = guardados);
    }
  }

  Future<void> _sincronizarFavoritosDePanel(MiPanel p) async {
    final app = context.read<AppEstado>();
    final uidActual = app.arranque?.usuarioId ?? 0;
    if (_uidFavs != uidActual) {
      _uidFavs = uidActual;
      _favsInicializados = false;
    }
    final local = app.local;
    final api = app.api;
    final clave = _claveStorageFavs();
    final guardados = await _leerFavsLocal(local, clave);

    if (p.esOffline) {
      _favoritos = guardados ?? normalizarFavoritosMiPanel(p.favoritos);
      _favsInicializados = true;
      return;
    }

    if (p.favoritos.isNotEmpty || _favsInicializados) {
      _favoritos = normalizarFavoritosMiPanel(p.favoritos);
      _favsInicializados = true;
      await _guardarFavsLocal(local, clave, _favoritos);
      return;
    }

    if (guardados != null && guardados.isNotEmpty) {
      _favoritos = guardados;
      _favsInicializados = true;
      try {
        final r = await api.postJson('/mi-panel/favoritos', {'favoritos': guardados});
        if (r['favoritos'] is List) {
          _favoritos = normalizarFavoritosMiPanel(r['favoritos']);
          await _guardarFavsLocal(local, clave, _favoritos);
        }
      } catch (_) {}
    } else {
      _favsInicializados = true;
    }
  }

  Future<void> _alternarFavorito(String clave) async {
    final limpios = normalizarFavoritosMiPanel([clave]);
    if (limpios.isEmpty) return;
    final k = limpios.first;
    final nuevos = List<String>.from(_favoritos);
    if (nuevos.contains(k)) {
      nuevos.remove(k);
    } else {
      nuevos.add(k);
    }
    setState(() => _favoritos = nuevos);
    final app = context.read<AppEstado>();
    final local = app.local;
    final api = app.api;
    final storageKey = _claveStorageFavs();
    await _guardarFavsLocal(local, storageKey, nuevos);
    try {
      final r = await api.postJson('/mi-panel/favoritos', {'favoritos': nuevos});
      if (r['favoritos'] is List && mounted) {
        final remotos = normalizarFavoritosMiPanel(r['favoritos']);
        setState(() => _favoritos = remotos);
        await _guardarFavsLocal(local, storageKey, remotos);
      }
    } catch (_) {
      // Se conserva localmente en el dispositivo aunque falle la red.
    }
  }

  @override
  void didUpdateWidget(covariant MiPanelPantalla old) {
    super.didUpdateWidget(old);
    if (old.vez != widget.vez) _cargar();
  }

  Future<void> _cargar() async {
    if (_cargando) return;
    final app = context.read<AppEstado>();
    final api = app.api;
    if (_panel == null) {
      final cache = await api.leerCache('/mi-panel/datos');
      if (cache != null && mounted && _panel == null) {
        final cachePanel = MiPanel.fromJson(cache);
        final guardados = await _leerFavsLocal(app.local, _claveStorageFavs());
        if (mounted && _panel == null) {
          setState(() {
            _panel = cachePanel;
            if (!_favsInicializados) {
              _favoritos = guardados ?? cachePanel.favoritos;
            }
          });
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final p = await pedirMiPanel(api);
      await _sincronizarFavoritosDePanel(p);
      if (mounted) setState(() => _panel = p);
    } on ApiError catch (e) {
      if (mounted) {
        if (_panel == null) {
          setState(() => _error = e.sinRed ? '${e.avisoCorto}. Desliza hacia abajo para reintentar.' : e.mensaje);
        } else if (!e.sinRed) {
          avisoCorto(context, e.mensaje, mal: true);
        }
      }
    }
    if (mounted) setState(() => _cargando = false);
  }

  /// Abre una pantalla del panel y, al volver, lo pone al día (lo hecho allí cambia los números).
  Future<void> _abrir(Widget pantalla) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => pantalla));
    if (mounted) _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppEstado>();
    final p = _panel;
    final nombre = (app.arranque?.nombre ?? '').split(' ').first;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        title: const Text('Mi panel'),
        backgroundColor: pal.pantalla(pal.superficie),
        actions: [
          const _BotonOfflineMiPanel(),
          BotonAgendaMiPanel(
            pendientesRemoto: p?.agendaPendientesHoy,
            alAbrir: () => _abrir(const AgendaPantalla()),
          ),
        ],
        bottom: _cargando && p != null ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 30),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 2, 2, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Hola,', style: TextStyle(fontSize: 13, color: pal.gris)),
                  Text(nombre.isEmpty ? '—' : nombre, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta)),
                ],
              ),
            ),
            if (p == null)
              (_error == null ? const CargandoFicha() : CargandoFicha(error: _error, alReintentar: _cargar))
            else ...[
              if (p.esOffline) BannerDatosOffline(guardadoEn: p.offlineEn, alReintentar: _cargar),
              if (p.miAviso != null) _TarjetaAviso(aviso: p.miAviso!, alTocar: () => _abrir(const MiAvisoPantalla())),
              _Botones(
                panel: p,
                abrir: _abrir,
                buscadorCtrl: _buscadorCtrl,
                busqueda: _busqueda,
                soloFavoritos: _soloFavoritos,
                favoritos: _favoritos,
                alBuscar: (v) => setState(() => _busqueda = v),
                alCambiarSoloFavoritos: (v) => setState(() => _soloFavoritos = v),
                alAlternarFavorito: _alternarFavorito,
              ),
              if (!p.puedeMetas && !p.tecnoSolo && !app.puedePanelTecno && !p.secciones.values.any((v) => v) && p.miAviso == null)
                Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Tu rol todavía no tiene nada que mostrar aquí.', textAlign: TextAlign.center, style: TextStyle(color: pal.gris, fontSize: 14)),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// El aviso de hoy del trabajador, en corto: lo que dice `MiAviso` y un toque para abrirlo.
class _TarjetaAviso extends StatelessWidget {
  const _TarjetaAviso({required this.aviso, required this.alTocar});

  final Map<String, dynamic> aviso;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final controles = (aviso['controles'] is List ? aviso['controles'] as List : const []).map(aTexto).toList();
    final sello = aMapa(aviso['sello']);
    final invitar = controles.contains('voy_tarde') || controles.contains('no_voy');
    final compacta = aBool(aviso['compacta']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: alTocar,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: pal.claro(Color(0xFFE7E9EC)))),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: pal.claro(Color(0xFFCCFBF1)), borderRadius: BorderRadius.circular(13)),
                  child: const Text('🕒', style: TextStyle(fontSize: 21)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(compacta ? '¿Llegas tarde o no puedes venir hoy?' : txt(aviso, 'titulo'),
                          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.3)),
                      if (!compacta && txt(aviso, 'texto').isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(txt(aviso, 'texto'), maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: pal.oscuro(Color(0xFF475569)))),
                        ),
                      if (txt(sello, 'texto').isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Pastilla(txt(sello, 'texto'), fondo: const Color(0xFFF1F5F9), letra: const Color(0xFF334155)),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(invitar ? 'Avisar a RRHH ›' : 'Ver mi aviso ›', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.oscuro(Color(0xFF0F766E)))),
                      ),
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
}

class _ItemPanel {
  const _ItemPanel({
    required this.clave,
    required this.titulo,
    required this.busqueda,
    required this.widget,
    this.anchoCompleto = false,
    this.estrellaClara = false,
  });

  final String clave;
  final String titulo;
  final String busqueda;
  final Widget widget;
  final bool anchoCompleto;
  final bool estrellaClara;
}

/// Normaliza texto para búsqueda instantánea en Mi panel sin acentos ni mayúsculas.
String normalizarBusquedaMiPanel(String s) {
  const conAcento = 'áàäâãéèëêíìïîóòöôõúùüûñçÁÀÄÂÃÉÈËÊÍÌÏÎÓÒÖÔÕÚÙÜÛÑÇ';
  const sinAcento = 'aaaaaeeeeiiiiooooouuuuncaaaaaeeeeiiiiooooouuuunc';
  final sb = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final ch = s[i];
    final idx = conAcento.indexOf(ch);
    sb.write(idx >= 0 ? sinAcento[idx] : ch.toLowerCase());
  }
  return sb.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Los botones del inicio, con buscador instantáneo y sección fijada de Favoritos sincronizada con la web.
class _Botones extends StatelessWidget {
  const _Botones({
    required this.panel,
    required this.abrir,
    required this.buscadorCtrl,
    required this.busqueda,
    required this.soloFavoritos,
    required this.favoritos,
    required this.alBuscar,
    required this.alCambiarSoloFavoritos,
    required this.alAlternarFavorito,
  });

  final MiPanel panel;
  final Future<void> Function(Widget) abrir;
  final TextEditingController buscadorCtrl;
  final String busqueda;
  final bool soloFavoritos;
  final List<String> favoritos;
  final ValueChanged<String> alBuscar;
  final ValueChanged<bool> alCambiarSoloFavoritos;
  final ValueChanged<String> alAlternarFavorito;

  @override
  Widget build(BuildContext context) {
    final p = panel;
    final appEstado = context.watch<AppEstado>();
    final api = appEstado.api;
    final items = <_ItemPanel>[];

    void agregar(
      String clave,
      String titulo,
      String sinonimos,
      Widget w, {
      bool anchoCompleto = false,
      bool estrellaClara = false,
    }) {
      items.add(_ItemPanel(
        clave: clave,
        titulo: titulo,
        busqueda: normalizarBusquedaMiPanel('$titulo $sinonimos ${clave.replaceAll('_', ' ')}'),
        widget: w,
        anchoCompleto: anchoCompleto,
        estrellaClara: estrellaClara,
      ));
    }

    // Franjas de ancho completo arriba del tablero (cuando no están fijadas en otro orden).
    if (p.ve('meta_tienda') && p.metaTiendaFranja) {
      agregar(
        'meta_tienda',
        'Meta de la tienda',
        'meta tienda objetivo mensual cx cm ventas sucursal',
        FranjaMetaTiendaPanel(
          api: api,
          vez: p,
          espacioDerecha: 36,
          alTocar: () => abrir(MetaTiendaPantalla(api: api)),
        ),
        anchoCompleto: true,
        estrellaClara: true,
      );
    }
    if (p.tecnoSolo) {
      agregar(
        'tecno_resumen',
        'TECNOGHM · Corte 21–20',
        'tecnoghm tecno camaras ezviz corte comisiones resumen seguridad',
        _FranjaTecno(
          resumen: p.tecnoResumen,
          alTocar: () => abrir(TecnoComisionesPantalla(api: api)),
        ),
        anchoCompleto: true,
        estrellaClara: true,
      );
    }
    if (p.puedeMetas) {
      agregar(
        'metas',
        'Metas y logros',
        'metas logros ranking kpis clientes nuevos incentivos bonos ventas',
        _Metas(alTocar: () => abrir(MetasPantalla(api: api))),
        anchoCompleto: true,
        estrellaClara: true,
      );
    }

    // Tarjetas TECNOGHM (vendedor explícito vs cuadro consolidado Admin/supervisor).
    final tk = aMapa(p.tecnoResumen?['kpis']);
    if (p.tecnoSolo) {
      if (p.ve('tecno_ventas')) {
        final factPend = aInt(tk['facturas_pendientes']);
        agregar(
          'tecno_ventas',
          'Mis Ventas',
          'mis ventas tecnoghm tecno facturas camaras ezviz',
          _Cuadro(
            icono: '🧾',
            fondo: const Color(0xFFFEF9C3),
            titulo: 'Mis Ventas',
            numero: aInt(tk['facturas_total']),
            pastilla: factPend > 0 ? '$factPend por cobrar' : '${tecnoUsd(aNum(tk['ventas_netas']))} vendido',
            pastillaAmbar: factPend > 0,
            alTocar: () => abrir(TecnoVentasPantalla(api: api)),
          ),
        );
      }
      if (p.ve('tecno_comisiones')) {
        agregar(
          'tecno_comisiones',
          'Mis Comisiones',
          'mis comisiones tecnoghm tecno pago ganancias camaras ezviz',
          _Cuadro(
            icono: '💎',
            fondo: const Color(0xFF0B0D12),
            titulo: 'Mis Comisiones',
            cifra: tecnoUsd(aNum(tk['comision_ganada'])),
            pastilla: 'A pagar ${tecnoUsd(aNum(tk['pagar']))}',
            alTocar: () => abrir(TecnoComisionesPantalla(api: api)),
          ),
        );
      }
      if (p.ve('tecno_catalogo')) {
        agregar(
          'tecno_catalogo',
          'Catálogo TECNOGHM',
          'catalogo tecnoghm tecno precios productos stock camaras ezviz modo cliente',
          _Cuadro(
            icono: '📦',
            fondo: const Color(0xFFFEF9C3),
            titulo: 'Catálogo TECNOGHM',
            numero: aInt(tk['productos_con_stock']),
            pastilla: 'Modo cliente',
            alTocar: () => abrir(TecnoCatalogoPantalla(api: api)),
          ),
        );
      }
      if (p.ve('tecno_estadisticas')) {
        agregar(
          'tecno_estadisticas',
          'Mis Estadísticas',
          'mis estadisticas tecnoghm tecno cobro corte indicadores camaras ezviz',
          _Cuadro(
            icono: '📊',
            fondo: const Color(0xFFFEF3C7),
            titulo: 'Mis Estadísticas',
            cifra: '${tecnoNum(aNum(tk['tasa_cobro']))}%',
            pastilla: 'Corte 21–20',
            alTocar: () => abrir(TecnoEstadisticasPantalla(api: api)),
          ),
        );
      }
    } else if (appEstado.puedePanelTecno) {
      agregar(
        'tecno_admin',
        'TECNOGHM',
        'tecnoghm tecno informe consolidado camaras ezviz comisiones vendedores',
        _Cuadro(
          icono: '⚡',
          fondo: const Color(0xFF0B0D12),
          titulo: 'TECNOGHM',
          numero: p.tecnoResumen != null ? aInt(tk['facturas_total']) : null,
          pastilla: p.tecnoResumen != null
              ? 'Ventas ${tecnoUsd(aNum(tk['ventas_netas']))} · Com ${tecnoUsd(aNum(tk['comision_ganada']))}'
              : null,
          debajo: 'Informe consolidado',
          alTocar: () => abrir(TecnoPanelPantalla(api: api)),
        ),
      );
    }

    if (p.ve('asistencias')) {
      final a = p.asistencias;
      agregar(
        'asistencias',
        'Asistencias',
        'asistencias rrhh retardos llegadas marcaje horario personal recursos humanos',
        _Cuadro(
          icono: '🕒',
          fondo: const Color(0xFFCCFBF1),
          titulo: 'Asistencias',
          numero: a == null ? null : aInt(a['por_revisar']),
          pastilla: a == null ? null : txt(a, 'llegadas_txt'),
          debajo: a == null ? 'Abrir para ver el día' : txt(a, 'linea'),
          alTocar: () => abrirAsistencias(context, api, inicio: a),
        ),
      );
    }
    if (p.ve('tareas')) {
      final r = p.tareasResumen;
      agregar(
        'tareas',
        'Tareas',
        'tareas pendientes asignadas equipo actividades',
        _Cuadro(
          icono: '✅',
          fondo: const Color(0xFFDCFCE7),
          titulo: 'Tareas',
          numero: r?.pendientes,
          urgente: pildoraDeTareas(r),
          alTocar: () => abrir(TareasPantalla(api: api)),
        ),
      );
    }
    if (p.ve('observaciones')) {
      final r = p.observacionesResumen;
      agregar(
        'observaciones',
        'Observaciones',
        'observaciones sugerencias jira mejoras desarrollo soporte tickets',
        _Cuadro(
          icono: '📝',
          fondo: const Color(0xFFFEF3C7),
          titulo: 'Observaciones',
          numero: r?.pendientes,
          urgente: pildoraDeObservaciones(r),
          alTocar: () => abrir(ObservacionesPantalla(api: api)),
        ),
      );
    }
    if (p.ve('egresos')) {
      agregar(
        'egresos',
        'Egresos por aprobar',
        'egresos aprobar gastos pagos salidas dinero',
        _Cuadro(
          icono: '💸',
          fondo: const Color(0xFFFFEDD5),
          titulo: 'Egresos por aprobar',
          numero: p.egresosPorAprobar,
          pastilla: p.egresosPorAprobar > 0 ? 'por aprobar' : null,
          pastillaAmbar: true,
          alTocar: () => abrir(EgresosPantalla(api: api)),
        ),
      );
    }
    if (p.ve('flujo_caja')) {
      agregar(
        'flujo_caja',
        'Flujo de caja',
        'flujo caja saldos bancos efectivo movimientos cierres tesoreria',
        BotonFlujoCajaPanel(api: api, vez: p, alTocar: () => abrir(FlujoCajaPantalla(api: api))),
      );
    }
    if (p.ve('visitas')) {
      agregar(
        'visitas',
        'Visitas',
        'visitas rutas vendedores gerentes clientes calle cobranza',
        BotonVisitasPanel(api: api, vez: p, alTocar: () => abrir(VisitasPanelPantalla(api: api))),
      );
    }
    if (p.ve('ubicaciones_usuarios')) {
      agregar(
        'ubicaciones_usuarios',
        'Ubicaciones de colaboradores',
        'ubicaciones colaboradores sedes tiendas sucursales personal rrhh',
        BotonUbicacionesPanel(api: api, vez: p, alTocar: () => abrir(UbicacionesPanelPantalla(api: api))),
      );
    }
    if (p.ve('planificacion_diaria')) {
      agregar(
        'planificacion_diaria',
        'Planificación diaria',
        'planificacion diaria agenda cumplimiento actividades',
        BotonPlanificacionDiariaPanel(api: api, vez: p, alTocar: () => abrir(PlanificacionDiariaPanelPantalla(api: api))),
      );
    }
    if (p.ve('deudas_colaboradores')) {
      agregar(
        'deudas_colaboradores',
        'Deudas de colaboradores',
        'deudas colaboradores cxp prestamos descuentos nomina saldos rrhh',
        BotonDeudasColaboradoresPanel(
          api: api,
          vez: p,
          resumenInicial: p.deudasColaboradoresResumen,
          alTocar: () => abrir(DeudasColaboradoresPantalla(api: api)),
        ),
      );
    }
    if (p.ve('solicitudes_deuda')) {
      agregar(
        'solicitudes_deuda',
        'Solicitudes de carga de deuda',
        'solicitudes deuda prestamo carga colaboradores adelanto aprobar rotura faltante cxp',
        BotonSolicitudesDeudaPanel(
          api: api,
          vez: p,
          resumenInicial: p.solicitudesDeudaResumen,
          alTocar: () => abrir(SolicitudesDeudaPantalla(api: api)),
        ),
      );
    }
    if (p.ve('verificacion_pagos_tienda')) {
      agregar(
        'verificacion_pagos_tienda',
        'Verificación de pagos',
        'verificacion pagos tienda pos banesco el rey transferencias cxc comprobantes cuentas por cobrar',
        BotonVerificacionPagosTiendaPanel(
          api: api,
          vez: p,
          resumenInicial: p.verificacionPagosTiendaResumen,
          alTocar: () => abrir(VerificacionPagosTiendaPantalla(api: api)),
        ),
      );
    }
    if (p.ve('entregas_ghm')) {
      agregar(
        'entregas_ghm',
        'Entregas GHM',
        'entregas ghm soportes fotos recepcion paquetes',
        BotonEntregasGhmPanel(
          api: api,
          vez: p,
          resumenInicial: p.entregasGhmResumen,
          alTocar: () => abrir(EntregasGhmPantalla(api: api)),
        ),
      );
    }
    if (p.ve('marketing')) {
      agregar(
        'marketing',
        'Material de marketing',
        'material marketing flyers videos redes publicidad drive',
        _Cuadro(
          icono: '📣',
          fondo: const Color(0xFFCFFAFE),
          titulo: 'Material de marketing',
          numero: p.marketingHoy,
          pastilla: p.marketingHoy > 0 ? 'para hoy' : null,
          alTocar: () => abrir(MarketingPantalla(api: api)),
        ),
      );
    }
    if (p.ve('pedidos')) {
      final tit = p.conFiltros ? 'Pedidos' : 'Mis pedidos';
      agregar(
        'pedidos',
        tit,
        'pedidos mis pedidos ordenes venta autorizar despacho ruta',
        _Cuadro(
          icono: '📦',
          fondo: const Color(0xFFDBEAFE),
          titulo: tit,
          numero: p.pedidos.length,
          pastilla: p.porAutorizar > 0 ? '${p.porAutorizar} por autorizar' : (p.porHacer > 0 ? '${p.porHacer} por hacer' : null),
          alTocar: () => abrir(PedidosDelPanelPantalla(api: api, inicial: p)),
        ),
      );
    }
    if (p.ve('solicitudes')) {
      agregar(
        'solicitudes',
        'Solicitudes de pago',
        'solicitudes pago gastos proveedores cxp',
        _Cuadro(
          icono: '💰',
          fondo: const Color(0xFFDCFCE7),
          titulo: 'Solicitudes de pago',
          numero: p.solicitudes.length,
          alTocar: () => abrir(DocumentosDelPanelPantalla(
            titulo: 'Solicitudes de pago',
            documentos: p.solicitudes,
            vacio: 'No has pedido ningún pago todavía.',
            enlace: p.puedeSolicitar ? ('💰 Ir a Solicitudes de pago', '/gastos/solicitudes-pago') : null,
          )),
        ),
      );
    }
    if (p.ve('presupuestos')) {
      agregar(
        'presupuestos',
        'Presupuestos',
        'presupuestos compras cotizaciones gastos',
        _Cuadro(
          icono: '📋',
          fondo: const Color(0xFFFEF3C7),
          titulo: 'Presupuestos',
          numero: p.presupuestos.length,
          alTocar: () => abrir(DocumentosDelPanelPantalla(
            titulo: 'Presupuestos',
            documentos: p.presupuestos,
            vacio: 'No tienes presupuestos sin enviar.',
            enlace: p.puedePresupuestar ? ('📋 Ir a Presupuestos de compra', '/gastos/presupuestos') : null,
          )),
        ),
      );
    }
    if (p.ve('descuentos')) {
      agregar(
        'descuentos',
        'Solicitudes de descuento',
        'solicitudes descuento autorizaciones rebajas',
        _Cuadro(
          icono: '🏷️',
          fondo: const Color(0xFFFCE7F3),
          titulo: 'Solicitudes de descuento',
          numero: p.descuentos.length,
          alTocar: () => abrir(DescuentosPantalla(descuentos: p.descuentos)),
        ),
      );
    }
    if (p.ve('proceso')) {
      agregar(
        'proceso',
        'Proceso de facturación',
        'proceso facturacion pedidos despacho predespacho entrega devoluciones',
        _Cuadro(
          icono: '🧭',
          fondo: const Color(0xFFE0E7FF),
          titulo: 'Proceso de facturación',
          numero: p.procesoPorHacer,
          alTocar: () => abrir(ProcesoPantalla(api: api)),
        ),
      );
    }
    if (p.ve('traslados')) {
      final tr = p.trasladosResumen;
      final n = aInt(tr?['por_hacer']);
      final alertas = aInt(tr?['alertas']);
      final porAut = aInt(tr?['por_autorizar']);
      agregar(
        'traslados',
        'Traslados',
        'traslados transferencias mercancia tiendas almacen inventario',
        _Cuadro(
          icono: '🚚',
          fondo: const Color(0xFFCFFAFE),
          titulo: 'Traslados',
          numero: n,
          pastilla: alertas > 0 ? '$alertas con alerta' : (porAut > 0 ? '$porAut por autorizar' : null),
          pastillaAmbar: alertas > 0,
          alTocar: () => abrir(TrasladosPanelPantalla(api: api)),
        ),
      );
    }
    for (final (tipo, icono, fondo) in const [('carga', '🚚', Color(0xFFFFEDD5)), ('descarga', '📤', Color(0xFFFCE7F3))]) {
      if (!p.ve(tipo)) continue;
      agregar(
        tipo,
        tituloDeInventario[tipo]!,
        tipo == 'carga'
            ? 'carga compra inventario recepcion facturas proveedor'
            : 'descarga inventario solicitud facturacion hm salida',
        _Cuadro(
          icono: icono,
          fondo: fondo,
          titulo: tituloDeInventario[tipo]!,
          numero: p.inventarioPorHacer[tipo] ?? 0,
          alTocar: () => abrir(InventarioPantalla(api: api, tipo: tipo, local: appEstado.local, miId: appEstado.arranque?.usuarioId ?? 0)),
        ),
      );
    }
    if (p.ve('conteo')) {
      agregar(
        'conteo',
        tituloDeConteo,
        'conteo inventario auditoria stock fisico ajuste',
        _Cuadro(
          icono: '🧮',
          fondo: const Color(0xFFCFFAFE),
          titulo: tituloDeConteo,
          numero: p.inventarioPorHacer['conteo'] ?? 0,
          alTocar: () => abrir(ConteoPantalla(api: api, local: appEstado.local, miId: appEstado.arranque?.usuarioId ?? 0)),
        ),
      );
    }
    if (p.ve('cashea')) {
      agregar(
        'cashea',
        'Cashea',
        'cashea cuotas financiamiento deuda amarillo cxc',
        BotonCasheaPanel(api: api, vez: p, alTocar: () => abrir(CasheaPantalla(api: api))),
      );
    }
    if (p.ve('ventas')) {
      agregar(
        'ventas',
        'Ventas',
        'ventas facturacion ingresos hoy grupo',
        BotonVentasPanel(api: api, vez: p, alTocar: () => abrir(VentasPantalla(api: api))),
      );
    }
    if (p.ve('mis_clientes')) {
      final mc = p.misClientesResumen;
      final venc = aInt(mc?['vencidos_30']);
      final conDeuda = aInt(mc?['con_deuda']);
      final pastilla = venc > 0
          ? '$venc ${venc == 1 ? 'vencido' : 'vencidos'} +30 d'
          : (conDeuda > 0 ? '$conDeuda con deuda' : (mc != null ? 'Al día sin deuda' : null));
      agregar(
        'mis_clientes',
        'Mis Clientes',
        'mis clientes cartera deudas visitas cobranza vencidos pdf excel',
        _Cuadro(
          icono: '👥',
          fondo: const Color(0xFFCCFBF1),
          titulo: 'Mis Clientes',
          numero: mc != null ? aInt(mc['total']) : null,
          pastilla: pastilla,
          pastillaAmbar: venc > 0,
          debajo: mc == null ? 'Tu cartera, deudas y visitas' : null,
          alTocar: () => abrir(MisClientesPanelPantalla(api: api)),
        ),
      );
    }
    if (p.ve('meta_tienda') && !p.metaTiendaFranja) {
      agregar(
        'meta_tienda',
        'Meta de la tienda',
        'meta tienda objetivo mensual cx cm ventas sucursal',
        BotonMetaTiendaPanel(api: api, vez: p, alTocar: () => abrir(MetaTiendaPantalla(api: api))),
      );
    }
    if (p.ve('colaboradores')) {
      agregar(
        'colaboradores',
        'Colaboradores',
        'colaboradores empleados personal rrhh contratos fichas recursos humanos',
        BotonColaboradoresPanel(api: api, vez: p, alTocar: () => abrir(ColaboradoresPantalla(api: api))),
      );
    }
    if (p.ve('prospectos')) {
      agregar(
        'prospectos',
        'Prospectos',
        'prospectos candidatos reclutamiento entrevistas empleos rrhh',
        _Cuadro(
          icono: '👥',
          fondo: const Color(0xFFEDE9FE),
          titulo: 'Prospectos',
          numero: p.prospectosPorRevisar,
          alTocar: () => abrir(ProspectosPantalla(api: api)),
        ),
      );
    }
    if (p.ve('checkin_diario')) {
      final c = p.controlDiario;
      final avisos = aInt(c?['avisos']);
      final porLavar = aInt(p.lavadoHoy?['por_lavar']);
      final averias = p.averiasAbiertas ?? 0;
      final salidas = p.salidasHoy ?? 0;
      final lineas = <({String texto, Color color, bool fuerte})>[
        if (porLavar > 0) (texto: '🧽 $porLavar por lavar', color: const Color(0xFF0369A1), fuerte: true),
        if (averias > 0) (texto: '🔧 $averias ${averias == 1 ? 'avería abierta' : 'averías abiertas'}', color: const Color(0xFFB91C1C), fuerte: true),
        if (salidas > 0) (texto: '🚗 $salidas ${salidas == 1 ? 'salida' : 'salidas'} hoy', color: const Color(0xFF64748B), fuerte: false),
      ];
      final tit = c == null ? 'Check-in de vehículos' : 'Control diario de vehículo';
      agregar(
        'checkin_diario',
        tit,
        'control diario vehiculo checkin carros lavado averias salidas',
        c == null
            ? _Cuadro(
                icono: '🚐',
                fondo: const Color(0xFFDBEAFE),
                titulo: 'Check-in de vehículos',
                numero: p.checkinHoy,
                debajo: p.checkinVehiculos > 0 ? 'de ${p.checkinVehiculos} revisados hoy' : 'revisados hoy',
                lineas: lineas,
                alTocar: () => abrir(ControlDiarioEntrada(api: api, titulo: 'Check-in de vehículos')),
              )
            : _Cuadro(
                icono: '🚐',
                fondo: const Color(0xFFDBEAFE),
                titulo: 'Control diario de vehículo',
                cifra: '${aInt(c['hechos'])}/${aInt(c['total'])}',
                debajo: 'hechos hoy',
                alerta: avisos <= 0 ? null : (avisos == 1 ? '1 aviso por aprobar' : '$avisos avisos por aprobar'),
                lineas: lineas,
                alTocar: () => abrir(ControlDiarioEntrada(api: api)),
              ),
      );
    }
    if (p.ve('checkin_equipos')) {
      agregar(
        'checkin_equipos',
        'Checkin equipos',
        'checkin equipos telefonos computadoras pc auditoria inventario',
        _Cuadro(
          icono: '💻',
          fondo: const Color(0xFFDBEAFE),
          titulo: 'Checkin equipos',
          numero: p.checkinEquiposPorHacer,
          debajo: 'por hacer',
          alTocar: () => abrir(CheckinEquiposPanelPantalla(api: api)),
        ),
      );
    }
    if (p.ve('checkin_llaves')) {
      agregar(
        'checkin_llaves',
        'Checkin llaves',
        'checkin llaves puertas cerraduras tiendas',
        _Cuadro(
          icono: '🔑',
          fondo: const Color(0xFFFEF3C7),
          titulo: 'Checkin llaves',
          numero: p.checkinLlavesPorHacer,
          debajo: 'por hacer',
          alTocar: () => abrir(CheckinLlavesPanelPantalla(api: api)),
        ),
      );
    }
    if (p.ve('checkin_supervisor_tienda')) {
      final sr = p.checkinSupervisorResumen ?? const <String, dynamic>{};
      final visitasMes = aInt(sr['visitas_mes']);
      final promMes = aNum(sr['promedio_mes']);
      final pendMes = aInt(sr['tiendas_pendientes']);
      final critMes = aInt(sr['criticos_mes']);
      final promTxt = promMes.toStringAsFixed(1).replaceAll('.', ',');
      final lineas = <({String texto, Color color, bool fuerte})>[
        if (visitasMes > 0) (texto: 'Prom. $promTxt%', color: promMes >= 85 ? const Color(0xFF15803D) : (promMes >= 65 ? const Color(0xFFB45309) : const Color(0xFFB91C1C)), fuerte: true),
        if (pendMes > 0) (texto: '$pendMes ${pendMes == 1 ? 'tienda pendiente' : 'tiendas pendientes'}', color: const Color(0xFF0369A1), fuerte: false),
      ];
      agregar(
        'checkin_supervisor_tienda',
        'Supervisión Master',
        'supervision master checkin supervisor tienda auditoria',
        _Cuadro(
          icono: '🛡️',
          fondo: const Color(0xFFDBEAFE),
          titulo: 'Supervisión Master',
          numero: visitasMes,
          debajo: visitasMes == 1 ? 'visita este mes' : 'visitas este mes',
          alerta: critMes <= 0 ? null : (critMes == 1 ? '1 crítico este mes' : '$critMes críticos este mes'),
          lineas: lineas,
          alTocar: () => abrir(CheckinSupervisorTiendaPanelPantalla(api: api)),
        ),
      );
    }
    if (p.ve('vehiculos')) {
      agregar(
        'vehiculos',
        'Vehículos',
        'vehiculos flota camiones carros taller mantenimiento',
        _Cuadro(
          icono: '🚚',
          fondo: const Color(0xFFDBEAFE),
          titulo: 'Vehículos',
          numero: p.vehiculosVencidas,
          debajo: p.vehiculosVencidas == 1 ? 'trabajo vencido' : 'trabajos vencidos',
          alTocar: () => abrir(VehiculosPanelPantalla(api: api)),
        ),
      );
    }
    if (p.ve('revision_gratis')) {
      agregar(
        'revision_gratis',
        'Revisión gratis',
        'revision gratis taller clientes qr cambio aceite',
        _Cuadro(
          icono: '🔧',
          fondo: const Color(0xFFDCFCE7),
          titulo: 'Revisión gratis',
          numero: p.revisionPorContactar,
          debajo: 'por contactar',
          alTocar: () => abrir(RevisionPanelPantalla(api: api)),
        ),
      );
    }
    if (p.ve('codigos_barras')) {
      agregar(
        'codigos_barras',
        'Códigos de barras',
        'codigos barras scanner etiquetas sku productos inventario',
        _Cuadro(
          icono: '🔖',
          fondo: const Color(0xFFE2E8F0),
          titulo: 'Códigos de barras',
          numero: p.codigosBarrasSin,
          debajo: 'sin código con existencia',
          alTocar: () => abrir(CodigosBarrasPanelPantalla(api: api)),
        ),
      );
    }

    if (items.isEmpty) {
      return const SizedBox.shrink();
    }

    final porClave = {for (final it in items) it.clave: it};
    final favsExistentes = [for (final k in favoritos) if (porClave.containsKey(k)) porClave[k]!];
    final favSet = {for (final it in favsExistentes) it.clave};

    final q = normalizarBusquedaMiPanel(busqueda);
    final terminos = q.isEmpty ? const <String>[] : q.split(' ').where((t) => t.isNotEmpty).toList();
    bool coincide(_ItemPanel it) => terminos.isEmpty || terminos.every((t) => it.busqueda.contains(t));

    final favsVisibles = [for (final it in favsExistentes) if (coincide(it)) it];
    final otrosVisibles = soloFavoritos
        ? const <_ItemPanel>[]
        : [for (final it in items) if (!favSet.contains(it.clave) && coincide(it)) it];

    Widget grilla(List<_ItemPanel> lista) {
      return LayoutBuilder(
        builder: (context, caja) {
          final anchoMitad = (caja.maxWidth - 10) / 2;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final it in lista)
                SizedBox(
                  key: ValueKey('mipanel_card_${it.clave}'),
                  width: it.anchoCompleto ? caja.maxWidth : anchoMitad,
                  child: _EnvolturaFavorito(
                    clave: it.clave,
                    esFavorito: favSet.contains(it.clave),
                    anchoCompleto: it.anchoCompleto,
                    estrellaClara: it.estrellaClara,
                    alAlternar: () => alAlternarFavorito(it.clave),
                    child: it.widget,
                  ),
                ),
            ],
          );
        },
      );
    }

    final oscuro = Apariencia.instancia.nocturno;
    final colorEncabezadoFav = oscuro ? const Color(0xFFFBBF24) : const Color(0xFF92400E);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BarraBuscadorPanel(
          controller: buscadorCtrl,
          busqueda: busqueda,
          soloFavoritos: soloFavoritos,
          totalOpciones: items.length,
          totalFavoritos: favsExistentes.length,
          alBuscar: alBuscar,
          alCambiarSoloFavoritos: alCambiarSoloFavoritos,
        ),
        if (favsVisibles.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(3, 2, 3, 8),
            child: Row(
              children: [
                Text(
                  '★ FAVORITOS',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: colorEncabezadoFav),
                ),
                const Spacer(),
                Text('Fijados arriba', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: pal.gris)),
              ],
            ),
          ),
          grilla(favsVisibles),
          if (otrosVisibles.isNotEmpty) const SizedBox(height: 16),
        ],
        if (otrosVisibles.isNotEmpty) ...[
          if (favsVisibles.isNotEmpty || terminos.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(3, 0, 3, 8),
              child: Text(
                favsVisibles.isNotEmpty
                    ? 'TODAS LAS OPCIONES'
                    : 'RESULTADOS (${otrosVisibles.length})',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: pal.gris),
              ),
            ),
          grilla(otrosVisibles),
        ],
        if (favsVisibles.isEmpty && otrosVisibles.isEmpty)
          Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
            decoration: BoxDecoration(
              color: pal.tarjeta,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: pal.borde),
            ),
            child: Column(
              children: [
                Icon(
                  soloFavoritos && terminos.isEmpty ? Icons.star_border_rounded : Icons.search_off_rounded,
                  size: 30,
                  color: soloFavoritos && terminos.isEmpty ? const Color(0xFFF59E0B) : pal.gris,
                ),
                const SizedBox(height: 8),
                Text(
                  soloFavoritos && terminos.isEmpty
                      ? 'Aún no tienes favoritos'
                      : 'No encontramos «${busqueda.trim()}»',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta),
                ),
                const SizedBox(height: 4),
                Text(
                  soloFavoritos && terminos.isEmpty
                      ? 'Toca la estrella en cualquier tarjeta para fijarla arriba.'
                      : 'Prueba con otro nombre o muestra todas las opciones.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: pal.gris),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () {
                    buscadorCtrl.clear();
                    alBuscar('');
                    alCambiarSoloFavoritos(false);
                  },
                  child: const Text('Ver todas las opciones'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _BarraBuscadorPanel extends StatelessWidget {
  const _BarraBuscadorPanel({
    required this.controller,
    required this.busqueda,
    required this.soloFavoritos,
    required this.totalOpciones,
    required this.totalFavoritos,
    required this.alBuscar,
    required this.alCambiarSoloFavoritos,
  });

  final TextEditingController controller;
  final String busqueda;
  final bool soloFavoritos;
  final int totalOpciones;
  final int totalFavoritos;
  final ValueChanged<String> alBuscar;
  final ValueChanged<bool> alCambiarSoloFavoritos;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 44,
            decoration: BoxDecoration(
              color: pal.tarjeta,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: pal.borde),
            ),
            child: TextField(
              key: const ValueKey('mipanel_buscador_input'),
              controller: controller,
              onChanged: alBuscar,
              textInputAction: TextInputAction.search,
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: pal.tinta),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 11),
                prefixIcon: Icon(Icons.search_rounded, size: 20, color: pal.gris),
                hintText: 'Buscar opción en Mi panel…',
                hintStyle: TextStyle(fontSize: 14.5, color: pal.gris, fontWeight: FontWeight.w400),
                suffixIcon: busqueda.isEmpty
                    ? null
                    : IconButton(
                        key: const ValueKey('mipanel_buscador_limpiar'),
                        icon: Icon(Icons.close_rounded, size: 19, color: pal.gris),
                        tooltip: 'Limpiar búsqueda',
                        onPressed: () {
                          controller.clear();
                          alBuscar('');
                        },
                      ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _ChipFiltroPanel(
                key: const ValueKey('mipanel_chip_todas'),
                texto: 'Todas ($totalOpciones)',
                activo: !soloFavoritos,
                alTocar: () => alCambiarSoloFavoritos(false),
              ),
              _ChipFiltroPanel(
                key: const ValueKey('mipanel_chip_favoritos'),
                texto: '★ Favoritos ($totalFavoritos)',
                activo: soloFavoritos,
                esFavoritos: true,
                alTocar: () => alCambiarSoloFavoritos(!soloFavoritos),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChipFiltroPanel extends StatelessWidget {
  const _ChipFiltroPanel({
    super.key,
    required this.texto,
    required this.activo,
    required this.alTocar,
    this.esFavoritos = false,
  });

  final String texto;
  final bool activo;
  final bool esFavoritos;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final oscuro = Apariencia.instancia.nocturno;
    final bgActivo = oscuro ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final fgActivo = oscuro ? const Color(0xFF0F172A) : Colors.white;
    return Material(
      color: activo ? bgActivo : pal.tarjeta,
      shape: StadiumBorder(side: BorderSide(color: activo ? bgActivo : pal.borde)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6.5),
          child: Text(
            texto,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: activo ? fgActivo : (esFavoritos && !oscuro ? const Color(0xFF92400E) : pal.tinta),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

class _EnvolturaFavorito extends StatelessWidget {
  const _EnvolturaFavorito({
    required this.clave,
    required this.esFavorito,
    required this.anchoCompleto,
    required this.estrellaClara,
    required this.alAlternar,
    required this.child,
  });

  final String clave;
  final bool esFavorito;
  final bool anchoCompleto;
  final bool estrellaClara;
  final VoidCallback alAlternar;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final oscuro = Apariencia.instancia.nocturno;
    final Color bg;
    final Color border;
    final Color iconColor;
    if (esFavorito) {
      if (oscuro && !estrellaClara) {
        bg = const Color(0x38F59E0B);
        border = const Color(0xFFF59E0B);
        iconColor = const Color(0xFFFBBF24);
      } else {
        bg = const Color(0xFFFEF3C7);
        border = const Color(0xFFF59E0B);
        iconColor = const Color(0xFFD97706);
      }
    } else if (estrellaClara) {
      bg = const Color(0x26FFFFFF);
      border = const Color(0x47FFFFFF);
      iconColor = const Color(0xE6FFFFFF);
    } else if (oscuro) {
      bg = const Color(0x1FFFFFFF);
      border = pal.borde;
      iconColor = pal.gris;
    } else {
      bg = const Color(0xFFF8FAFC);
      border = pal.borde;
      iconColor = pal.gris;
    }

    final boton = Semantics(
      button: true,
      label: esFavorito ? 'Quitar de favoritos' : 'Fijar en favoritos',
      child: GestureDetector(
        key: ValueKey('fav_star_$clave'),
        behavior: HitTestBehavior.opaque,
        onTap: alAlternar,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              shape: BoxShape.circle,
              border: Border.all(color: border),
            ),
            child: Icon(
              esFavorito ? Icons.star_rounded : Icons.star_border_rounded,
              size: 16,
              color: iconColor,
            ),
          ),
        ),
      ),
    );

    return Stack(
      children: [
        child,
        if (anchoCompleto)
          Positioned(top: 0, bottom: 0, right: 26, child: Center(child: boton))
        else
          Positioned(bottom: 4, right: 4, child: boton),
      ],
    );
  }
}

class _FranjaTecno extends StatelessWidget {
  const _FranjaTecno({required this.resumen, required this.alTocar});

  final Map<String, dynamic>? resumen;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final k = aMapa(resumen?['kpis']);
    final ventas = tecnoUsd(aNum(k['ventas_netas']));
    final com = tecnoUsd(aNum(k['comision_ganada']));
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          colors: [Color(0xFF0B0D12), Color(0xFF1C1917), Color(0xFF854D0E)],
          stops: [0, 0.58, 1],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: const Color(0x59FACC15)),
        boxShadow: const [BoxShadow(color: Color(0x42CA8A04), blurRadius: 22, offset: Offset(0, 10))],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 50,
                  height: 50,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: pal.claro(const Color(0x29FACC15)), borderRadius: BorderRadius.circular(13)),
                  child: const Text('⚡', style: TextStyle(fontSize: 24)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('TECNOGHM · Corte 21–20', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFFFACC15))),
                      Text('Ventas $ventas · Comisión ganada $com', style: const TextStyle(fontSize: 12.5, color: Color(0xE8FFFFFF))),
                    ],
                  ),
                ),
                const SizedBox(width: 38),
                const Text('›', style: TextStyle(fontSize: 26, color: Color(0xFFFACC15))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Metas extends StatelessWidget {
  const _Metas({required this.alTocar});

  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(colors: [Color(0xFF4F46E5), Color(0xFF6D28D9), Color(0xFF9333EA)], stops: [0, 0.55, 1], begin: Alignment.topLeft, end: Alignment.bottomRight),
        boxShadow: [BoxShadow(color: Color(0x474F46E5), blurRadius: 22, offset: Offset(0, 10))],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 50,
                  height: 50,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: pal.claro(Color(0x33FFFFFF)), borderRadius: BorderRadius.circular(13)),
                  child: const Text('🏆', style: TextStyle(fontSize: 26)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Metas y logros', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white)),
                      Text('Tus metas, el ranking y tus clientes nuevos', style: TextStyle(fontSize: 12.5, color: Color(0xD9FFFFFF))),
                    ],
                  ),
                ),
                const SizedBox(width: 38),
                Text('›', style: TextStyle(fontSize: 26, color: Color(0xCCFFFFFF))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Un cuadro del inicio: icono con su color, el número a la derecha, el título y la pastilla morada.
class _Cuadro extends StatelessWidget {
  const _Cuadro({
    required this.icono,
    required this.fondo,
    required this.titulo,
    required this.alTocar,
    this.numero,
    this.cifra,
    this.pastilla,
    this.pastillaAmbar = false,
    this.urgente,
    this.debajo,
    this.alerta,
    this.lineas = const [],
  });

  final String icono;
  final Color fondo;
  final String titulo;
  final int? numero;
  final String? pastilla;

  /// La pastilla en ámbar en vez de morada: lo que espera la decisión de quien mira («por aprobar»).
  final bool pastillaAmbar;
  final String? debajo;

  /// En vez de [numero], un texto («3/8»).
  final String? cifra;

  /// Lo que espera a alguien, en ámbar («2 avisos por aprobar»).
  final String? alerta;

  /// Lo que urge, en la píldora roja en vez de la morada («2 vencidas»).
  final String? urgente;

  /// Más líneas debajo, cada una con su color («🧽 2 por lavar» en azul, «🔧 1 avería abierta» en rojo…); [fuerte], en
  /// negrita, como las de color del botón de la web.
  final List<({String texto, Color color, bool fuerte})> lineas;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: pal.tarjeta,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: alTocar,
        child: Container(
          constraints: const BoxConstraints(minHeight: 118),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: pal.claro(Color(0xFFE7E9EC))),
            boxShadow: [BoxShadow(color: Color(0x0D11111A), blurRadius: 2, offset: Offset(0, 1))],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(13)),
                    child: Text(icono, style: const TextStyle(fontSize: 21)),
                  ),
                  const Spacer(),
                  if (cifra != null || numero != null)
                    Text(cifra ?? '$numero', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                ],
              ),
              const SizedBox(height: 10),
              Text(titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.2)),
              if (pastilla != null && pastilla!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: pastillaAmbar
                      ? Pastilla(pastilla!, fondo: const Color(0xFFFEF3C7), letra: const Color(0xFFB45309))
                      : Pastilla(pastilla!, fondo: const Color(0xFFEDE9FE), letra: const Color(0xFF6D28D9)),
                ),
              if (urgente != null && urgente!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Pastilla(urgente!, fondo: const Color(0xFFFEE2E2), letra: const Color(0xFFB91C1C)),
                ),
              if (debajo != null && debajo!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(debajo!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: pal.gris)),
                ),
              if (alerta != null && alerta!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(alerta!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFFB45309)))),
                ),
              for (final l in lineas)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(l.texto,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, fontWeight: l.fuerte ? FontWeight.w800 : FontWeight.w600, color: pal.oscuro(l.color))),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// El sello de un pedido en las listas del panel (`db-sello`): rojo denegado, ámbar mora, verde entregado, gris sin
/// etapa, azul en camino.
Tono tonoDelPedido(PedidoDelPanel p) {
  if (p.denegado) return tonoRojo;
  if (p.estado == 'pending_auth_mora') return tonoAmbar;
  if (p.paso >= 7) return tonoVerde;
  if (p.paso == 0) return tonoGris;
  return tonoAzul;
}

/// Los pedidos de Mi panel: los míos o, con equipo o pasos, sus filtros —Míos / Mi equipo / Por hacer, período,
/// vendedor y las chips de estado o de paso—, como la web. Cada fila abre la ficha del pedido.
class PedidosDelPanelPantalla extends StatefulWidget {
  const PedidosDelPanelPantalla({super.key, required this.api, required this.inicial});

  final Api api;
  final MiPanel inicial;

  @override
  State<PedidosDelPanelPantalla> createState() => _PedidosDelPanelPantallaState();
}

class _PedidosDelPanelPantallaState extends State<PedidosDelPanelPantalla> {
  late MiPanel _p = widget.inicial;
  late final ComentariosEstado _comentarios = ComentariosEstado(widget.api);
  bool _cargando = false;
  bool _subiendoCola = false;

  int get _uidCola {
    final u = widget.api.cacheOffline?.usuarioActual ?? 0;
    return u > 0 ? u : (ColaPedidosOffline.enModoPrueba ? 1 : 0);
  }

  AlmacenLocal? get _localCola => widget.api.cacheOffline?.almacen;

  @override
  void initState() {
    super.initState();
    if (_uidCola > 0) {
      ColaPedidosOffline.instancia.cargar(_uidCola, local: _localCola);
    }
    _verComentarios();
  }

  @override
  void dispose() {
    _comentarios.dispose();
    super.dispose();
  }

  void _verComentarios() => _comentarios.ver([for (final x in _p.pedidos) (tipo: 'pedido', id: x.id)]);

  /// Cambia un filtro: lo demás que ya estaba elegido se conserva, como los enlaces de la web.
  Future<void> _filtrar(Map<String, String?> cambia) async {
    final f = <String, String?>{
      'alcance': _p.alcance,
      'estado': _p.estado,
      'periodo': _p.periodo,
      'vendedor': _p.vendedor > 0 ? '${_p.vendedor}' : null,
      'paso': _p.paso != 'todos' ? _p.paso : null,
      ...cambia,
    };
    final query = <String, String>{
      for (final e in f.entries)
        if (e.value != null && e.value!.isNotEmpty) e.key: e.value!,
    };
    setState(() => _cargando = true);
    try {
      final p = await pedirMiPanel(widget.api, query);
      if (!mounted) return;
      setState(() => _p = p);
      _verComentarios();
    } on ApiError catch (e) {
      if (e.sinRed) {
        final localFiltrado = await _filtrarOfflineLocal(query);
        if (localFiltrado != null && mounted) {
          setState(() => _p = localFiltrado);
          if (mounted) setState(() => _cargando = false);
          return;
        }
      }
      if (mounted) avisoCorto(context, e.sinRed ? '${e.avisoCorto}.' : e.mensaje, mal: true);
    }
    if (mounted) setState(() => _cargando = false);
  }

  /// Filtra localmente sobre los paquetes cacheados de Mi panel (`mios`, `equipo` o `por_hacer`) cuando no hay red.
  Future<MiPanel?> _filtrarOfflineLocal(Map<String, String> query) async {
    final alc = query['alcance'] ?? _p.alcance;
    final est = query['estado'] ?? 'todos';
    final per = query['periodo'] ?? _p.periodo;
    final vendId = aInt(query['vendedor']);
    final pasoFiltro = query['paso'] ?? 'todos';

    final candidatos = <Map<String, String>?>[
      {'alcance': alc, 'estado': 'todos', 'periodo': per},
      {'alcance': alc, 'estado': _p.estado, 'periodo': per},
      {'alcance': alc, 'estado': 'todos', 'periodo': 'todo'},
      if (alc == 'mios') null,
    ];
    Map<String, dynamic>? crudo;
    for (final q in candidatos) {
      crudo = await widget.api.leerCache('/mi-panel/datos', query: q);
      if (crudo != null) break;
    }
    if (crudo == null) return null;

    final base = MiPanel.fromJson(crudo);
    final vendNombre = vendId > 0 ? (base.vendedores[vendId] ?? _p.vendedores[vendId] ?? '').trim().toLowerCase() : '';

    bool coincideEstado(PedidoDelPanel x, String claveEst) {
      if (claveEst.isEmpty || claveEst == 'todos') return true;
      if (x.estado == claveEst) return true;
      return switch (claveEst) {
        'por_autorizar' => x.paso == 1 && !x.denegado,
        'en_proceso' => !x.denegado && x.paso >= 2 && x.paso < 8,
        'facturados' => !x.denegado && x.paso >= 4,
        'entregados' => !x.denegado && x.paso >= 8,
        'denegados' => x.denegado,
        _ => x.estado == claveEst,
      };
    }

    bool coincidePaso(PedidoDelPanel x, String clavePaso) {
      if (clavePaso.isEmpty || clavePaso == 'todos') return true;
      if (x.estado == clavePaso) return true;
      return switch (clavePaso) {
        'autorizar' => x.paso == 1 && !x.denegado,
        'negociacion' || 'verificar_negociacion' => x.paso == 2 && !x.denegado,
        'facturacion' || 'facturar' => x.paso == 3 && !x.denegado,
        'predespacho' || 'apartar' => (x.paso == 4 || x.paso == 5) && !x.denegado,
        'verificacion' || 'verificar' => x.paso == 6 && !x.denegado,
        'ruta' => x.paso == 7 && !x.denegado,
        _ => true,
      };
    }

    final filtrados = base.pedidos.where((x) {
      if (vendNombre.isNotEmpty && x.vendedor.trim().toLowerCase() != vendNombre) return false;
      if (alc == 'por_hacer') return coincidePaso(x, pasoFiltro);
      return coincideEstado(x, est);
    }).toList();

    final datosMod = Map<String, dynamic>.from(aMapa(crudo['datos']));
    final filtrosMod = Map<String, dynamic>.from(aMapa(datosMod['filtros']))
      ..['alcance'] = alc
      ..['estado'] = est
      ..['periodo'] = per
      ..['vendedor'] = vendId
      ..['paso'] = pasoFiltro;
    datosMod['filtros'] = filtrosMod;
    final panelFiltrado = MiPanel.fromJson({
      ...crudo,
      '_offline': true,
      'datos': datosMod,
    });
    return MiPanel(
      secciones: panelFiltrado.secciones,
      pedidos: filtrados,
      filtros: panelFiltrado.filtros,
      solicitudes: panelFiltrado.solicitudes,
      presupuestos: panelFiltrado.presupuestos,
      descuentos: panelFiltrado.descuentos,
      asistencias: panelFiltrado.asistencias,
      miAviso: panelFiltrado.miAviso,
      convPropia: panelFiltrado.convPropia,
      pasos: panelFiltrado.pasos,
      procesoPorHacer: panelFiltrado.procesoPorHacer,
      trasladosResumen: panelFiltrado.trasladosResumen,
      inventarioPorHacer: panelFiltrado.inventarioPorHacer,
      prospectosPorRevisar: panelFiltrado.prospectosPorRevisar,
      checkinHoy: panelFiltrado.checkinHoy,
      checkinVehiculos: panelFiltrado.checkinVehiculos,
      controlDiario: panelFiltrado.controlDiario,
      lavadoHoy: panelFiltrado.lavadoHoy,
      averiasAbiertas: panelFiltrado.averiasAbiertas,
      salidasHoy: panelFiltrado.salidasHoy,
      checkinEquiposPorHacer: panelFiltrado.checkinEquiposPorHacer,
      checkinLlavesPorHacer: panelFiltrado.checkinLlavesPorHacer,
      checkinSupervisorResumen: panelFiltrado.checkinSupervisorResumen,
      deudasColaboradoresResumen: panelFiltrado.deudasColaboradoresResumen,
      verificacionPagosTiendaResumen: panelFiltrado.verificacionPagosTiendaResumen,
      entregasGhmResumen: panelFiltrado.entregasGhmResumen,
      vehiculosVencidas: panelFiltrado.vehiculosVencidas,
      revisionPorContactar: panelFiltrado.revisionPorContactar,
      codigosBarrasSin: panelFiltrado.codigosBarrasSin,
      tareasResumen: panelFiltrado.tareasResumen,
      observacionesResumen: panelFiltrado.observacionesResumen,
      marketingHoy: panelFiltrado.marketingHoy,
      egresosPorAprobar: panelFiltrado.egresosPorAprobar,
      agendaPendientesHoy: panelFiltrado.agendaPendientesHoy,
      porHacerPasos: panelFiltrado.porHacerPasos,
      estados: panelFiltrado.estados,
      periodos: panelFiltrado.periodos,
      puedeSolicitar: panelFiltrado.puedeSolicitar,
      puedePresupuestar: panelFiltrado.puedePresupuestar,
      puedeMetas: panelFiltrado.puedeMetas,
      metaTiendaFranja: panelFiltrado.metaTiendaFranja,
      favoritos: panelFiltrado.favoritos,
      tecnoSolo: panelFiltrado.tecnoSolo,
      tecnoResumen: panelFiltrado.tecnoResumen,
      esOffline: true,
      offlineEn: panelFiltrado.offlineEn,
    );
  }

  Future<void> _abrir(PedidoDelPanel x) async {
    await abrirFichaPedido(
      context,
      widget.api,
      pedidoId: x.id,
      conv: _p.convPropia,
      snapshotInicial: {
        'pedido_id': x.id,
        'folio': x.folio,
        'cliente': x.cliente,
        'vendedor': x.vendedor,
        'total': x.total,
        'estado': x.estado,
        'estado_label': x.estadoLabel,
        'paso': x.paso,
        'denegado': x.denegado,
        'fecha': x.hace,
      },
    );
    if (mounted) _filtrar(const {});
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        title: Text(p.conFiltros ? 'Pedidos' : 'Mis pedidos'),
        backgroundColor: pal.pantalla(pal.superficie),
        bottom: _cargando ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: RefreshIndicator(
        onRefresh: () => _filtrar(const {}),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 30),
          children: [
            if (p.esOffline) BannerDatosOffline(guardadoEn: p.offlineEn, alReintentar: () => _filtrar(const {})),
            _bannerColaPedidosOffline(),
            if (p.conFiltros) _filtros(p),
            if (p.pedidos.isEmpty)
              Padding(
                padding: const EdgeInsets.all(28),
                child: Text(
                  p.alcance == 'por_hacer'
                      ? 'No hay pedidos esperando por ti.'
                      : (p.conFiltros ? 'No hay pedidos con estos filtros.' : 'Todavía no has hecho ningún pedido.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: pal.gris, fontSize: 14),
                ),
              )
            else
              for (final x in p.pedidos) _FilaPedido(p: x, panel: p, comentarios: _comentarios, alTocar: () => _abrir(x), api: widget.api),
          ],
        ),
      ),
    );
  }

  Widget _filtros(MiPanel p) {
    final admin = aBool(p.filtros['admin']);
    final segmentos = <(String, String)>[
      ('mios', 'Míos'),
      if (aBool(p.filtros['equipo'])) ('equipo', admin ? 'Todos' : 'Mi equipo'),
      if (aBool(p.filtros['bandeja'])) ('por_hacer', 'Por hacer${p.porHacer > 0 ? ' · ${p.porHacer}' : ''}'),
    ];
    final chips = <Widget>[];
    if (p.alcance == 'por_hacer') {
      final pasos = p.pasosDeMiRol;
      if (pasos.length > 1) {
        chips.add(_Chip(texto: 'Todos', n: p.porHacer, activo: p.paso == 'todos', morado: false, alTocar: () => _filtrar({'paso': null})));
      }
      for (final paso in pasos) {
        chips.add(_Chip(
          texto: p.porHacerPasos[paso] ?? paso,
          n: p.porPaso[paso] ?? 0,
          activo: paso == p.paso || pasos.length == 1,
          morado: true,
          alTocar: () => _filtrar({'paso': paso}),
        ));
      }
    } else if (aBool(p.filtros['equipo'])) {
      for (final e in p.estados.entries) {
        chips.add(_Chip(
          texto: e.value,
          n: p.conteos[e.key] ?? 0,
          activo: e.key == p.estado,
          morado: e.key == 'por_autorizar',
          alTocar: () => _filtrar({'estado': e.key}),
        ));
      }
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(color: pal.borde, borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                for (final s in segmentos)
                  Expanded(
                    child: GestureDetector(
                      onTap: () => _filtrar({'alcance': s.$1, if (s.$1 != 'equipo') 'vendedor': null, if (s.$1 != 'por_hacer') 'paso': null}),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                        decoration: BoxDecoration(
                          color: p.alcance == s.$1 ? pal.tarjeta : Colors.transparent,
                          borderRadius: BorderRadius.circular(9),
                          boxShadow: p.alcance == s.$1 ? [BoxShadow(color: Color(0x1F0F172A), blurRadius: 2, offset: Offset(0, 1))] : null,
                        ),
                        child: Text(
                          s.$2,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.alcance == s.$1 ? pal.tinta : pal.oscuro(Color(0xFF475569))),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (p.alcance != 'por_hacer')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  if (p.alcance == 'equipo')
                    Expanded(
                      child: _Selector<int>(
                        valor: p.vendedor,
                        opciones: [(0, 'Todos los vendedores'), for (final e in p.vendedores.entries) (e.key, e.value)],
                        alCambiar: (v) => _filtrar({'vendedor': v == 0 ? null : '$v'}),
                      ),
                    ),
                  if (p.alcance == 'equipo') const SizedBox(width: 8),
                  Expanded(
                    child: _Selector<String>(
                      valor: p.periodo,
                      opciones: [for (final e in p.periodos.entries) (e.key, e.value)],
                      alCambiar: (v) => _filtrar({'periodo': v}),
                    ),
                  ),
                ],
              ),
            ),
          if (chips.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(spacing: 6, runSpacing: 6, children: chips),
            ),
        ],
      ),
    );
  }

  Widget _bannerColaPedidosOffline() {
    final uid = _uidCola;
    if (uid <= 0) return const SizedBox.shrink();
    return ValueListenableBuilder<int>(
      valueListenable: ColaPedidosOffline.instancia.cambios,
      builder: (context, _, __) {
        final cola = ColaPedidosOffline.instancia.pendientesDe(uid);
        if (cola.isEmpty) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          decoration: BoxDecoration(
            color: pal.nocturno ? const Color(0xFF1E3A8A) : const Color(0xFFEFF6FF),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: pal.nocturno ? const Color(0xFF3B82F6) : const Color(0xFFBFDBFE)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text('⏳', style: TextStyle(fontSize: 18)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${cola.length} solicitud${cola.length == 1 ? '' : 'es'} en cola sin conexión',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta),
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: _subiendoCola
                        ? null
                        : () async {
                            setState(() => _subiendoCola = true);
                            try {
                              final n = await ColaPedidosOffline.instancia.sincronizar(widget.api, uid, local: _localCola);
                              if (!context.mounted) return;
                              if (n > 0) {
                                avisoCorto(context, '✓ Se enviaron $n solicitud(es).');
                                _filtrar(const {});
                              } else {
                                avisoCorto(context, 'Aún sin conexión para enviar.', mal: true);
                              }
                            } finally {
                              if (mounted) setState(() => _subiendoCola = false);
                            }
                          },
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    ),
                    child: Text(_subiendoCola ? 'Enviando…' : 'Enviar ahora', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              for (final item in cola.take(4))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Text(item.iconoTipo, style: const TextStyle(fontSize: 13)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${item.etiquetaTipo} · ${item.clienteNombre.isEmpty ? 'Cliente' : item.clienteNombre}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.tinta2),
                        ),
                      ),
                      Text(
                        usd(item.totalEstimado),
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Selector<T> extends StatelessWidget {
  const _Selector({required this.valor, required this.opciones, required this.alCambiar});

  final T valor;
  final List<(T, String)> opciones;
  final ValueChanged<T> alCambiar;

  @override
  Widget build(BuildContext context) {
    final hay = opciones.any((o) => o.$1 == valor);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.borde)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: hay ? valor : null,
          isExpanded: true,
          style: TextStyle(fontSize: 13.5, color: pal.tinta),
          items: [for (final o in opciones) DropdownMenuItem<T>(value: o.$1, child: Text(o.$2, overflow: TextOverflow.ellipsis))],
          onChanged: (v) {
            if (v != null) alCambiar(v);
          },
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.texto, required this.n, required this.activo, required this.morado, required this.alTocar});

  final String texto;
  final int n;
  final bool activo;
  final bool morado;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final color = morado ? const Color(0xFF6D28D9) : pal.azulPrimario;
    return Material(
      color: activo ? color : pal.tarjeta,
      shape: StadiumBorder(side: BorderSide(color: activo ? color : pal.borde)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Text.rich(TextSpan(
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: activo ? Colors.white : pal.oscuro(Color(0xFF334155))),
            children: [TextSpan(text: texto), TextSpan(text: '  $n', style: const TextStyle(fontWeight: FontWeight.w900))],
          )),
        ),
      ),
    );
  }
}

class _FilaPedido extends StatelessWidget {
  const _FilaPedido({required this.p, required this.panel, required this.comentarios, required this.alTocar, required this.api});

  final PedidoDelPanel p;
  final MiPanel panel;
  final ComentariosEstado comentarios;
  final VoidCallback alTocar;
  final Api api;

  @override
  Widget build(BuildContext context) {
    final tono = tonoDelPedido(p);
    final conVendedor = (panel.alcance == 'equipo' || panel.alcance == 'por_hacer') && p.vendedor.isNotEmpty;
    final tarjeta = Material(
      color: pal.tarjeta,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: alTocar,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.claro(Color(0xFFE7E9EC)))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(child: Text(p.folio, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta))),
                  Text(usd(p.total), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.tinta, fontFeatures: [FontFeature.tabularFigures()])),
                ],
              ),
              Padding(padding: const EdgeInsets.only(top: 3), child: Text(p.cliente, style: TextStyle(fontSize: 12.5, color: pal.gris))),
              // El vendedor (3 nov 2026, Marcos: «que se resalte más»): en su pastilla, en negrita y en tinta, como la web
              // (`.db-vend` de chat/dashboard). Sin color propio: el color es del estado.
              if (conVendedor)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(7, 3, 10, 3),
                    decoration: BoxDecoration(color: pal.claro(const Color(0xFFF1F5F9)), borderRadius: BorderRadius.circular(8)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.person_outline_rounded, size: 16, color: pal.oscuro(const Color(0xFF475569))),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(p.vendedor,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                        ),
                      ],
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Flexible(child: Sello(p.estadoLabel, tono)),
                    const Spacer(),
                    Text(panel.conFiltros ? p.hace : '', style: TextStyle(fontSize: 11.5, color: pal.gris)),
                  ],
                ),
              ),
              if (p.paso > 0 || p.denegado)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: LineaDePasos(
                    paso: p.paso,
                    denegado: p.denegado,
                    // Las etiquetas del servidor si trae la línea de ocho (`pasos_v2`); si no, las de la app.
                    etiquetas: panel.pasos.length == pasosPedido.length ? [for (var n = 1; n <= pasosPedido.length; n++) panel.pasos[n] ?? pasosPedido[n - 1]] : pasosPedido,
                  ),
                ),
              Row(
                children: [
                  ListenableBuilder(
                    listenable: comentarios,
                    builder: (context, _) {
                      final info = comentarios.de('pedido', p.id);
                      if (info == null) return const SizedBox.shrink();
                      return TextButton(
                        onPressed: () async {
                          await abrirComentarios(context, api, tipo: 'pedido', id: p.id, titulo: 'Pedido ${p.folio}');
                          await comentarios.repasar();
                        },
                        child: Text(info.sinLeer > 0 ? '💬 ${info.sinLeer} nuevo${info.sinLeer == 1 ? '' : 's'}' : '💬 Comentarios',
                            style: TextStyle(color: info.sinLeer > 0 ? pal.oscuro(Color(0xFFEA580C)) : pal.azulPrimario, fontWeight: FontWeight.w700)),
                      );
                    },
                  ),
                  const Spacer(),
                  Text('Ver completo ›', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.azulPrimario)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          tarjeta,
          Positioned(
            top: -7,
            right: -5,
            child: IgnorePointer(
              child: ListenableBuilder(
                listenable: comentarios,
                builder: (context, _) {
                  final info = comentarios.de('pedido', p.id);
                  return info == null || info.conteo <= 0 ? const SizedBox.shrink() : _NumeroDeComentarios(info: info);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Cuántos comentarios tiene el pedido, en la esquina de su ficha (6 nov 2026, como la web). El naranja lleno es que hay
/// alguno sin leer; el suave, que ya los leíste.
class _NumeroDeComentarios extends StatelessWidget {
  const _NumeroDeComentarios({required this.info});

  final InfoComentarios info;

  @override
  Widget build(BuildContext context) {
    final nuevos = info.sinLeer > 0;
    return Container(
      constraints: const BoxConstraints(minWidth: 24),
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: nuevos ? const Color(0xFFF97316) : pal.claro(const Color(0xFFFFEDD5)),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: pal.tarjeta, width: 2),
      ),
      child: Text(
        info.conteo > 99 ? '99+' : '${info.conteo}',
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, height: 1, color: nuevos ? Colors.white : pal.oscuro(const Color(0xFFC2410C))),
      ),
    );
  }
}

/// Las solicitudes de pago o los presupuestos: son la misma tabla y se pintan igual (`_db_presupuesto`).
class DocumentosDelPanelPantalla extends StatelessWidget {
  const DocumentosDelPanelPantalla({super.key, required this.titulo, required this.documentos, required this.vacio, this.enlace});

  final String titulo;
  final List<DocumentoDelPanel> documentos;
  final String vacio;

  /// El texto y la ruta del sistema (se abre en el navegador).
  final (String, String)? enlace;

  static Tono tonoDe(String estado) => switch (estado) {
        'aprobado' || 'ejecutado' => tonoVerde,
        'rechazado' => tonoRojo,
        'en_observacion' || 'en_espera' => tonoAmbar,
        'solicitado' => tonoAzul,
        _ => tonoGris,
      };

  @override
  Widget build(BuildContext context) {
    final e = enlace;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: Text(titulo), backgroundColor: pal.pantalla(pal.superficie)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 30),
        children: [
          if (e != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: OutlinedButton(onPressed: () => abrirEnlace(context, '$servidor${e.$2}'), child: Text(e.$1)),
            ),
          if (documentos.isEmpty)
            Padding(padding: const EdgeInsets.all(28), child: Text(vacio, textAlign: TextAlign.center, style: TextStyle(color: pal.gris, fontSize: 14)))
          else
            for (final d in documentos)
              _Fila(
                titulo: d.titulo,
                monto: usd(d.total),
                sub: d.proveedor,
                sello: Sello(d.estadoLabel, tonoDe(d.estado)),
                fecha: d.fecha,
              ),
        ],
      ),
    );
  }
}

/// Las autorizaciones de descuento que pedí y en qué quedaron.
class DescuentosPantalla extends StatelessWidget {
  const DescuentosPantalla({super.key, required this.descuentos});

  final List<DescuentoDelPanel> descuentos;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: const Text('Solicitudes de descuento'), backgroundColor: pal.pantalla(pal.superficie)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 30),
        children: [
          if (descuentos.isEmpty)
            Padding(
              padding: EdgeInsets.all(28),
              child: Text('No has pedido ningún descuento especial.', textAlign: TextAlign.center, style: TextStyle(color: pal.gris, fontSize: 14)),
            )
          else
            for (final d in descuentos)
              _Fila(
                titulo: 'Autorizó ${d.aprobador}',
                monto: '${formatoMonto(d.descuento2).replaceFirst(RegExp(r',?0+$'), '')}%',
                sub: d.factura.isEmpty ? '' : 'Usada en la factura ${d.factura}',
                sello: switch (d.estado) {
                  'usada' => const Sello('Usada', tonoVerde),
                  'caducada' => const Sello('Caducada sin usar', tonoGris),
                  _ => const Sello('Vigente', tonoAmbar),
                },
                fecha: d.cuando,
              ),
        ],
      ),
    );
  }
}

class _Fila extends StatelessWidget {
  const _Fila({required this.titulo, required this.monto, required this.sub, required this.sello, required this.fecha});

  final String titulo;
  final String monto;
  final String sub;
  final Widget sello;
  final String fecha;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.claro(Color(0xFFE7E9EC)))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(titulo, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta))),
              const SizedBox(width: 8),
              Text(monto, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.tinta, fontFeatures: [FontFeature.tabularFigures()])),
            ],
          ),
          if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(sub, style: TextStyle(fontSize: 12.5, color: pal.gris))),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [Flexible(child: sello), const Spacer(), Text(fecha, style: TextStyle(fontSize: 11.5, color: pal.gris))]),
          ),
        ],
      ),
    );
  }
}

/// Botón rápido en la barra superior de Mi panel para descargar o actualizar manualmente el material sin conexión
/// en cualquier momento del día (aparte de las descargas automáticas programadas de las 12:00 p. m. y 1:00 a. m.).
class _BotonOfflineMiPanel extends StatelessWidget {
  const _BotonOfflineMiPanel();

  String _horaLegible(String? iso) {
    if (iso == null || iso.isEmpty) return '';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return '';
    final hh = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final mm = dt.minute.toString().padLeft(2, '0');
    final ap = dt.hour < 12 ? 'a. m.' : 'p. m.';
    final hoy = DateTime.now();
    final esHoy = dt.year == hoy.year && dt.month == hoy.month && dt.day == hoy.day;
    return esHoy ? 'hoy $hh:$mm $ap' : '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} $hh:$mm $ap';
  }

  ChatsEstado? _chatsOpcionales(BuildContext context) {
    try {
      return Provider.of<ChatsEstado?>(context, listen: false);
    } catch (_) {
      return null;
    }
  }

  void _abrirHoja(BuildContext context) {
    final app = context.read<AppEstado>();
    final chats = _chatsOpcionales(context);
    final uid = app.arranque?.usuarioId ?? 0;
    SincronizadorOffline.instancia.cargarPreferencia(app.local, usuarioId: uid);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (hoja) => _HojaCentroOfflineMiPanel(
        app: app,
        chats: chats,
        uid: uid,
        horaLegible: _horaLegible,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final uid = context.select<AppEstado, int>((a) => a.arranque?.usuarioId ?? 0);
    final chats = _chatsOpcionales(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        SincronizadorOffline.instancia,
        GestorColasOffline.instancia.cambios,
        if (chats != null) chats,
      ]),
      builder: (context, _) {
        final sync = SincronizadorOffline.instancia;
        final colas = GestorColasOffline.instancia.resumenMemoria(uid, chats: chats);
        final iconoBase = sync.descargando
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  value: sync.progreso,
                  strokeWidth: 2.3,
                  color: const Color(0xFF16A34A),
                ),
              )
            : Icon(
                colas.hayErrores
                    ? Icons.cloud_off_rounded
                    : (colas.hayPendientes
                        ? Icons.cloud_upload_outlined
                        : (sync.ultimaSincronizacionIso != null ? Icons.cloud_done_outlined : Icons.cloud_download_outlined)),
                color: colas.hayErrores
                    ? const Color(0xFFDC2626)
                    : (colas.hayPendientes ? const Color(0xFFD97706) : pal.tinta),
              );

        return IconButton(
          key: const ValueKey('mipanel_icono_offline'),
          tooltip: colas.hayPendientes ? 'Envíos pendientes (${colas.total})' : 'Material sin conexión',
          onPressed: () => _abrirHoja(context),
          icon: !colas.hayPendientes
              ? iconoBase
              : Stack(
                  clipBehavior: Clip.none,
                  children: [
                    iconoBase,
                    Positioned(
                      right: -6,
                      top: -5,
                      child: Container(
                        key: const ValueKey('mipanel_badge_colas_offline'),
                        constraints: const BoxConstraints(minWidth: 17, minHeight: 17),
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colas.hayErrores ? const Color(0xFFDC2626) : const Color(0xFFD97706),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: pal.barra, width: 1.5),
                        ),
                        child: Text(
                          colas.total > 99 ? '99+' : '${colas.total}',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            height: 1.05,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}

class _HojaCentroOfflineMiPanel extends StatefulWidget {
  const _HojaCentroOfflineMiPanel({
    required this.app,
    required this.chats,
    required this.uid,
    required this.horaLegible,
  });

  final AppEstado app;
  final ChatsEstado? chats;
  final int uid;
  final String Function(String?) horaLegible;

  @override
  State<_HojaCentroOfflineMiPanel> createState() => _HojaCentroOfflineMiPanelState();
}

class _HojaCentroOfflineMiPanelState extends State<_HojaCentroOfflineMiPanel> {
  List<ItemBandejaOffline> _items = const [];
  bool _cargandoCola = true;
  bool _subiendoCola = false;

  @override
  void initState() {
    super.initState();
    GestorColasOffline.instancia.cambios.addListener(_recargarCola);
    _recargarCola();
  }

  @override
  void dispose() {
    GestorColasOffline.instancia.cambios.removeListener(_recargarCola);
    super.dispose();
  }

  Future<void> _recargarCola() async {
    final lista = await GestorColasOffline.instancia.listarTodo(
      widget.uid,
      local: widget.app.local,
      chats: widget.chats,
    );
    if (!mounted) return;
    setState(() {
      _items = lista;
      _cargandoCola = false;
    });
  }

  Future<void> _subirTodo() async {
    if (_subiendoCola) return;
    setState(() => _subiendoCola = true);
    try {
      final subidos = await GestorColasOffline.instancia.sincronizarTodo(
        widget.app.api,
        widget.uid,
        local: widget.app.local,
        chats: widget.chats,
      );
      await _recargarCola();
      if (!mounted) return;
      avisoCorto(
        context,
        subidos > 0
            ? 'Se subieron $subidos envío(s) pendientes.'
            : (_items.isEmpty ? 'Todo al día.' : 'No se pudieron subir aún (revisa tu señal o los avisos en rojo).'),
        mal: subidos == 0 && _items.isNotEmpty,
      );
    } finally {
      if (mounted) setState(() => _subiendoCola = false);
    }
  }

  Future<void> _confirmarDescarte(ItemBandejaOffline item) async {
    final fn = item.descartar;
    if (fn == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Descartar este envío pendiente?'),
        content: Text(
          'Se eliminará de la cola local «${item.titulo}» (${item.modulo}). Esta acción no se puede deshacer.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB91C1C)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Descartar'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await fn();
      await _recargarCola();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SincronizadorOffline.instancia,
      builder: (context, _) {
        final sync = SincronizadorOffline.instancia;
        final hora = widget.horaLegible(sync.ultimaSincronizacionIso);
        final resumen = sync.ultimoResumen ?? '';
        final conError = _items.where((x) => x.tieneError).length;
        final maxAlto = MediaQuery.sizeOf(context).height * 0.82;

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxAlto),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 2, 18, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: pal.claro(const Color(0xFFDCFCE7)),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(Icons.cloud_sync_rounded, color: pal.oscuro(const Color(0xFF15803D)), size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Centro sin conexión', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
                            Text(
                              'Copia automática en Wi-Fi: 12:00 p. m. y 1:00 a. m.',
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.gris),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: pal.claro(const Color(0xFFF8FAFC)),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: pal.borde),
                    ),
                    child: Text(
                      resumen.isNotEmpty
                          ? '${hora.isNotEmpty ? 'Última descarga ($hora): ' : ''}$resumen'
                          : 'Aún no has descargado el paquete completo hoy. Puedes actualizarlo manualmente cuando quieras.',
                      style: TextStyle(fontSize: 13, color: pal.tinta2, height: 1.35),
                    ),
                  ),
                  if (!_cargandoCola && _items.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            conError > 0
                                ? 'Bandeja de envíos pendientes (${_items.length} · $conError con aviso)'
                                : 'Bandeja de envíos pendientes (${_items.length})',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: pal.oscuro(conError > 0 ? const Color(0xFFB91C1C) : pal.tinta),
                            ),
                          ),
                        ),
                        FilledButton.tonalIcon(
                          key: const ValueKey('btn_bandeja_subir_todo'),
                          onPressed: _subiendoCola ? null : _subirTodo,
                          icon: _subiendoCola
                              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.cloud_upload_rounded, size: 17),
                          label: Text(_subiendoCola ? 'Subiendo…' : 'Subir todo'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final item in _items)
                      Container(
                        key: ValueKey('item_cola_${item.idUnico}'),
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                        decoration: BoxDecoration(
                          color: pal.claro(item.tieneError ? const Color(0xFFFEF2F2) : const Color(0xFFFFFBEB)),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: pal.claro(item.tieneError ? const Color(0xFFFCA5A5) : const Color(0xFFFDE68A)),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Text(item.icono, style: const TextStyle(fontSize: 18)),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.modulo.toUpperCase(),
                                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.3, color: pal.gris),
                                  ),
                                  Text(
                                    item.titulo,
                                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta),
                                  ),
                                  if (item.subtitulo.isNotEmpty)
                                    Text(
                                      item.subtitulo,
                                      style: TextStyle(fontSize: 12, color: pal.gris),
                                    ),
                                  if (item.tieneError)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Text(
                                        '⚠️ ${item.error}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: pal.oscuro(const Color(0xFFB91C1C)),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (item.compartirPdf != null)
                              IconButton(
                                key: ValueKey('btn_pdf_${item.idUnico}'),
                                tooltip: 'Compartir comprobante PDF provisional',
                                onPressed: () async {
                                  final err = await item.compartirPdf!();
                                  if (err != null && context.mounted) {
                                    avisoCorto(context, err, mal: true);
                                  }
                                },
                                icon: Icon(Icons.picture_as_pdf_rounded, size: 20, color: pal.oscuro(const Color(0xFF1D4ED8))),
                              ),
                            if (item.descartar != null && item.tieneError)
                              IconButton(
                                tooltip: 'Descartar envío rechazado',
                                onPressed: _subiendoCola ? null : () => _confirmarDescarte(item),
                                icon: Icon(Icons.delete_outline_rounded, size: 20, color: pal.oscuro(const Color(0xFFB91C1C))),
                              ),
                          ],
                        ),
                      ),
                  ],
                  const SizedBox(height: 14),
                  if (sync.descargando) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            sync.etapaActual.isEmpty ? 'Descargando material…' : sync.etapaActual,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta),
                          ),
                        ),
                        if (sync.progreso != null)
                          Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: Text(
                              '${(sync.progreso!.clamp(0.0, 1.0) * 100).floor().clamp(0, 99)} %',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: pal.oscuro(const Color(0xFF15803D)),
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: LinearProgressIndicator(value: sync.progreso, minHeight: 6),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () => sync.detener(),
                      icon: const Icon(Icons.stop_circle_outlined, size: 18),
                      label: const Text('Detener descarga'),
                    ),
                  ] else
                    FilledButton.icon(
                      key: const ValueKey('btn_mipanel_descargar_offline'),
                      onPressed: widget.app.arranque == null
                          ? null
                          : () {
                              sync.descargarAhora(
                                api: widget.app.api,
                                local: widget.app.local,
                                arranque: widget.app.arranque,
                                chats: widget.chats,
                              );
                            },
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 46),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.cloud_download_rounded, size: 20),
                      label: const Text('Descargar material offline ahora', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
