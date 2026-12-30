import '../api/cache_offline.dart';
import 'fichas.dart' show pasoPedidoV2;
import 'observaciones.dart' show ResumenObservaciones, resumenObservacionesDe;
import 'tareas.dart' show ResumenTareas, resumenTareasDe;
import 'util.dart';

/// Un pedido de la lista de Mi panel (`MiDashboard::pedidos`, con su estado de `Etapas::estadoDe`).
class PedidoDelPanel {
  PedidoDelPanel({
    required this.id,
    required this.folio,
    required this.cliente,
    required this.vendedor,
    required this.total,
    required this.hace,
    required this.estado,
    required this.estadoLabel,
    required this.paso,
    required this.denegado,
  });

  factory PedidoDelPanel.fromJson(Map<String, dynamic> j) => PedidoDelPanel(
        id: aInt(j['id']),
        folio: aTexto(j['folio']),
        cliente: aTexto(j['cliente']),
        vendedor: aTexto(j['vendedor']),
        total: aNum(j['total']),
        hace: aTexto(j['hace']),
        estado: aTexto(j['estado']),
        estadoLabel: aTexto(j['estado_label']),
        paso: pasoPedidoV2(j),
        denegado: aBool(j['denegado']),
      );

  final int id;
  final String folio;
  final String cliente;
  final String vendedor;
  final double total;
  final String hace;
  final String estado;
  final String estadoLabel;

  /// De 1 (Solicitado) a 8 (Entregado) en la línea de ocho (`pasoPedidoV2`); 0 si está denegado.
  final int paso;
  final bool denegado;
}

/// Una solicitud de pago o un presupuesto (son la misma fila: los separa el estado).
class DocumentoDelPanel {
  DocumentoDelPanel({
    required this.id,
    required this.titulo,
    required this.proveedor,
    required this.total,
    required this.estado,
    required this.estadoLabel,
    required this.fecha,
  });

  factory DocumentoDelPanel.fromJson(Map<String, dynamic> j) => DocumentoDelPanel(
        id: aInt(j['id']),
        titulo: aTexto(j['titulo']),
        proveedor: aTexto(j['proveedor']),
        total: aNum(j['total']),
        estado: aTexto(j['estado']),
        estadoLabel: aTexto(j['estado_label']),
        fecha: aTexto(j['fecha']),
      );

  final int id;
  final String titulo;
  final String proveedor;
  final double total;

  /// `solicitado`, `aprobado`, `rechazado`… (el color del sello, `_db_presupuesto`).
  final String estado;
  final String estadoLabel;
  final String fecha;
}

/// Una autorización de descuento pedida (`MiDashboard::descuentos`).
class DescuentoDelPanel {
  DescuentoDelPanel({required this.id, required this.aprobador, required this.descuento1, required this.descuento2, required this.cuando, required this.factura, required this.estado});

  factory DescuentoDelPanel.fromJson(Map<String, dynamic> j) => DescuentoDelPanel(
        id: aInt(j['id']),
        aprobador: aTexto(j['aprobador']),
        descuento1: aNum(j['descuento_1']),
        descuento2: aNum(j['descuento_2']),
        cuando: aTexto(j['cuando']),
        factura: aTexto(j['factura']),
        estado: aTexto(j['estado']),
      );

  final int id;
  final String aprobador;
  final double descuento1;
  final double descuento2;
  final String cuando;
  final String factura;

  /// `vigente`, `usada` o `caducada`.
  final String estado;
}

