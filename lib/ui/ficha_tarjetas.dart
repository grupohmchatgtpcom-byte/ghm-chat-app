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
import '../config.dart';
import '../estado/chats_estado.dart';
import '../estado/comentarios_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/comentarios.dart';
import '../pantallas/ficha_cotizacion.dart';
import '../pantallas/ficha_pedido.dart';
import '../pantallas/ficha_tramite.dart';
import '../pantallas/ficha_visita.dart';
import '../pantallas/mi_aviso.dart';
import '../pantallas/mis_clientes.dart';
import '../pantallas/visor_imagenes.dart';
import '../pantallas/abrir_chat.dart';
import '../pantallas/asistencias.dart';
import '../pantallas/cashea.dart' show PastillaCashea, SelloCobroCashea;
import '../pantallas/cobro.dart' show abrirCobro;
import '../pantallas/cobro_mis.dart';
import 'abrir_archivo.dart';
import 'eliminacion_cobro.dart';
import 'ficha_cambio_negociacion.dart';
import 'ficha_checkin_diario.dart';
import 'ficha_checkin_equipo.dart';
import 'ficha_checkin_llaves.dart';
import 'ficha_checkin_vehiculo.dart';
import 'ficha_cierre_flujo.dart';
import 'ficha_codigo_barras.dart';
import 'ficha_combustible.dart';
import 'ficha_comun.dart';
import 'ficha_egreso.dart';
import 'ficha_inventario.dart';
import 'ficha_lavado_salida.dart';
import 'ficha_marketing.dart';
import 'ficha_sugerencia.dart';
import 'ficha_traslado.dart';
import 'galeria_soportes.dart';
import 'tema.dart';
import 'apariencia.dart';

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
      TipoFicha.asistencia => _Asistencia(ficha: ficha, c: contexto),
      TipoFicha.cierreCaja => _CierreCaja(ficha: ficha, c: contexto),
      TipoFicha.cierreFlujo => TarjetaCierreFlujo(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
      TipoFicha.solicitudCarga || TipoFicha.descarga || TipoFicha.conteo => TarjetaInventario(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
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
      TipoFicha.traslado => TarjetaTraslado(ficha: ficha, c: contexto, comentar: _Comentar(ficha: ficha, c: contexto)),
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
  final m = RegExp(r'uploads/((?:sigeh/)?(?:asistencia|autorizaciones|biometria_facial)/.+)$').firstMatch(foto);
  return m == null ? urlDelSitio(foto) : '$apiBase/rrhh/uploads/${m.group(1)}';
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

class _Pedido extends StatelessWidget {
  const _Pedido({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final e = estadoDePedido(s);
    final mat = materialDePedido(s);
    final items = aInt(s['items_count']);
    final ultimo = aMapa(s['ultimo']);
    final id = ficha.entidadId > 0 ? ficha.entidadId : aInt(s['pedido_id']);
    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CabeceraFicha(
            icono: mat?.icono ?? '🛒',
            titulo: mat?.nombre ?? 'Pedido de venta',
            color: mat?.color ?? azulPedido,
            sello: Sello('${e.icono} ${e.texto}', e.tono),
          ),
          _Folio(txt(s, 'folio').isEmpty ? '#$id' : txt(s, 'folio')),
          if (aBool(s['eliminacion_pendiente']))
            const Padding(padding: EdgeInsets.only(bottom: 6), child: Sello('🗑️ Eliminación solicitada', tonoRojo)),
          LineaDePasos(paso: pasoPedidoV2(s), denegado: aBool(s['denegado']), compacta: true),
          _Cliente(txt(s, 'cliente')),
          DatosFicha([
            '📍 ${txt(s, 'ubicacion').isEmpty ? '—' : txt(s, 'ubicacion')}',
            '👤 ${txt(s, 'vendedor').isEmpty ? '—' : txt(s, 'vendedor')}',
            if (txt(s, 'fecha').isNotEmpty) '📅 ${txt(s, 'fecha')}',
          ]),
          CajaTotal(
            izquierda: mat != null
                ? DatoFicha(etiqueta: 'Costo interno', valor: usd(s['costo_pop']), color: mat.color, tamanio: 17, debajo: 'Para el cliente: ${usd(0)}')
                : DatoFicha(etiqueta: 'Total', valor: usd(s['total']), color: const Color(0xFF15803D), tamanio: 17),
            derecha: DatoFicha(etiqueta: 'Productos', valor: '$items ítem${items == 1 ? '' : 's'}', derecha: true),
          ),
          if (txt(s, 'primer_item').isNotEmpty) PrimerProducto(icono: '🛍️', nombre: txt(s, 'primer_item'), total: items),
          if (ultimo.isNotEmpty) _Ultimo(ultimo),
          BotonFicha(
            texto: '📦 Ver pedido y gestionar ↗',
            alTocar: () => abrirFichaPedido(context, c.api, mensajeId: c.enHilo ? 0 : c.mensajeId, pedidoId: id, conv: c.conv, alCambiar: c.alCambiar),
          ),
          _Comentar(ficha: ficha, c: c),
        ],
      ),
    );
  }
}

// ── Cotización ──

class _Cotizacion extends StatelessWidget {
  const _Cotizacion({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  static const _oro = Color(0xFFA16207);

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final e = estadoDePedido(s);
    final items = aInt(s['items_count']);
    final pedido = aMapa(s['pedido']);
    final idPedido = aInt(pedido['id']);
    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CabeceraFicha(icono: '📄', titulo: 'Cotización', color: _oro, sello: Sello('${e.icono} ${e.texto}', e.tono)),
          _Folio(txt(s, 'folio').isEmpty ? '#${ficha.entidadId}' : txt(s, 'folio')),
          if (idPedido > 0)
            InkWell(
              onTap: () => abrirFichaPedido(context, c.api, pedidoId: idPedido, conv: c.conv, alCambiar: c.alCambiar),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text.rich(TextSpan(
                  style: TextStyle(fontSize: 11.5, color: pal.oscuro(Color(0xFF475569))),
                  children: [
                    const TextSpan(text: '🛒 Pasó al pedido '),
                    TextSpan(text: txt(pedido, 'folio'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    const TextSpan(text: ' ↗'),
                  ],
                )),
              ),
            ),
          _Cliente(txt(s, 'cliente')),
          DatosFicha([
            '📍 ${txt(s, 'ubicacion').isEmpty ? '—' : txt(s, 'ubicacion')}',
            '👤 ${txt(s, 'vendedor').isEmpty ? '—' : txt(s, 'vendedor')}',
            if (txt(s, 'fecha').isNotEmpty) '📅 ${txt(s, 'fecha')}',
          ]),
          CajaTotal(
            izquierda: DatoFicha(etiqueta: 'Total', valor: usd(s['total']), color: const Color(0xFF15803D), tamanio: 17),
            derecha: DatoFicha(etiqueta: 'Productos', valor: '$items ítem${items == 1 ? '' : 's'}', derecha: true),
          ),
          if (txt(s, 'primer_item').isNotEmpty) PrimerProducto(icono: '🛍️', nombre: txt(s, 'primer_item'), total: items),
          BotonFicha(
            texto: s['vigente'] == false ? '📄 Ver la cotización ↗' : '📄 Ver y enviar al cliente ↗',
            color: _oro,
            alTocar: c.mensajeId > 0 ? () => abrirCotizacion(context, c.api, mensajeId: c.mensajeId, conv: c.conv, alCambiar: c.alCambiar) : null,
          ),
        ],
      ),
    );
  }
}

// ── Visita ──

class _Visita extends StatelessWidget {
  const _Visita({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  static const _marino = Color(0xFF0C4A6E);

  void _abrir(BuildContext context) {
    if (c.mensajeId > 0) abrirVisita(context, c.api, mensajeId: c.mensajeId, conv: c.conv, alCambiar: c.alCambiar);
  }

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final r = resultadoDeVisita(s);
    final comprobantes = aListaDeMapas(s['comprobantes']);
    final fotos = (s['fotos'] is List ? s['fotos'] as List : const []).map(aTexto).where((f) => f.isNotEmpty).toList();
    final sellos = sellosDeVisita(s);
    final cotizacionViva = comprobantes.any((x) => txt(x, 'tipo') == 'cotizacion' && x['vigente'] != false);
    return CajaFicha(
      recortar: true,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (fotos.isNotEmpty)
            GestureDetector(
              onTap: () => _abrir(context),
              child: AspectRatio(
                aspectRatio: 4 / 3,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    FotoDeRed(urlDelSitio(fotos.first)),
                    if (fotos.length > 1)
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: const Color(0xB80F172A), borderRadius: BorderRadius.circular(999)),
                          child: Text('📸 ${fotos.length} fotos', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CabeceraFicha(icono: '📍', titulo: 'Visita a cliente', color: _marino, sello: Sello('${r.icono} ${r.texto}', r.tono)),
                _Folio(txt(s, 'cliente').isEmpty ? '—' : txt(s, 'cliente'), grande: true),
                DatosFicha([
                  '👤 ${txt(s, 'vendedor').isEmpty ? '—' : txt(s, 'vendedor')}',
                  if (txt(s, 'fecha').isNotEmpty) '📅 ${txt(s, 'fecha')}',
                  if (fotos.isEmpty) '📸 sin fotos',
                  if (aBool(s['gps'])) '🛰️ con ubicación',
                ]),
                if (sellos.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 2),
                    child: Wrap(spacing: 5, runSpacing: 5, children: [for (final x in sellos) Pastilla(x.texto, fondo: x.fondo, letra: x.letra)]),
                  ),
                if (r.porcentaje != null)
                  CajaTotal(
                    centrar: true,
                    izquierda: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const MiniEtiqueta('Evaluación'),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: (r.porcentaje! / 100).clamp(0.0, 1.0),
                            minHeight: 8,
                            color: r.colorPorcentaje,
                            backgroundColor: pal.borde,
                          ),
                        ),
                      ],
                    ),
                    derecha: DatoFicha(
                      etiqueta: '',
                      valor: '${r.porcentaje!.round()}%',
                      color: r.colorPorcentaje,
                      tamanio: 17,
                      derecha: true,
                      debajo: '${txt(s, 'puntos')}/${txt(s, 'total_puntos')} pts',
                    ),
                  )
                else
                  Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('Sin preguntas puntuables: esta plantilla no lleva porcentaje.', style: TextStyle(fontSize: 11.5, color: pal.oscuro(Color(0xFF475569)))),
                  ),
                if (txt(s, 'nota').isNotEmpty) NotaCitada(txt(s, 'nota')),
                if (comprobantes.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [for (final cp in comprobantes) ChipDocumento(cp: cp, alTocarPedido: (id) => abrirFichaPedido(context, c.api, pedidoId: id, conv: c.conv))],
                    ),
                  ),
                BotonFicha(
                  texto: '📍 Ver visita${cotizacionViva ? ' y su cotización' : ''} ↗',
                  color: _marino,
                  alTocar: c.mensajeId > 0 ? () => _abrir(context) : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Un pedido, cotización o cobro hecho en la visita (`visitaComprobanteChip`). El del pedido lleva a su ficha.
class ChipDocumento extends StatelessWidget {
  const ChipDocumento({super.key, required this.cp, this.alTocarPedido});

  final Map<String, dynamic> cp;
  final void Function(int id)? alTocarPedido;

  @override
  Widget build(BuildContext context) {
    final tipo = txt(cp, 'tipo');
    final pop = aBool(cp['pop']);
    final icono = pop ? '📦' : (const {'pedido': '🛒', 'cotizacion': '📄', 'cobro': '💵'}[tipo] ?? '🧾');
    final colores = const {
          'pedido': (Color(0xFFF3E8FF), Color(0xFF7E22CE)),
          'cotizacion': (Color(0xFFFEF9C3), Color(0xFFA16207)),
          'cobro': (Color(0xFFDCFCE7), Color(0xFF15803D)),
        }[tipo] ??
        (const Color(0xFFE2E8F0), const Color(0xFF334155));
    final id = aInt(cp['id']);
    final irA = tipo == 'pedido' && id > 0 && alTocarPedido != null;
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: colores.$1, borderRadius: BorderRadius.circular(999)),
      child: Text.rich(
        TextSpan(
          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(colores.$2)),
          children: [
            TextSpan(text: '$icono ${txt(cp, 'folio')} · ${pop ? 'costo ${usd(cp['costo'])}' : usd(cp['total'])} '),
            TextSpan(text: txt(cp, 'estado'), style: const TextStyle(fontWeight: FontWeight.w600)),
            if (irA) const TextSpan(text: ' ↗'),
          ],
        ),
      ),
    );
    return irA ? GestureDetector(onTap: () => alTocarPedido!(id), child: chip) : chip;
  }
}

