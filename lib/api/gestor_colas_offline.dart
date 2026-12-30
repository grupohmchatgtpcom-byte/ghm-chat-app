import 'dart:async';

import 'package:flutter/foundation.dart';

import '../asistencia/cola_asistencia.dart';
import '../estado/chats_estado.dart';
import '../estado/cola_envio.dart';
import '../estado/mi_aviso_estado.dart';
import '../modelos/mensaje.dart' show formatoMonto;
import '../modelos/util.dart';
import 'agenda_offline.dart';
import 'almacen_local.dart';
import 'api.dart';
import 'catalogo_offline.dart';
import 'checkin_diario_offline.dart';
import 'clientes_nuevos_offline.dart';
import 'cobros_offline.dart';
import 'conteos_offline.dart';
import 'descarga_segundo_plano.dart';
import 'ficha_credito_offline.dart';
import 'pdf_comprobante_offline.dart';
import 'pdf_ficha_credito.dart';
import 'pos_offline.dart';
import 'predespacho_offline.dart';
import 'revision_gratis_offline.dart';
import 'rutas_entrega_offline.dart';
import 'visitas_offline.dart';

/// Conteo instantáneo en memoria (0 ms) para pintar insignias en la barra de `Mi panel` y `Ajustes`.
class ResumenRapidoColas {
  const ResumenRapidoColas({
    required this.total,
    required this.conError,
    required this.resumenCorto,
  });

  final int total;
  final int conError;
  final String resumenCorto;

  bool get hayPendientes => total > 0;
  bool get hayErrores => conError > 0;

  void _sincronizarJob() {
    unawaited(
      DescargaSegundoPlano.instancia.programarSincronizacionRed(
        hayPendientes: total > conError,
      ),
    );
  }
}

/// Elemento individual normalizado de cualquiera de las colas offline para mostrar en la Bandeja Central.
class ItemBandejaOffline {
  const ItemBandejaOffline({
    required this.idUnico,
    required this.modulo,
    required this.icono,
    required this.titulo,
    required this.subtitulo,
    this.error,
    this.descartar,
    this.compartirPdf,
  });

  final String idUnico;
  final String modulo;
  final String icono;
  final String titulo;
  final String subtitulo;
  final String? error;
  final Future<void> Function()? descartar;
  final Future<String?> Function()? compartirPdf;

  bool get tieneError => error != null && error!.trim().isNotEmpty;
}

/// Coordinador central unificado de las 15 colas sin conexión de la aplicación:
/// - Insignia reactiva en vivo (`cambios` + `resumenMemoria` en 0 ms).
/// - Listado consolidado (`listarTodo`) con detalle de errores, PDFs locales y descarte seguro.
/// - Mutex global por usuario (`sincronizarTodo`) compartido con `ChatsEstado.vaciarCola()` y despertadores de fondo.
/// - Sincronización completa incluso sin pantalla (`chats == null`, vaciando también `ColaEnvio` y `MiAvisoEstado`).
/// - Programación automática de `SincronizarColasJobService` (`NETWORK_TYPE_ANY`) en Android cuando quedan envíos pendientes.
class GestorColasOffline {
  GestorColasOffline._() {
    cambios.addListener(_alCambiarColas);
  }

  static final GestorColasOffline instancia = GestorColasOffline._();

  int _ultimoUidConocido = 0;
  final Map<int, Future<int>> _syncPorUsuario = {};

  /// Registra el usuario de la sesión activa para que cualquier encolado posterior programe `JobScheduler` al instante,
  /// incluso si el usuario aún no ha abierto `Mi panel`.
  void registrarUsuarioActivo(int uid) {
    if (uid > 0) _ultimoUidConocido = uid;
  }

  /// Indica si actualmente corre una sincronización activa para [uid].
  bool sincronizandoUsuario(int uid) => _syncPorUsuario.containsKey(uid);

  late final Listenable cambios = Listenable.merge([
    ColaEnvio.cambios,
    CatalogoOffline.instancia.cambiosPublicaciones,
    ColaClientesNuevosOffline.instancia.cambios,
    ColaFichaCreditoOffline.instancia.cambios,
    ColaPedidosOffline.instancia.cambios,
    ColaVisitasOffline.instancia.cambios,
    ColaCobrosOffline.instancia.cambios,
    ColaPredespachoOffline.instancia.cambios,
    ColaEntregasRutaOffline.instancia.cambios,
    ColaCheckinDiarioOffline.instancia.cambios,
    ColaRevisionGratisOffline.instancia.cambios,
    ColaConteosOffline.instancia.cambios,
    ColaAsistencia.cambios,
    AgendaOffline.instancia.cambios,
    MiAvisoEstado.cambiosCola,
  ]);