/// Mi panel entero (`GET mi-panel/datos`, lo mismo que la vista de la web).
class MiPanel {
  MiPanel({
    required this.secciones,
    required this.pedidos,
    required this.filtros,
    required this.solicitudes,
    required this.presupuestos,
    required this.descuentos,
    required this.asistencias,
    required this.miAviso,
    required this.convPropia,
    required this.pasos,
    required this.procesoPorHacer,
    this.trasladosResumen,
    this.inventarioPorHacer = const {},
    this.prospectosPorRevisar = 0,
    this.checkinHoy = 0,
    this.checkinVehiculos = 0,
    this.controlDiario,
    this.lavadoHoy,
    this.averiasAbiertas,
    this.salidasHoy,
    this.checkinEquiposPorHacer = 0,
    this.checkinLlavesPorHacer = 0,
    this.checkinSupervisorResumen,
    this.deudasColaboradoresResumen,
    this.solicitudesDeudaResumen,
    this.verificacionPagosTiendaResumen,
    this.entregasGhmResumen,
    this.vehiculosVencidas = 0,
    this.revisionPorContactar = 0,
    this.codigosBarrasSin = 0,
    this.misClientesResumen,
    this.tareasResumen,
    this.observacionesResumen,
    this.marketingHoy = 0,
    this.egresosPorAprobar = 0,
    this.agendaPendientesHoy,
    required this.porHacerPasos,
    required this.estados,
    required this.periodos,
    required this.puedeSolicitar,
    required this.puedePresupuestar,
    this.puedeMetas = false,
    this.metaTiendaFranja = false,
    this.favoritos = const [],
    this.tecnoSolo = false,
    this.tecnoResumen,
    this.esOffline = false,
    this.offlineEn = '',
  });