// ── Observación ──

class _Observacion extends StatelessWidget {
  const _Observacion({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  Widget build(BuildContext context) {
    final o = ficha.snapshot;
    final (fondo, icono) = switch (txt(o, 'prioridad')) {
      'alta' => (const Color(0xFFDC2626), '🔴'),
      'baja' => (const Color(0xFF16A34A), '🟢'),
      _ => (const Color(0xFFD97706), '🟡'),
    };
    final fotos = (o['fotos'] is List ? o['fotos'] as List : const []).map(aTexto).where((f) => f.isNotEmpty).map(urlDelSitio).toList();
    void ver(int i) => verImagenes(context, [for (final f in fotos) NetworkImage(f)], inicial: i, titulo: txt(o, 'tipo'));
    final etiqueta = txt(o, 'prioridad_label').isEmpty ? 'Media' : txt(o, 'prioridad_label');
    final tipo = '${txt(o, 'tipo').isEmpty ? 'Observación' : txt(o, 'tipo')}${txt(o, 'categoria').isEmpty ? '' : ' · ${txt(o, 'categoria')}'}';
    return CajaFicha(
      recortar: true,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: pal.claro(fondo),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(
              children: [
                Text('$icono ${etiqueta.toUpperCase()}', style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.3)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(tipo,
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xEBFFFFFF), fontSize: 11.5, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
          if (fotos.length == 1)
            GestureDetector(onTap: () => ver(0), child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 260), child: FotoDeRed(fotos.first, ancho: double.infinity)))
          else if (fotos.length > 1)
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              mainAxisSpacing: 2,
              crossAxisSpacing: 2,
              childAspectRatio: 1.25,
              children: [for (var i = 0; i < fotos.length; i++) GestureDetector(onTap: () => ver(i), child: FotoDeRed(fotos[i]))],
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 11, 13, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(txt(o, 'descripcion'), style: TextStyle(fontSize: 14, height: 1.4, color: pal.tinta2)),
                const SizedBox(height: 9),
                Text.rich(TextSpan(
                  style: TextStyle(fontSize: 11.5, color: pal.gris),
                  children: [
                    TextSpan(text: txt(o, 'autor'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (txt(o, 'origen').isNotEmpty) TextSpan(text: ' · ${txt(o, 'origen')}'),
                    TextSpan(text: ' · ${txt(o, 'fecha')}'),
                  ],
                )),
                _Comentar(ficha: ficha, c: c),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Asistencia (Reglas de notificación) ──

class _Asistencia extends StatelessWidget {
  const _Asistencia({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  Widget build(BuildContext context) {
    final a = ficha.snapshot;
    final eliminado = aBool(a['eliminado']);
    final fondo = eliminado
        ? const Color(0xFF64748B)
        : (const {
              'marcada': Color(0xFF0D9488),
              'aprobada': Color(0xFF16A34A),
              'rechazada': Color(0xFFDC2626),
              'manual': Color(0xFFD97706),
              'modificada': Color(0xFF2563EB),
            }[txt(a, 'evento')] ??
            const Color(0xFF0F766E));
    final nuevo = txt(a, 'resumen').isNotEmpty;
    final marcas = aListaDeMapas(a['marcas']);
    final cambios = aListaDeMapas(a['cambios']);
    final esAutorizacion = ficha.entidadTipo == 'asistencia_autorizacion';
    final nota = [
      if (txt(a, 'nota_ausencia').isNotEmpty) 'Ausencia: ${txt(a, 'nota_ausencia')}',
      if (txt(a, 'observacion').isNotEmpty) '${esAutorizacion ? 'Motivo: ' : 'Obs.: '}${txt(a, 'observacion')}',
    ].join('\n');
    final titulo = nuevo
        ? (txt(a, 'titulo').isEmpty ? (txt(a, 'evento_label').isEmpty ? 'Asistencia' : txt(a, 'evento_label')) : txt(a, 'titulo'))
        : '${txt(a, 'evento_label').isEmpty ? 'Asistencia' : txt(a, 'evento_label')}${eliminado ? ' · ELIMINADO' : ''}';
    final sub = [nuevo && txt(a, 'dia').isNotEmpty ? txt(a, 'dia') : txt(a, 'fecha'), txt(a, 'estado'), txt(a, 'cargo')].where((x) => x.isNotEmpty).join(' · ');
    return CajaFicha(
      recortar: true,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: pal.claro(fondo),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Text('🕒 ${titulo.toUpperCase()}', style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.3)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(a, 'colaborador'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 11.5, color: pal.gris)),
                if (nuevo) ...[
                  const SizedBox(height: 8),
                  _ConNegritas(texto: txt(a, 'resumen'), negritas: [txt(a, 'quien'), txt(a, 'colaborador'), txt(a, 'dia')]),
                  if (cambios.isNotEmpty) ...[
                    const _TituloSeccion('Qué cambió'),
                    for (final x in cambios) _Cambio(que: txt(x, 'que'), antes: txt(x, 'antes'), despues: txt(x, 'despues')),
                  ] else if (txt(a, 'detalle').isNotEmpty)
                    _Detalle(txt(a, 'detalle')),
                ] else if (txt(a, 'detalle').isNotEmpty)
                  _Detalle(txt(a, 'detalle')),
                if (marcas.isNotEmpty) ...[
                  if (nuevo) _TituloSeccion(eliminado ? 'Lo que tenía el día' : 'Cómo quedó el día') else const SizedBox(height: 8),
                  _Marcas(marcas: marcas, api: c.api, tachadas: eliminado),
                ],
                if (nota.isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 7), child: Text(nota, style: TextStyle(fontSize: 12, color: pal.oscuro(Color(0xFF334155))))),
                if (nuevo)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 9),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
                    child: Text.rich(TextSpan(
                      style: TextStyle(fontSize: 11.5, color: pal.oscuro(Color(0xFF475569))),
                      children: txt(a, 'quien').isEmpty
                          ? [TextSpan(text: txt(a, 'hecho_el').isEmpty ? txt(a, 'cuando') : txt(a, 'hecho_el'))]
                          : [
                              const TextSpan(text: 'Hecho por '),
                              TextSpan(text: txt(a, 'quien'), style: TextStyle(fontWeight: FontWeight.w700, color: pal.tinta)),
                              if (txt(a, 'quien_rol').isNotEmpty) TextSpan(text: ' (${txt(a, 'quien_rol')})'),
                              TextSpan(text: ' ${txt(a, 'hecho_el').isEmpty ? txt(a, 'cuando') : txt(a, 'hecho_el')}'),
                            ],
                    )),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${txt(a, 'quien').isEmpty ? '' : 'Por ${txt(a, 'quien')} · '}${txt(a, 'cuando')}',
                      style: TextStyle(fontSize: 11.5, color: pal.gris),
                    ),
                  ),
                if (txt(a, 'link').isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => abrirEnlace(context, urlDelSitio(txt(a, 'link'))),
                      style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 0), visualDensity: VisualDensity.compact),
                      child: const Text('Ver en asistencia ↗', style: TextStyle(fontSize: 12)),
                    ),
                  ),
                _Comentar(ficha: ficha, c: c),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TituloSeccion extends StatelessWidget {
  const _TituloSeccion(this.texto, {Color? color}) : _color = color;

  final String texto;
  final Color? _color;

  /// Si no se dio, el de la paleta del modo (un valor por defecto no puede leerla).
  Color get color => _color ?? pal.gris;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 9, bottom: 3),
      child: Text(texto.toUpperCase(), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: pal.oscuro(color), letterSpacing: 0.3)),
    );
  }
}

class _Detalle extends StatelessWidget {
  const _Detalle(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(color: pal.rayaSuave, borderRadius: BorderRadius.circular(8)),
      child: Text(texto, style: TextStyle(fontSize: 12.5, color: pal.tinta2)),
    );
  }
}

/// Un texto con ciertas palabras en negrita (el resumen de la asistencia: quién, a quién y qué día).
class _ConNegritas extends StatelessWidget {
  const _ConNegritas({required this.texto, required this.negritas});

  final String texto;
  final List<String> negritas;

  @override
  Widget build(BuildContext context) {
    final marcas = <({int desde, int hasta})>[];
    for (final n in negritas.where((x) => x.isNotEmpty)) {
      final i = texto.indexOf(n);
      if (i >= 0 && !marcas.any((m) => i < m.hasta && i + n.length > m.desde)) marcas.add((desde: i, hasta: i + n.length));
    }
    marcas.sort((a, b) => a.desde.compareTo(b.desde));
    final partes = <TextSpan>[];
    var pos = 0;
    for (final m in marcas) {
      if (m.desde > pos) partes.add(TextSpan(text: texto.substring(pos, m.desde)));
      partes.add(TextSpan(text: texto.substring(m.desde, m.hasta), style: TextStyle(fontWeight: FontWeight.w700, color: pal.tinta)));
      pos = m.hasta;
    }
    if (pos < texto.length) partes.add(TextSpan(text: texto.substring(pos)));
    return Text.rich(TextSpan(style: TextStyle(fontSize: 12.5, height: 1.45, color: pal.tinta2), children: partes));
  }
}

/// «Entrada  7:05 am → 7:30 am»: lo de antes tachado en rojo y lo de ahora en verde.
class _Cambio extends StatelessWidget {
  const _Cambio({required this.que, required this.antes, required this.despues});

  final String que;
  final String antes;
  final String despues;

  @override
  Widget build(BuildContext context) {
    final borrado = despues == '(eliminado)';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.borde))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 82, child: Text(que, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(Color(0xFF334155))))),
          Expanded(
            child: Text.rich(TextSpan(
              style: const TextStyle(fontSize: 12),
              children: [
                TextSpan(
                  text: antes,
                  style: TextStyle(color: pal.oscuro(Color(0xFFB91C1C)), decoration: TextDecoration.lineThrough, decorationColor: Color(0xFFFCA5A5)),
                ),
                TextSpan(text: '  →  ', style: TextStyle(color: pal.gris2)),
                TextSpan(
                  text: despues,
                  style: borrado
                      ? TextStyle(color: pal.gris, fontStyle: FontStyle.italic)
                      : TextStyle(color: pal.oscuro(Color(0xFF15803D)), fontWeight: FontWeight.w700),
                ),
              ],
            )),
          ),
        ],
      ),
    );
  }
}

/// Las marcas del día en una rejilla de dos, con su foto a un toque (la foto se pide con el token y el permiso).
class _Marcas extends StatelessWidget {
  const _Marcas({required this.marcas, required this.api, this.tachadas = false});

  final List<Map<String, dynamic>> marcas;
  final Api api;
  final bool tachadas;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: tachadas ? 0.6 : 1,
      child: LayoutBuilder(
        builder: (context, caja) {
          final ancho = (caja.maxWidth - 5) / 2;
          return Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final x in marcas)
                Container(
                  width: ancho,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(txt(x, 'tipo').toUpperCase(), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: pal.gris)),
                      Text(
                        txt(x, 'hora').isEmpty ? '—' : txt(x, 'hora'),
                        style: TextStyle(fontSize: 12, color: pal.tinta, decoration: tachadas ? TextDecoration.lineThrough : null),
                      ),
                      if (aBool(x['manual']) || aBool(x['fuera_horario']))
                        Wrap(spacing: 4, children: [
                          if (aBool(x['manual'])) const _Etiquetita('MANUAL', Color(0xFFFEF3C7), Color(0xFF92400E)),
                          if (aBool(x['fuera_horario'])) const _Etiquetita('FUERA DE HORA', Color(0xFFFEE2E2), Color(0xFF991B1B)),
                        ]),
                      if (txt(x, 'foto').isNotEmpty)
                        GestureDetector(
                          onTap: () => verImagenes(context, [NetworkImage(urlFotoRrhh(txt(x, 'foto')), headers: api.cabeceras)], titulo: txt(x, 'tipo')),
                          child: Padding(
                            padding: EdgeInsets.only(top: 2),
                            child: Text('📷 ver foto', style: TextStyle(fontSize: 11, color: pal.azulPrimario, fontWeight: FontWeight.w600)),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Etiquetita extends StatelessWidget {
  const _Etiquetita(this.texto, this.fondo, this.letra);

  final String texto;
  final Color fondo;
  final Color letra;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 2),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(6)),
      child: Text(texto, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: pal.oscuro(letra))),
    );
  }
}

// ── Aviso de retraso o ausencia ──

