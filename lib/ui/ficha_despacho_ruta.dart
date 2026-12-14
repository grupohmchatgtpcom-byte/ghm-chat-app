import 'package:flutter/material.dart';

import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/ficha_pedido.dart';
import '../pantallas/visor_imagenes.dart';
import 'abrir_archivo.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha, urlFotoRrhh;

enum _ModoDespacho { entregado, ruta, pausa, devuelto }

/// Ficha operativa del grupo «Ruta de despacho» (`entidad_tipo == 'despacho_ruta'`), réplica nativa de
/// `public/chat-despacho-ruta.js`: cabecera con gradiente según estado, franja de entrega confirmada con evidencias,
/// bloque protagonista de destino con acceso en 1 toque a Maps y llamada, motivo del reporte, galería en alta
/// resolución (foto hero + grilla de 2 columnas), chofer con verificación facial de quién cargó, productos colapsables
/// y acceso directo a la ficha completa del pedido o traslado.
class TarjetaDespachoRuta extends StatefulWidget {
  const TarjetaDespachoRuta({super.key, required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  State<TarjetaDespachoRuta> createState() => _TarjetaDespachoRutaState();
}

class _TarjetaDespachoRutaState extends State<TarjetaDespachoRuta> {
  static const int _maxLineas = 4;
  bool _expandido = false;

  @override
  Widget build(BuildContext context) {
    final f = widget.ficha;
    final c = widget.c;
    final s = f.snapshot;

    final esDevuelto = txt(s, 'evento') == 'devuelto';
    final subtipo = txt(s, 'subtipo');
    final proximaSalida = aBool(s['proxima_salida']);
    final esTraslado = aBool(s['es_traslado']);
    final esEntregado = aBool(s['entregado']);
    final entregadoEn = txt(s, 'entregado_en');
    final entregadoPosterior = aBool(s['entregado_posterior']);
    final esPausa = esDevuelto && (subtipo == 'lugar_cerrado' || subtipo == 'no_contesta');

    final modo = esEntregado
        ? _ModoDespacho.entregado
        : (!esDevuelto ? _ModoDespacho.ruta : (esPausa ? _ModoDespacho.pausa : _ModoDespacho.devuelto));

    final pedidoId = aInt(s['pedido_id']) > 0 ? aInt(s['pedido_id']) : f.entidadId;
    final rutaId = aInt(s['ruta_id']);
    final ordenParada = aInt(s['orden_parada']);
    final totalParadas = aInt(s['total_paradas']);

    final folioNumero = txt(s, 'folio_numero');
    final folioRespaldo = txt(s, 'folio');
    final folioBase = folioNumero.isNotEmpty
        ? folioNumero
        : (folioRespaldo.isNotEmpty ? folioRespaldo : (pedidoId > 0 ? '#$pedidoId' : ''));
    final prefijo = esTraslado ? 'Traslado ' : 'Pedido ';
    final tituloFolio = folioBase.toLowerCase().startsWith(prefijo.trim().toLowerCase())
        ? folioBase
        : '$prefijo$folioBase';
    final factura = !esTraslado ? txt(s, 'factura') : '';

    final origenNombre = txt(s, 'origen_nombre');
    final vendedorNombre = txt(s, 'vendedor_nombre');
    final dest = aMapa(s['destino']);
    final chofer = aMapa(s['chofer']);
    final qcRaw = aMapa(s['quien_cargo']);
    final tieneQuienCargo = txt(qcRaw, 'nombre').isNotEmpty;

    final fotos = aListaDeMapas(s['fotos']).where((x) => txt(x, 'url').isNotEmpty).toList();
    final fotosEntrega = aListaDeMapas(s['fotos_entrega']).where((x) => txt(x, 'url').isNotEmpty).toList();
    final lineas = aListaDeMapas(s['lineas']);

    final kicker = _kickerDe(
      esEntregado: esEntregado,
      esDevuelto: esDevuelto,
      entregadoPosterior: entregadoPosterior,
      esTraslado: esTraslado,
      proximaSalida: proximaSalida,
      subtipo: subtipo,
    );

    final paradaBadge = esEntregado
        ? '✓ Entregado'
        : ((!esDevuelto && ordenParada > 0)
            ? 'Parada #$ordenParada${totalParadas > 1 ? '/$totalParadas' : ''}'
            : (rutaId > 0 ? 'Ruta #$rutaId' : ''));

    final colorBordeTarjeta = switch (modo) {
      _ModoDespacho.entregado => pal.claro(const Color(0xFF86EFAC)),
      _ModoDespacho.ruta => pal.claro(const Color(0xFFBFDBFE)),
      _ModoDespacho.pausa => pal.claro(const Color(0xFFFDE68A)),
      _ModoDespacho.devuelto => pal.claro(const Color(0xFFFECACA)),
    };

    final gradienteCabecera = switch (modo) {
      _ModoDespacho.entregado => const [Color(0xFF065F46), Color(0xFF15803D)],
      _ModoDespacho.ruta => const [Color(0xFF0F172A), Color(0xFF1E3A8A)],
      _ModoDespacho.pausa => const [Color(0xFF78350F), Color(0xFFB45309)],
      _ModoDespacho.devuelto => const [Color(0xFF7F1D1D), Color(0xFFB91C1C)],
    };

    final vehLabel = [txt(chofer, 'vehiculo'), txt(chofer, 'placa')].where((x) => x.isNotEmpty).join(' · ');
    final telOriginal = txt(dest, 'telefono');
    final telLimpio = telOriginal.replaceAll(RegExp(r'[^\d+]'), '');
    final mapaUrl = txt(dest, 'mapa');

    final etiquetaFotos = txt(s, 'fotos_etiqueta').isNotEmpty
        ? txt(s, 'fotos_etiqueta')
        : (esDevuelto ? 'Soporte fotográfico' : 'Mercancía cargada por el chofer');

    final motivoTexto = txt(s, 'motivo').isNotEmpty
        ? txt(s, 'motivo')
        : (txt(s, 'estado_badge').isNotEmpty ? txt(s, 'estado_badge') : 'Devuelto por el chofer');
    final estadoOperativo = txt(s, 'estado_operativo');

    return Container(
      key: ValueKey('ficha_despacho_ruta_${c.mensajeId > 0 ? c.mensajeId : pedidoId}'),
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorBordeTarjeta, width: 1.5),
        boxShadow: const [BoxShadow(color: Color(0x140F172A), blurRadius: 12, offset: Offset(0, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Cabecera con gradiente según estado
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: gradienteCabecera,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        kicker,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: Color(0xE6FFFFFF),
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 7,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            tituloFolio,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                              color: Colors.white,
                              height: 1.2,
                            ),
                          ),
                          if (factura.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0x2EFFFFFF),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: const Color(0x40FFFFFF)),
                              ),
                              child: Text(
                                'Fac. $factura',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (paradaBadge.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0x29FFFFFF),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: const Color(0x3DFFFFFF)),
                    ),
                    child: Text(
                      paradaBadge,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // 2. Franja verde de confirmación cuando entregado == true
          if (esEntregado)
            Container(
              key: const ValueKey('drt_entregado_bar'),
              margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: pal.claro(const Color(0xFFDCFCE7)),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: pal.claro(const Color(0xFF86EFAC)), width: 1.5),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '✅ ${(esDevuelto || entregadoPosterior) ? (esTraslado ? 'Ya fue entregada en salida posterior' : 'Ya fue entregado en salida posterior') : (esTraslado ? 'Entregado en tienda destino' : 'Pedido entregado al cliente')}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: pal.oscuro(const Color(0xFF14532D)),
                          height: 1.25,
                        ),
                      ),
                      if (entregadoEn.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Fecha de entrega: $entregadoEn',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: pal.oscuro(const Color(0xFF166534)),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (fotosEntrega.isNotEmpty)
                    Material(
                      color: const Color(0xFF16A34A),
                      borderRadius: BorderRadius.circular(8),
                      child: InkWell(
                        key: const ValueKey('drt_btn_evidencia_entrega'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _abrirGaleria(
                          context,
                          fotosEntrega,
                          0,
                          folio: folioBase,
                          prefijoRespaldo: 'Evidencia de entrega',
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          child: Text(
                            '📸 Evidencia (${fotosEntrega.length})',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),

          // 3. Bloque protagonista de destino
          _BloqueDestino(
            modo: modo,
            esEntregado: esEntregado,
            esDevuelto: esDevuelto,
            nombre: txt(dest, 'nombre').isEmpty ? 'Destino' : txt(dest, 'nombre'),
            tipo: txt(dest, 'tipo'),
            direccion: txt(dest, 'direccion'),
            mapaUrl: mapaUrl,
            telefonoMostrar: telOriginal,
            telefonoLimpio: telLimpio,
            origenNombre: origenNombre,
          ),

          // 4. Motivo del reporte (cuando evento == 'devuelto')
          if (esDevuelto)
            _BloqueMotivo(
              modo: modo,
              esEntregado: esEntregado,
              motivo: motivoTexto,
              estadoOperativo: estadoOperativo,
            ),

          // 5. Galería de fotos EN GRANDE (alta resolución)
          if (fotos.isNotEmpty) ...[
            _EncabezadoSeccion(
              izquierda: '📸 $etiquetaFotos',
              derecha: '${fotos.length} ${fotos.length == 1 ? 'foto' : 'fotos'}',
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: _GaleriaAltaResolucion(
                fotos: fotos,
                alTocar: (idx) => _abrirGaleria(
                  context,
                  fotos,
                  idx,
                  folio: folioBase,
                  prefijoRespaldo: 'Foto',
                ),
              ),
            ),
          ],

          // 6. Franja de chofer + verificación facial
          Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(
              color: pal.superficie,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: pal.borde),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    RichText(
                      text: TextSpan(
                        style: TextStyle(fontSize: 12.5, color: pal.tinta, height: 1.3),
                        children: [
                          const TextSpan(text: '🚚 '),
                          TextSpan(
                            text: txt(chofer, 'nombre').isEmpty ? 'Chofer' : txt(chofer, 'nombre'),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                    ),
                    if (vehLabel.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: pal.claro(const Color(0xFFE2E8F0)),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          vehLabel,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: pal.oscuro(const Color(0xFF1E293B)),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                  ],
                ),
                if (tieneQuienCargo) ...[
                  const SizedBox(height: 7),
                  Container(
                    padding: const EdgeInsets.only(top: 7),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: pal.borde)),
                    ),
                    child: _FilaQuienCargo(
                      c: c,
                      nombre: txt(qcRaw, 'nombre'),
                      cargo: txt(qcRaw, 'cargo'),
                      foto: txt(qcRaw, 'foto'),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // 7. Lista de productos cargados
          if (lineas.isNotEmpty) ...[
            _EncabezadoSeccion(
              izquierda: '📦 Productos ${esDevuelto ? 'del despacho' : 'cargados'} (${lineas.length})',
              derecha: vendedorNombre.isNotEmpty ? 'Vend.: $vendedorNombre' : '',
            ),
            Container(
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: pal.tarjeta,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: pal.borde),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < (_expandido ? lineas.length : (lineas.length > _maxLineas ? _maxLineas : lineas.length)); i++)
                    _FilaProductoDespacho(
                      linea: lineas[i],
                      mostrarBordeInferior: i < (_expandido ? lineas.length : (lineas.length > _maxLineas ? _maxLineas : lineas.length)) - 1,
                    ),
                  if (lineas.length > _maxLineas)
                    InkWell(
                      key: const ValueKey('drt_btn_mas_productos'),
                      onTap: () => setState(() => _expandido = !_expandido),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: pal.superficie,
                          border: Border(top: BorderSide(color: pal.borde)),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          _expandido
                              ? '▲ Mostrar menos productos'
                              : '▼ Ver ${lineas.length - _maxLineas} más',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: pal.oscuro(const Color(0xFF1D4ED8)),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],

          // 8. Botón inferior «Ver ficha del pedido ↗»
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Material(
              color: pal.claro(const Color(0xFFEFF6FF)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: pal.oscuro(const Color(0xFF1D4ED8)), width: 1.5),
              ),
              child: InkWell(
                key: const ValueKey('drt_btn_ver_ficha'),
                borderRadius: BorderRadius.circular(10),
                onTap: () => abrirFichaPedido(
                  context,
                  c.api,
                  mensajeId: c.mensajeId,
                  pedidoId: pedidoId,
                  conv: c.conv,
                  alCambiar: c.alCambiar,
                  snapshotInicial: _respaldoParaFichaPedido(
                    s,
                    pedidoId: pedidoId,
                    folio: folioBase,
                    esTraslado: esTraslado,
                    esEntregado: esEntregado,
                    dest: dest,
                    chofer: chofer,
                    lineas: lineas,
                  ),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 40),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Center(
                      child: Text(
                        esTraslado ? '📦 Ver ficha del pedido / traslado ↗' : '📦 Ver ficha del pedido ↗',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: pal.oscuro(const Color(0xFF1E40AF)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _kickerDe({
    required bool esEntregado,
    required bool esDevuelto,
    required bool entregadoPosterior,
    required bool esTraslado,
    required bool proximaSalida,
    required String subtipo,
  }) {
    if (esEntregado) {
      if (esDevuelto || entregadoPosterior) {
        return esTraslado
            ? '✅ TRANSFERENCIA ENTREGADA · (REPORTE PREVIO)'
            : '✅ PEDIDO ENTREGADO · (REPORTE PREVIO)';
      }
      return esTraslado ? '✅ TRANSFERENCIA ENTREGADA' : '✅ PEDIDO ENTREGADO';
    }
    if (!esDevuelto) {
      if (esTraslado) {
        return proximaSalida ? '🔁 TRASLADO EN RUTA · PRÓX. SALIDA' : '🔁 TRANSFERENCIA SALIÓ EN RUTA';
      }
      if (proximaSalida) {
        return '🔄 PEDIDO EN RUTA · PRÓXIMA SALIDA';
      }
      return '🚚 SALIÓ EN RUTA';
    }
    return switch (subtipo) {
      'lugar_cerrado' => '🔒 NO ENTREGADO · LUGAR CERRADO',
      'no_contesta' => '📵 NO ENTREGADO · CLIENTE NO CONTESTA',
      'devolucion_factura' => '↩️ MERCANCÍA DEVUELTA A ALMACÉN',
      _ => '↩️ DEVUELTO POR CHOFER · NO ENTREGADO',
    };
  }

  void _abrirGaleria(
    BuildContext context,
    List<Map<String, dynamic>> lista,
    int inicial, {
    required String folio,
    required String prefijoRespaldo,
  }) {
    final imagenes = <ImageProvider>[];
    final titulos = <String>[];
    for (var i = 0; i < lista.length; i++) {
      final f = lista[i];
      // Siempre URL completa en alta resolución, nunca la miniatura de 320 px.
      final url = urlDelSitio(txt(f, 'url'));
      if (url.isEmpty) continue;
      imagenes.add(NetworkImage(url));
      final et = txt(f, 'etiqueta').isNotEmpty ? txt(f, 'etiqueta') : '$prefijoRespaldo #${i + 1}';
      titulos.add(folio.isNotEmpty ? '$et · $folio' : et);
    }
    if (imagenes.isEmpty) return;
    verImagenes(context, imagenes, inicial: inicial, titulos: titulos);
  }

  static Map<String, dynamic> _respaldoParaFichaPedido(
    Map<String, dynamic> s, {
    required int pedidoId,
    required String folio,
    required bool esTraslado,
    required bool esEntregado,
    required Map<String, dynamic> dest,
    required Map<String, dynamic> chofer,
    required List<Map<String, dynamic>> lineas,
  }) {
    return {
      'pedido_id': pedidoId,
      'es_traslado': esTraslado,
      'folio': folio,
      'cliente': txt(dest, 'nombre'),
      'ubicacion': txt(s, 'origen_nombre'),
      'vendedor': txt(s, 'vendedor_nombre'),
      'chofer': txt(chofer, 'nombre'),
      'direccion': txt(dest, 'direccion'),
      'factura': txt(s, 'factura'),
      'fecha': txt(s, 'fecha_hora').isNotEmpty ? txt(s, 'fecha_hora') : txt(s, 'fecha'),
      'estado': esEntregado ? 'despachado' : 'ruta',
      'paso_v2': esEntregado ? 8 : 7,
      'items_count': lineas.length,
      'lineas': lineas,
    };
  }
}

class _BloqueDestino extends StatelessWidget {
  const _BloqueDestino({
    required this.modo,
    required this.esEntregado,
    required this.esDevuelto,
    required this.nombre,
    required this.tipo,
    required this.direccion,
    required this.mapaUrl,
    required this.telefonoMostrar,
    required this.telefonoLimpio,
    required this.origenNombre,
  });

  final _ModoDespacho modo;
  final bool esEntregado;
  final bool esDevuelto;
  final String nombre;
  final String tipo;
  final String direccion;
  final String mapaUrl;
  final String telefonoMostrar;
  final String telefonoLimpio;
  final String origenNombre;

  @override
  Widget build(BuildContext context) {
    final (fondo, borde, colorEtiqueta) = switch (modo) {
      _ModoDespacho.ruta => (
          pal.claro(const Color(0xFFEFF6FF)),
          pal.claro(const Color(0xFF93C5FD)),
          pal.oscuro(const Color(0xFF1D4ED8)),
        ),
      _ModoDespacho.entregado => (
          pal.claro(const Color(0xFFECFDF5)),
          pal.claro(const Color(0xFF6EE7B7)),
          pal.oscuro(const Color(0xFF047857)),
        ),
      _ModoDespacho.pausa => (
          pal.claro(const Color(0xFFFFFBEB)),
          pal.claro(const Color(0xFFFCD34D)),
          pal.oscuro(const Color(0xFFB45309)),
        ),
      _ModoDespacho.devuelto => (
          pal.claro(const Color(0xFFFEF2F2)),
          pal.claro(const Color(0xFFFCA5A5)),
          pal.oscuro(const Color(0xFFB91C1C)),
        ),
    };

    final etiqueta = esEntregado
        ? '📍 ENTREGADO EN'
        : (esDevuelto ? '📍 DESTINO DEL DESPACHO' : '📍 A DÓNDE LO LLEVA');
    final hayAcciones = mapaUrl.isNotEmpty || telefonoLimpio.isNotEmpty || origenNombre.isNotEmpty;

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: borde, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  etiqueta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: colorEtiqueta,
                  ),
                ),
              ),
              if (tipo.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  tipo.toUpperCase(),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    color: colorEtiqueta,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Text(
            nombre,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: pal.tinta,
              height: 1.25,
            ),
          ),
          if (direccion.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              direccion,
              style: TextStyle(
                fontSize: 12.5,
                color: pal.oscuro(const Color(0xFF334155)),
                height: 1.35,
              ),
            ),
          ],
          if (hayAcciones) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (mapaUrl.isNotEmpty)
                  Material(
                    color: const Color(0xFF1D4ED8),
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      key: const ValueKey('drt_btn_maps'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => abrirEnlace(context, mapaUrl),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                        child: Text(
                          '🗺️ Ver ubicación en Maps',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (telefonoLimpio.isNotEmpty)
                  Material(
                    color: pal.tarjeta.withValues(alpha: 0.9),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                      side: BorderSide(color: pal.claro(const Color(0xFFCBD5E1))),
                    ),
                    child: InkWell(
                      key: const ValueKey('drt_btn_llamar'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => abrirEnlace(context, 'tel:$telefonoLimpio'),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                        child: Text(
                          '📞 $telefonoMostrar',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: pal.oscuro(const Color(0xFF334155)),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (origenNombre.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: pal.tarjeta.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: pal.claro(const Color(0xFFCBD5E1))),
                    ),
                    child: Text(
                      '🏭 Sale de: $origenNombre',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: pal.oscuro(const Color(0xFF334155)),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _BloqueMotivo extends StatelessWidget {
  const _BloqueMotivo({
    required this.modo,
    required this.esEntregado,
    required this.motivo,
    required this.estadoOperativo,
  });

  final _ModoDespacho modo;
  final bool esEntregado;
  final String motivo;
  final String estadoOperativo;

  @override
  Widget build(BuildContext context) {
    final (fondo, borde, tinta) = esEntregado
        ? (
            pal.claro(const Color(0xFFF8FAFC)),
            pal.claro(const Color(0xFFCBD5E1)),
            pal.oscuro(const Color(0xFF475569)),
          )
        : (modo == _ModoDespacho.pausa
            ? (
                pal.claro(const Color(0xFFFFFBEB)),
                pal.claro(const Color(0xFFFDE68A)),
                pal.oscuro(const Color(0xFF78350F)),
              )
            : (
                pal.claro(const Color(0xFFFFF1F2)),
                pal.claro(const Color(0xFFFECDD3)),
                pal.oscuro(const Color(0xFF881337)),
              ));

    return Container(
      key: const ValueKey('drt_motivo_box'),
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            esEntregado ? '📋 REPORTE PREVIO (RESUELTO Y ENTREGADO)' : '⚠️ MOTIVO DEL REPORTE',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
              color: tinta,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            motivo,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: tinta,
              height: 1.35,
            ),
          ),
          if (!esEntregado && estadoOperativo.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '📌 $estadoOperativo',
              style: TextStyle(
                fontSize: 11.5,
                color: tinta.withValues(alpha: 0.9),
                height: 1.3,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EncabezadoSeccion extends StatelessWidget {
  const _EncabezadoSeccion({required this.izquierda, required this.derecha});

  final String izquierda;
  final String derecha;

  @override
  Widget build(BuildContext context) {
    final estilo = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.5,
      color: pal.oscuro(const Color(0xFF475569)),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(13, 0, 13, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              izquierda.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: estilo,
            ),
          ),
          if (derecha.isNotEmpty) ...[
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                derecha.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: estilo,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GaleriaAltaResolucion extends StatelessWidget {
  const _GaleriaAltaResolucion({required this.fotos, required this.alTocar});

  final List<Map<String, dynamic>> fotos;
  final void Function(int indice) alTocar;

  @override
  Widget build(BuildContext context) {
    final tieneHero = fotos.length == 1 || fotos.length.isOdd;
    final inicioGrilla = tieneHero ? 1 : 0;
    final filas = <Widget>[];

    if (tieneHero) {
      filas.add(
        _CeldaFotoGrande(
          key: const ValueKey('drt_foto_0'),
          foto: fotos[0],
          indice: 0,
          alto: 222,
          mostrarAmpliar: true,
          alTocar: () => alTocar(0),
        ),
      );
    }

    for (var i = inicioGrilla; i < fotos.length; i += 2) {
      if (filas.isNotEmpty) filas.add(const SizedBox(height: 7));
      final tieneSegunda = i + 1 < fotos.length;
      filas.add(
        Row(
          children: [
            Expanded(
              child: _CeldaFotoGrande(
                key: ValueKey('drt_foto_$i'),
                foto: fotos[i],
                indice: i,
                alto: 164,
                mostrarAmpliar: false,
                alTocar: () => alTocar(i),
              ),
            ),
            if (tieneSegunda) ...[
              const SizedBox(width: 7),
              Expanded(
                child: _CeldaFotoGrande(
                  key: ValueKey('drt_foto_${i + 1}'),
                  foto: fotos[i + 1],
                  indice: i + 1,
                  alto: 164,
                  mostrarAmpliar: false,
                  alTocar: () => alTocar(i + 1),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: filas,
    );
  }
}

class _CeldaFotoGrande extends StatelessWidget {
  const _CeldaFotoGrande({
    super.key,
    required this.foto,
    required this.indice,
    required this.alto,
    required this.mostrarAmpliar,
    required this.alTocar,
  });

  final Map<String, dynamic> foto;
  final int indice;
  final double alto;
  final bool mostrarAmpliar;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    // Usar siempre `url` completo resuelto contra el servidor para máxima nitidez (no la miniatura de 320 px).
    final urlCompleta = urlDelSitio(txt(foto, 'url'));
    final etiqueta = txt(foto, 'etiqueta').isNotEmpty ? txt(foto, 'etiqueta') : 'Foto #${indice + 1}';

    return GestureDetector(
      onTap: alTocar,
      child: Container(
        height: alto,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: pal.claro(const Color(0xFFCBD5E1))),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            FotoDeRed(
              urlCompleta,
              alto: alto,
              ancho: double.infinity,
              fit: BoxFit.cover,
            ),
            Positioned(
              left: 8,
              right: 8,
              bottom: 8,
              child: Row(
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xC70F172A),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '📸 $etiqueta',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  if (mostrarAmpliar) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xC70F172A),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Text(
                        '🔍 Ampliar',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilaQuienCargo extends StatelessWidget {
  const _FilaQuienCargo({
    required this.c,
    required this.nombre,
    required this.cargo,
    required this.foto,
  });

  final ContextoFicha c;
  final String nombre;
  final String cargo;
  final String foto;

  @override
  Widget build(BuildContext context) {
    final urlFoto = foto.isEmpty ? '' : urlFotoRrhh(foto);
    final iniciales = Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      color: pal.claro(const Color(0xFFDCFCE7)),
      child: Text(
        inicialesDe(nombre),
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: pal.oscuro(const Color(0xFF15803D)),
        ),
      ),
    );

    final avatar = Container(
      width: 32,
      height: 32,
      padding: const EdgeInsets.all(1.5),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: Color(0xFF16A34A),
      ),
      child: ClipOval(
        child: urlFoto.isEmpty
            ? iniciales
            : FotoDeRed(
                urlFoto,
                alto: 29,
                ancho: 29,
                cabeceras: c.api.cabeceras,
                respaldo: iniciales,
              ),
      ),
    );

    return Row(
      children: [
        if (urlFoto.isNotEmpty)
          GestureDetector(
            onTap: () => verImagenes(
              context,
              [NetworkImage(urlFoto, headers: c.api.cabeceras)],
              titulo: 'Cargó: $nombre',
            ),
            child: avatar,
          )
        else
          avatar,
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Cargó: $nombre',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: pal.tinta,
                  height: 1.2,
                ),
              ),
              if (cargo.isNotEmpty)
                Text(
                  cargo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: pal.gris,
                    height: 1.2,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: pal.claro(const Color(0xFFDCFCE7)),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: pal.claro(const Color(0xFF86EFAC))),
          ),
          child: Text(
            '✓ Rostro',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: pal.oscuro(const Color(0xFF15803D)),
            ),
          ),
        ),
      ],
    );
  }
}

class _FilaProductoDespacho extends StatelessWidget {
  const _FilaProductoDespacho({
    required this.linea,
    required this.mostrarBordeInferior,
  });

  final Map<String, dynamic> linea;
  final bool mostrarBordeInferior;

  @override
  Widget build(BuildContext context) {
    final nombre = txt(linea, 'producto').isEmpty ? 'Producto' : txt(linea, 'producto');
    final marca = txt(linea, 'marca');
    final sku = txt(linea, 'sku');
    final sub = [if (marca.isNotEmpty) marca, if (sku.isNotEmpty) 'SKU $sku'].join(' · ');
    final unidad = txt(linea, 'unidad');
    final cantTxt = '${cantidad(linea['cantidad'])}${unidad.isNotEmpty ? ' $unidad' : '×'}';
    final imgUrl = urlDelSitio(txt(linea, 'imagen'));

    final respaldoThumb = Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      color: pal.superficie,
      child: const Text('📦', style: TextStyle(fontSize: 18)),
    );

    final miniatura = Container(
      width: 44,
      height: 44,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: pal.superficie,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: pal.borde),
      ),
      child: imgUrl.isEmpty
          ? respaldoThumb
          : FotoDeRed(
              imgUrl,
              alto: 44,
              ancho: 44,
              fit: BoxFit.cover,
              respaldo: respaldoThumb,
            ),
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: mostrarBordeInferior
          ? BoxDecoration(border: Border(bottom: BorderSide(color: pal.rayaSuave)))
          : null,
      child: Row(
        children: [
          if (imgUrl.isNotEmpty)
            GestureDetector(
              onTap: () => verImagenes(
                context,
                [NetworkImage(imgUrl)],
                titulo: nombre,
              ),
              child: miniatura,
            )
          else
            miniatura,
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  nombre,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: pal.tinta,
                    height: 1.25,
                  ),
                ),
                if (sub.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: pal.gris,
                      height: 1.2,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: pal.claro(const Color(0xFFEFF6FF)),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: pal.claro(const Color(0xFFBFDBFE))),
            ),
            child: Text(
              cantTxt,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: pal.oscuro(const Color(0xFF1E40AF)),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