  factory MiPanel.fromJson(Map<String, dynamic> j) {
    final d = aMapa(j['datos']);
    Map<String, String> etiquetas(dynamic v) {
      final m = aMapa(v);
      return {for (final e in m.entries) e.key: e.value is Map ? aTexto((e.value as Map)['label']) : aTexto(e.value)};
    }

    // La línea de ocho (7 nov 2026), si el servidor la manda; si no, la de siete de antes, con la que no casa `paso`.
    final pasos = aMapa(j['pasos_v2'] ?? j['pasos']);
    return MiPanel(
      secciones: {for (final e in aMapa(d['secciones']).entries) e.key: aBool(e.value)},
      pedidos: aListaDeMapas(d['pedidos']).map(PedidoDelPanel.fromJson).toList(),
      filtros: aMapa(d['filtros']),
      solicitudes: aListaDeMapas(d['solicitudes']).map(DocumentoDelPanel.fromJson).toList(),
      presupuestos: aListaDeMapas(d['presupuestos']).map(DocumentoDelPanel.fromJson).toList(),
      descuentos: aListaDeMapas(d['descuentos']).map(DescuentoDelPanel.fromJson).toList(),
      asistencias: d['asistencias'] is Map<String, dynamic> ? d['asistencias'] as Map<String, dynamic> : null,
      miAviso: d['mi_aviso'] is Map<String, dynamic> ? d['mi_aviso'] as Map<String, dynamic> : null,
      convPropia: aInt(j['conv_propia']),
      pasos: {for (final e in pasos.entries) aInt(e.key): aTexto(aMapa(e.value)['label'])},
      procesoPorHacer: aInt(j['proceso_por_hacer']),
      trasladosResumen: j['traslados_resumen'] is Map<String, dynamic> ? j['traslados_resumen'] as Map<String, dynamic> : null,
      inventarioPorHacer: {for (final e in aMapa(j['inventario_por_hacer']).entries) e.key: aInt(e.value)},
      prospectosPorRevisar: aInt(j['prospectos_por_revisar']),
      checkinHoy: aInt(j['checkin_diario_hoy']),
      checkinVehiculos: aInt(j['checkin_diario_vehiculos']),
      controlDiario: j['control_diario'] is Map<String, dynamic> ? j['control_diario'] as Map<String, dynamic> : null,
      lavadoHoy: j['lavado_hoy'] is Map<String, dynamic> ? j['lavado_hoy'] as Map<String, dynamic> : null,
      averiasAbiertas: j.containsKey('averias_abiertas') ? aInt(j['averias_abiertas']) : null,
      salidasHoy: j.containsKey('salidas_hoy') ? aInt(j['salidas_hoy']) : null,
      checkinEquiposPorHacer: aInt(j['checkin_equipos_por_hacer']),
      checkinLlavesPorHacer: aInt(j['checkin_llaves_por_hacer']),
      checkinSupervisorResumen: j['checkin_supervisor_resumen'] is Map<String, dynamic> ? j['checkin_supervisor_resumen'] as Map<String, dynamic> : null,
      deudasColaboradoresResumen: j['deudas_colaboradores_resumen'] is Map<String, dynamic> ? j['deudas_colaboradores_resumen'] as Map<String, dynamic> : null,
      solicitudesDeudaResumen: j['solicitudes_deuda_resumen'] is Map<String, dynamic> ? j['solicitudes_deuda_resumen'] as Map<String, dynamic> : null,
      verificacionPagosTiendaResumen: j['verificacion_pagos_tienda_resumen'] is Map<String, dynamic> ? j['verificacion_pagos_tienda_resumen'] as Map<String, dynamic> : null,
      entregasGhmResumen: j['entregas_ghm_resumen'] is Map<String, dynamic> ? j['entregas_ghm_resumen'] as Map<String, dynamic> : null,
      vehiculosVencidas: aInt(j['vehiculos_vencidas']),
      revisionPorContactar: aInt(j['revision_por_contactar']),
      codigosBarrasSin: aInt(j['codigos_barras_sin']),
      misClientesResumen: j['mis_clientes_resumen'] is Map<String, dynamic> ? j['mis_clientes_resumen'] as Map<String, dynamic> : null,
      tareasResumen: resumenTareasDe(j['tareas_resumen']),
      observacionesResumen: resumenObservacionesDe(j['observaciones_resumen']),
      marketingHoy: aInt(j['marketing_hoy']),
      egresosPorAprobar: aInt(j['egresos_por_aprobar']),
      agendaPendientesHoy: j['agenda_resumen'] is Map ? aInt(aMapa(j['agenda_resumen'])['pendientes_hoy']) : null,
      porHacerPasos: etiquetas(j['por_hacer_pasos']),
      estados: etiquetas(j['estados_pedido']),
      periodos: etiquetas(j['periodos_pedido']),
      puedeSolicitar: aBool(j['puede_solicitar']),
      puedePresupuestar: aBool(j['puede_presupuestar']),
      puedeMetas: aBool(j['puede_metas']),
      metaTiendaFranja: aBool(j['meta_tienda_franja']),
      favoritos: normalizarFavoritosMiPanel(j['favoritos']),
      tecnoSolo: aBool(j['tecno_solo']),
      tecnoResumen: j['tecno_resumen'] is Map<String, dynamic> ? j['tecno_resumen'] as Map<String, dynamic> : null,
      esOffline: esRespuestaOffline(j),
      offlineEn: fechaRespuestaOffline(j),
    );
  }

  final Map<String, bool> secciones;
  final List<PedidoDelPanel> pedidos;

  /// alcance (mios / equipo / por_hacer), estado, periodo, vendedor, vendedores, pasos, paso, por_paso, por_hacer,
  /// por_autorizar, conteos, equipo, bandeja.
  final Map<String, dynamic> filtros;
  final List<DocumentoDelPanel> solicitudes;
  final List<DocumentoDelPanel> presupuestos;
  final List<DescuentoDelPanel> descuentos;

  /// La tarjeta de RRHH: por_revisar, llegadas_txt, linea…
  final Map<String, dynamic>? asistencias;

  /// La tarjeta del aviso del trabajador (la de `MiAviso::de`), o null si hoy no le toca.
  final Map<String, dynamic>? miAviso;

  /// Su chat «Tú»: para abrir un pedido desde el panel hace falta una conversación suya.
  final int convPropia;

  /// 1 → «Solicitado» … 7 → «Entregado».
  final Map<int, String> pasos;
  final int procesoPorHacer;
  final Map<String, dynamic>? trasladosResumen;