  void _alCambiarColas() {
    final uid = _ultimoUidConocido;
    if (uid <= 0) return;
    final r = resumenMemoria(uid);
    unawaited(
      DescargaSegundoPlano.instancia.programarSincronizacionRed(
        hayPendientes: r.total > r.conError,
      ),
    );
  }

  /// Lectura síncrona en 0 ms con las 15 colas cargadas en memoria.
  ResumenRapidoColas resumenMemoria(int uid, {ChatsEstado? chats}) {
    if (uid <= 0) return const ResumenRapidoColas(total: 0, conError: 0, resumenCorto: '');
    _ultimoUidConocido = uid;

    final msgs = chats != null ? chats.cola.pendientes.length : ColaEnvio.cantidadEnMemoria(uid);
    final pubCat = CatalogoOffline.instancia.publicacionesEnMemoria(uid);
    final clientes = ColaClientesNuevosOffline.instancia.pendientesDe(uid);
    final fichasCred = ColaFichaCreditoOffline.instancia.pendientesDe(uid);
    final pedidos = ColaPedidosOffline.instancia.pendientesDe(uid);
    final visitas = ColaVisitasOffline.instancia.pendientesDe(uid);
    final cobros = ColaCobrosOffline.instancia.pendientesDe(uid);
    final predesp = ColaPredespachoOffline.instancia.pendientesDe(uid);
    final entregas = ColaEntregasRutaOffline.instancia.pendientesDe(uid);
    final checkins = ColaCheckinDiarioOffline.instancia.pendientesDe(uid);
    final revisiones = ColaRevisionGratisOffline.instancia.pendientesDe(uid);
    final conteos = ColaConteosOffline.instancia.cantidadEnMemoria(uid);
    final asistencias = ColaAsistencia.cantidadEnMemoria(uid);
    final agenda = AgendaOffline.instancia.cantidadColaEnMemoria(uid);
    final miAviso = MiAvisoEstado.cantidadEnMemoria(uid);

    final total = msgs +
        pubCat +
        clientes.length +
        fichasCred.length +
        pedidos.length +
        visitas.length +
        cobros.length +
        predesp.length +
        entregas.length +
        checkins.length +
        revisiones.length +
        conteos +
        asistencias +
        agenda +
        miAviso;

    var conError = ColaConteosOffline.instancia.erroresEnMemoria(uid);
    for (final x in clientes) {
      if ((x.ultimoError ?? '').isNotEmpty) conError++;
    }
    for (final x in fichasCred) {
      if ((x.ultimoError ?? '').isNotEmpty) conError++;
    }
    for (final x in pedidos) {
      if ((x.ultimoError ?? '').isNotEmpty) conError++;
    }
    for (final x in visitas) {
      if ((x.ultimoError ?? '').isNotEmpty) conError++;
    }
    for (final x in cobros) {
      if ((x.ultimoError ?? '').isNotEmpty) conError++;
    }
    for (final x in predesp) {
      if ((x.ultimoError ?? '').isNotEmpty) conError++;
    }
    for (final x in entregas) {
      if ((x.ultimoError ?? '').isNotEmpty) conError++;
    }
    for (final x in checkins) {
      if ((x.ultimoError ?? '').isNotEmpty) conError++;
    }
    for (final x in revisiones) {
      if ((x.ultimoError ?? '').isNotEmpty) conError++;
    }

    final partes = <String>[
      if (msgs > 0) '$msgs mensaje(s)',
      if (pubCat > 0) '$pubCat publicación(es)',
      if (clientes.isNotEmpty) '${clientes.length} cliente(s)',
      if (fichasCred.isNotEmpty) '${fichasCred.length} ficha(s) crédito',
      if (pedidos.isNotEmpty) '${pedidos.length} pedido(s)',
      if (visitas.isNotEmpty) '${visitas.length} visita(s)',
      if (cobros.isNotEmpty) '${cobros.length} cobro(s)',
      if (predesp.isNotEmpty) '${predesp.length} predespacho(s)',
      if (entregas.isNotEmpty) '${entregas.length} entrega(s)',
      if (checkins.isNotEmpty) '${checkins.length} check-in',
      if (revisiones.isNotEmpty) '${revisiones.length} revisión(es)',
      if (conteos > 0) '$conteos conteo(s)',
      if (asistencias > 0) '$asistencias asistencia(s)',
      if (agenda > 0) '$agenda agenda',
      if (miAviso > 0) '1 aviso asistencia',
    ];

    return ResumenRapidoColas(
      total: total,
      conError: conError,
      resumenCorto: partes.join(' · '),
    ).._sincronizarJob();
  }

