import 'package:flutter/foundation.dart';

import '../asistencia/cola_asistencia.dart';
import '../estado/chats_estado.dart';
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
import 'pdf_comprobante_offline.dart';
import 'pos_offline.dart';
import 'predespacho_offline.dart';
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

/// Coordinador central de todas las colas sin conexión de la aplicación:
/// - Insignia reactiva en vivo (`cambios` + `resumenMemoria`).
/// - Listado consolidado (`listarTodo`) con detalle de errores y descarte seguro de rechazados.
/// - Sincronización completa respetando dependencias (`Clientes nuevos` → `Pedidos` → `Visitas` → resto).
/// - Conteo total antes de cerrar sesión para evitar pérdida accidental de trabajo sin señal.
class GestorColasOffline {
  GestorColasOffline._();

  static final GestorColasOffline instancia = GestorColasOffline._();

  late final Listenable cambios = Listenable.merge([
    ColaClientesNuevosOffline.instancia.cambios,
    ColaPedidosOffline.instancia.cambios,
    ColaVisitasOffline.instancia.cambios,
    ColaCobrosOffline.instancia.cambios,
    ColaPredespachoOffline.instancia.cambios,
    ColaEntregasRutaOffline.instancia.cambios,
    ColaCheckinDiarioOffline.instancia.cambios,
    ColaConteosOffline.instancia.cambios,
    AgendaOffline.instancia.cambios,
  ]);