  /// «Carga de compra» y «Descarga de inventario» (27 oct 2026): `carga` → lo que espera un paso de quien mira
  /// (`EnMiPanel::porHacerIds`), y desde la 0.9.8 el «Conteo de inventario» (`conteo`, `ConteoEnMiPanel::porHacerIds`).
  /// Solo trae las que le salen.
  final Map<String, int> inventarioPorHacer;

  /// «Prospectos» (0.9.11): los activos, que esperan su primera revisión (`EnMiPanel::porRevisar`).
  final int prospectosPorRevisar;

  /// «Check-in de vehículos» (0.9.15): los vehículos revisados hoy, y cuántos hay.
  final int checkinHoy;
  final int checkinVehiculos;

  /// «Control diario de vehículo» (0.9.31): {hechos, total, avisos} de hoy, o null con un servidor que no lo tiene.
  final Map<String, dynamic>? controlDiario;

  /// Y en el mismo botón, desde el 18 nov 2026 (0.9.43), como `ChatController::dashboard`: el lavado de hoy ({por_lavar,
  /// vencidos, en_curso, total}), las averías abiertas y las salidas marcadas hoy. Null con un servidor que no los manda.
  final Map<String, dynamic>? lavadoHoy;
  final int? averiasAbiertas;
  final int? salidasHoy;

  /// «Checkin equipos» (0.9.18): lo que le toca a quien mira, por confirmar o por verificar.
  final int checkinEquiposPorHacer;

  /// «Checkin llaves» (0.9.35): lo que espera a quien mira, por confirmar si confirma más por verificar si verifica.
  final int checkinLlavesPorHacer;

  /// «Supervisión Master» (0.9.74): {visitas_mes, promedio_mes, criticos_mes, tiendas_pendientes} o null.
  final Map<String, dynamic>? checkinSupervisorResumen;

  /// «Deudas de colaboradores» (0.9.94): {con_deuda, total_colaboradores, saldo_pendiente, saldo_pendiente_txt} o null.
  final Map<String, dynamic>? deudasColaboradoresResumen;

  /// «Solicitudes de carga de deuda» (1.0.3): {pendientes, monto_pendiente_usd, monto_pendiente_txt, subtitulo} o null.
  final Map<String, dynamic>? solicitudesDeudaResumen;

  /// «Verificación de pagos de tienda» (0.9.94): {pendientes, pendientes_usd, pendientes_txt, verificados, procesados, total} o null.
  final Map<String, dynamic>? verificacionPagosTiendaResumen;

  /// «Entregas GHM» (0.9.94): {total, hoy, por_recibir_mias, recibidas, ve_todos} o null.
  final Map<String, dynamic>? entregasGhmResumen;

  /// «Vehículos» (0.9.18): los trabajos de taller vencidos.
  final int vehiculosVencidas;

  /// Los clientes de «Revisión gratis» a los que ya les toca.
  final int revisionPorContactar;

  /// «Códigos de barras» (0.9.32): los productos que faltan por código. Desde el 14 nov 2026 el servidor cuenta solo los que
  /// tienen existencia en alguna tienda (`CodigosDeBarras::conteos`), lo mismo que la cabecera de la herramienta.
  final int codigosBarrasSin;

  /// «Mis Clientes»: {total, con_deuda, vencidos_30, deuda_total} o null.
  final Map<String, dynamic>? misClientesResumen;

  /// «Tareas» (0.9.38): las mías por hacer, mis vencidas, las prórrogas que esperan mi respuesta y las del equipo
  /// vencidas (`Vista::resumen`); null si no le sale.
  final ResumenTareas? tareasResumen;

  /// «Observaciones» (0.9.45): las pendientes que ve y cuántas son de prioridad alta (`Panel::resumen`); null si no le sale.
  final ResumenObservaciones? observacionesResumen;

  /// «Material de marketing» (0.9.45): las publicaciones que tocan hoy (`Material::paraHoy`), el número de su cuadro.
  final int marketingHoy;