  /// Carga de disco todas las colas (las 15 fuentes) y devuelve la lista normalizada completa.
  Future<List<ItemBandejaOffline>> listarTodo(
    int uid, {
    AlmacenLocal? local,
    ChatsEstado? chats,
    ColaAsistencia? colaAsistencia,
  }) async {
    if (uid <= 0) return const [];
    _ultimoUidConocido = uid;
    await Future.wait([
      ColaClientesNuevosOffline.instancia.cargar(uid, local: local),
      ColaFichaCreditoOffline.instancia.cargar(uid, local: local),
      ColaPedidosOffline.instancia.cargar(uid, local: local),
      ColaVisitasOffline.instancia.cargar(uid, local: local),
      ColaCobrosOffline.instancia.cargar(uid, local: local),
      ColaPredespachoOffline.instancia.cargar(uid, local: local),
      ColaEntregasRutaOffline.instancia.cargar(uid, local: local),
      ColaCheckinDiarioOffline.instancia.cargar(uid, local: local),
      ColaRevisionGratisOffline.instancia.cargar(uid, local: local),
    ]);

    final items = <ItemBandejaOffline>[];

    // 1. Mensajes del chat (en memoria o en disco sin pantalla).
    if (chats != null) {
      for (final m in chats.cola.pendientes) {
        final txt = m.contenido.trim().isNotEmpty ? m.contenido.trim() : (m.archivo?.nombre ?? m.tipo);
        items.add(ItemBandejaOffline(
          idUnico: 'msg_${m.clienteUuid}',
          modulo: 'Mensajes del chat',
          icono: '💬',
          titulo: txt.length > 48 ? '${txt.substring(0, 48)}…' : txt,
          subtitulo: 'Conversación #${m.conv}',
          descartar: () => chats.cola.quitar(m.clienteUuid),
        ));
      }
    } else if (local != null) {
      final rawCola = await local.leer('u${uid}_cola');
      if (rawCola != null && rawCola.isNotEmpty && rawCola != '[]') {
        final colaTmp = ColaEnvio(Api(), local, uid);
        await colaTmp.cargar();
        for (final m in colaTmp.pendientes) {
          final txt = m.contenido.trim().isNotEmpty ? m.contenido.trim() : (m.archivo?.nombre ?? m.tipo);
          items.add(ItemBandejaOffline(
            idUnico: 'msg_${m.clienteUuid}',
            modulo: 'Mensajes del chat',
            icono: '💬',
            titulo: txt.length > 48 ? '${txt.substring(0, 48)}…' : txt,
            subtitulo: 'Conversación #${m.conv}',
            descartar: () => colaTmp.quitar(m.clienteUuid),
          ));
        }
      }
    }

    // 2. Publicaciones del catálogo al chat.
    if (local != null) {
      try {
        final pubs = await CatalogoOffline.instancia.leerColaPublicaciones(local, uid);
        for (final pub in pubs) {
          final idPub = aTexto(pub['id']);
          final resTxt = aTexto(pub['resumen']).trim();
          items.add(ItemBandejaOffline(
            idUnico: 'cat_$idPub',
            modulo: 'Publicaciones del catálogo',
            icono: '🏷️',
            titulo: resTxt.isEmpty ? 'Productos para compartir en el chat' : resTxt,
            subtitulo: 'Catálogo offline',
            descartar: idPub.isEmpty ? null : () => CatalogoOffline.instancia.descartarPublicacion(local, uid, idPub),
          ));
        }
      } catch (_) {}
    }

    // 3. Clientes nuevos.
    for (final c in ColaClientesNuevosOffline.instancia.pendientesDe(uid)) {
      items.add(ItemBandejaOffline(
        idUnico: 'cli_${c.idTemporal}',
        modulo: 'Clientes nuevos',
        icono: '👤',
        titulo: c.nombreCompleto,
        subtitulo: [if (c.cedula.isNotEmpty) c.cedula, c.telefono, if (c.locationNombre.isNotEmpty) c.locationNombre].join(' · '),
        error: c.ultimoError,
        descartar: () => ColaClientesNuevosOffline.instancia.eliminar(uid, c.idTemporal, local: local),
      ));
    }

    // 4. Fichas de crédito.
    for (final fc in ColaFichaCreditoOffline.instancia.pendientesDe(uid)) {
      items.add(ItemBandejaOffline(
        idUnico: 'fcr_${fc.clave}',
        modulo: 'Ficha de crédito',
        icono: '📝',
        titulo: fc.clienteNombre.isEmpty ? 'Cliente #${fc.clienteId}' : fc.clienteNombre,
        subtitulo: '${fc.requisitosLlenos}/${fc.requisitosTotal} requisitos · ${fc.horaCorta}',
        error: fc.ultimoError,
        descartar: () => ColaFichaCreditoOffline.instancia.eliminar(uid, fc.clave, local: local),
        compartirPdf: () => PdfFichaCredito.exportarYCompartir(
          ficha: fc.fichaMapa,
          estado: fc.estadoMapa,
        ),
      ));
    }

    // 5. Pedidos / cotizaciones / solicitudes POS.
    for (final p in ColaPedidosOffline.instancia.pendientesDe(uid)) {
      items.add(ItemBandejaOffline(
        idUnico: 'ped_${p.claveEnvio}',
        modulo: 'Pedidos y cotizaciones',
        icono: p.iconoTipo,
        titulo: '${p.etiquetaTipo} · ${p.clienteNombre.isEmpty ? 'Cliente' : p.clienteNombre}',
        subtitulo: '\$${formatoMonto(p.totalEstimado)} · ${p.horaCorta}',
        error: p.ultimoError,
        descartar: () => ColaPedidosOffline.instancia.eliminar(uid, p.claveEnvio, local: local),
        compartirPdf: () => PdfComprobanteOffline.compartirPedido(p),
      ));
    }

    // 6. Visitas comerciales.
    for (final v in ColaVisitasOffline.instancia.pendientesDe(uid)) {
      items.add(ItemBandejaOffline(
        idUnico: 'vis_${v.clave}',
        modulo: 'Visitas comerciales',
        icono: '📍',
        titulo: v.clienteNombre.isEmpty ? 'Cliente #${v.clienteId}' : v.clienteNombre,
        subtitulo: 'Guardada ${v.horaCorta} · ${v.fotos.length} foto(s)',
        error: v.ultimoError,
        descartar: () => ColaVisitasOffline.instancia.descartar(v.clave, uid, local: local),
      ));
    }

    // 7. Cobros.
    for (final cb in ColaCobrosOffline.instancia.pendientesDe(uid)) {
      items.add(ItemBandejaOffline(
        idUnico: 'cob_${cb.claveUuid}',
        modulo: 'Cobros',
        icono: '💵',
        titulo: cb.clienteNombre.isEmpty ? 'Cobro registrado' : cb.clienteNombre,
        subtitulo: '\$${formatoMonto(cb.totalUsd)} · ${cb.metodo}',
        error: cb.ultimoError,
        descartar: () => ColaCobrosOffline.instancia.eliminar(uid, cb.claveUuid, local: local),
        compartirPdf: () => PdfComprobanteOffline.compartirCobro(cb),
      ));
    }

    // 8. Predespacho.
    for (final pr in ColaPredespachoOffline.instancia.pendientesDe(uid)) {
      final tipoDoc = pr.esTraslado ? 'Transferencia' : 'Pedido';
      items.add(ItemBandejaOffline(
        idUnico: 'pre_${pr.clave}',
        modulo: 'Predespacho',
        icono: '📦',
        titulo: '$tipoDoc ${pr.folio.isEmpty ? '#${pr.entidadId}' : pr.folio}',
        subtitulo: pr.confirmar ? 'Confirmado con fotos · por pasar a Verificación' : 'Avance parcial guardado',
        error: pr.ultimoError,
        descartar: () => ColaPredespachoOffline.instancia.eliminarPorClave(uid, pr.clave, local: local),
      ));
    }

    // 9. Entregas de ruta (choferes).
    for (final er in ColaEntregasRutaOffline.instancia.pendientesDe(uid)) {
      items.add(ItemBandejaOffline(
        idUnico: 'rut_${er.clave}',
        modulo: 'Entregas de ruta',
        icono: er.accion == 'entregar' ? '🚚' : (er.accion == 'posponer' ? '🔒' : '⚠️'),
        titulo: '${er.etiquetaAccion} · ${er.cliente}',
        subtitulo: [if (er.documento.isNotEmpty) er.documento, if (er.horaHecho.isNotEmpty) er.horaHecho].join(' · '),
        error: er.ultimoError,
        descartar: () => ColaEntregasRutaOffline.instancia.eliminarPorClave(uid, er.clave, local: local),
      ));
    }

    // 10. Check-in diario de vehículo.
    for (final cd in ColaCheckinDiarioOffline.instancia.pendientesDe(uid)) {
      items.add(ItemBandejaOffline(
        idUnico: 'chk_${cd.clienteUuid}',
        modulo: 'Check-in de vehículo',
        icono: '🚗',
        titulo: 'Control diario · ${cd.vehiculoNombre.isEmpty ? 'Vehículo #${cd.vehiculoId}' : cd.vehiculoNombre}',
        subtitulo: [if (cd.placa.isNotEmpty) cd.placa, if (cd.averias.isNotEmpty) '${cd.averias.length} novedad(es)'].join(' · '),
        error: cd.ultimoError,
        descartar: () => ColaCheckinDiarioOffline.instancia.eliminar(uid, cd.clienteUuid, local: local),
      ));
    }

    // 11. Revisión gratis (taller mecánico).
    for (final rv in ColaRevisionGratisOffline.instancia.pendientesDe(uid)) {
      final nFotos = rv.fotosLocalesPendientes;
      items.add(ItemBandejaOffline(
        idUnico: 'rev_${rv.clave}',
        modulo: 'Revisión gratis',
        icono: '🔧',
        titulo: rv.carroTitulo.isEmpty ? 'Revisión en taller' : rv.carroTitulo,
        subtitulo: [
          if (rv.clienteNombre.isNotEmpty) rv.clienteNombre,
          if (nFotos > 0) '$nFotos foto(s) diferida(s)',
          rv.horaCorta,
        ].join(' · '),
        error: rv.ultimoError,
        descartar: () => ColaRevisionGratisOffline.instancia.eliminar(uid, rv.clave, local: local),
      ));
    }

    // 12. Conteos de inventario.
    try {
      final conteos = await ColaConteosOffline.instancia.listarPendientes(local, uid);
      for (final ct in conteos) {
        final clave = aTexto(ct['clave']);
        final nLin = aInt(ct['lineas']);
        final errCnt = aTexto(ct['error']).isNotEmpty
            ? aTexto(ct['error'])
            : ColaConteosOffline.instancia.errorDeClave(clave);
        items.add(ItemBandejaOffline(
          idUnico: 'cnt_$clave',
          modulo: 'Conteo de inventario',
          icono: '📋',
          titulo: aInt(ct['id']) > 0 ? 'Conteo #${aInt(ct['id'])}' : 'Conteo nuevo',
          subtitulo: '$nLin producto(s)${aBool(ct['pendiente_finalizar']) ? ' · listo para finalizar' : ''}',
          error: errCnt,
          descartar: local == null ? null : () => ColaConteosOffline.instancia.descartarBorrador(local, uid, clave),
        ));
      }
    } catch (_) {}

    // 13. Mi aviso de asistencia («Voy tarde» / «Hoy no voy»).
    if (local != null) {
      try {
        final pAv = await MiAvisoEstado.leerColaDe(local, uid);
        if (pAv != null) {
          final camposAv = aMapa(pAv['campos']);
          final tipoAv = aTexto(camposAv['tipo']) == 'ausencia' ? 'Ausencia' : 'Llegada tarde';
          final motivoAv = aTexto(camposAv['motivo']).trim();
          items.add(ItemBandejaOffline(
            idUnico: 'mav_$uid',
            modulo: 'Mi aviso de asistencia',
            icono: '🙋',
            titulo: '$tipoAv${motivoAv.isEmpty ? '' : ' · $motivoAv'}',
            subtitulo: aTexto(pAv['escrito_en']),
            descartar: () => MiAvisoEstado.descartarColaDe(local, uid),
          ));
        }
      } catch (_) {}
    }

    // 14. Marcas de asistencia biométrica.
    try {
      final instAsi = colaAsistencia ?? ColaAsistencia();
      final marcas = await instAsi.pendientes(operador: uid);
      for (final m in marcas) {
        items.add(ItemBandejaOffline(
          idUnico: 'asi_${m.clave}',
          modulo: 'Asistencia biométrica',
          icono: '⏱️',
          titulo: '${m.nombre} (${m.tipo})',
          subtitulo: m.fecha,
        ));
      }
    } catch (_) {}

    // 15. Operaciones de Mi agenda.
    try {
      final paqAg = await AgendaOffline.instancia.leerPaquete(uid);
      final colaAg = aListaDeMapas(paqAg['cola']);
      for (var i = 0; i < colaAg.length; i++) {
        final op = colaAg[i];
        final idxOp = i;
        final subAg = aTexto(aMapa(op['payload'])['titulo']).isNotEmpty
            ? aTexto(aMapa(op['payload'])['titulo'])
            : aTexto(aMapa(op['datos'])['titulo']);
        items.add(ItemBandejaOffline(
          idUnico: 'agd_$i',
          modulo: 'Mi agenda',
          icono: '📅',
          titulo: 'Cambio de agenda (${aTexto(op['accion']).isEmpty ? 'pendiente' : aTexto(op['accion'])})',
          subtitulo: subAg,
          descartar: () => AgendaOffline.instancia.descartarOperacionCola(uid, idxOp, local: local),
        ));
      }
    } catch (_) {}

    final hayPorSubir = items.any((x) => !x.tieneError);
    unawaited(DescargaSegundoPlano.instancia.programarSincronizacionRed(hayPendientes: hayPorSubir));
    return items;
  }