class _AvisoAsistencia extends StatelessWidget {
  const _AvisoAsistencia({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  Widget build(BuildContext context) {
    final a = ficha.snapshot;
    final t = tonoDeAviso(a);
    final nombre = txt(a, 'colaborador');
    final propia = a['para_trabajador'] == true;
    final tipo = txt(a, 'aviso_tipo');
    final titulo = txt(a, 'titulo').isNotEmpty ? txt(a, 'titulo') : (txt(a, 'evento_label').isNotEmpty ? txt(a, 'evento_label') : 'Aviso de retraso o ausencia');
    // El nombre en negrita y separado de lo que pasa: «**Lionel Urrieta** — llega tarde (≈ 8:30) · caso transporte».
    final linea = txt(a, 'linea');
    final List<TextSpan> partes;
    if (tipo.isEmpty || linea.isEmpty) {
      partes = [TextSpan(text: nombre.isEmpty ? 'Aviso de asistencia' : nombre, style: const TextStyle(fontWeight: FontWeight.w800))];
    } else if (nombre.isNotEmpty && linea.startsWith('$nombre ')) {
      partes = [TextSpan(text: nombre, style: const TextStyle(fontWeight: FontWeight.w800)), TextSpan(text: ' — ${linea.substring(nombre.length + 1)}')];
    } else {
      partes = [TextSpan(text: linea)];
    }
    final sub = txt(a, 'sub').isNotEmpty ? txt(a, 'sub') : [txt(a, 'cargo'), txt(a, 'dia').isNotEmpty ? txt(a, 'dia') : txt(a, 'fecha')].where((x) => x.isNotEmpty).join(' · ');
    final relato = propia ? txt(a, 'relato') : '';
    final nota = propia ? txt(a, 'nota') : '';
    final resuelto = txt(a, 'resuelto');
    final hoy = DateTime.now();
    final hoyIso = '${hoy.year}-${'${hoy.month}'.padLeft(2, '0')}-${'${hoy.day}'.padLeft(2, '0')}';
    final fecha = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(txt(a, 'fecha_iso')) ? txt(a, 'fecha_iso') : '';
    final verMiAviso = propia && (fecha.isEmpty || fecha == hoyIso);
    final tenue = !(tipo.isNotEmpty && txt(a, 'estado_clave') == 'pendiente');
    return CajaFicha(
      recortar: true,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: t.tono,
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            child: Text('🕒 $titulo', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(TextSpan(style: TextStyle(fontSize: 14, height: 1.4, fontWeight: FontWeight.w500, color: pal.tinta), children: partes)),
                if (sub.isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 4), child: Text(sub, style: TextStyle(fontSize: 12, height: 1.4, color: pal.gris))),
                if (relato.isNotEmpty)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(8)),
                    child: Text('«$relato»', style: TextStyle(fontSize: 13, height: 1.45, color: pal.tinta2)),
                  ),
                if (txt(a, 'origen').isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: relato.isNotEmpty ? 4 : 8),
                    child: Text(txt(a, 'origen'), style: TextStyle(fontSize: 12, height: 1.4, color: pal.oscuro(Color(0xFF475569)))),
                  ),
                if (nota.isNotEmpty)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(color: pal.claro(t.tinte), borderRadius: BorderRadius.circular(8)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(resuelto.isNotEmpty ? 'Lo resolvió $resuelto' : 'Nota de RRHH',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(t.tinta))),
                        Text('«$nota»', style: TextStyle(fontSize: 13, height: 1.45, color: pal.tinta2)),
                      ],
                    ),
                  )
                else if (resuelto.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Lo resolvió $resuelto', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(t.tinta))),
                  ),
                if (verMiAviso)
                  _BotonAviso(
                    texto: 'Ver mi aviso',
                    tono: t.tono,
                    tenue: tenue,
                    alTocar: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MiAvisoPantalla())),
                  )
                else if (!propia && c.gestionaAsistencia && !c.enHilo && aInt(a['colaborador_id']) > 0)
                  // A RRHH: ese día en «El día», con la hoja de esa persona abierta (el enlace de la web).
                  _BotonAviso(
                    texto: 'Revisar en Asistencias ›',
                    tono: t.tono,
                    tenue: tenue,
                    alTocar: () => abrirAsistencias(context, c.api, fecha: fecha, persona: aInt(a['colaborador_id'])),
                  ),
                _Comentar(ficha: ficha, c: c),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// El botón ancho del aviso: lleno mientras el aviso siga abierto, en tenue lo ya decidido.
class _BotonAviso extends StatelessWidget {
  const _BotonAviso({required this.texto, required this.tono, required this.tenue, required this.alTocar});

  final String texto;
  final Color tono;
  final bool tenue;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: tenue ? pal.claro(Color(0xFFF0FDFA)) : tono,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: alTocar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Center(
              child: Text('$texto  ›',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: tenue ? pal.oscuro(Color(0xFF115E59)) : Colors.white)),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Cierre de caja ──

class _CierreCaja extends StatelessWidget {
  const _CierreCaja({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  static Color _colorDif(String clase) => switch (clase) {
        'ok' => const Color(0xFF15803D),
        'aviso' => const Color(0xFFB45309),
        'mal' => const Color(0xFFDC2626),
        _ => pal.tinta,
      };

  @override
  Widget build(BuildContext context) {
    final a = ficha.snapshot;
    final evento = txt(a, 'formato') == 'evento';
    final devuelto = txt(a, 'evento') == 'devuelto';
    final fondo = evento ? (aColor(a['color_cab']) ?? const Color(0xFF334155)) : (devuelto ? const Color(0xFFC2410C) : const Color(0xFF15803D));
    final emoji = evento ? (txt(a, 'emoji').isEmpty ? '🧾' : txt(a, 'emoji')) : (devuelto ? '↩️' : '✅');
    final titulo = (txt(a, 'titulo').isEmpty ? 'Cierre de caja' : txt(a, 'titulo')).toUpperCase();
    final id = txt(a, 'id');
    final sub = [
      txt(a, 'cajero'),
      '${txt(a, 'dia').isEmpty ? '' : '${txt(a, 'dia')} '}${txt(a, 'fecha')}'.trim(),
      if (id.isNotEmpty) 'Cierre #$id',
      if (evento) txt(a, 'tipo'),
    ].where((x) => x.isNotEmpty).join(' · ');
    final cajas = aListaDeMapas(a['cajas']);
    final varias = cajas.length > 1;

    Widget fila({required bool ok, required String etiqueta, String valor = '', bool rayada = false}) => Container(
          padding: const EdgeInsets.symmetric(vertical: 3),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.claro(Color(0xFFEEF2F7))))),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 16,
                child: Text(ok ? '✓' : '✕', style: TextStyle(fontWeight: FontWeight.w800, color: pal.oscuro(ok ? pal.oscuro(Color(0xFF16A34A)) : const Color(0xFFDC2626)))),
              ),
              Expanded(
                child: Text(etiqueta, style: TextStyle(fontSize: 12, color: pal.oscuro(ok ? pal.tinta2 : const Color(0xFFDC2626)), decoration: rayada ? TextDecoration.lineThrough : null)),
              ),
              if (valor.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(valor, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
              ],
            ],
          ),
        );

    final revisado = <Widget>[];
    final malos = <Widget>[];
    if (!evento) {
      for (final k in cajas) {
        final pre = varias ? '${txt(k, 'tienda')} — ' : '';
        if (varias) {
          revisado.add(Padding(
            padding: const EdgeInsets.only(top: 7, bottom: 2),
            child: Text('${txt(k, 'tienda')}${aInt(k['numero']) > 1 ? ' · caja ${txt(k, 'numero')}' : ''}',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.tinta)),
          ));
        }
        for (final x in aListaDeMapas(k['campos'])) {
          final ok = aBool(x['ok']);
          revisado.add(fila(ok: ok, etiqueta: txt(x, 'e'), valor: txt(x, 'v')));
          if (!ok) malos.add(fila(ok: false, etiqueta: '$pre${txt(x, 'e')}', valor: txt(x, 'v')));
        }
        for (final x in aListaDeMapas(k['soportes'])) {
          final ok = aBool(x['ok']);
          revisado.add(fila(ok: ok, etiqueta: 'Soporte ${txt(x, 'e')}${ok ? '' : ' · rechazado'}'));
          if (!ok) malos.add(fila(ok: false, etiqueta: '${pre}Soporte ${txt(x, 'e')} · rechazado'));
        }
      }
    }
    final nSop = aInt(a['n_soportes']);
    final resumen = '${aInt(a['n_ok'])} de ${aInt(a['n_campos'])} campos ✓${nSop > 0 ? ' · ${nSop - aInt(a['n_rech'])} de $nSop soportes ✓' : ''}';

    return CajaFicha(
      recortar: true,
      padding: EdgeInsets.zero,
      child: Opacity(
        opacity: evento && aBool(a['eliminado']) ? 0.85 : 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: pal.claro(fondo),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Text('$emoji $titulo', style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.3)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(13, 10, 13, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(txt(a, 'tiendas').isEmpty ? 'Cierre #$id' : txt(a, 'tiendas'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                  if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 11.5, color: pal.gris)),
                  if (evento && txt(a, 'detalle').isNotEmpty)
                    Padding(padding: const EdgeInsets.only(top: 7), child: Text(txt(a, 'detalle'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta))),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        _Cifra('Operac.', txt(a, 'operaciones')),
                        const SizedBox(width: 6),
                        _Cifra('Cobrado', txt(a, 'total')),
                        const SizedBox(width: 6),
                        _Cifra('Dif.', txt(a, 'diferencia'), color: _colorDif(txt(a, 'color'))),
                      ],
                    ),
                  ),
                  // Recibido con faltante (10 nov 2026): en rojo bajo las cifras, porque lo asume la tienda.
                  if (aBool(a['con_faltante']))
                    Container(
                      key: const ValueKey('cierre_con_faltante'),
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: pal.claro(Color(0xFFFEF2F2)),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: pal.claro(Color(0xFFFECACA))),
                      ),
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(
                            text: '⚠️ Recibido con faltante${txt(a, 'faltante').isEmpty ? '' : ' de \$ ${txt(a, 'faltante')}'}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const TextSpan(text: ' · Lo asume la tienda'),
                        ]),
                        style: TextStyle(fontSize: 12.5, color: pal.oscuro(const Color(0xFFB91C1C))),
                      ),
                    ),
                  if (evento) ...[
                    if (txt(a, 'estado').isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(top: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                        decoration: BoxDecoration(color: pal.claro(Color(0xFFEEF2FF)), borderRadius: BorderRadius.circular(999)),
                        child: Text(txt(a, 'estado'), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(Color(0xFF3730A3)))),
                      ),
                    if (aListaDeMapas(a['cambios']).isNotEmpty) ...[
                      const _TituloSeccion('Lo que cambió'),
                      for (final x in aListaDeMapas(a['cambios']))
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.claro(Color(0xFFEEF2F7))))),
                          child: Row(
                            children: [
                              Expanded(child: Text(txt(x, 'que'), style: TextStyle(fontSize: 12, color: pal.tinta2))),
                              Text.rich(TextSpan(
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                children: [
                                  TextSpan(
                                    text: txt(x, 'antes').isEmpty ? '—' : txt(x, 'antes'),
                                    style: TextStyle(color: pal.gris2, fontWeight: FontWeight.w600, decoration: TextDecoration.lineThrough),
                                  ),
                                  TextSpan(text: ' → ${txt(x, 'despues').isEmpty ? '—' : txt(x, 'despues')}'),
                                ],
                              )),
                            ],
                          ),
                        ),
                    ],
                    if (cajas.isNotEmpty) ...[
                      const _TituloSeccion('Cajas'),
                      for (final k in cajas)
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
                          decoration: BoxDecoration(
                            color: aBool(k['esta']) ? pal.claro(Color(0xFFEFF6FF)) : null,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 16,
                                child: Text(aBool(k['guardada']) ? '✓' : '○',
                                    style: TextStyle(fontWeight: FontWeight.w800, color: aBool(k['guardada']) ? pal.oscuro(Color(0xFF16A34A)) : pal.gris2)),
                              ),
                              Expanded(
                                child: Text(
                                  '${txt(k, 'tienda')}${aInt(k['numero']) > 1 ? ' · caja ${txt(k, 'numero')}' : ''}${aBool(k['guardada']) ? '' : ' · sin guardar'}',
                                  style: TextStyle(fontSize: 12, color: aBool(k['guardada']) ? pal.tinta2 : pal.gris2),
                                ),
                              ),
                              if (aBool(k['guardada']))
                                Text('\$ ${txt(k, 'cobrado').isEmpty ? '0,00' : txt(k, 'cobrado')}',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
                            ],
                          ),
                        ),
                    ],
                  ] else ...[
                    Padding(padding: const EdgeInsets.only(top: 8), child: Text(resumen, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(Color(0xFF334155))))),
                    if (devuelto && malos.isNotEmpty) ...[const _TituloSeccion('Por corregir', color: Color(0xFFDC2626)), ...malos],
                    if (revisado.isNotEmpty)
                      devuelto ? _Plegable(titulo: 'Ver toda la revisión', hijos: revisado) : Column(children: [const _TituloSeccion('Lo revisado'), ...revisado]),
                  ],
                  if (txt(a, 'observacion').isNotEmpty)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
                      child: Text('📝 ${txt(a, 'observacion')}', style: TextStyle(fontSize: 12, color: pal.tinta2)),
                    ),
                  if (!evento && txt(a, 'instruccion').isNotEmpty && !aBool(a['con_faltante']))
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(color: pal.claro(Color(0xFFFFF7ED)), borderRadius: BorderRadius.circular(8)),
                      child: Text(txt(a, 'instruccion'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.oscuro(Color(0xFF9A3412)))),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 9),
                    child: Text.rich(TextSpan(
                      style: TextStyle(fontSize: 11.5, color: pal.gris),
                      children: [
                        if (!evento) const TextSpan(text: 'Revisó '),
                        if (txt(a, 'quien').isNotEmpty) TextSpan(text: txt(a, 'quien'), style: TextStyle(fontWeight: FontWeight.w700, color: pal.tinta)),
                        TextSpan(text: '${txt(a, 'quien').isNotEmpty || !evento ? ' · ' : ''}${txt(a, 'cuando')}'),
                      ],
                    )),
                  ),
                  if (txt(a, 'link').isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => abrirEnlace(context, urlDelSitio(txt(a, 'link'))),
                        style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                        child: const Text('Abrir el cierre ↗', style: TextStyle(fontSize: 12)),
                      ),
                    ),
                  _Comentar(ficha: ficha, c: c),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Cifra extends StatelessWidget {
  const _Cifra(this.etiqueta, this.valor, {Color? color}) : _color = color;

  final String etiqueta;
  final String valor;
  final Color? _color;

  /// Si no se dio, el de la paleta del modo (un valor por defecto no puede leerla).
  Color get color => _color ?? pal.tinta;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        decoration: BoxDecoration(color: pal.rayaSuave, borderRadius: BorderRadius.circular(8)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(etiqueta.toUpperCase(), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: pal.gris)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text('\$ ${valor.isEmpty ? '0,00' : valor}',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(color), fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lo que va plegado («Ver toda la revisión»): se abre y se cierra tocando el título.
class _Plegable extends StatefulWidget {
  const _Plegable({required this.titulo, required this.hijos});

  final String titulo;
  final List<Widget> hijos;

  @override
  State<_Plegable> createState() => _PlegableState();
}

class _PlegableState extends State<_Plegable> {
  bool _abierto = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => _abierto = !_abierto),
          child: Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Text('${_abierto ? '▾' : '▸'} ${widget.titulo}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.azulPrimario)),
          ),
        ),
        if (_abierto) ...widget.hijos,
      ],
    );
  }
}

