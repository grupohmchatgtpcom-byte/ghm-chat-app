import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/catalogo_offline.dart';
import '../api/pdf_catalogo_offline.dart';
import '../config.dart';
import '../estado/chats_estado.dart';
import '../estado/cobro_estado.dart' show leerClientesCobro, etiquetaClientesCobro, etiquetaClientesCobroCompleta;
import '../estado/comentarios_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/observaciones.dart' show progresoFaseObs;
import '../modelos/util.dart';
import '../pantallas/comentarios.dart';
import '../pantallas/ficha_cotizacion.dart';
import '../pantallas/ficha_pedido.dart';
import '../pantallas/ficha_tramite.dart';
import '../pantallas/ficha_visita.dart';
import '../pantallas/mi_aviso.dart';
import '../pantallas/mis_clientes.dart';
import '../pantallas/proceso_devoluciones.dart';
import '../pantallas/visor_imagenes.dart';
import '../pantallas/abrir_chat.dart';
import '../pantallas/asistencias.dart';
import '../pantallas/cashea.dart' show PastillaCashea, SelloCobroCashea;
import '../pantallas/cobro.dart' show abrirCobro;
import '../pantallas/cobro_cashea_editar_cobranza.dart' show abrirEditarCasheaCobranza;
import '../pantallas/cobro_mis.dart';
import 'abrir_archivo.dart';
import 'eliminacion_cobro.dart';
import 'ficha_cambio_negociacion.dart';
import 'ficha_checkin_diario.dart';
import 'ficha_checkin_equipo.dart';
import 'checkin_equipos_comun.dart' show CaraColaborador;
import 'ficha_checkin_llaves.dart';
import 'ficha_checkin_vehiculo.dart';
import 'ficha_cierre_caja.dart';
import 'ficha_cierre_flujo.dart';
import 'ficha_codigo_barras.dart';
import 'ficha_combustible.dart';
import 'ficha_comun.dart';
import 'ficha_despacho_ruta.dart';
import 'ficha_deuda_colaborador.dart';
import 'ficha_egreso.dart';
import 'ficha_entrega_ghm.dart';
import 'ficha_inventario.dart';
import 'ficha_lavado_salida.dart';
import 'ficha_marketing.dart';
import 'ficha_olvido_marca.dart';
import 'ficha_planificacion_diaria.dart';
import 'ficha_precio_producto.dart';
import 'ficha_revision_pedido.dart';
import 'ficha_solicitud_deuda.dart';
import 'ficha_sugerencia.dart';
import 'ficha_traslado.dart';
import 'ficha_venta_pos.dart';
import 'ficha_verificacion_pago_tienda.dart';
import 'foto_producto.dart';
import 'galeria_soportes.dart';
import 'soportes_pedido.dart';
import 'tema.dart';
import 'apariencia.dart';

part 'fichas/ficha_ventas.dart';
part 'fichas/ficha_observacion.dart';
part 'fichas/ficha_asistencia.dart';
part 'fichas/ficha_cobro.dart';
part 'fichas/ficha_ruta_catalogo.dart';
part 'fichas/ficha_tramite_movimiento.dart';

/// De dónde es una ficha: la API, el mensaje y la conversación que la tienen (0 dentro de una conversación de
/// comentarios, donde la ficha va fijada arriba), y a quién avisar si algo cambió al actuar sobre ella (el chat repasa
/// sus mensajes: la ficha del servidor ya cambió).
class ContextoFicha {
  const ContextoFicha({
    required this.api,
    this.mensajeId = 0,
    this.conv = 0,
    this.fecha,
    this.contenido = '',
    this.enHilo = false,
    this.comentarios,
    this.alCambiar,
    this.miId = 0,
    this.chats,
    this.gestionaAsistencia = false,
    this.local,
    this.irAMensaje,
    this.ultimoMensajeDePedido,
  });

  final Api api;
  final int mensajeId;

  /// La conversación donde se ve. En un hilo, la propia «Tú» de quien mira (`documento.conv`).
  final int conv;
  final DateTime? fecha;

  /// El texto del mensaje: los trámites viejos traen ahí lo que el snapshot no.
  final String contenido;
  final bool enHilo;
  final ComentariosEstado? comentarios;
  final VoidCallback? alCambiar;
  final int miId;

  /// La lista de chats, para abrir otro desde la ficha («Escribirle»). Va pasada a mano: su `Provider` vive dentro
  /// de la pantalla de inicio, y una pantalla abierta encima no lo alcanza.
  final ChatsEstado? chats;

  /// Quien gestiona la asistencia (`permisos.gestiona_asistencia` del arranque): la ficha de un aviso le ofrece
  /// «Revisar en Asistencias».
  final bool gestionaAsistencia;

  /// Dónde guarda el teléfono lo escrito a medias de una ficha con su propio flujo («Verificar y cargar como compra»,
  /// 28 oct 2026). Sin él, el flujo funciona igual, pero lo escrito no queda para la próxima vez.
  final AlmacenLocal? local;