  Future<bool> _hayPosibleTrabajo(
    int uid, {
    AlmacenLocal? local,
    ChatsEstado? chats,
    ColaAsistencia? colaAsistencia,
  }) async {
    if (chats == null || colaAsistencia != null) return true;
    if (chats.cola.pendientes.isNotEmpty) return true;
    if (resumenMemoria(uid, chats: chats).hayPendientes) return true;
    if (local == null) return false;
    if (CatalogoOffline.instancia.puedeHaberPublicacionesPendientes) return true;

    final banderas = <String>[
      ColaClientesNuevosOffline.claveBandera(uid),
      ColaFichaCreditoOffline.claveBandera(uid),
      ColaPedidosOffline.claveBandera(uid),
      ColaVisitasOffline.claveBandera(uid),
      ColaCobrosOffline.claveBandera(uid),
      ColaCheckinDiarioOffline.claveBandera(uid),
      ColaPredespachoOffline.claveBandera(uid),
      ColaEntregasRutaOffline.claveBandera(uid),
      ColaRevisionGratisOffline.claveBandera(uid),
      'u_${uid}_hay_cola_agenda',
    ];
    for (final b in banderas) {
      if (await local.leer(b) == '1') return true;
    }
    final cntRaw = await local.leer('u${uid}_conteos_offline_cola');
    if (cntRaw != null && cntRaw.isNotEmpty && cntRaw != '[]') return true;
    final avRaw = await local.leer(MiAvisoEstado.claveColaDe(uid));
    if (avRaw != null && avRaw.isNotEmpty && avRaw != 'null') return true;
    return false;
  }