// ── Cobro ──

/// La tarjeta del cobro se pone al día sola (`ajax/cobro?accion=estado`), como la web: UNA petición para todas las
/// que se ven, y lo de hace menos de 20 segundos no se vuelve a pedir.
class _Cobro extends StatefulWidget {
  const _Cobro({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  State<_Cobro> createState() => _CobroState();
}

class _CobroState extends State<_Cobro> {
  static final _frescos = <int, ({DateTime cuando, Map<String, dynamic> snap})>{};
  static final _pedidos = <int>{};
  static final _avisar = StreamController<void>.broadcast();
  static bool? _puedeCxc2;
  static Timer? _espera;
  static Api? _api;

  StreamSubscription<void>? _escucha;
  Timer? _cada;
  bool _bajandoPdf = false;
  bool _recibiendo = false;
  String? _abriendoFactura;

  int get _id {
    final s = widget.ficha.snapshot;
    return aInt(s['id']) > 0 ? aInt(s['id']) : widget.ficha.entidadId;
  }

  @override
  void initState() {
    super.initState();
    _escucha = _avisar.stream.listen((_) {
      if (mounted) setState(() {});
    });
    _pedir(widget.c.api, _id);
    _cada = Timer.periodic(const Duration(seconds: 60), (_) => _pedir(widget.c.api, _id));
  }

  @override
  void dispose() {
    _escucha?.cancel();
    _cada?.cancel();
    super.dispose();
  }

  static void _pedir(Api api, int id) {
    if (id <= 0) return;
    final f = _frescos[id];
    if (f != null && DateTime.now().difference(f.cuando) < const Duration(seconds: 20) && _puedeCxc2 != null) return;
    _api = api;
    _pedidos.add(id);
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 400), _refrescar);
  }

  static Future<void> _refrescar() async {
    final api = _api;
    if (api == null || _pedidos.isEmpty) return;
    final ids = _pedidos.take(60).toList();
    _pedidos.removeAll(ids);
    try {
      final r = await api.get('/ajax/cobro', query: {'accion': 'estado', 'ids': ids.join(',')});
      _puedeCxc2 = aBool(r['puede_cxc2']);
      final cobros = aMapa(r['cobros']);
      final ahora = DateTime.now();
      for (final id in ids) {
        final s = cobros['$id'];
        if (s is Map<String, dynamic>) _frescos[id] = (cuando: ahora, snap: s);
      }
      _avisar.add(null);
    } on ApiError {
      // Se queda la ficha como llegó; el minuto siguiente lo intenta otra vez.
    }
  }

  Future<void> _verComprobante(int total) => verComprobanteCobro(context, widget.c.api, _id, total);

  Future<void> _escribirle(int usuario) => escribirleA(context, widget.c.api, widget.c.chats, usuario);

  /// El comprobante de ESTE cobro en PDF (7 nov 2026, el usuario: «el documento de ese cobro: el monto, la factura exacta,
  /// los productos, cómo está pagando el cliente, el vendedor, todo»): `cobro/{id}/pdf` con el token, el mismo
  /// `CobroComprobanteController` de la web. Se comparte (WhatsApp, correo), como la factura en PDF de Mis clientes.
  Future<void> _comprobantePdf(String cliente) async {
    if (_bajandoPdf) return;
    setState(() => _bajandoPdf = true);
    final id = _id;
    final nombre = 'Cobro $id${cliente.isEmpty ? '' : ' - $cliente'}.pdf';
    final error = await compartirPdf(widget.c.api, '$apiBase/cobro/$id/pdf', nombre, 'Comprobante del cobro #$id');
    if (!mounted) return;
    setState(() => _bajandoPdf = false);
    if (error != null) avisoCorto(context, error, mal: true);
  }

  Future<void> _editarCobro() async {
    final res = await abrirCobro(
      context,
      api: widget.c.api,
      local: widget.c.local ?? AlmacenEnArchivos(),
      miId: widget.c.miId,
      conv: widget.c.conv,
      chats: widget.c.chats,
      editarId: _id,
    );
    if (!mounted || res == null || res.isEmpty) return;
    _frescos[_id] = (cuando: DateTime.now(), snap: res);
    _avisar.add(null);
  }

