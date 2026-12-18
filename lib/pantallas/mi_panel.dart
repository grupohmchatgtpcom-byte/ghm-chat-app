import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../config.dart';
import '../estado/app_estado.dart';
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

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void didUpdateWidget(covariant MiPanelPantalla old) {
    super.didUpdateWidget(old);
    if (old.vez != widget.vez) _cargar();
  }

  Future<void> _cargar() async {
    if (_cargando) return;
    final api = context.read<AppEstado>().api;
    if (_panel == null) {
      final cache = await api.leerCache('/mi-panel/datos');
      if (cache != null && mounted && _panel == null) {
        setState(() => _panel = MiPanel.fromJson(cache));
      }
    }
    if (!mounted) return;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final p = await pedirMiPanel(api);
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
              _Botones(panel: p, abrir: _abrir),
              if (!p.puedeMetas && !p.tecnoSolo && !p.secciones.values.any((v) => v) && p.miAviso == null)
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

/// Los botones del inicio, de dos en dos: Metas y logros a lo ancho, con su color.
class _Botones extends StatelessWidget {
  const _Botones({required this.panel, required this.abrir});

  final MiPanel panel;
  final Future<void> Function(Widget) abrir;

  @override
  Widget build(BuildContext context) {
    final p = panel;
    final api = context.read<AppEstado>().api;
    final appEstado = context.watch<AppEstado>();
    final cuadros = <Widget>[];
    final tk = aMapa(p.tecnoResumen?['kpis']);
    if (p.tecnoSolo) {
      if (p.ve('tecno_ventas')) {
        final factPend = aInt(tk['facturas_pendientes']);
        cuadros.add(_Cuadro(
          icono: '🧾',
          fondo: const Color(0xFFFEF9C3),
          titulo: 'Mis Ventas',
          numero: aInt(tk['facturas_total']),
          pastilla: factPend > 0 ? '$factPend por cobrar' : '${tecnoUsd(aNum(tk['ventas_netas']))} vendido',
          pastillaAmbar: factPend > 0,
          alTocar: () => abrir(TecnoVentasPantalla(api: api)),
        ));
      }
      if (p.ve('tecno_comisiones')) {
        cuadros.add(_Cuadro(
          icono: '💎',
          fondo: const Color(0xFF0B0D12),
          titulo: 'Mis Comisiones',
          cifra: tecnoUsd(aNum(tk['comision_ganada'])),
          pastilla: 'A pagar ${tecnoUsd(aNum(tk['pagar']))}',
          alTocar: () => abrir(TecnoComisionesPantalla(api: api)),
        ));
      }
      if (p.ve('tecno_catalogo')) {
        cuadros.add(_Cuadro(
          icono: '📦',
          fondo: const Color(0xFFFEF9C3),
          titulo: 'Catálogo TECNOGHM',
          numero: aInt(tk['productos_con_stock']),
          pastilla: 'Modo cliente',
          alTocar: () => abrir(TecnoCatalogoPantalla(api: api)),
        ));
      }
      if (p.ve('tecno_estadisticas')) {
        cuadros.add(_Cuadro(
          icono: '📊',
          fondo: const Color(0xFFFEF3C7),
          titulo: 'Mis Estadísticas',
          cifra: '${tecnoNum(aNum(tk['tasa_cobro']))}%',
          pastilla: 'Corte 21–20',
          alTocar: () => abrir(TecnoEstadisticasPantalla(api: api)),
        ));
      }
    } else if (appEstado.puedePanelTecno) {
      cuadros.add(_Cuadro(
        icono: '⚡',
        fondo: const Color(0xFF0B0D12),
        titulo: 'TECNOGHM',
        numero: p.tecnoResumen != null ? aInt(tk['facturas_total']) : null,
        pastilla: p.tecnoResumen != null
            ? 'Ventas ${tecnoUsd(aNum(tk['ventas_netas']))} · Com ${tecnoUsd(aNum(tk['comision_ganada']))}'
            : null,
        debajo: 'Informe consolidado',
        alTocar: () => abrir(TecnoPanelPantalla(api: api)),
      ));
    }
    if (p.ve('asistencias')) {
      final a = p.asistencias;
      cuadros.add(_Cuadro(
        icono: '🕒',
        fondo: const Color(0xFFCCFBF1),
        titulo: 'Asistencias',
        numero: a == null ? null : aInt(a['por_revisar']),
        pastilla: a == null ? null : txt(a, 'llegadas_txt'),
        debajo: a == null ? 'Abrir para ver el día' : txt(a, 'linea'),
        alTocar: () => abrirAsistencias(context, api, inicio: a),
      ));
    }
    // «Tareas» (app 0.9.38, 13 nov 2026), como la web: después de Asistencias. El número, las mías por hacer; la píldora
    // roja, lo que urge (mis vencidas, las que piden tiempo, las del equipo vencidas: la primera que aplique). El servidor
    // solo lo enciende para la app que lo abre (`MiPanelAppController::APP_CON_TAREAS`).
    if (p.ve('tareas')) {
      final r = p.tareasResumen;
      cuadros.add(_Cuadro(
        icono: '✅',
        fondo: const Color(0xFFDCFCE7),
        titulo: 'Tareas',
        numero: r?.pendientes,
        urgente: pildoraDeTareas(r),
        alTocar: () => abrir(TareasPantalla(api: api)),
      ));
    }
    // «Observaciones» (app 0.9.45, 20 nov 2026), como la web: después de Tareas. El número, las pendientes que ve; la píldora
    // roja, las de prioridad alta. El servidor solo lo enciende para la app que lo abre (`APP_CON_OBSERVACIONES`).
    if (p.ve('observaciones')) {
      final r = p.observacionesResumen;
      cuadros.add(_Cuadro(
        icono: '📝',
        fondo: const Color(0xFFFEF3C7),
        titulo: 'Observaciones',
        numero: r?.pendientes,
        urgente: pildoraDeObservaciones(r),
        alTocar: () => abrir(ObservacionesPantalla(api: api)),
      ));
    }
    // «Egresos por aprobar» (app 0.9.45, 20 nov 2026, `App\Gastos\AprobacionEgresos`), como la web: después de Observaciones,
    // 💸 sobre naranja, el número de los que esperan y la píldora ámbar. Solo a quien los aprueba (`APP_CON_EGRESOS`).
    if (p.ve('egresos')) {
      cuadros.add(_Cuadro(
        icono: '💸',
        fondo: const Color(0xFFFFEDD5),
        titulo: 'Egresos por aprobar',
        numero: p.egresosPorAprobar,
        pastilla: p.egresosPorAprobar > 0 ? 'por aprobar' : null,
        pastillaAmbar: true,
        alTocar: () => abrir(EgresosPantalla(api: api)),
      ));
    }
    // «Flujo de caja» nativo en Mi panel (app 0.9.83): saldos por canal, movimientos, registro y cierres diarios.
    // El servidor solo lo enciende para la app que lo abre (`MiPanelAppController::APP_CON_FLUJO_CAJA`).
    if (p.ve('flujo_caja')) {
      cuadros.add(BotonFlujoCajaPanel(api: api, vez: p, alTocar: () => abrir(FlujoCajaPantalla(api: api))));
    }
    // «Visitas y rutas» nativo en Mi panel (app 0.9.83): visitas de vendedores y gerentes, equipo, rutas y cartera.
    if (p.ve('visitas')) {
      cuadros.add(BotonVisitasPanel(api: api, vez: p, alTocar: () => abrir(VisitasPanelPantalla(api: api))));
    }
    // «Ubicaciones de colaboradores» nativo en Mi panel (app 0.9.85): sedes con logos y colaboradores/usuarios asignados.
    if (p.ve('ubicaciones_usuarios')) {
      cuadros.add(BotonUbicacionesPanel(api: api, vez: p, alTocar: () => abrir(UbicacionesPanelPantalla(api: api))));
    }
    // «Planificación diaria» nativo en Mi panel (app 0.9.86): cumplimiento diario, rachas y equipo asignado.
    if (p.ve('planificacion_diaria')) {
      cuadros.add(BotonPlanificacionDiariaPanel(api: api, vez: p, alTocar: () => abrir(PlanificacionDiariaPanelPantalla(api: api))));
    }
    // «Deudas de colaboradores» (CxP de colaboradores) nativo en Mi panel (app 0.9.94).
    if (p.ve('deudas_colaboradores')) {
      cuadros.add(BotonDeudasColaboradoresPanel(
        api: api,
        vez: p,
        resumenInicial: p.deudasColaboradoresResumen,
        alTocar: () => abrir(DeudasColaboradoresPantalla(api: api)),
      ));
    }
    // «Verificación de pagos de tienda» (Transferencia Banesco El Rey) nativo en Mi panel (app 0.9.94).
    if (p.ve('verificacion_pagos_tienda')) {
      cuadros.add(BotonVerificacionPagosTiendaPanel(
        api: api,
        vez: p,
        resumenInicial: p.verificacionPagosTiendaResumen,
        alTocar: () => abrir(VerificacionPagosTiendaPantalla(api: api)),
      ));
    }
    // «Entregas GHM» (soporte fotográfico interno de entregas y confirmación de recepción) nativo en Mi panel (app 0.9.94).
    if (p.ve('entregas_ghm')) {
      cuadros.add(BotonEntregasGhmPanel(
        api: api,
        vez: p,
        resumenInicial: p.entregasGhmResumen,
        alTocar: () => abrir(EntregasGhmPantalla(api: api)),
      ));
    }
    // «Material de marketing» (app 0.9.45, 20 nov 2026), como la web: 📣 sobre cian y lo que toca publicar hoy. Solo ver y
    // descargar; publicar sigue en la web. Lo enciende el servidor (`APP_CON_MARKETING`) si el módulo de David está arriba.
    if (p.ve('marketing')) {
      cuadros.add(_Cuadro(
        icono: '📣',
        fondo: const Color(0xFFCFFAFE),
        titulo: 'Material de marketing',
        numero: p.marketingHoy,
        pastilla: p.marketingHoy > 0 ? 'para hoy' : null,
        alTocar: () => abrir(MarketingPantalla(api: api)),
      ));
    }
    if (p.ve('pedidos')) {
      cuadros.add(_Cuadro(
        icono: '📦',
        fondo: const Color(0xFFDBEAFE),
        titulo: p.conFiltros ? 'Pedidos' : 'Mis pedidos',
        numero: p.pedidos.length,
        pastilla: p.porAutorizar > 0 ? '${p.porAutorizar} por autorizar' : (p.porHacer > 0 ? '${p.porHacer} por hacer' : null),
        alTocar: () => abrir(PedidosDelPanelPantalla(api: api, inicial: p)),
      ));
    }
    if (p.ve('solicitudes')) {
      cuadros.add(_Cuadro(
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
      ));
    }
    if (p.ve('presupuestos')) {
      cuadros.add(_Cuadro(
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
      ));
    }
    if (p.ve('descuentos')) {
      cuadros.add(_Cuadro(
        icono: '🏷️',
        fondo: const Color(0xFFFCE7F3),
        titulo: 'Solicitudes de descuento',
        numero: p.descuentos.length,
        alTocar: () => abrir(DescuentosPantalla(descuentos: p.descuentos)),
      ));
    }
    if (p.ve('proceso')) {
      cuadros.add(_Cuadro(
        icono: '🧭',
        fondo: const Color(0xFFE0E7FF),
        titulo: 'Proceso de facturación',
        numero: p.procesoPorHacer,
        alTocar: () => abrir(ProcesoPantalla(api: api)),
      ));
    }
    if (p.ve('traslados')) {
      final tr = p.trasladosResumen;
      final n = aInt(tr?['por_hacer']);
      final alertas = aInt(tr?['alertas']);
      final porAut = aInt(tr?['por_autorizar']);
      cuadros.add(_Cuadro(
        icono: '🚚',
        fondo: const Color(0xFFCFFAFE),
        titulo: 'Traslados',
        numero: n,
        pastilla: alertas > 0 ? '$alertas con alerta' : (porAut > 0 ? '$porAut por autorizar' : null),
        pastillaAmbar: alertas > 0,
        alTocar: () => abrir(TrasladosPanelPantalla(api: api)),
      ));
    }
    // «Carga de compra» y «Descarga de inventario» (27 oct 2026), como la web: el número es lo que espera un paso de
    // QUIEN MIRA. El servidor solo los enciende para la app que los abre (`APP_CON_INVENTARIO`).
    // La compra a medio cargar se guarda en el teléfono (28 oct 2026, `CompraTelefonoPantalla`), a nombre de quien mira.
    final app = context.read<AppEstado>();
    for (final (tipo, icono, fondo) in const [('carga', '🚚', Color(0xFFFFEDD5)), ('descarga', '📤', Color(0xFFFCE7F3))]) {
      if (!p.ve(tipo)) continue;
      cuadros.add(_Cuadro(
        icono: icono,
        fondo: fondo,
        titulo: tituloDeInventario[tipo]!,
        numero: p.inventarioPorHacer[tipo] ?? 0,
        alTocar: () => abrir(InventarioPantalla(api: api, tipo: tipo, local: app.local, miId: app.arranque?.usuarioId ?? 0)),
      ));
    }
    // «Conteo de inventario» (app 0.9.8, 29 oct 2026), como la web: el número es lo que espera un paso de QUIEN MIRA
    // (aceptarlo en la tienda, revisarlo y enviarlo, aprobarlo, aplicarlo, o seguir y terminar el suyo). El servidor solo
    // lo enciende para la app que lo abre (`MiPanelAppController::APP_CON_CONTEO`).
    if (p.ve('conteo')) {
      cuadros.add(_Cuadro(
        icono: '🧮',
        fondo: const Color(0xFFCFFAFE),
        titulo: tituloDeConteo,
        numero: p.inventarioPorHacer['conteo'] ?? 0,
        alTocar: () => abrir(ConteoPantalla(api: api, local: app.local, miId: app.arranque?.usuarioId ?? 0)),
      ));
    }
    // «Cashea» (app 0.9.8, 29 oct 2026), como la web: amarillo con la C negra y lo que debe Cashea hoy; en rojo, lo
    // vencido. Lo enciende el servidor a quien tiene `cashea.view` (`MiPanelAppController::APP_CON_CASHEA`), y el número
    // lo pide el propio botón después de pintarse el panel (`mi-panel/cashea/resumen`), cada vez que el panel se pone al día.
    if (p.ve('cashea')) {
      cuadros.add(BotonCasheaPanel(api: api, vez: p, alTocar: () => abrir(CasheaPantalla(api: api))));
    }
    // «Ventas» (app 0.9.15, 3 nov 2026), como el botón verde de la web: lo vendido hoy en el grupo y cómo va contra el
    // mismo día de la semana pasada, que el propio botón pide después de pintarse el panel (`mi-panel/ventas/resumen`).
    // Lo enciende el servidor a quien tiene `dashboard.data` (`MiPanelAppController::APP_CON_VENTAS`).
    if (p.ve('ventas')) {
      cuadros.add(BotonVentasPanel(api: api, vez: p, alTocar: () => abrir(VentasPantalla(api: api))));
    }
    // «Meta de la tienda» (app 0.9.31, 9 nov 2026), como el botón de la web: el % del mes de su tienda y lo que falta, que el
    // propio botón pide después de pintarse el panel (`mi-panel/meta-tienda/resumen`). Lo enciende el servidor a quien tiene
    // entre sus ubicaciones una tienda con meta este mes (`MiPanelAppController::APP_CON_META_TIENDA`).
    if (p.ve('meta_tienda') && !p.metaTiendaFranja) {
      cuadros.add(BotonMetaTiendaPanel(api: api, vez: p, alTocar: () => abrir(MetaTiendaPantalla(api: api))));
    }
    // «Colaboradores» (app 0.9.15, 3 nov 2026), como la web: la cuadrícula de caras y la ficha de cada uno con su resumen
    // por temas. El número, los activos y cuántos piden atención, lo pide el propio botón (`mi-panel/colaboradores/resumen`).
    // Lo enciende el servidor a quien ve colaboradores (`MiPanelAppController::APP_CON_COLABORADORES`).
    if (p.ve('colaboradores')) {
      cuadros.add(BotonColaboradoresPanel(api: api, vez: p, alTocar: () => abrir(ColaboradoresPantalla(api: api))));
    }
    // «Prospectos» (app 0.9.11, 30 oct 2026), como la web: a quien ve el módulo (`sigeh.prospectos.ver`), y el número son
    // los activos, los que esperan su primera revisión. El servidor solo lo enciende para la app que lo abre
    // (`MiPanelAppController::APP_CON_PROSPECTOS`).
    if (p.ve('prospectos')) {
      cuadros.add(_Cuadro(
        icono: '👥',
        fondo: const Color(0xFFEDE9FE),
        titulo: 'Prospectos',
        numero: p.prospectosPorRevisar,
        alTocar: () => abrir(ProspectosPantalla(api: api)),
      ));
    }
    // «Check-in de vehículos» (app 0.9.15, 31 oct 2026), como la web: a quien ve todos los check-ins
    // (`vehiculos.ver_checkin`); el número son los vehículos revisados hoy (la web dice «N hoy»). El servidor solo lo
    // enciende para la app que lo abre (`MiPanelAppController::APP_CON_CHECKIN_PANEL`).
    // Desde la 0.9.31 (9 nov 2026) es el «Control diario de vehículo», como la web: «hechos/total» de hoy y, en ámbar, los
    // avisos por aprobar (`control_diario`). Con un servidor anterior, lo de antes.
    // Desde la 0.9.43 (18 nov 2026), como el botón de la web (`chat/dashboard.blade.php`): debajo, «🧽 N por lavar»,
    // «🔧 N averías abiertas» y «🚗 N salidas hoy», cada línea solo si llega su clave y tiene algo que decir (N > 0). Y abre
    // la entrada del panel, que elige entre la bitácora del día y las pestañas de antes según el servidor.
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
      cuadros.add(c == null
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
            ));
    }
    // «Checkin equipos» (app 0.9.18, 4 nov 2026), como la web: a quien ve el módulo; el número es lo que le toca confirmar o
    // verificar. El servidor solo lo enciende para la app que lo abre (`MiPanelAppController::APP_CON_CHECKIN_EQUIPOS`).
    if (p.ve('checkin_equipos')) {
      cuadros.add(_Cuadro(
        icono: '💻',
        fondo: const Color(0xFFDBEAFE),
        titulo: 'Checkin equipos',
        numero: p.checkinEquiposPorHacer,
        debajo: 'por hacer',
        alTocar: () => abrir(CheckinEquiposPanelPantalla(api: api)),
      ));
    }
    // «Checkin llaves» (app 0.9.35, 11 nov 2026): a quien ve el módulo; el número es lo que le toca confirmar o verificar.
    // El servidor solo lo enciende para la app que lo abre (`MiPanelAppController::APP_CON_CHECKIN_LLAVES`).
    if (p.ve('checkin_llaves')) {
      cuadros.add(_Cuadro(
        icono: '🔑',
        fondo: const Color(0xFFFEF3C7),
        titulo: 'Checkin llaves',
        numero: p.checkinLlavesPorHacer,
        debajo: 'por hacer',
        alTocar: () => abrir(CheckinLlavesPanelPantalla(api: api)),
      ));
    }
    // «Supervisión Master» (Checkin de Supervisor de Tienda, app 0.9.74): visitas del mes, promedio y pendientes.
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
      cuadros.add(_Cuadro(
        icono: '🛡️',
        fondo: const Color(0xFFDBEAFE),
        titulo: 'Supervisión Master',
        numero: visitasMes,
        debajo: visitasMes == 1 ? 'visita este mes' : 'visitas este mes',
        alerta: critMes <= 0 ? null : (critMes == 1 ? '1 crítico este mes' : '$critMes críticos este mes'),
        lineas: lineas,
        alTocar: () => abrir(CheckinSupervisorTiendaPanelPantalla(api: api)),
      ));
    }
    // «Vehículos» (app 0.9.18, 4 nov 2026), como la web: a quien ve el módulo; el número son los trabajos vencidos. El servidor
    // solo lo enciende para la app que lo abre (`MiPanelAppController::APP_CON_VEHICULOS`).
    if (p.ve('vehiculos')) {
      cuadros.add(_Cuadro(
        icono: '🚚',
        fondo: const Color(0xFFDBEAFE),
        titulo: 'Vehículos',
        numero: p.vehiculosVencidas,
        debajo: p.vehiculosVencidas == 1 ? 'trabajo vencido' : 'trabajos vencidos',
        alTocar: () => abrir(VehiculosPanelPantalla(api: api)),
      ));
    }
    // «Revisión gratis» (app 0.9.22, 5 nov 2026), como la web. El servidor solo lo enciende para la app que lo abre
    // (`MiPanelAppController::APP_CON_REVISION`).
    if (p.ve('revision_gratis')) {
      cuadros.add(_Cuadro(
        icono: '🔧',
        fondo: const Color(0xFFDCFCE7),
        titulo: 'Revisión gratis',
        numero: p.revisionPorContactar,
        debajo: 'por contactar',
        alTocar: () => abrir(RevisionPanelPantalla(api: api)),
      ));
    }
    // «Códigos de barras» (app 0.9.32, 10 nov 2026), como la web: a quien ve su panel (`codigos_barras.ver`); el número son
    // los que faltan por código entre los que tienen existencia (desde el 14 nov: el panel que abre llama «sin código» a
    // los de todo el catálogo). El servidor solo lo enciende para la app que lo abre
    // (`MiPanelAppController::APP_CON_CODIGOS_BARRAS`).
    if (p.ve('codigos_barras')) {
      cuadros.add(_Cuadro(
        icono: '🔖',
        fondo: const Color(0xFFE2E8F0),
        titulo: 'Códigos de barras',
        numero: p.codigosBarrasSin,
        debajo: 'sin código con existencia',
        alTocar: () => abrir(CodigosBarrasPanelPantalla(api: api)),
      ));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // «Meta de la tienda» como franja, para la gente de la tienda (0.9.32, 10 nov 2026); a los demás, el botón.
        if (p.ve('meta_tienda') && p.metaTiendaFranja)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: FranjaMetaTiendaPanel(api: api, vez: p, alTocar: () => abrir(MetaTiendaPantalla(api: api))),
          ),
        if (p.tecnoSolo)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _FranjaTecno(
              resumen: p.tecnoResumen,
              alTocar: () => abrir(TecnoComisionesPantalla(api: api)),
            ),
          ),
        if (p.puedeMetas)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _Metas(alTocar: () => abrir(MetasPantalla(api: api))),
          ),
        LayoutBuilder(
          builder: (context, caja) {
            final ancho = (caja.maxWidth - 10) / 2;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [for (final c in cuadros) SizedBox(width: ancho, child: c)],
            );
          },
        ),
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

  @override
  void initState() {
    super.initState();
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
    setState(() => _cargando = true);
    try {
      final p = await pedirMiPanel(widget.api, {
        for (final e in f.entries)
          if (e.value != null && e.value!.isNotEmpty) e.key: e.value!,
      });
      if (!mounted) return;
      setState(() => _p = p);
      _verComentarios();
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? '${e.avisoCorto}.' : e.mensaje, mal: true);
    }
    if (mounted) setState(() => _cargando = false);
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