  /// «Egresos por aprobar» (0.9.45): los que esperan en el negocio (`AprobacionEgresos::cuantosPorAprobar`), el número de su
  /// cuadro. Solo le sale a quien los aprueba.
  final int egresosPorAprobar;
  final int? agendaPendientesHoy;
  final Map<String, String> porHacerPasos;
  final Map<String, String> estados;
  final Map<String, String> periodos;

  /// El enlace a Solicitudes de pago y a Presupuestos del sistema (el permiso de ver o crear).
  final bool puedeSolicitar;
  final bool puedePresupuestar;
  final bool puedeMetas;

  /// «Meta de la tienda» como franja a lo ancho (la gente de la tienda) o como botón (los demás). 0.9.32, 10 nov 2026.
  final bool metaTiendaFranja;

  /// Claves canónicas de tarjetas fijadas en «Favoritos» de Mi panel (sincronizadas 1:1 con la web).
  final List<String> favoritos;
  final bool tecnoSolo;
  final Map<String, dynamic>? tecnoResumen;

  /// Si este panel vino de la caché offline del teléfono.
  final bool esOffline;
  final String offlineEn;

  bool ve(String seccion) => secciones[seccion] ?? false;

  // Los filtros de los pedidos, ya leídos.
  bool get conFiltros => aBool(filtros['equipo']) || aBool(filtros['bandeja']);
  String get alcance => aTexto(filtros['alcance']).isEmpty ? 'mios' : aTexto(filtros['alcance']);
  String get estado => aTexto(filtros['estado']).isEmpty ? 'todos' : aTexto(filtros['estado']);
  String get periodo => aTexto(filtros['periodo']).isEmpty ? 'todo' : aTexto(filtros['periodo']);
  String get paso => aTexto(filtros['paso']).isEmpty ? 'todos' : aTexto(filtros['paso']);
  int get vendedor => aInt(filtros['vendedor']);
  int get porAutorizar => aInt(filtros['por_autorizar']);
  int get porHacer => aInt(filtros['por_hacer']);
  List<String> get pasosDeMiRol => (filtros['pasos'] is List ? filtros['pasos'] as List : const []).map(aTexto).toList();
  Map<String, int> get porPaso => {for (final e in aMapa(filtros['por_paso']).entries) e.key: aInt(e.value)};
  Map<String, int> get conteos => {for (final e in aMapa(filtros['conteos']).entries) e.key: aInt(e.value)};

  /// Los vendedores de su equipo, para el filtro (id → nombre).
  Map<int, String> get vendedores => {for (final e in aMapa(filtros['vendedores']).entries) aInt(e.key): aTexto(e.value)};
}

/// Normaliza y deduplica las claves de favoritos de Mi panel conservando su orden
/// (mismas reglas y alias que `App\Chat\FavoritosMiPanel::limpiar`).
List<String> normalizarFavoritosMiPanel(dynamic entrada, {int tope = 40}) {
  Iterable<dynamic> crudos;
  if (entrada is Iterable) {
    crudos = entrada;
  } else if (entrada is String) {
    final trim = entrada.trim();
    if (trim.isEmpty) return const [];
    crudos = trim.split(',');
  } else {
    return const [];
  }

  final limpias = <String>[];
  final vistas = <String>{};
  final formato = RegExp(r'^[a-z0-9_-]{1,50}$');
  for (final raw in crudos) {
    var clave = aTexto(raw).trim().toLowerCase();
    if (clave.isEmpty || !formato.hasMatch(clave)) continue;
    if (clave == 'asis') {
      clave = 'asistencias';
    } else if (clave == 'revision') {
      clave = 'revision_gratis';
    } else if (clave == 'metas_card') {
      clave = 'metas';
    }
    if (vistas.add(clave)) {
      limpias.add(clave);
      if (limpias.length >= tope) break;
    }
  }
  return limpias;
}