  /// «Marcar como recibido» (13 nov 2026, `App\Cxc2\RecibidoEfectivo`): Administración dice que ya tiene el efectivo, y
  /// el cobro pasa a verificación. Quién puede lo dice el servidor (`recibido.puede`); aquí se pregunta y se manda.
  Future<void> _recibir() async {
    final id = _id;
    final seguro = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Marcar como recibido'),
        content: const Text(textoConfirmarRecibido),
        actions: [
          TextButton(key: const ValueKey('cobro_recibir_no'), onPressed: () => Navigator.pop(c, false), child: const Text('Todavía no')),
          FilledButton(key: const ValueKey('cobro_recibir_si'), onPressed: () => Navigator.pop(c, true), child: const Text('Sí, lo tengo')),
        ],
      ),
    );
    if (seguro != true || !mounted) return;
    final mensajero = ScaffoldMessenger.maybeOf(context);
    setState(() => _recibiendo = true);
    try {
      final r = exigirExito(await widget.c.api.post('/ajax/cobro', {'accion': 'recibir', 'id': '$id'}));
      // La ficha al día que manda el servidor, sin esperar al minuto.
      if (r['cobro'] is Map<String, dynamic>) _frescos[id] = (cuando: DateTime.now(), snap: r['cobro'] as Map<String, dynamic>);
      mensajero
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('✅ ${txt(r, 'msg').isEmpty ? 'Efectivo recibido.' : txt(r, 'msg')}')));
      _avisar.add(null);
    } on ApiError catch (e) {
      mensajero
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('⚠️ ${e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje}'),
          backgroundColor: const Color(0xFF991B1B),
        ));
    }
    if (mounted) setState(() => _recibiendo = false);
  }

  /// «Ver factura» (13 nov 2026): la factura tal como la imprime el POS. El servidor da su enlace (`factura_impresa`, que
  /// comprueba que quien mira ve la ficha y que el número es del cobro) y se abre dentro de la app, como las demás páginas
  /// del sistema.
  Future<void> _verFacturaImpresa(String numero) async {
    if (_abriendoFactura != null) return;
    setState(() => _abriendoFactura = numero);
    try {
      final r = exigirExito(await widget.c.api.get('/ajax/cobro', query: {'accion': 'factura_impresa', 'id': '$_id', 'numero': numero}));
      final url = txt(r, 'url');
      if (!mounted) return;
      if (url.isEmpty) {
        avisoCorto(context, 'No se pudo abrir la factura.', mal: true);
      } else {
        await abrirEnlace(context, url);
      }
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _abriendoFactura = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = _id;
    final s = _frescos[id]?.snap ?? widget.ficha.snapshot;
    final estado = txt(s, 'estado').isEmpty ? 'registrado' : txt(s, 'estado');
    final tono = tonoDeCobro(estado);
    // El efectivo por recibir (13 nov 2026): null si el cobro no lleva ese paso. Un servidor de antes no manda la clave,
    // y entonces la ficha y sus botones quedan como en la 0.9.36.
    final recibido = s['recibido'] is Map ? aMapa(s['recibido']) : null;
    final devolucion = s['devolucion'] is Map ? aMapa(s['devolucion']) : null;
    final devueltoActivo = devolucion != null && aBool(devolucion['activa']);
    final servidorNuevo = s.containsKey('recibido');
    final clase = claseCxc2(s);
    final cl = _clasesCxc2[clase]!;
    // Un «Cobro por Cashea» de facturas vencidas (17 nov 2026, `App\Cxc2\CobroCashea`): la C amarilla en la cabecera y su
    // sello con lo que financia Cashea, como la web (`esCashea` de chat-cobro.js).
    final esCashea = clase == 'cobro' && aNum(s['cashea_usd']) > 0.005;
    const suave = Color(0xFF556274);
    const texto = Color(0xFF334155);
    const verde = Color(0xFF13753C);
    if (s['existe'] == false) {
      return CajaFicha(
        child: Opacity(
          opacity: 0.8,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _CabeceraCobro(id: id, etiqueta: 'Borrado', tono: tonoGris),
              // Borrado a pedido de alguien (28 oct 2026): quién lo pidió, quién lo aprobó y por qué.
              Text(textoCobroEliminado(s).isEmpty ? 'Este cobro ya no está en CxC2.' : textoCobroEliminado(s),
                  style: TextStyle(fontSize: 13, height: 1.4, color: pal.oscuro(texto))),
            ],
          ),
        ),
      );
    }
    final cliente = aMapa(s['cliente']);
    final reporto = aMapa(s['reporto']);
    final verificado = aMapa(s['verificado']);
    final procesado = aMapa(s['procesado']);
    final facturas = aListaDeMapas(s['facturas']);
    final numerosDeFacturas = [for (final f in facturas) if (txt(f, 'numero').isNotEmpty) txt(f, 'numero')];
    String factura(Map<String, dynamic> f) => '${txt(f, 'numero')}${f['monto'] != null ? ' ${usd(f['monto'])}' : ''}';
    final lineaFacturas = facturas.length > 3
        ? '${facturas.take(2).map(factura).join(' · ')} y ${facturas.length - 2} más'
        : facturas.map(factura).join(' · ');
    String diaMes(String iso) {
      final p = iso.length >= 10 ? iso.substring(0, 10).split('-') : const <String>[];
      return p.length == 3 ? '${p[2]}/${p[1]}' : iso;
    }

    final tasa = aNum(s['monto_bs']) > 0 ? '${txt(s, 'tasa_tipo').isEmpty ? 'tasa ' : '${txt(s, 'tasa_tipo').toUpperCase()} '}${formatoMonto(aNum(s['tasa']))}' : '';
    final nota = txt(procesado, 'nota').isNotEmpty ? txt(procesado, 'nota') : txt(verificado, 'nota');
    final pasos = [
      (t: 'Registrado', hecho: true, quien: txt(reporto, 'nombre'), cuando: txt(s, 'registrado_en')),
      // «Recibido» por Administración, entre Registrado y Verificado, en el cobro en efectivo (13 nov 2026).
      if (recibido != null)
        (
          t: 'Recibido',
          hecho: txt(recibido, 'fecha').isNotEmpty || verificado.isNotEmpty || procesado.isNotEmpty,
          quien: txt(recibido, 'por'),
          cuando: txt(recibido, 'fecha'),
        ),
      (t: 'Verificado', hecho: verificado.isNotEmpty, quien: txt(verificado, 'por'), cuando: txt(verificado, 'fecha')),
      (t: 'Procesado', hecho: procesado.isNotEmpty, quien: txt(procesado, 'por'), cuando: txt(procesado, 'fecha')),
    ];
    final soyQuienReporta = aInt(reporto['id']) == widget.c.miId && widget.c.miId > 0;
    final fotos = aInt(s['fotos']);
    final botones = <Widget>[
      // Lo primero que tiene que hacer Administración con esta ficha, a la vista.
      if (recibido != null && aBool(recibido['puede']))
        _BotonCobro(
          key: const ValueKey('cobro_recibir'),
          icono: _recibiendo ? Icons.hourglass_top_rounded : Icons.check_rounded,
          texto: 'Marcar como recibido',
          fuerte: true,
          alTocar: _recibiendo ? null : _recibir,
        ),
      if (devueltoActivo && aBool(devolucion['puede_editar']))
        _BotonCobro(
          key: const ValueKey('cobro_editar_devuelto'),
          icono: Icons.edit_rounded,
          texto: 'Editar cobro',
          fuerte: true,
          alTocar: _editarCobro,
        ),
      if (fotos > 0 && widget.c.enHilo) _BotonCobro(icono: Icons.attach_file_rounded, texto: 'Comprobante', alTocar: () => _verComprobante(fotos)),
      // La factura impresa, una por factura y hasta tres (13 nov 2026); el servidor de antes no la sabe dar.
      if (servidorNuevo)
        for (final n in numerosDeFacturas.take(3))
          _BotonCobro(
            key: ValueKey('cobro_factura_impresa_$n'),
            icono: _abriendoFactura == n ? Icons.hourglass_top_rounded : Icons.receipt_rounded,
            texto: numerosDeFacturas.length == 1 ? 'Ver factura' : 'Factura $n',
            alTocar: _abriendoFactura != null ? null : () => _verFacturaImpresa(n),
          ),
      // La factura y todo lo que le ha pasado (30 oct 2026): para quien ve la ficha, aunque no tenga CxC2. Desde el
      // 13 nov 2026, con «Ver factura» al lado, se llama «Historial».
      if (numerosDeFacturas.isNotEmpty)
        _BotonCobro(
          icono: servidorNuevo ? Icons.history_rounded : Icons.receipt_long_rounded,
          texto: servidorNuevo
              ? (numerosDeFacturas.length == 1 ? 'Historial de la factura' : 'Historial de las facturas')
              : (numerosDeFacturas.length == 1 ? 'Ver la factura' : 'Ver las facturas'),
          alTocar: () => verFacturaDeLaFicha(context, widget.c.api, id, numerosDeFacturas),
        ),
      // El comprobante de ESTE cobro en PDF (7 nov 2026): el monto, cómo pagó, sus facturas con los productos y el soporte.
      _BotonCobro(
        key: const ValueKey('cobro_comprobante_pdf'),
        icono: _bajandoPdf ? Icons.hourglass_top_rounded : Icons.picture_as_pdf_rounded,
        texto: _bajandoPdf ? 'Preparando el PDF…' : 'Comprobante PDF',
        alTocar: () => _comprobantePdf(txt(cliente, 'nombre')),
      ),
      if (_puedeCxc2 == true) _BotonCobro(icono: Icons.open_in_new_rounded, texto: 'Abrir en CxC2', alTocar: () => abrirEnlace(context, '$servidor/cxc2/$id')),
      if (!soyQuienReporta && aInt(reporto['id']) > 0)
        _BotonCobro(icono: Icons.chat_bubble_outline_rounded, texto: 'Escribirle', alTocar: () => _escribirle(aInt(reporto['id']))),
    ];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: devueltoActivo ? const Color(0xFFF59E0B) : (esCashea ? const Color(0xFFF0D400) : pal.claro(Color(0xFFE2E7EF)))),
        boxShadow: const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Opacity(
        opacity: estado == 'anulado' ? 0.8 : 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CabeceraCobro(id: id, etiqueta: txt(s, 'estado_label').isEmpty ? estado : txt(s, 'estado_label'), tono: tono, clase: clase, cashea: esCashea),
            if (devueltoActivo) ...[
              const Padding(padding: EdgeInsets.only(bottom: 6), child: Sello('Devuelto para corrección', tonoAmbar)),
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: pal.claro(const Color(0xFFFFFBEB)),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: pal.claro(const Color(0xFFFCD34D))),
                ),
                child: Text(
                  'Devuelto por ${txt(devolucion, 'por').isEmpty ? 'CxC' : txt(devolucion, 'por')}: ${txt(devolucion, 'obs')}',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.oscuro(const Color(0xFF92400E)), height: 1.35),
                ),
              ),
            ],
            // Un descuento o una nota de CxC2 llega por aquí también (las Reglas de «Cobro»): su sello dice qué es.
            if (clase != 'cobro') Padding(padding: const EdgeInsets.only(bottom: 6), child: Sello(cl.sello, tonoAmbar)),
            if (esCashea)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: SelloCobroCashea(financia: aNum(s['cashea_usd']).toDouble(), orden: txt(s, 'cashea_orden')),
              ),
            // Los comprobantes en grande (24 oct 2026, como la web); en el hilo de comentarios, solo el botón.
            if (fotos > 0 && !widget.c.enHilo)
              GaleriaComprobantesCobro(api: widget.c.api, id: id, fotos: fotos, alVerTodos: () => _verComprobante(fotos)),
            Text(txt(cliente, 'nombre'), maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: pal.tinta)),
            const SizedBox(height: 2),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 10,
              children: [
                Text('${clase == 'descuento' ? '− ' : ''}${usd(s['total_usd'])}',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: [FontFeature.tabularFigures()])),
                if (aNum(s['monto_bs']) > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(bolivares(s['monto_bs']), style: TextStyle(fontSize: 13, color: pal.oscuro(suave), fontFeatures: [FontFeature.tabularFigures()])),
                  ),
              ],
            ),
            // Qué % de la factura es el descuento (27 oct 2026, como la web: `pctDescuento` de chat-cobro.js).
            if (clase == 'descuento' && aNum(s['descuento_pct']) > 0) _PctDescuento(s),
            if (clase == 'cobro') ...[
              _LineaCobro('${txt(s, 'metodo_label')}${txt(s, 'banco').isEmpty ? '' : ' a ${txt(s, 'banco')}'}${tasa.isEmpty ? '' : ' · $tasa'}'),
              _LineaCobro('${txt(s, 'ref').isEmpty ? '' : 'Ref ${txt(s, 'ref')} · '}pagó el ${diaMes(txt(s, 'fecha_pago'))}'),
            ] else ...[
              // Un descuento o una nota no tiene método ni referencia: qué es y qué hace con la factura (como la web).
              _LineaCobro(
                  '${clase == 'descuento' ? (txt(s, 'descuento_tipo') == 'producto' ? 'Descuento por producto' : 'Descuento general') : cl.nombre} · pedido el ${diaMes(txt(s, 'fecha_pago'))}'),
              _LineaCobro(
                clase == 'descuento'
                    ? 'Baja la factura al procesarlo: no es un pago.'
                    : (clase == 'nc' ? 'Abona a la factura al procesarla.' : 'Sube la deuda de la factura al procesarla.'),
                color: const Color(0xFF93540A),
              ),
            ],
            if (lineaFacturas.isNotEmpty) _LineaCobro(lineaFacturas),
            if (aNum(s['iva_usd']) > 0) _LineaCobro('Incluye IVA ${usd(s['iva_usd'])} · no va a la factura'),
            if (aBool(s['anticipo_exceso'])) const _LineaCobro('Lo que sobra queda a favor del cliente'),
            if (aBool(s['pago_con_descuento'])) const _LineaCobro('El cliente dice que pagó con descuento', color: Color(0xFF93540A)),
            if (recibido != null && aBool(recibido['pendiente'])) const _LineaCobro('Efectivo por recibir en Administración', color: Color(0xFF93540A)),
            if (estado != 'anulado')
              Container(
                margin: const EdgeInsets.only(top: 8, bottom: 2),
                padding: const EdgeInsets.only(top: 10),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.claro(Color(0xFFE2E7EF))))),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < pasos.length; i++)
                      Expanded(
                        child: Column(
                          children: [
                            SizedBox(
                              height: 20,
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Container(
                                      height: 2,
                                      color: i == 0 ? Colors.transparent : (pasos[i].hecho && pasos[i - 1].hecho ? verde : pal.claro(Color(0xFFE2E7EF))),
                                    ),
                                  ),
                                  Container(
                                    width: 20,
                                    height: 20,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: pasos[i].hecho ? verde : pal.tarjeta,
                                      border: pasos[i].hecho ? null : Border.all(color: pal.claro(Color(0xFFCFD7E3)), width: 2),
                                    ),
                                    child: pasos[i].hecho ? const Icon(Icons.check_rounded, size: 13, color: Colors.white) : null,
                                  ),
                                  Expanded(
                                    child: Container(
                                      height: 2,
                                      color: i == pasos.length - 1 ? Colors.transparent : (pasos[i].hecho && pasos[i + 1].hecho ? verde : pal.claro(Color(0xFFE2E7EF))),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(pasos[i].t, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.oscuro(texto))),
                            if (pasos[i].hecho && pasos[i].quien.isNotEmpty)
                              Text(
                                '${pasos[i].quien.split(' ').first} · ${diaMes(pasos[i].cuando)}',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 10.5, color: pal.oscuro(suave)),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            if (nota.isNotEmpty) _LineaCobro('«$nota»', cursiva: true),
            // La solicitud de eliminación (28 oct 2026): su aviso y, a quien le toca, sus botones. La respuesta trae la
            // ficha al día y se pinta sin esperar al minuto.
            if (s['eliminacion'] is Map)
              ZonaEliminacionCobro(
                api: widget.c.api,
                id: id,
                eliminacion: aMapa(s['eliminacion']),
                alResponder: (cobro) {
                  _frescos[id] = (cuando: DateTime.now(), snap: cobro);
                  _avisar.add(null);
                },
              ),
            if (botones.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 6, runSpacing: 6, children: botones)),
            _Comentar(ficha: widget.ficha, c: widget.c),
          ],
        ),
      ),
    );
  }
}

/// Cobro, descuento o nota de CxC2 (`CobrosChat::clase`, 26 oct 2026): cómo se llama, su sello y su icono. Los cuatro
/// llegan por las mismas Reglas de «Cobro»; sin esto, un descuento aprobado parecía un cobro (`CLASES_CXC2` de la web).
const _clasesCxc2 = <String, ({String nombre, String sello, IconData icono})>{
  'cobro': (nombre: 'Cobro', sello: '', icono: Icons.receipt_long_rounded),
  'descuento': (nombre: 'Descuento', sello: 'Descuento · no es un pago', icono: Icons.sell_rounded),
  'nc': (nombre: 'Nota de crédito', sello: 'Nota de crédito', icono: Icons.description_rounded),
  'nd': (nombre: 'Nota de débito', sello: 'Nota de débito', icono: Icons.description_rounded),
};

/// La clase del registro que trae la ficha; un valor raro (o ninguno, las fichas viejas) es un cobro.
String claseCxc2(Map<String, dynamic> s) => _clasesCxc2.containsKey(txt(s, 'clase')) ? txt(s, 'clase') : 'cobro';