  /// Lleva la vista a un mensaje concreto de la conversación abierta (p. ej. saltar de una ficha inhabilitada a la vigente).
  final void Function(int mensajeId)? irAMensaje;

  /// Devuelve el último mensaje cargado en la conversación para ese `pedido_id`, para inhabilitar fichas anteriores en vivo.
  final ({int mensajeId, String estadoLabel})? Function(int pedidoId)? ultimoMensajeDePedido;
}

/// La tarjeta de una ficha según su tipo, como la pinta la web.
class TarjetaFicha extends StatelessWidget {
  const TarjetaFicha({super.key, required this.ficha, required this.contexto});

  final FichaAccion ficha;
  final ContextoFicha contexto;

  @override
  Widget build(BuildContext context) {
    return switch (tipoDeFicha(ficha)) {
      TipoFicha.pedido => _Pedido(ficha: ficha, c: contexto),
      TipoFicha.cotizacion => _Cotizacion(ficha: ficha, c: contexto),
      TipoFicha.visita => _Visita(ficha: ficha, c: contexto),
      TipoFicha.observacion => _Observacion(ficha: ficha, c: contexto),
      TipoFicha.avisoAsistencia => _AvisoAsistencia(ficha: ficha, c: contexto),
      TipoFicha.olvidoMarca => TarjetaOlvidoMarca(ficha: ficha, c: contexto),
      TipoFicha.asistencia => _Asistencia(ficha: ficha, c: contexto),
      TipoFicha.cierreCaja => TarjetaCierreCaja(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
      TipoFicha.cierreFlujo => TarjetaCierreFlujo(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
      TipoFicha.solicitudCarga || TipoFicha.descarga || TipoFicha.conteo || TipoFicha.ajusteSolicitud => TarjetaInventario(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
      TipoFicha.cambioNegociacion => TarjetaCambioNegociacion(ficha: ficha, c: contexto),
      TipoFicha.cobro => _Cobro(ficha: ficha, c: contexto),
      TipoFicha.ruta => _Ruta(ficha: ficha, c: contexto),
      TipoFicha.movimiento => _Movimiento(ficha: ficha, c: contexto),
      TipoFicha.marketing => TarjetaMarketing(ficha: ficha, c: contexto),
      TipoFicha.catalogo => _Catalogo(ficha: ficha, c: contexto),
      TipoFicha.checkinDiario => TarjetaCheckinDiario(ficha: ficha),
      TipoFicha.lavadoVehiculo => TarjetaLavado(ficha: ficha),
      TipoFicha.salidaVehiculo => TarjetaSalida(ficha: ficha),
      TipoFicha.cargaCombustible || TipoFicha.descargaCombustible => TarjetaCombustible(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
      TipoFicha.checkinEquipo => TarjetaCheckinEquipo(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
      TipoFicha.equipoCheckin => TarjetaEquipoCheckin(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
      TipoFicha.checkinVehiculo => TarjetaCheckinVehiculo(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
      TipoFicha.checkinLlave => TarjetaCheckinLlave(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
      TipoFicha.llavesJuego => TarjetaJuegoLlaves(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
      TipoFicha.codigoBarras => TarjetaCodigoBarras(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
      TipoFicha.sugerencia => TarjetaSugerencia(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
      TipoFicha.revisionPedido => TarjetaRevisionPedido(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
      TipoFicha.traslado => TarjetaTraslado(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
      TipoFicha.ventaPos => TarjetaVentaPos(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
      TipoFicha.precioProducto => TarjetaPrecioProducto(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
      TipoFicha.planificacionDiaria => TarjetaPlanificacionDiaria(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
      TipoFicha.despachoRuta => TarjetaDespachoRuta(ficha: ficha, c: contexto),
      TipoFicha.deudaColaborador => TarjetaDeudaColaborador(ficha: ficha, c: contexto),
      TipoFicha.solicitudDeuda => TarjetaSolicitudDeuda(ficha: ficha, c: contexto),
      TipoFicha.verificacionPagoTienda => TarjetaVerificacionPagoTienda(ficha: ficha, c: contexto),
      TipoFicha.entregaGhm => TarjetaEntregaGhm(ficha: ficha, c: contexto),
      TipoFicha.tramite => _Tramite(ficha: ficha, c: contexto),
    };
  }
}

/// El botón de comentarios: solo si quien mira tiene conversación de ese documento. Dentro del hilo, no.
class _Comentar extends StatelessWidget {
  const _Comentar({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  Widget build(BuildContext context) {
    final com = c.comentarios;
    final datos = comentariosDe(ficha);
    if (c.enHilo || com == null || datos == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: com,
      builder: (context, _) {
        final info = com.de(datos.tipo, datos.id);
        if (info == null) return const SizedBox.shrink();
        return BotonComentarios(
          info: info,
          alTocar: () async {
            await abrirComentarios(context, c.api, tipo: datos.tipo, id: datos.id, titulo: datos.titulo);
            await com.repasar();
          },
        );
      },
    );
  }
}

/// La dirección de una foto de asistencia (`/uploads/sigeh/asistencia/…`): por la puerta de la app, con el token y con
/// su permiso, como la web (`rrhh/uploads/{ruta}`).
String urlFotoRrhh(String foto) {
  final limpio = foto.trim();
  final mCol = RegExp(r'^(?:https?://[^/]+)?/?colaboradores/(\d+/avatar.*)$').firstMatch(limpio);
  if (mCol != null) return '$apiBase/colaboradores/${mCol.group(1)}';
  final m = RegExp(r'uploads/((?:sigeh/)?(?:asistencia|autorizaciones|biometria_facial)/.+)$').firstMatch(limpio);
  return m == null ? urlDelSitio(limpio) : '$apiBase/rrhh/uploads/${m.group(1)}';
}

/// El comprobante de un cobro (`ajax/cobro?accion=foto`, que pregunta `puedeVer`): las fotos en el visor; un PDF, al
/// teléfono y con la app que lo abra. Lo usan la ficha del cobro y su detalle en «Mis cobros».
Future<void> verComprobanteCobro(BuildContext context, Api api, int id, int total) async {
  final mensajero = ScaffoldMessenger.of(context);
  final navegador = Navigator.of(context);
  try {
    final imagenes = <ImageProvider>[];
    for (var n = 0; n < (total <= 0 ? 1 : total); n++) {
      final r = exigirExito(await api.get('/ajax/cobro', query: {'accion': 'foto', 'id': '$id', 'n': '$n'}));
      final bytes = base64Decode(aTexto(r['datos']));
      final tipo = aTexto(r['tipo']);
      if (!tipo.startsWith('image/')) {
        final carpeta = await getTemporaryDirectory();
        final f = File('${carpeta.path}/cobro_${id}_$n.${tipo.contains('pdf') ? 'pdf' : 'bin'}');
        await f.writeAsBytes(bytes, flush: true);
        await OpenFilex.open(f.path, type: tipo);
        return;
      }
      imagenes.add(MemoryImage(bytes));
    }
    if (imagenes.isNotEmpty) {
      await navegador.push(MaterialPageRoute<void>(builder: (_) => VisorImagenes(imagenes: imagenes, titulo: 'Comprobante · Cobro #$id')));
    }
  } on ApiError catch (e) {
    mensajero.showSnackBar(SnackBar(content: Text(e.sinRed ? '${e.avisoCorto}: el comprobante no se pudo bajar.' : e.mensaje)));
  } on FormatException {
    mensajero.showSnackBar(const SnackBar(content: Text('El comprobante llegó dañado.')));
  }
}

/// «Escribirle» a quien registró algo: su chat directo (`ajax/buscar_contactos` lo crea si no existe).
Future<void> escribirleA(BuildContext context, Api api, ChatsEstado? chats, int usuario) async {
  final mensajero = ScaffoldMessenger.of(context);
  try {
    final r = exigirExito(await api.post('/ajax/buscar_contactos', {'iniciar_con': '$usuario'}));
    final conv = aInt(r['conversacion_id']);
    if (conv > 0 && chats != null && context.mounted) await abrirConversacionPorId(context, chats, conv);
  } on ApiError catch (e) {
    mensajero.showSnackBar(SnackBar(content: Text(e.sinRed ? '${e.avisoCorto}.' : e.mensaje)));
  }
}

class _Folio extends StatelessWidget {
  const _Folio(this.texto, {this.grande = false});

  final String texto;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        texto,
        style: TextStyle(
          fontSize: grande ? 15 : 12,
          fontWeight: FontWeight.w900,
          color: pal.oscuro(azulPedido),
          fontFamily: grande ? null : 'monospace',
          letterSpacing: grande ? 0 : 0.5,
        ),
      ),
    );
  }
}

class _Cliente extends StatelessWidget {
  const _Cliente(this.nombre);

  final String nombre;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Text('🏢 ${nombre.isEmpty ? '—' : nombre}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta)),
    );
  }
}

/// El último paso del pedido: «Facturado · **Ana** · 22/10 09:30» y su nota.
class _Ultimo extends StatelessWidget {
  const _Ultimo(this.u);

  final Map<String, dynamic> u;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              style: TextStyle(fontSize: 11.5, color: pal.oscuro(Color(0xFF475569)), height: 1.4),
              children: [
                TextSpan(text: '${txt(u, 'label')} · '),
                TextSpan(text: txt(u, 'usuario'), style: const TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: ' · ${txt(u, 'fecha')}'),
              ],
            ),
          ),
          if (txt(u, 'notas').isNotEmpty) NotaCitada(txt(u, 'notas')),
        ],
      ),
    );
  }
}

// ── Pedido ──