  /// Lectura síncrona en 0 ms con las colas ya cargadas en memoria.
  ResumenRapidoColas resumenMemoria(int uid, {ChatsEstado? chats}) {
    if (uid <= 0) return const ResumenRapidoColas(total: 0, conError: 0, resumenCorto: '');

    final clientes = ColaClientesNuevosOffline.instancia.pendientesDe(uid);
    final pedidos = ColaPedidosOffline.instancia.pendientesDe(uid);
    final visitas = ColaVisitasOffline.instancia.pendientesDe(uid);
    final cobros = ColaCobrosOffline.instancia.pendientesDe(uid);
    final predesp = ColaPredespachoOffline.instancia.pendientesDe(uid);
    final entregas = ColaEntregasRutaOffline.instancia.pendientesDe(uid);
    final checkins = ColaCheckinDiarioOffline.instancia.pendientesDe(uid);
    final msgs = chats?.cola.pendientes.length ?? 0;

    final total = clientes.length +
        pedidos.length +
        visitas.length +
        cobros.length +
        predesp.length +
        entregas.length +
        checkins.length +
        msgs;

    var conError = 0;
    for (final x in clientes) {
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

    final partes = <String>[
      if (clientes.isNotEmpty) '${clientes.length} cliente(s)',
      if (pedidos.isNotEmpty) '${pedidos.length} pedido(s)',
      if (visitas.isNotEmpty) '${visitas.length} visita(s)',
      if (cobros.isNotEmpty) '${cobros.length} cobro(s)',
      if (predesp.isNotEmpty) '${predesp.length} predespacho(s)',
      if (entregas.isNotEmpty) '${entregas.length} entrega(s)',
      if (checkins.isNotEmpty) '${checkins.length} check-in',
      if (msgs > 0) '$msgs mensaje(s)',
    ];

    return ResumenRapidoColas(
      total: total,
      conError: conError,
      resumenCorto: partes.join(' · '),
    );
  }

  /// Carga de disco todas las colas (incluyendo Conteos, Asistencias y Agenda) y devuelve la lista completa.
  Future<List<ItemBandejaOffline>> listarTodo(
    int uid, {
    AlmacenLocal? local,
    ChatsEstado? chats,
  }) async {
    if (uid <= 0) return const [];
    await Future.wait([
      ColaClientesNuevosOffline.instancia.cargar(uid, local: local),
      ColaPedidosOffline.instancia.cargar(uid, local: local),
      ColaVisitasOffline.instancia.cargar(uid, local: local),
      ColaCobrosOffline.instancia.cargar(uid, local: local),
      ColaPredespachoOffline.instancia.cargar(uid, local: local),
      ColaEntregasRutaOffline.instancia.cargar(uid, local: local),
      ColaCheckinDiarioOffline.instancia.cargar(uid, local: local),
    ]);

    final items = <ItemBandejaOffline>[];

    // 1. Mensajes del chat.
    if (chats != null) {
      for (final m in chats.cola.pendientes) {
        final txt = m.contenido.trim().isNotEmpty ? m.contenido.trim() : (m.archivo?.nombre ?? m.tipo);
        items.add(ItemBandejaOffline(
          idUnico: 'msg_${m.clienteUuid}',
          modulo: 'Mensajes del chat',
          icono: '💬',
          titulo: txt.length > 48 ? '${txt.substring(0, 48)}…' : txt,
          subtitulo: 'Conversación #${m.conv}',
        ));
      }
    }

    // 2. Clientes nuevos.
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

    // 3. Pedidos / cotizaciones / solicitudes POS.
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

    // 4. Visitas comerciales.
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

    // 5. Cobros.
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

    // 6. Predespacho.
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

    // 7. Entregas de ruta (choferes).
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

    // 8. Check-in diario de vehículo.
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

    // 9. Conteos de inventario.
    try {
      final conteos = await ColaConteosOffline.instancia.listarPendientes(local, uid);
      for (final ct in conteos) {
        final clave = aTexto(ct['clave']);
        final nLin = aInt(ct['lineas']);
        items.add(ItemBandejaOffline(
          idUnico: 'cnt_$clave',
          modulo: 'Conteo de inventario',
          icono: '📋',
          titulo: aInt(ct['id']) > 0 ? 'Conteo #${aInt(ct['id'])}' : 'Conteo nuevo',
          subtitulo: '$nLin producto(s)${aBool(ct['pendiente_finalizar']) ? ' · listo para finalizar' : ''}',
        ));
      }
    } catch (_) {}

    // 10. Marcas de asistencia biométrica.
    try {
      final marcas = await ColaAsistencia().pendientes(operador: uid);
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

    // 11. Operaciones de Mi agenda.
    try {
      final paqAg = await AgendaOffline.instancia.leerPaquete(uid);
      final colaAg = aListaDeMapas(paqAg['cola']);
      for (var i = 0; i < colaAg.length; i++) {
        final op = colaAg[i];
        items.add(ItemBandejaOffline(
          idUnico: 'agd_$i',
          modulo: 'Mi agenda',
          icono: '📅',
          titulo: 'Cambio de agenda (${aTexto(op['accion']).isEmpty ? 'pendiente' : aTexto(op['accion'])})',
          subtitulo: aTexto(aMapa(op['datos'])['titulo']),
        ));
      }
    } catch (_) {}

    return items;
  }

  /// Ejecuta la subida ordenada de todas las colas del usuario y devuelve cuántos elementos lograron sincronizarse.
  Future<int> sincronizarTodo(
    Api api,
    int uid, {
    AlmacenLocal? local,
    ChatsEstado? chats,
  }) async {
    if (uid <= 0) return 0;
    final antes = (await listarTodo(uid, local: local, chats: chats)).length;
    if (chats != null) {
      await chats.vaciarCola();
    } else {
      if (local != null) {
        try {
          await CatalogoOffline.instancia.vaciarPublicaciones(api, local, uid);
        } catch (_) {}
      }
      await ColaClientesNuevosOffline.instancia.sincronizar(api, uid, local: local);
      await ColaPedidosOffline.instancia.sincronizar(api, uid, local: local);
      await ColaVisitasOffline.instancia.sincronizar(api, uid, local: local);
      await ColaCobrosOffline.instancia.sincronizar(api, uid, local: local);
      await ColaCheckinDiarioOffline.instancia.sincronizar(api, uid, local: local);
      await ColaPredespachoOffline.instancia.sincronizar(api, uid, local: local);
      await ColaEntregasRutaOffline.instancia.sincronizar(api, uid, local: local);
      await ColaConteosOffline.instancia.sincronizar(api, uid, local: local);
    }
    try {
      await ColaAsistencia().subir(api, uid);
    } catch (_) {}
    try {
      await AgendaOffline.instancia.sincronizarColaPendiente(api, uid, local: local);
    } catch (_) {}
    final despues = (await listarTodo(uid, local: local, chats: chats)).length;
    return antes > despues ? (antes - despues) : 0;
  }
}