class _CabeceraCobro extends StatelessWidget {
  const _CabeceraCobro({required this.id, required this.etiqueta, required this.tono, this.clase = 'cobro', this.cashea = false});

  final int id;
  final String etiqueta;
  final Tono tono;
  final String clase;

  /// Vino de un «Cobro por Cashea»: la pastilla amarilla con la C, antes del estado.
  final bool cashea;

  @override
  Widget build(BuildContext context) {
    final cl = _clasesCxc2[clase] ?? _clasesCxc2['cobro']!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(color: pal.claro(Color(0xFFE9EFF9)), borderRadius: BorderRadius.circular(9)),
            child: Icon(cl.icono, size: 16, color: pal.oscuro(azulGhm)),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text('${cl.nombre} #$id', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(Color(0xFF334155))))),
          if (cashea) ...[const PastillaCashea(), const SizedBox(width: 6)],
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(color: tono.fondo, borderRadius: BorderRadius.circular(999)),
            child: Text(etiqueta, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.oscuro(tono.letra))),
          ),
        ],
      ),
    );
  }
}

/// «15 %», con hasta dos decimales y la coma de Venezuela (`fmtPct` de la web).
String porcentajeVe(num n) {
  final t = n.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return '${t.replaceAll('.', ',')} %';
}

/// «10 %», «5 % y 10 %», o «del 5 % al 20 %» si son más de tres (`listaPct` de la web).
String listaDePorcentajes(List<num> l) {
  final v = [for (final x in l) if (x > 0) x];
  if (v.length > 3) {
    final menor = v.reduce((a, b) => a < b ? a : b);
    final mayor = v.reduce((a, b) => a > b ? a : b);
    return 'del ${porcentajeVe(menor)} al ${porcentajeVe(mayor)}';
  }
  if (v.length > 1) return '${v.sublist(0, v.length - 1).map(porcentajeVe).join(', ')} y ${porcentajeVe(v.last)}';
  return v.map(porcentajeVe).join();
}

/// Debajo del monto de un descuento: «**15 %** de la factura ($309,33)» y, en el de por producto, sus %.
class _PctDescuento extends StatelessWidget {
  const _PctDescuento(this.s);

  final Map<String, dynamic> s;

  @override
  Widget build(BuildContext context) {
    final total = aNum(s['factura_total']);
    final lineas = s['descuento_pct_lineas'] is List ? [for (final x in s['descuento_pct_lineas'] as List) aNum(x)] : <num>[];
    final porProducto = txt(s, 'descuento_tipo') == 'producto' && lineas.isNotEmpty;
    final color = pal.nocturno ? pal.tinta2 : const Color(0xFF334155);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: porcentajeVe(aNum(s['descuento_pct'])), style: const TextStyle(fontWeight: FontWeight.w800)),
          TextSpan(text: ' de la factura${total > 0 ? ' (${usd(total)})' : ''}'),
          if (porProducto) TextSpan(text: ' · por producto: ${listaDePorcentajes(lineas)}'),
        ]),
        style: TextStyle(fontSize: 13, height: 1.4, color: color, fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );
  }
}

class _LineaCobro extends StatelessWidget {
  const _LineaCobro(this.texto, {this.color = _gris, this.cursiva = false});

  static const _gris = Color(0xFF334155);

  final String texto;
  final Color color;
  final bool cursiva;

  @override
  Widget build(BuildContext context) {
    // De noche la descripción va en blanco, que se lea (27 oct 2026, el usuario: «pon esas letras blancas»); un color
    // de aviso (el ámbar de «pagó con descuento») se aclara con su tono.
    final Color c;
    if (!pal.nocturno) {
      c = cursiva ? const Color(0xFF556274) : color;
    } else {
      c = cursiva || color == _gris ? pal.tinta2 : pal.oscuro(color);
    }
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(texto, style: TextStyle(fontSize: 13, height: 1.4, color: c, fontStyle: cursiva ? FontStyle.italic : null)),
    );
  }
}

class _BotonCobro extends StatelessWidget {
  const _BotonCobro({super.key, required this.icono, required this.texto, required this.alTocar, this.fuerte = false});

  final IconData icono;
  final String texto;

  /// Null: apagado mientras se manda.
  final VoidCallback? alTocar;

  /// Lleno, en azul: lo que le toca hacer a quien mira (`cob-btn-fuerte` de la web).
  final bool fuerte;

  @override
  Widget build(BuildContext context) {
    final letra = fuerte ? Colors.white : pal.oscuro(azulGhm);
    return Opacity(
      opacity: alTocar == null ? 0.6 : 1,
      child: Material(
        color: fuerte ? (pal.nocturno ? pal.azulPrimario : azulGhm) : pal.claro(Color(0xFFF4F6FA)),
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: alTocar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icono, size: 15, color: letra),
                  const SizedBox(width: 6),
                  Text(texto, style: TextStyle(fontSize: 12.5, fontWeight: fuerte ? FontWeight.w700 : FontWeight.w600, color: letra)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// La pregunta antes de «Marcar como recibido», la misma de `ChatCobro.recibir` de la web.
const textoConfirmarRecibido = '¿Ya tienes el efectivo de este cobro en la mano? Se marca como recibido y pasa a verificación.';

// ── Ruta ──

class _Ruta extends StatelessWidget {
  const _Ruta({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  Widget build(BuildContext context) {
    final r = ficha.snapshot;
    final id = aInt(r['ruta_id']) > 0 ? aInt(r['ruta_id']) : ficha.entidadId;
    final paradas = aInt(r['paradas']);
    final clientes = (r['clientes'] is List ? r['clientes'] as List : const []).map(aTexto).where((x) => x.isNotEmpty).toList();
    final mas = paradas - clientes.length;
    final cerrada = aBool(r['cerrada']);
    return CajaFicha(
      apagada: cerrada,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Row(
              children: [
                const Text('🗺️', style: TextStyle(fontSize: 16)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('Ruta asignada',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.oscuro(cerrada ? pal.gris : azulPedido))),
                ),
                if (cerrada)
                  const Sello('Cerrada', tonoGris)
                else if (aInt(r['intervalo_dias']) > 0)
                  Sello('cada ${aInt(r['intervalo_dias'])} días', const Tono(Color(0xFFEFF6FF), azulPedido, Color(0xFFBFDBFE))),
              ],
            ),
          ),
          Text(
            txt(r, 'nombre').isEmpty ? 'Ruta #$id' : txt(r, 'nombre'),
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: pal.tinta,
              decoration: cerrada ? TextDecoration.lineThrough : null,
              decorationColor: grisClaro,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text.rich(TextSpan(
              style: TextStyle(fontSize: 13, color: pal.tinta2),
              children: [const TextSpan(text: '👤 '), TextSpan(text: txt(r, 'vendedor').isEmpty ? '—' : txt(r, 'vendedor'), style: const TextStyle(fontWeight: FontWeight.w700))],
            )),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: DatosFicha([
              if (txt(r, 'fecha').isNotEmpty) '📅 ${txt(r, 'fecha')}',
              '📍 $paradas ${paradas == 1 ? 'cliente' : 'clientes'}',
              if (txt(r, 'creada_por').isNotEmpty) '📝 ${txt(r, 'creada_por')}',
            ]),
          ),
          if (clientes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text.rich(TextSpan(
                style: TextStyle(fontSize: 12, color: pal.oscuro(Color(0xFF475569))),
                children: [TextSpan(text: clientes.join(' · ')), if (mas > 0) TextSpan(text: ' +$mas más', style: TextStyle(color: pal.gris2))],
              )),
            ),
          if (txt(r, 'notas').isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 7), child: Text('“${txt(r, 'notas')}”', style: TextStyle(fontSize: 12, color: pal.oscuro(Color(0xFF475569))))),
          if (cerrada && txt(r, 'cerrada_por').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Text('Reemplazada por «${txt(r, 'cerrada_por')}»', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.gris)),
            ),
          BotonFicha(
            texto: '🗺️ ${cerrada ? 'Ver mi ruta actual' : 'Ver mi ruta'} ↗',
            color: pal.azulPrimario,
            claro: cerrada,
            // En la pestaña Asignada de «Mis clientes»: la que está vigente, aunque esta ficha sea de una ya cerrada.
            alTocar: () => abrirMisClientes(context, c.api, conv: c.conv, pestana: 2),
          ),
        ],
      ),
    );
  }
}

// ── Catálogo ──

/// « cajas» tras el stock de un producto con presentación: en esa ubicación `qty_available` está en cajas.
String _enCajas(Map<String, dynamic> it, num stock) => txt(it, 'presentacion').isEmpty ? '' : (stock == 1 ? ' caja' : ' cajas');

/// La presentación que se enseña: `empaque` («1x6», o «1»), o en una ficha de antes, `presentacion`.
String _empaque(Map<String, dynamic> it) => txt(it, 'empaque').isNotEmpty ? txt(it, 'empaque') : txt(it, 'presentacion');

/// En la fila corta de una ficha con varios: «· 1x6», nada si va suelto.
String _empaqueCorto(Map<String, dynamic> it) {
  final e = _empaque(it);
  return e.isEmpty || e == '1' ? '' : ' · $e';
}

class _Catalogo extends StatelessWidget {
  const _Catalogo({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  static const _cian = Color(0xFF0E7490);

  List<Widget> _precios(Map<String, dynamic> it, Map<String, dynamic> s) {
    final vista = txt(s, 'vista');
    final p = <Widget>[
      if (vista != 'detal' && it['mayor'] != null)
        Text('${txt(s, 'label_mayor').isEmpty ? 'Mayor' : txt(s, 'label_mayor')}: ${usd(it['mayor'])}',
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(Color(0xFF15803D)))),
      if (vista != 'mayor' && it['detal'] != null)
        Text('${txt(s, 'label_detal').isEmpty ? 'Detal' : txt(s, 'label_detal')}: ${usd(it['detal'])}',
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(azulPedido))),
    ];
    return p.isEmpty ? [Text('Sin precio', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.gris2))] : p;
  }

  /// [formato]: '' (el catálogo en la web), 'pdf' o 'excel' (31 oct 2026, la misma ruta del PDF con otro nombre:
  /// `/catalogo-publico/excel` con el mismo enlace firmado; un .xlsx con foto, SKU y un precio por columna).
  Future<void> _compartir(BuildContext context, Map<String, dynamic> s, String formato) async {
    final q = txt(s, 'enlace');
    if (q.isEmpty) {
      avisoCorto(context, 'Esta ficha no trae enlace');
      return;
    }
    final donde = txt(s, 'ubicacion');
    final url = '$servidor/catalogo-publico${formato.isEmpty ? '' : '/$formato'}?$q';
    final excel = formato == 'excel';
    final hoy = DateTime.now();
    final fecha = '${hoy.day.toString().padLeft(2, '0')}-${hoy.month.toString().padLeft(2, '0')}-${hoy.year}';
    await mostrarCompartir(
      context,
      url: url,
      titulo: excel ? 'Excel del catálogo' : (formato == 'pdf' ? 'PDF del catálogo' : 'Catálogo público'),
      sub: donde.isEmpty ? 'Enlace público, se ve sin entrar al sistema' : donde,
      texto: '${excel ? 'Excel del catálogo' : (formato == 'pdf' ? 'PDF del catálogo' : 'Catálogo de productos')}${donde.isEmpty ? '' : ' de $donde'}',
      // Un Excel no se ve en el navegador: el enlace lo descarga.
      abrir: excel ? '⬇️ Descargar Excel' : (formato == 'pdf' ? '👁️ Ver PDF' : '🔗 Abrir catálogo'),
      // El archivo va como ARCHIVO, como en la web (24 oct 2026): al cliente le llega el catálogo, no un enlace que abrir.
      pdf: formato.isEmpty ? null : c.api,
      nombrePdf: excel ? 'Catálogo${donde.isEmpty ? '' : ' $donde'} $fecha.xlsx' : 'Catalogo${donde.isEmpty ? '' : ' $donde'}.pdf',
      excel: excel,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final items = aListaDeMapas(s['items']);
    final total = aInt(s['total']) > 0 ? aInt(s['total']) : items.length;
    String img(Map<String, dynamic> it) => urlDelSitio(txt(it, 'imagen').isEmpty ? '/img/default.png' : txt(it, 'imagen'));
    final Widget cuerpo;
    if (items.length == 1) {
      final it = items.first;
      final stock = aNum(it['stock']);
      cuerpo = Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(color: pal.superficie, height: 150, width: double.infinity, child: FotoDeRed(img(it), fit: BoxFit.contain)),
          ),
          const SizedBox(height: 8),
          Text(txt(it, 'nombre'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.3)),
          Text('${txt(it, 'sku')}${txt(it, 'marca').isEmpty ? '' : ' · ${txt(it, 'marca')}'}', style: TextStyle(fontSize: 11, color: pal.gris)),
          // Lo que se enseña es `empaque` («1x6», o «1»; 7 nov 2026); una ficha de antes solo trae `presentacion`, que sale
          // donde la ubicación cuenta por caja (ahí el stock son cajas).
          if (_empaque(it).isNotEmpty)
            Text.rich(
              TextSpan(children: [const TextSpan(text: 'Presentación: '), TextSpan(text: _empaque(it), style: const TextStyle(fontWeight: FontWeight.w700))]),
              style: TextStyle(fontSize: 11.5, color: pal.tinta2),
            ),
          Padding(padding: const EdgeInsets.only(top: 6), child: Wrap(spacing: 8, runSpacing: 4, alignment: WrapAlignment.center, children: _precios(it, s))),
          Pastilla(stock > 0 ? 'Stock: ${cantidad(stock)}${_enCajas(it, stock)}' : 'Sin stock',
              fondo: stock > 0 ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2), letra: stock > 0 ? const Color(0xFF15803D) : const Color(0xFFB91C1C)),
          if (txt(it, 'ficha').isNotEmpty)
            TextButton(
              onPressed: () => abrirEnlace(context, urlDelSitio(txt(it, 'ficha'))),
              child: Text('📑 Ver ficha técnica', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(Color(0xFFC2410C)))),
            ),
        ],
      );
    } else {
      cuerpo = Column(
        children: [
          for (final it in items.take(4))
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Container(color: pal.tarjeta, width: 40, height: 40, child: FotoDeRed(img(it), fit: BoxFit.contain)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${txt(it, 'nombre')}${_empaqueCorto(it)}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tinta)),
                        Wrap(spacing: 8, children: _precios(it, s)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          if (total > 4) Text('+${total - 4} más en el catálogo', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(_cian))),
        ],
      );
    }
    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CabeceraFicha(icono: '🏷️', titulo: total == 1 ? 'Producto del catálogo' : 'Catálogo · $total productos', color: _cian),
          if (txt(s, 'nota').isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
              decoration: BoxDecoration(
                color: pal.superficie,
                border: Border(left: BorderSide(color: Color(0xFF67E8F9), width: 3)),
                borderRadius: BorderRadius.only(topRight: Radius.circular(6), bottomRight: Radius.circular(6)),
              ),
              child: Text(txt(s, 'nota'), style: TextStyle(fontSize: 12.5, color: pal.tinta)),
            ),
          cuerpo,
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('📍 ${txt(s, 'ubicacion')} · ${txt(s, 'usuario_nombre')}${txt(s, 'fecha').isEmpty ? '' : ' · ${txt(s, 'fecha')}'}',
                style: TextStyle(fontSize: 11, color: pal.gris2)),
          ),
          BotonFicha(texto: '🔗 Abrir catálogo', color: _cian, alTocar: () => _compartir(context, s, '')),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: BotonFicha(texto: '📄 PDF', color: _cian, claro: true, alTocar: () => _compartir(context, s, 'pdf'))),
              const SizedBox(width: 6),
              Expanded(child: BotonFicha(texto: '📊 Excel', color: const Color(0xFF15803D), claro: true, alTocar: () => _compartir(context, s, 'excel'))),
            ],
          ),
        ],
      ),
    );
  }
}