  /// Ejecuta la subida ordenada de todas las 15 colas del usuario bajo un único mutex global por usuario
  /// y devuelve cuántos elementos lograron sincronizarse con el servidor.
  Future<int> sincronizarTodo(
    Api api,
    int uid, {
    AlmacenLocal? local,
    ChatsEstado? chats,
    ColaAsistencia? colaAsistencia,
  }) {
    if (uid <= 0) return Future<int>.value(0);
    _ultimoUidConocido = uid;
    final enVuelo = _syncPorUsuario[uid];
    if (enVuelo != null) return enVuelo;

    final futuro = _sincronizarTodoInterno(
      api,
      uid,
      local: local,
      chats: chats,
      colaAsistencia: colaAsistencia,
    );
    _syncPorUsuario[uid] = futuro;
    return futuro.whenComplete(() {
      if (identical(_syncPorUsuario[uid], futuro)) {
        _syncPorUsuario.remove(uid);
      }
    });
  }

  Future<int> _sincronizarTodoInterno(
    Api api,
    int uid, {
    AlmacenLocal? local,
    ChatsEstado? chats,
    ColaAsistencia? colaAsistencia,
  }) async {
    if (!await _hayPosibleTrabajo(uid, local: local, chats: chats, colaAsistencia: colaAsistencia)) {
      return 0;
    }

    var subidos = 0;

    // 1. Mensajes y adjuntos del chat (en vivo con burbuja abierta, o desde disco en segundo plano si `chats == null`).
    if (chats != null) {
      subidos += await chats.vaciarSoloMensajesChat();
    } else if (local != null) {
      try {
        final rawCola = await local.leer('u${uid}_cola');
        if (rawCola != null && rawCola.isNotEmpty && rawCola != '[]') {
          final colaHeadless = ColaEnvio(api, local, uid);
          await colaHeadless.cargar();
          await colaHeadless.vaciar(alEnviar: (_, __) => subidos++);
        }
      } catch (_) {}
    }

    // 2. Publicaciones del catálogo al chat.
    if (local != null) {
      try {
        subidos += await CatalogoOffline.instancia.vaciarPublicaciones(api, local, uid);
      } catch (_) {}
    }

    // 3. Clientes nuevos creados sin señal (asigna ID definitivo y lo propaga a Ficha de crédito, Pedidos y Visitas).
    try {
      subidos += await ColaClientesNuevosOffline.instancia.sincronizar(api, uid, local: local);
    } catch (_) {}

    // 4. Fichas de crédito.
    try {
      subidos += await ColaFichaCreditoOffline.instancia.sincronizar(api, uid, local: local);
    } catch (_) {}

    // 5. Pedidos y cotizaciones POS (antes de Visitas para que `PedidoDeVisita::sellar` los vincule en el servidor).
    try {
      subidos += await ColaPedidosOffline.instancia.sincronizar(api, uid, local: local);
    } catch (_) {}

    // 6. Visitas comerciales.
    try {
      subidos += await ColaVisitasOffline.instancia.sincronizar(api, uid, local: local);
    } catch (_) {}

    // 7. Cobros.
    try {
      subidos += await ColaCobrosOffline.instancia.sincronizar(api, uid, local: local);
    } catch (_) {}

    // 8. Check-in diario de vehículos.
    try {
      subidos += await ColaCheckinDiarioOffline.instancia.sincronizar(api, uid, local: local);
    } catch (_) {}

    // 9. Predespacho.
    try {
      subidos += await ColaPredespachoOffline.instancia.sincronizar(api, uid, local: local);
    } catch (_) {}

    // 10. Entregas de ruta (choferes).
    try {
      subidos += await ColaEntregasRutaOffline.instancia.sincronizar(api, uid, local: local);
    } catch (_) {}

    // 11. Revisión gratis (sube fotos diferidas `local:` + vehículo nuevo si aplica + visita).
    try {
      subidos += await ColaRevisionGratisOffline.instancia.sincronizar(api, uid, local: local);
    } catch (_) {}

    // 12. Conteos de inventario.
    try {
      subidos += await ColaConteosOffline.instancia.sincronizar(api, uid, local: local);
    } catch (_) {}

    // 13. Mi aviso de asistencia («Voy tarde» / «Hoy no voy» sin requerir la pantalla abierta).
    if (local != null) {
      try {
        subidos += await MiAvisoEstado.sincronizarSinPantalla(api, local, uid);
      } catch (_) {}
    }

    // 14. Marcas de asistencia biométrica.
    if (colaAsistencia != null || chats == null || ColaAsistencia.cantidadEnMemoria(uid) > 0) {
      try {
        final rAsi = await (colaAsistencia ?? ColaAsistencia()).subir(api, uid);
        subidos += rAsi.subidas;
      } catch (_) {}
    }

    // 15. Operaciones de Mi agenda y cuadernos.
    try {
      subidos += await AgendaOffline.instancia.sincronizarColaPendiente(api, uid, local: local);
    } catch (_) {}

    final resumenPost = resumenMemoria(uid, chats: chats);
    unawaited(
      DescargaSegundoPlano.instancia.programarSincronizacionRed(
        hayPendientes: resumenPost.total > resumenPost.conError,
      ),
    );
    return subidos;
  }

  @visibleForTesting
  void reiniciarParaPruebas() {
    _syncPorUsuario.clear();
    _ultimoUidConocido = 0;
  }
}