/// La hoja de compartir un enlace público (el catálogo, la cotización): abrirlo, mandarlo por donde el teléfono
/// sepa (WhatsApp, Telegram, correo…) o copiarlo.
///
/// Con [pdf] (la API con que bajarlo), lo primero es mandar el PDF como ARCHIVO (24 oct 2026, Marcos: que al cliente
/// le llegue el catálogo, no un enlace), como hace la web; el enlace queda debajo. El PDF ya pesa poco: lleva
/// miniaturas de las fotos (`CatalogoUbicacionUtil`).
Future<void> mostrarCompartir(
  BuildContext context, {
  required String url,
  required String titulo,
  required String sub,
  required String texto,
  required String abrir,
  Api? pdf,
  String nombrePdf = 'documento.pdf',
  bool excel = false,
}) {
  var preparando = false;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (hoja) => StatefulBuilder(
      builder: (hoja, repintar) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(titulo, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta)),
            Text(sub, style: TextStyle(fontSize: 13, color: pal.gris)),
            const SizedBox(height: 14),
            if (pdf != null) ...[
              FilledButton.icon(
                onPressed: preparando
                    ? null
                    : () async {
                        repintar(() => preparando = true);
                        final error = await compartirPdf(pdf, url, nombrePdf, texto, excel: excel);
                        if (!hoja.mounted) return;
                        repintar(() => preparando = false);
                        if (error == null) {
                          Navigator.of(hoja).pop();
                        } else {
                          avisoCorto(hoja, error);
                        }
                      },
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: const Color(0xFF15803D)),
                icon: preparando
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                    : Icon(excel ? Icons.table_chart_rounded : Icons.picture_as_pdf_rounded),
                label: Text(preparando ? 'Preparando el ${excel ? 'Excel' : 'PDF'}…' : '📤 Compartir el ${excel ? 'Excel' : 'PDF'}'),
              ),
              const SizedBox(height: 8),
            ],
            FilledButton(
              onPressed: () {
                Navigator.of(hoja).pop();
                abrirEnlace(context, url);
              },
              style: pdf != null
                  ? FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), backgroundColor: pal.tarjeta, foregroundColor: pal.oscuro(azulGhm),
                      side: BorderSide(color: pal.borde))
                  : FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: Text(abrir),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () async {
                Navigator.of(hoja).pop();
                try {
                  await SharePlus.instance.share(ShareParams(text: '$texto\n$url', subject: texto));
                } catch (_) {
                  if (context.mounted) avisoCorto(context, 'No se pudo compartir.');
                }
              },
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: const Text('📤 Compartir enlace'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () async {
                Navigator.of(hoja).pop();
                await Clipboard.setData(ClipboardData(text: url));
                if (context.mounted) avisoCorto(context, 'Enlace copiado.');
              },
              child: const Text('🔗 Copiar enlace'),
            ),
          ],
        ),
      ),
    ),
    ),
  );
}

/// Baja el PDF (o el Excel, con [excel]) de [url] y lo manda como archivo con la hoja de compartir de Android.
/// Devuelve el motivo si no se pudo (el 422 de «más de 1500 productos» trae el suyo).
Future<String?> compartirPdf(Api api, String url, String nombre, String texto, {bool excel = false}) async {
  final tipo = excel ? 'el Excel' : 'el PDF';
  try {
    final carpeta = await getTemporaryDirectory();
    final limpio = nombre.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    final f = File('${carpeta.path}/$limpio');
    await api.descargar(url, f);
    await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: excel ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' : 'application/pdf')], text: texto, subject: texto));
    return null;
  } on ApiError catch (e) {
    return e.sinRed ? '${e.avisoCorto}: no se pudo bajar $tipo.' : e.mensaje;
  } catch (_) {
    return 'No se pudo compartir $tipo.';
  }
}

// ── Trámites: solicitud de pago, presupuesto, egreso ──

class _Tramite extends StatelessWidget {
  const _Tramite({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  /// Lo que el snapshot no trae y el texto viejo sí (`**Descripción:** …`).
  static String _delTexto(String contenido, List<String> etiquetas) {
    for (final e in etiquetas) {
      final m = RegExp('\\*\\*$e:\\*\\*\\s*([^\\n•]+)', caseSensitive: false).firstMatch(contenido);
      if (m != null) return m.group(1)!.trim();
    }
    return '';
  }

  static double _monto(String crudo) => double.tryParse(crudo.replaceAll('.', '').replaceAll(',', '.')) ?? 0;

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final contenido = c.contenido;
    final cab = cabeceraDeTramite(ficha, contenido);
    final estadoCrudo = txt(s, 'estado').isNotEmpty ? txt(s, 'estado') : (contenido.contains('Aprobado') ? 'APROBADO' : 'registrado');
    final estado = estadoCrudo.toUpperCase();
    final sello = estadoDeTramite(estado);
    var desc = txt(s, 'descripcion').isNotEmpty ? txt(s, 'descripcion') : txt(s, 'titulo');
    if (desc.isEmpty) desc = _delTexto(contenido, const ['Descripción', 'Título', 'Concepto']);
    var prov = txt(s, 'proveedor').isNotEmpty ? txt(s, 'proveedor') : txt(s, 'proveedor_nombre');
    if (prov.isEmpty) prov = _delTexto(contenido, const ['Proveedor']);
    var forma = txt(s, 'forma_pago').replaceFirst('_', ' ').toUpperCase();
    if (forma.isEmpty) forma = _delTexto(contenido, const ['Forma de Pago']).toUpperCase();
    var bs = aNum(s['total_bs']);
    var montoUsd = aNum(s['monto_usd']) > 0 ? aNum(s['monto_usd']) : aNum(s['total_usd']);
    if (bs == 0 && montoUsd == 0 && contenido.isNotEmpty) {
      final mBs = RegExp(r'Bs\s*([\d.,]+)', caseSensitive: false).firstMatch(contenido);
      if (mBs != null) bs = _monto(mBs.group(1)!);
      final mUsd = RegExp(r'\$([\d.,]+)').firstMatch(contenido);
      if (mUsd != null) montoUsd = _monto(mUsd.group(1)!);
    }
    final folio = folioDeTramite(ficha, contenido);
    final nota = txt(s, 'nota_observacion');
    final quien = txt(s, 'usuario_accion');
    final primer = txt(s, 'primer_item');
    final items = aInt(s['items_count']) > 0 ? aInt(s['items_count']) : (primer.isNotEmpty ? 1 : 0);
    final fecha = c.fecha != null
        ? fechaErp('${c.fecha!.year}-${'${c.fecha!.month}'.padLeft(2, '0')}-${'${c.fecha!.day}'.padLeft(2, '0')} ${'${c.fecha!.hour}'.padLeft(2, '0')}:${'${c.fecha!.minute}'.padLeft(2, '0')}')
        : fechaErp(txt(s, 'fecha'));
    final soporte = txt(s, 'comprobante_egreso').isNotEmpty || txt(s, 'comprobante').isNotEmpty || txt(s, 'foto').isNotEmpty;
    final esEgreso = txt(s, 'comprobante_egreso').isNotEmpty || (estado == 'APROBADO' && soporte);
    final aprobado = estado == 'APROBADO' || estado == 'EJECUTADO' || esEgreso;
    final observado = estado == 'EN_OBSERVACION' || (nota.isNotEmpty && estado != 'RECHAZADO' && estado != 'APROBADO' && estado != 'EJECUTADO');
    // La aprobación del egreso (0.9.45): la de la web pide `esEgreso` (su clave, su tipo o el texto) y el egreso que nació
    // de ella (`gasto_id`) o, en el trámite «egreso», su propio número.
    final fichaDeEgreso = ficha.clave == 'egreso' || ficha.clave == 'egreso_tarjeta' || ficha.entidadTipo == 'egreso' || contenido.contains('Egreso');
    final gastoId = aInt(s['gasto_id']) > 0 ? aInt(s['gasto_id']) : (ficha.entidadTipo == 'egreso' ? ficha.entidadId : 0);
    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CabeceraFicha(icono: cab.icono, titulo: cab.titulo, color: cab.color, sello: Sello(sello.texto, sello.tono)),
          if (folio.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(folio, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: pal.oscuro(Color(0xFF0284C7)), fontFamily: 'monospace', letterSpacing: 0.5)),
            ),
          if (fichaDeEgreso && gastoId > 0) FranjaEgreso(api: c.api, gastoId: gastoId, margen: const EdgeInsets.only(bottom: 8)),
          if (estado == 'EN_ESPERA')
            _Banner(
              fondo: const Color(0xFFF0F9FF),
              borde: const Color(0xFFBAE6FD),
              color: const Color(0xFF0369A1),
              titulo: '👍 Solicitud Aceptada (En Espera de Pago)',
              lineas: [if (quien.isNotEmpty) 'Por: $quien'],
            ),
          if (observado)
            _Banner(
              fondo: const Color(0xFFFFF7ED),
              borde: const Color(0xFFFDBA74),
              color: const Color(0xFFC2410C),
              titulo: '⚠️ Puesto en Observación',
              lineas: [nota.isEmpty ? 'Requiere corrección' : nota, if (quien.isNotEmpty) 'Por: $quien'],
            ),
          if (estado == 'RECHAZADO')
            _Banner(
              fondo: const Color(0xFFFEF2F2),
              borde: const Color(0xFFFCA5A5),
              color: const Color(0xFFB91C1C),
              titulo: '❌ Solicitud Rechazada',
              lineas: [if (nota.isNotEmpty) 'Motivo: $nota', if (quien.isNotEmpty) 'Por: $quien'],
            ),
          if (aprobado)
            _Banner(
              fondo: const Color(0xFFF0FDF4),
              borde: const Color(0xFF86EFAC),
              color: const Color(0xFF15803D),
              titulo: '✅ Pago Aprobado y Procesado',
              lineas: [
                if (txt(s, 'egreso_folio').isNotEmpty || aInt(s['gasto_id']) > 0)
                  'Egreso: ${txt(s, 'egreso_folio').isNotEmpty ? txt(s, 'egreso_folio') : '#EGR-${'${aInt(s['gasto_id'])}'.padLeft(4, '0')}'}',
                if (txt(s, 'referencia').isNotEmpty) 'Ref / Op: ${txt(s, 'referencia')}',
                if (quien.isNotEmpty) 'Procesado por: $quien',
              ],
            ),
          if (fecha.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('📅 $fecha', style: TextStyle(fontSize: 11.5, color: pal.gris, fontWeight: FontWeight.w600)),
            ),
          if (desc.isNotEmpty) ...[
            const MiniEtiqueta('Concepto / Descripción'),
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 8),
              child: Text(desc, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta, height: 1.35)),
            ),
          ],
          if (prov.isNotEmpty || forma.isNotEmpty || (primer.isEmpty && items > 0))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (prov.isNotEmpty) _Chip('🏢 $prov', pal.superficie, pal.tinta2, pal.borde),
                  if (forma.isNotEmpty) _Chip('💳 $forma', const Color(0xFFEFF6FF), azulPedido, const Color(0xFFBFDBFE)),
                  if (primer.isEmpty && items > 0) _Chip('📦 $items ítem(s)', const Color(0xFFFAF5FF), const Color(0xFF7E22CE), const Color(0xFFE9D5FF)),
                ],
              ),
            ),
          if (primer.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: PrimerProducto(icono: '🛒', nombre: primer, total: items)),
          if (bs > 0 || montoUsd > 0)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.symmetric(vertical: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.borde, width: 1.5)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const MiniEtiqueta('Monto Total'),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (bs > 0) Text(bolivares(bs), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: pal.tinta)),
                      if (montoUsd > 0 && bs > 0) _Chip('(${usd(montoUsd)} USD)', const Color(0xFFDCFCE7), const Color(0xFF15803D), const Color(0xFF86EFAC)),
                      if (montoUsd > 0 && bs == 0) Text('${usd(montoUsd)} USD', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: pal.oscuro(Color(0xFF15803D)))),
                    ],
                  ),
                ],
              ),
            ),
          if (soporte)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 4, bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
              child: Text('${esEgreso ? '🧾 Comprobante de Pago' : '📷 Soporte adjunto'} · se ve en la ficha completa',
                  style: TextStyle(fontSize: 11, color: pal.oscuro(Color(0xFF475569)), fontWeight: FontWeight.w700)),
            ),
          BotonFicha(
            texto: '📄 Ver Ficha Completa ↗',
            color: const Color(0xFF0284C7),
            alTocar: () => abrirFichaTramite(
              context,
              c.api,
              mensajeId: c.mensajeId,
              entidadTipo: ficha.entidadTipo.isEmpty ? ficha.clave : ficha.entidadTipo,
              entidadId: ficha.entidadId,
              alCambiar: c.alCambiar,
            ),
          ),
          if (fichaDeEgreso && gastoId > 0) _Comentar(ficha: ficha, c: c),
        ],
      ),
    );
  }
}

/// Un movimiento del flujo de caja, IGUAL que la web (`renderizarTarjetaMovimientoCaja` y su CSS `.ccj-*`/`.mvc-*`,
/// 23-24 oct 2026; el usuario mandó la captura de un egreso): la cabecera de su color («💸 EGRESO REGISTRADO»), los
/// soportes en grande, qué fue, «Egreso · fecha · #id · origen», el monto (verde si entra, ámbar si sale), lo que
/// cambió, el detalle en filas (la etiqueta a la izquierda y el valor a la derecha, en negrita), la observación y quién
/// y cuándo con «Abrir Flujo de Caja ↗».
class _Movimiento extends StatelessWidget {
  const _Movimiento({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  static const _letra = Color(0xFF1E293B);
  static const _gris = Color(0xFF64748B);
  static const _oscuro = Color(0xFF0F172A);
  static const _raya = Color(0xFFEEF2F7);

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final id = aInt(s['id']) > 0 ? aInt(s['id']) : ficha.entidadId;
    final entra = aBool(s['entra']);
    final eliminado = aBool(s['eliminado']);
    // Las fichas viejas solo traen `soporte`.
    final lista = [for (final x in (s['soportes'] is List ? s['soportes'] as List : const [])) aTexto(x)].where((u) => u.isNotEmpty).toList();
    final urls = lista.isNotEmpty ? lista : [if (txt(s, 'soporte').isNotEmpty) txt(s, 'soporte')];
    final soportes = [
      for (final u in urls)
        Soporte(
          imagen: esPdf(u) ? null : NetworkImage(urlDelSitio(u)),
          pdf: esPdf(u),
          alAbrirAparte: () => abrirEnlace(context, urlDelSitio(u)),
        ),
    ];
    final cambios = aListaDeMapas(s['cambios']);
    final detalle = <(String, String)>[
      ('Categoría', txt(s, 'categoria')),
      ('Cuenta', txt(s, 'cuenta')),
      ('Forma de pago', txt(s, 'forma_pago')),
      ('Referencia', txt(s, 'referencia')),
      ('Beneficiario', txt(s, 'beneficiario')),
      ('Tasa', txt(s, 'tasa')),
      ('Registró', txt(s, 'registro')),
    ].where((d) => d.$2.isNotEmpty).toList();
    final sub = [txt(s, 'tipo'), txt(s, 'fecha'), if (id > 0) '#$id', txt(s, 'origen')].where((x) => x.isNotEmpty).join(' · ');

    // `.ccj-fila`: una raya fina arriba, la etiqueta que se estira y el valor en negrita a la derecha.
    Widget fila(String et, Widget valor) => Container(
          padding: const EdgeInsets.symmetric(vertical: 3.5),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.claro(_raya)))),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(et, style: TextStyle(fontSize: 12.5, color: pal.oscuro(_letra)))),
              const SizedBox(width: 8),
              Flexible(child: Align(alignment: Alignment.centerRight, child: valor)),
            ],
          ),
        );
    final estiloValor = TextStyle(fontSize: 12.5, color: pal.oscuro(_letra), fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]);
    // `.ccj-sec`.
    Widget seccion(String t) => Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 3),
          child: Text(t.toUpperCase(), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: pal.oscuro(_gris), letterSpacing: 0.3)),
        );

    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.claro(Color(0xFFE2E8F0)), width: 1.5),
        boxShadow: const [BoxShadow(color: Color(0x0D000000), blurRadius: 10, offset: Offset(0, 3))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // `.ccj-cab`.
          Container(
            color: aColor(s['color_cab']) ?? const Color(0xFF334155),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Text(
              '${txt(s, 'emoji').isEmpty ? '🧾' : txt(s, 'emoji')} ${(txt(s, 'titulo').isEmpty ? 'Movimiento de caja' : txt(s, 'titulo')).toUpperCase()}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.3),
            ),
          ),
          // `.ccj-cuerpo` (un borrado se ve algo apagado).
          Opacity(
            opacity: eliminado ? 0.85 : 1,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(13, 10, 13, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GaleriaSoportes(soportes: soportes),
                  Text(
                    txt(s, 'descripcion').isEmpty ? 'Movimiento #$id' : txt(s, 'descripcion'),
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.oscuro(_oscuro), height: 1.3),
                  ),
                  if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 1), child: Text(sub, style: TextStyle(fontSize: 12, color: pal.oscuro(_gris)))),
                  // `.mvc-monto`: verde si entra, ámbar si sale.
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${entra ? '+' : '−'} ${txt(s, 'monto')}',
                      style: TextStyle(
                        fontSize: 19.5,
                        fontWeight: FontWeight.w900,
                        height: 1.15,
                        color: entra ? pal.oscuro(Color(0xFF15803D)) : pal.oscuro(Color(0xFFB45309)),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  // La aprobación de HOY (0.9.45, `chat-egresos.js`): solo de lo que sale de la caja y sigue en el flujo.
                  if (!eliminado && id > 0 && (txt(s, 'tipo') == 'Egreso' || txt(s, 'tipo') == 'Reembolso'))
                    FranjaEgreso(api: c.api, gastoId: id),
                  if (eliminado)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                      decoration: BoxDecoration(color: pal.claro(Color(0xFFFEE2E2)), borderRadius: BorderRadius.circular(999)),
                      child: Text('Eliminado', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(Color(0xFF991B1B)))),
                    ),
                  if (cambios.isNotEmpty) ...[
                    seccion('Lo que cambió'),
                    for (final x in cambios)
                      fila(
                        txt(x, 'que'),
                        Text.rich(
                          TextSpan(children: [
                            TextSpan(
                              text: txt(x, 'antes').isEmpty ? '—' : txt(x, 'antes'),
                              style: const TextStyle(decoration: TextDecoration.lineThrough, color: Color(0xFF94A3B8), fontWeight: FontWeight.w600),
                            ),
                            TextSpan(text: ' → ${txt(x, 'despues').isEmpty ? '—' : txt(x, 'despues')}'),
                          ]),
                          textAlign: TextAlign.right,
                          style: estiloValor,
                        ),
                      ),
                  ],
                  if (detalle.isNotEmpty) ...[
                    seccion('Detalle'),
                    for (final d in detalle) fila(d.$1, Text(d.$2, textAlign: TextAlign.right, style: estiloValor)),
                  ],
                  if (txt(s, 'observacion').isNotEmpty)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: pal.claro(Color(0xFFF8FAFC)),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: pal.claro(Color(0xFFE2E8F0))),
                      ),
                      child: Text('📝 ${txt(s, 'observacion')}', style: TextStyle(fontSize: 12.5, color: pal.oscuro(_letra))),
                    ),
                  // `.ccj-pie`: quién (en negrita), cuándo y el enlace al Flujo de Caja.
                  if (txt(s, 'quien').isNotEmpty || txt(s, 'cuando').isNotEmpty || txt(s, 'link').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 9),
                      child: Text.rich(
                        TextSpan(children: [
                          if (txt(s, 'quien').isNotEmpty) ...[
                            TextSpan(text: txt(s, 'quien'), style: TextStyle(fontWeight: FontWeight.w700, color: pal.oscuro(_oscuro))),
                            const TextSpan(text: ' · '),
                          ],
                          TextSpan(text: txt(s, 'cuando')),
                          if (txt(s, 'link').isNotEmpty) ...[
                            const TextSpan(text: ' · '),
                            WidgetSpan(
                              alignment: PlaceholderAlignment.baseline,
                              baseline: TextBaseline.alphabetic,
                              child: GestureDetector(
                                onTap: () => abrirEnlace(context, urlDelSitio(txt(s, 'link'))),
                                child: const Text('Abrir Flujo de Caja ↗', style: TextStyle(fontSize: 12, color: Color(0xFF2563EB), fontWeight: FontWeight.w600)),
                              ),
                            ),
                          ],
                        ]),
                        style: TextStyle(fontSize: 12, color: pal.oscuro(_gris), height: 1.4),
                      ),
                    ),
                  _Comentar(ficha: ficha, c: c),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.fondo, required this.borde, required this.color, required this.titulo, required this.lineas});

  final Color fondo;
  final Color borde;
  final Color color;
  final String titulo;
  final List<String> lineas;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.claro(borde), width: 1.5)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo.toUpperCase(), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: pal.oscuro(color))),
          for (final l in lineas)
            Padding(padding: const EdgeInsets.only(top: 2), child: Text(l, style: TextStyle(fontSize: 11.5, color: pal.oscuro(color), fontWeight: FontWeight.w600, height: 1.35))),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.texto, this.fondo, this.letra, this.borde);

  final String texto;
  final Color fondo;
  final Color letra;
  final Color borde;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(6), border: Border.all(color: pal.claro(borde))),
      child: Text(texto, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.oscuro(letra))),
    );
  }
}
