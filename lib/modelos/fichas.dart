import 'package:flutter/material.dart';

import '../config.dart';
import '../ui/apariencia.dart';
import 'mensaje.dart';
import 'util.dart';

// Las fichas del chat (fase 5, 22 oct 2026): de qué tipo es cada una y con qué colores se pinta. Las tablas son las
// de la web (`renderizarTarjetaAccion` y sus vecinas en `chat/index.blade.php`): si allí cambian, se cambian aquí.

/// Un sello de color: fondo, letra y borde. Los de la web, de día; de noche, su versión oscura (27 oct 2026): el
/// fondo y el borde pasan por [Paleta.claro] y la letra por [Paleta.oscuro].
class Tono {
  const Tono(this._fondo, this._letra, this._borde);

  final Color _fondo;
  final Color _letra;
  final Color _borde;

  Color get fondo => pal.claro(_fondo);
  Color get letra => pal.oscuro(_letra);
  Color get borde => pal.claro(_borde);
}

const tonoAmbar = Tono(Color(0xFFFEF3C7), Color(0xFFB45309), Color(0xFFFCD34D));
const tonoRojo = Tono(Color(0xFFFEE2E2), Color(0xFFB91C1C), Color(0xFFFCA5A5));
const tonoAzul = Tono(Color(0xFFDBEAFE), Color(0xFF1D4ED8), Color(0xFF93C5FD));
const tonoVerde = Tono(Color(0xFFDCFCE7), Color(0xFF15803D), Color(0xFF86EFAC));
const tonoGris = Tono(Color(0xFFF1F5F9), Color(0xFF475569), Color(0xFFCBD5E1));
const tonoNaranja = Tono(Color(0xFFFFEDD5), Color(0xFFC2410C), Color(0xFFFDBA74));
const tonoCeleste = Tono(Color(0xFFE0F2FE), Color(0xFF0369A1), Color(0xFF7DD3FC));

/// El `ped-badge` azul claro de la web: la tienda de una sugerencia de un cliente (11 nov 2026).
const tonoAzulClaro = Tono(Color(0xFFEFF6FF), Color(0xFF1D4ED8), Color(0xFFBFDBFE));

/// Qué tarjeta lleva una ficha. El orden de [tipoDeFicha] es el de la web: el aviso de asistencia va ANTES que el
/// resto de asistencia (comparten clave) y lo que no es nada de lo demás es un trámite (solicitud de pago,
/// presupuesto, egreso).
enum TipoFicha {
  marketing,
  catalogo,
  pedido,
  cotizacion,
  visita,
  observacion,
  avisoAsistencia,
  olvidoMarca,
  asistencia,
  cierreCaja,
  cierreFlujo,
  solicitudCarga,
  descarga,
  conteo,
  ajusteSolicitud,
  cambioNegociacion,
  cobro,
  ruta,
  movimiento,
  checkinDiario,
  lavadoVehiculo,
  salidaVehiculo,
  cargaCombustible,
  descargaCombustible,
  checkinEquipo,
  equipoCheckin,
  checkinVehiculo,
  checkinLlave,
  llavesJuego,
  codigoBarras,
  sugerencia,
  revisionPedido,
  traslado,
  ventaPos,
  precioProducto,
  planificacionDiaria,
  despachoRuta,
  deudaColaborador,
  solicitudDeuda,
  verificacionPagoTienda,
  entregaGhm,
  tramite,
}

TipoFicha tipoDeFicha(FichaAccion f) {
  final t = f.entidadTipo;
  final c = f.clave;
  if (t == 'marketing' || c == 'marketing') return TipoFicha.marketing;
  if (t == 'catalogo' || c == 'catalogo') return TipoFicha.catalogo;
  if (t == 'pedido' || c == 'pedido') return TipoFicha.pedido;
  if (t == 'cotizacion') return TipoFicha.cotizacion;
  if (t == 'visita' || c == 'visita') return TipoFicha.visita;
  if (t == 'observacion' || c == 'observacion') return TipoFicha.observacion;
  if (t == 'asistencia_aviso') return TipoFicha.avisoAsistencia;
  if (t == 'olvido_marca' || c == 'olvido_marca') return TipoFicha.olvidoMarca;
  if (t == 'asistencia' || t == 'asistencia_autorizacion') return TipoFicha.asistencia;
  if (t == 'cierre_caja') return TipoFicha.cierreCaja;
  // El cierre del día del Flujo de Caja (2 nov 2026; obligatorio desde el 13 nov, `AvisoCierreFlujo`).
  if (t == 'cierre_flujo' || c == 'cierre_flujo') return TipoFicha.cierreFlujo;
  // Una solicitud de carga de compra o de descarga de inventario (27 oct 2026, Reglas de notificación), con sus
  // botones (`renderizarTarjetaInventario`): antes que el cobro y el movimiento, como en la web.
  if (t == 'solicitud_carga') return TipoFicha.solicitudCarga;
  if (t == 'descarga') return TipoFicha.descarga;
  // Un conteo de inventario (29 oct 2026, `App\Inventario\AvisoConteo::ficha`): la misma tarjeta, con lo que falta y lo
  // que sobra. Sin esto caía en trámite, y su «Ver Ficha Completa» da 404 (`ajax/ficha_info` solo sirve trámites).
  if (t == 'conteo') return TipoFicha.conteo;
  // Una solicitud de ajuste de inventario (11 dic 2026, `App\Inventario\AvisoAjuste::ficha`): la misma tarjeta de
  // inventario, con Faltante/Sobrante/Diferencia neta, líder y botones. Sin esto caía en trámite («Solicitud de Pago»).
  if (t == 'ajuste_solicitud') return TipoFicha.ajusteSolicitud;
  // Una solicitud de cambio de negociación (4 nov 2026, `App\Negociacion\AvisoCambio::ficha`), con sus botones: antes que
  // el cobro, como en la web (`ChatNegociacion.tarjeta`). Sin esto caía en trámite.
  if (t == 'cambio_negociacion') return TipoFicha.cambioNegociacion;
  if (t == 'cobro') return TipoFicha.cobro;
  if (t == 'ruta' || c == 'ruta') return TipoFicha.ruta;
  // Un movimiento del flujo de caja (registrado, editado o eliminado; 23 oct 2026): `renderizarTarjetaMovimientoCaja`.
  if (t == 'gasto' && aTexto(f.snapshot['formato']) == 'movimiento') return TipoFicha.movimiento;
  // El check-in diario de un vehículo (31 oct 2026, `renderizarTarjetaCheckinDiario`): sin esto caía en trámite, y su
  // «Ver ficha completa» da 404 (`ajax/ficha_info` solo sirve trámites).
  if (t == 'checkin_diario' || c == 'checkin_diario') return TipoFicha.checkinDiario;
  // El lavado y la salida de un carro (18 nov 2026, `renderizarTarjetaLavado` y `renderizarTarjetaSalida`), igual: se pintan
  // del snapshot y sin «Ver ficha completa». Su clave y su tipo son el nombre de la herramienta.
  if (t == 'lavado_vehiculo' || c == 'lavado_vehiculo') return TipoFicha.lavadoVehiculo;
  if (t == 'salida_vehiculo' || c == 'salida_vehiculo') return TipoFicha.salidaVehiculo;
  // Un equipo del inventario y la auditoría de un equipo (4 nov 2026, `renderizarTarjetaEquipoCheckin` y
  // `renderizarTarjetaCheckinEquipo`), igual: se pintan del snapshot. Primero el equipo: las dos salen de la misma herramienta.
  if (t == 'equipo_checkin') return TipoFicha.equipoCheckin;
  if (t == 'checkin_equipo' || c == 'checkin_equipos') return TipoFicha.checkinEquipo;
  // La inspección larga de un vehículo (4 nov 2026, `renderizarTarjetaCheckinVehiculo`), igual. No es la `checkin_diario`.
  if (t == 'checkin_vehiculo' || c == 'checkin_vehiculos') return TipoFicha.checkinVehiculo;
  // Un juego de llaves y el checkin de un juego (11 nov 2026, «Checkin de llaves»): se pintan del snapshot. Primero el juego:
  // los dos salen de la misma herramienta (`checkin_llaves`).
  if (t == 'llaves_juego') return TipoFicha.llavesJuego;
  if (t == 'checkin_llave' || c == 'checkin_llaves') return TipoFicha.checkinLlave;
  // El código de barras de un producto (10 nov 2026, `AvisoCodigo`): sale por las Reglas; su número es el del producto.
  if (t == 'codigo_barras' || c == 'codigo_barras') return TipoFicha.codigoBarras;
  // Lo que un cliente escribió en el buzón de su ficha, en el portal de «Revisión gratis» (10 nov 2026, `AvisoSugerencia`):
  // sale por las Reglas y su clave es la de la regla, así que solo la dice el tipo. Su número es el de la sugerencia.
  if (t == 'revision_sugerencia') return TipoFicha.sugerencia;
  // Un pedido enviado por un cliente desde el portal de «Revisión gratis» (`AvisoPedidoPortal`, `ChatRevisionPedido`).
  if (t == 'revision_pedido' || c == 'revision_pedido') return TipoFicha.revisionPedido;
  // Una transferencia de stock (19 nov 2026, `AvisoTraslado::ficha`, `renderizarTarjetaTraslado`): sale por las Reglas, una
  // por cada paso, y se pinta del snapshot. Sin esto caía en trámite, y su «Ver Ficha Completa» abriría el egreso de ese
  // número (`ajax/ficha_info` solo sirve trámites).
  if (t == 'traslado') return TipoFicha.traslado;
  // Solicitudes de carga y descarga de combustible (Vehículos, 24 nov 2026): se identifican por entidad, clave o `snapshot.formato`.
  final fmt = aTexto(f.snapshot['formato']);
  if (t == 'carga_combustible' || c == 'carga_combustible' || fmt == 'carga_combustible') return TipoFicha.cargaCombustible;
  if (t == 'descarga_combustible' || c == 'descarga_combustible' || fmt == 'descarga_combustible') return TipoFicha.descargaCombustible;
  if (t == 'venta_pos' || c == 'venta_pos' || fmt == 'venta_pos') return TipoFicha.ventaPos;
  if (t == 'revision_pedido' || c == 'revision_pedido' || fmt == 'revision_pedido') return TipoFicha.revisionPedido;
  if (t == 'precio_producto' || c == 'precio_producto' || fmt == 'precio_producto') return TipoFicha.precioProducto;
  if (t == 'planificacion_diaria' || c == 'planificacion_diaria') return TipoFicha.planificacionDiaria;
  if (t == 'despacho_ruta' || c == 'despacho_ruta' || fmt == 'despacho_ruta') return TipoFicha.despachoRuta;
  if (t == 'deuda_colaborador' || c == 'deuda_colaborador' || fmt == 'deuda_colaborador') return TipoFicha.deudaColaborador;
  if (t == 'solicitud_deuda' || c == 'solicitud_deuda' || fmt == 'solicitud_deuda') return TipoFicha.solicitudDeuda;
  if (t == 'verificacion_pago_tienda' || c == 'verificacion_pago_tienda' || fmt == 'verificacion_pago_tienda') return TipoFicha.verificacionPagoTienda;
  if (t == 'entrega_ghm' || c == 'hacer_entrega' || fmt == 'entrega_ghm' || aTexto(f.snapshot['tipo_tarjeta']) == 'entrega_ghm') return TipoFicha.entregaGhm;
  return TipoFicha.tramite;
}

/// La conversación de comentarios de una ficha (las Reglas de notificación): su tipo y su número para
/// `avisos/mios/{tipo}` y `avisos/hilos/{tipo}/{id}`, y el título de la ventana. Null si ese tipo no tiene (trámites,
/// cotización, visita, ruta y catálogo no la tienen, como en la web).
({String tipo, int id, String titulo})? comentariosDe(FichaAccion f) {
  final s = f.snapshot;
  String t(String k) => aTexto(s[k]).trim();
  final tipo = tipoDeFicha(f);
  if (tipo == TipoFicha.pedido) {
    final id = f.entidadId > 0 ? f.entidadId : aInt(s['pedido_id']);
    if (id <= 0) return null;
    return (tipo: 'pedido', id: id, titulo: t('folio').isEmpty ? 'Pedido' : 'Pedido ${t('folio')}');
  }
  final id = switch (tipo) {
    TipoFicha.codigoBarras => f.entidadId > 0 ? f.entidadId : aInt(s['producto_id']),
    // Dos numeraciones: el de un checkin de llaves y el de un juego.
    TipoFicha.checkinLlave => f.entidadId > 0 ? f.entidadId : aInt(s['checkin_id']),
    TipoFicha.llavesJuego => f.entidadId > 0 ? f.entidadId : aInt(s['juego_id']),
    TipoFicha.sugerencia => f.entidadId > 0 ? f.entidadId : aInt(s['sugerencia_id']),
    TipoFicha.revisionPedido => f.entidadId > 0 ? f.entidadId : aInt(s['pedido_id']),
    TipoFicha.ventaPos => f.entidadId > 0 ? f.entidadId : aInt(s['transaction_id']),
    TipoFicha.precioProducto => f.entidadId > 0 ? f.entidadId : aInt(s['lote_id']),
    _ => aInt(s['id']) > 0 ? aInt(s['id']) : f.entidadId,
  };
  if (id <= 0) return null;
  final cliLista = [
    for (final x in aListaDeMapas(s['clientes']))
      if (aTexto(x['nombre']).trim().isNotEmpty) aTexto(x['nombre']).trim(),
  ];
  final cliente = cliLista.length > 1 ? '${cliLista.first} (+${cliLista.length - 1} más)' : aTexto(aMapa(s['cliente'])['nombre']).trim();
  return switch (tipo) {
    TipoFicha.observacion => () {
        final depto = t('departamento').isNotEmpty ? t('departamento') : t('seccion');
        final tipoTxt = t('tipo');
        final partes = [if (tipoTxt.isNotEmpty) tipoTxt, if (depto.isNotEmpty) depto];
        return (tipo: 'observacion', id: id, titulo: partes.isEmpty ? 'Observación' : partes.join(' · '));
      }(),
    TipoFicha.asistencia => (
        tipo: f.entidadTipo.isEmpty ? 'asistencia' : f.entidadTipo,
        id: id,
        titulo: '${t('colaborador').isEmpty ? 'Asistencia' : t('colaborador')} · ${t('fecha')}',
      ),
    TipoFicha.avisoAsistencia => (tipo: 'asistencia_aviso', id: id, titulo: '${t('colaborador').isEmpty ? 'Aviso' : t('colaborador')} · ${t('fecha')}'),
    TipoFicha.cierreCaja => (tipo: 'cierre_caja', id: id, titulo: 'Cierre #$id${t('tiendas').isEmpty ? '' : ' · ${t('tiendas')}'}'),
    // «Cierre del flujo de caja 13/11/2026», el `data-coment-titulo` de la web.
    TipoFicha.cierreFlujo => (tipo: 'cierre_flujo', id: id, titulo: 'Cierre del flujo de caja${t('fecha').isEmpty ? '' : ' ${t('fecha')}'}'),
    // Un descuento o una nota de CxC2 llega como «cobro» con su `clase_label` (26 oct 2026).
    TipoFicha.cobro => (tipo: 'cobro', id: id, titulo: '${t('clase_label').isEmpty ? 'Cobro' : t('clase_label')} #$id${cliente.isEmpty ? '' : ' · $cliente'}'),
    TipoFicha.movimiento => (
        tipo: 'gasto',
        id: id,
        titulo: '${t('tipo').isEmpty ? 'Movimiento' : t('tipo')} #$id${t('descripcion').isEmpty ? '' : ' · ${t('descripcion')}'}',
      ),
    // Una carga, una descarga (27 oct 2026), un conteo (29 oct 2026) o una solicitud de ajuste (11 dic 2026).
    TipoFicha.solicitudCarga || TipoFicha.descarga || TipoFicha.conteo || TipoFicha.ajusteSolicitud => (
        tipo: switch (tipo) {
          TipoFicha.descarga => 'descarga',
          TipoFicha.conteo => 'conteo',
          TipoFicha.ajusteSolicitud => 'ajuste_solicitud',
          _ => 'solicitud_carga',
        },
        id: id,
        titulo: '${t('numero').isEmpty ? '${switch (tipo) {
          TipoFicha.descarga => 'Descarga',
          TipoFicha.conteo => 'Conteo',
          TipoFicha.ajusteSolicitud => 'Ajuste',
          _ => 'Carga',
        }} #$id' : t('numero')}'
            '${t('tienda').isEmpty ? '' : ' · ${t('tienda')}'}',
      ),
    // Dos numeraciones: el id de la primera es una auditoría y el de la segunda, un equipo.
    TipoFicha.checkinEquipo => (tipo: 'checkin_equipo', id: id, titulo: 'Checkin de equipo${t('equipo').isEmpty ? '' : ' · ${t('equipo')}'}'),
    TipoFicha.equipoCheckin => (tipo: 'equipo_checkin', id: id, titulo: 'Equipo${t('equipo').isEmpty ? '' : ' · ${t('equipo')}'}'),
    TipoFicha.checkinVehiculo => (tipo: 'checkin_vehiculo', id: id, titulo: 'Checkin de vehículo${t('placa').isEmpty ? '' : ' · ${t('placa')}'}'),
    TipoFicha.checkinLlave => (tipo: 'checkin_llave', id: id, titulo: 'Checkin de llaves${t('ubicacion').isEmpty ? '' : ' · ${t('ubicacion')}'}'),
    TipoFicha.llavesJuego => (tipo: 'llaves_juego', id: id, titulo: 'Juego de llaves${t('ubicacion').isEmpty ? '' : ' · ${t('ubicacion')}'}'),
    TipoFicha.codigoBarras => (tipo: 'codigo_barras', id: id, titulo: 'Código de barras${t('producto').isEmpty ? '' : ' · ${t('producto')}'}'),
    // «Sugerencia · María Pérez», el `data-coment-titulo` de la web.
    TipoFicha.sugerencia => (tipo: 'revision_sugerencia', id: id, titulo: t('cliente').isEmpty ? 'Sugerencia de un cliente' : 'Sugerencia · ${t('cliente')}'),
    TipoFicha.revisionPedido => (
        tipo: 'revision_pedido',
        id: id,
        titulo: 'Pedido ${t('codigo').isEmpty ? '#$id' : t('codigo')}${t('cliente').isEmpty ? '' : ' · ${t('cliente')}'}',
      ),
    // «Transferencia TR-0012 · Galpón → El Mayor», el `data-coment-titulo` de la web.
    TipoFicha.traslado => (tipo: 'traslado', id: id, titulo: 'Transferencia ${t('folio')} · ${t('origen')} → ${t('destino')}'),
    TipoFicha.cargaCombustible => (tipo: 'carga_combustible', id: id, titulo: t('numero').isEmpty ? 'Carga #$id' : t('numero')),
    TipoFicha.descargaCombustible => (tipo: 'descarga_combustible', id: id, titulo: t('numero').isEmpty ? 'Descarga #$id' : t('numero')),
    TipoFicha.ventaPos => (
        tipo: 'venta_pos',
        id: id,
        titulo: t('folio').isEmpty ? 'Factura #$id' : 'Factura ${t('folio')}${t('cliente').isEmpty ? '' : ' · ${t('cliente')}'}',
      ),
    TipoFicha.precioProducto => (
        tipo: 'precio_producto',
        id: id,
        titulo: '${t('titulo').isEmpty ? 'Precios' : t('titulo')}${t('canal_label').isEmpty ? '' : ' · ${t('canal_label')}'}',
      ),
    TipoFicha.tramite => () {
        final esEgreso = f.clave == 'egreso' || f.clave == 'egreso_tarjeta' || f.entidadTipo == 'egreso';
        final gastoId = aInt(s['gasto_id']) > 0 ? aInt(s['gasto_id']) : (f.entidadTipo == 'egreso' ? f.entidadId : 0);
        if (!esEgreso || gastoId <= 0) return null;
        return (tipo: 'gasto', id: gastoId, titulo: 'Egreso #$gastoId${t('descripcion').isEmpty ? '' : ' · ${t('descripcion')}'}');
      }(),
    _ => null,
  };
}

// ── Carga de compra y descarga de inventario ──

const _tonoVioleta = Tono(Color(0xFFEDE9FE), Color(0xFF6D28D9), Color(0xFFC4B5FD));
const _tonoIndigo = Tono(Color(0xFFE0E7FF), Color(0xFF3730A3), Color(0xFFC7D2FE));

/// La revisión de Operaciones de un conteo (fase 3), el cian de la web (29 oct 2026).
const _tonoTeal = Tono(Color(0xFFCFFAFE), Color(0xFF0E7490), Color(0xFF67E8F9));

/// El color del estado de una solicitud de carga, de una descarga o de un conteo (`estado_color`, el de su pantalla),
/// como `invChips` de la web. Lo que no sea ninguno, en gris.
Tono tonoDeInventario(String color) => switch (color) {
      'info' => tonoAzul,
      'teal' => _tonoTeal,
      'primary' => _tonoVioleta,
      'warning' => tonoAmbar,
      'success' => tonoVerde,
      'danger' => tonoRojo,
      _ => tonoGris,
    };

/// El sello de la presidencia: índigo cuando ya la verificó, ámbar mientras le toca.
Tono tonoDePresidencia(bool hecho) => hecho ? _tonoIndigo : tonoAmbar;

// ── Pedido y cotización ──

/// El estado de un pedido o de una cotización (`PEDIDO_ESTADOS` de la web): icono y colores.
const _estadosPedido = <String, (String, Tono)>{
  'pending_auth': ('⏳', tonoAmbar),
  'pending_auth_mora': ('⚠️', tonoRojo),
  // «Verificación de negociación» (7 nov 2026): aprobado por el gerente, falta verificar la negociación y la nota.
  'pending_neg': ('🤝', Tono(Color(0xFFFAE8FF), Color(0xFFA21CAF), Color(0xFFF0ABFC))),
  'ordered': ('✅', tonoAzul),
  'processed': ('🧾', Tono(Color(0xFFE0E7FF), Color(0xFF4338CA), Color(0xFFC7D2FE))),
  'apartado': ('📦', tonoNaranja),
  'verificado': ('🔍', Tono(Color(0xFFCCFBF1), Color(0xFF0F766E), Color(0xFF5EEAD4))),
  'ruta': ('🚚', Tono(Color(0xFFF3E8FF), Color(0xFF7E22CE), Color(0xFFD8B4FE))),
  'despachado': ('🏁', tonoVerde),
  'completed': ('🏁', tonoVerde),
  'denegado': ('⛔', tonoRojo),
  'draft': ('📝', tonoGris),
  'cotizacion': ('📄', Tono(Color(0xFFFEF9C3), Color(0xFFA16207), Color(0xFFFDE68A))),
  'cotizacion_convertida': ('✅', tonoVerde),
};

({String icono, String texto, Tono tono}) estadoDePedido(Map<String, dynamic> p) {
  final estado = aTexto(p['estado']);
  final clave = aBool(p['denegado']) ? 'denegado' : (estado.isEmpty ? 'pending_auth' : estado);
  final e = _estadosPedido[clave] ?? _estadosPedido['draft']!;
  final texto = aTexto(p['estado_label']).trim();
  return (icono: e.$1, texto: texto.isEmpty ? clave : texto, tono: e.$2);
}

/// Los ocho pasos (7 nov 2026), con las etiquetas cortas de `Etapas::PASOS_V2`: la «Verificación de negociación» es el
/// tercero, «Negociación» (el «Verificado» es el de logística). Con las largas no caben.
const pasosPedido = ['Solicitado', 'Autorizado', 'Negociación', 'Facturado', 'Apartado', 'Verificado', 'En ruta', 'Entregado'];

/// El paso del pedido en esa línea de ocho: `paso_v2` del servidor; una ficha guardada antes solo trae `paso`, el de la
/// línea de siete, que se corre uno desde Facturado. Un pedido Autorizado de antes (`ordered`) ya no espera la verificación.
int pasoPedidoV2(Map<String, dynamic> p) {
  if (p['paso_v2'] != null) return aInt(p['paso_v2']);
  if (aTexto(p['estado']) == 'ordered') return 3;
  final viejo = aInt(p['paso']);
  return viejo >= 3 ? viejo + 1 : viejo;
}

/// La solicitud de material a 0 para el cliente (POP o comodato): su nombre, icono y color; null si es de venta.
({String nombre, String icono, Color color, String material})? materialDePedido(Map<String, dynamic> p) {
  if (aBool(p['comodato'])) return (nombre: 'Solicitud de comodato', icono: '🤝', color: const Color(0xFF0F766E), material: 'comodato');
  if (aBool(p['pop'])) return (nombre: 'Solicitud de POP', icono: '📦', color: const Color(0xFF6D28D9), material: 'material POP');
  return null;
}

/// Si al pedido (o a alguna de sus facturas) se le solicitó devolución y no está rechazada (`PedidosChat::devolucionDelPedido`),
/// devuelve su número y la etiqueta de su estado para pintar la franja `.ped-devolucion-franja`.
({int id, String estadoLabel})? devolucionDePedido(Map<String, dynamic> p) {
  final dev = p['devolucion'] is Map ? aMapa(p['devolucion']) : const <String, dynamic>{};
  if (aTexto(dev['estado']).trim() == 'rechazada') return null;
  final tiene = p.containsKey('devolucion_solicitada')
      ? (aBool(p['devolucion_solicitada']) || dev.isNotEmpty)
      : (dev.isNotEmpty || aTexto(p['ultimo_etapa']).trim() == 'devolucion_solicitada');
  if (!tiene) return null;
  return (id: aInt(dev['id']), estadoLabel: aTexto(dev['estado_label']).trim());
}

// ── Trámites (solicitud de pago, presupuesto, egreso) ──

({String titulo, String icono, Color color}) cabeceraDeTramite(FichaAccion f, String contenido) {
  final t = f.entidadTipo;
  final c = f.clave;
  if (t == 'solicitud_pago' || c == 'solicitud_pago' || contenido.contains('Solicitud')) {
    return (titulo: 'Solicitud de Pago', icono: '💰', color: const Color(0xFF0284C7));
  }
  if (t == 'presupuesto' || c == 'presupuesto' || contenido.contains('Presupuesto')) {
    return (titulo: 'Presupuesto Registrado', icono: '📋', color: const Color(0xFF7C3AED));
  }
  if (c == 'egreso' || c == 'egreso_tarjeta' || contenido.contains('Egreso')) {
    return (titulo: c == 'egreso_tarjeta' ? 'Egreso por Tarjeta' : 'Egreso Registrado', icono: '💳', color: const Color(0xFFD97706));
  }
  return (titulo: 'Trámite Administrativo', icono: '⚡', color: const Color(0xFF0284C7));
}

({String texto, Tono tono}) estadoDeTramite(String estado) => switch (estado) {
      'SOLICITADO' => (texto: 'SOLICITADO', tono: tonoAmbar),
      'EN_ESPERA' => (texto: 'EN ESPERA DE PAGO', tono: tonoCeleste),
      'EN_OBSERVACION' => (texto: 'EN OBSERVACIÓN', tono: tonoNaranja),
      'APROBADO' => (texto: 'APROBADO', tono: tonoVerde),
      'EJECUTADO' => (texto: '✓ PROCESADO', tono: tonoVerde),
      'RECHAZADO' => (texto: 'RECHAZADO', tono: tonoRojo),
      'BORRADOR' => (texto: 'BORRADOR', tono: tonoGris),
      _ => (texto: estado, tono: tonoVerde),
    };

/// El folio de un trámite: el que trae el texto (`#SOL-0001`) o el del número de la entidad.
String folioDeTramite(FichaAccion f, String contenido) {
  final m = RegExp(r'`(#?[A-Z]{3}-\d+)`', caseSensitive: false).firstMatch(contenido);
  if (m != null) return m.group(1)!;
  if (f.entidadId <= 0) return '';
  final pref = f.entidadTipo == 'solicitud_pago' ? '#SOL-' : (f.entidadTipo == 'presupuesto' ? '#PRE-' : '#EGR-');
  return '$pref${'${f.entidadId}'.padLeft(4, '0')}';
}

// ── Cobro ──

Tono tonoDeCobro(String estado) => switch (estado) {
      'registrado' => const Tono(Color(0xFFFFF4E2), Color(0xFF93540A), Color(0xFFFCD9A8)),
      'verificado' => const Tono(Color(0xFFE6EFFF), Color(0xFF1D4FB8), Color(0xFFBFD3FA)),
      'procesado' => const Tono(Color(0xFFE7F6ED), Color(0xFF13753C), Color(0xFFB4E2C5)),
      _ => tonoGris,
    };

// ── Visita ──

({String icono, String texto, Tono tono, double? porcentaje, Color colorPorcentaje}) resultadoDeVisita(Map<String, dynamic> v) {
  final tono = switch (aTexto(v['resultado'])) {
    'cobro' => tonoVerde,
    'no_estaba' => tonoRojo,
    'reagendar' => tonoAmbar,
    'otro' => const Tono(Color(0xFFE2E8F0), Color(0xFF334155), Color(0xFFCBD5E1)),
    _ => const Tono(Color(0xFFE0F2FE), Color(0xFF075985), Color(0xFFBAE6FD)),
  };
  final pct = aNumONulo(v['porcentaje']);
  final color = pct == null
      ? const Color(0xFF94A3B8)
      : (pct >= 70 ? const Color(0xFF16A34A) : (pct >= 40 ? const Color(0xFFD97706) : const Color(0xFFDC2626)));
  final icono = aTexto(v['resultado_icono']).trim();
  final texto = aTexto(v['resultado_label']).trim();
  return (icono: icono.isEmpty ? '📍' : icono, texto: texto.isEmpty ? 'Registrada' : texto, tono: tono, porcentaje: pct, colorPorcentaje: color);
}

/// Los sellos de la visita (qué clase fue y si se hizo donde vive el cliente), como el historial de visitas. Las
/// fichas de antes no traen `tipo_visita` y no se inventa nada.
List<({String texto, Color fondo, Color letra})> sellosDeVisita(Map<String, dynamic> v) {
  final tipo = aTexto(v['tipo_visita']);
  if (tipo.isEmpty) return const [];
  final s = <({String texto, Color fondo, Color letra})>[];
  if (tipo == 'sin_evaluacion') {
    s.add((texto: '📝 Sin evaluación', fondo: const Color(0xFFE0F2FE), letra: const Color(0xFF075985)));
  } else if (tipo == 'no_estaba') {
    s.add((texto: '🚫 El cliente no estaba', fondo: const Color(0xFFFEE2E2), letra: const Color(0xFFB91C1C)));
  } else {
    s.add((texto: '✅ Con evaluación', fondo: const Color(0xFFDCFCE7), letra: const Color(0xFF15803D)));
  }
  final d = aNumONulo(v['distancia_m']);
  final m = d == null ? '' : ' · a ${formatoEntero(d)} m';
  final enRango = v['en_rango'];
  if (enRango == true) {
    s.add((texto: '📍 En la dirección del cliente$m', fondo: const Color(0xFFDCFCE7), letra: const Color(0xFF15803D)));
  } else if (enRango == false) {
    s.add((texto: '⚠️ Fuera de la dirección del cliente$m', fondo: const Color(0xFFFEF3C7), letra: const Color(0xFFB45309)));
  } else {
    s.add((texto: '📍 Sin dirección del cliente para comparar', fondo: const Color(0xFFF1F5F9), letra: const Color(0xFF475569)));
  }
  final confirmo = v['confirmo_ubicacion'];
  if (confirmo == false) {
    s.add((texto: '🙋 Dijo que no estaba en la ubicación del cliente', fondo: const Color(0xFFFEF3C7), letra: const Color(0xFFB45309)));
  } else if (confirmo == true) {
    s.add((texto: '🙋 Dijo que estaba en la ubicación del cliente', fondo: const Color(0xFFDBEAFE), letra: const Color(0xFF1D4ED8)));
  }
  return s;
}

// ── Aviso de asistencia ──

/// El tono del aviso de retraso o ausencia, con la regla de «Asistencias»: la ausencia por justificar en morado, el
/// retraso en azul, lo aprobado en verde, lo no justificado (o el día sin salida) en rojo y lo anulado en gris.
({Color tono, Color tinte, Color tinta}) tonoDeAviso(Map<String, dynamic> a) {
  final tipo = aTexto(a['aviso_tipo']).trim();
  final estado = aTexto(a['estado_clave']).trim();
  final titulo = aTexto(a['titulo']).trim();
  var clave = tipo == 'ausencia' ? 'morado' : 'azul';
  if (tipo.isEmpty) {
    clave = titulo == 'Día sin salida' ? 'rojo' : 'gris';
  } else if (estado == 'anulado') {
    clave = 'gris';
  } else if (estado == 'aprobado') {
    clave = 'verde';
  } else if (estado == 'no_justificado') {
    clave = 'rojo';
  }
  return switch (clave) {
    'morado' => (tono: const Color(0xFF6D28D9), tinte: const Color(0xFFF5F3FF), tinta: const Color(0xFF5B21B6)),
    'azul' => (tono: const Color(0xFF1D4ED8), tinte: const Color(0xFFEFF6FF), tinta: const Color(0xFF1E40AF)),
    'verde' => (tono: const Color(0xFF15803D), tinte: const Color(0xFFF0FDF4), tinta: const Color(0xFF166534)),
    'rojo' => (tono: const Color(0xFFB91C1C), tinte: const Color(0xFFFEF2F2), tinta: const Color(0xFF991B1B)),
    _ => (tono: const Color(0xFF475569), tinte: const Color(0xFFF1F5F9), tinta: const Color(0xFF334155)),
  };
}

// ── Formatos ──

/// «$1.234,56», como `fmtUsd` de la web.
String usd(dynamic n) => '\$${formatoMonto(aNum(n))}';

/// «Bs 1.234,56».
String bolivares(dynamic n) => 'Bs ${formatoMonto(aNum(n))}';

/// «1.234» sin decimales.
String formatoEntero(num n) {
  final r = n.round();
  final s = r.abs().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  return r < 0 ? '-$s' : s;
}

/// «4» o «2,5»: una cantidad sin ceros de más.
String cantidad(dynamic n) {
  final v = aNum(n);
  if (v == v.roundToDouble()) return formatoEntero(v);
  return formatoMonto(v).replaceFirst(RegExp(r',?0+$'), '');
}

/// La dirección entera de algo del sitio que la ficha trae relativo (`/uploads/img/…`, `uploads/chat/…`): las fichas
/// no guardan direcciones absolutas (regla del sistema).
String urlDelSitio(String ruta) {
  final r = ruta.trim();
  if (r.isEmpty) return '';
  if (r.startsWith('http://') || r.startsWith('https://')) return r;
  return r.startsWith('/') ? '$servidor$r' : '$servidor/$r';
}

/// «22/10/2026 • 4:11 p. m.» (`formatFechaERP` de la web). Lo que no sea una fecha del sistema se deja tal cual.
String fechaErp(String s) {
  final t = s.trim();
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{1,2}):(\d{2}))?').firstMatch(t);
  if (m == null) return t;
  final fecha = '${m.group(3)}/${m.group(2)}/${m.group(1)}';
  if (m.group(4) == null) return fecha;
  final h = int.parse(m.group(4)!);
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$fecha • $h12:${m.group(5)} ${h >= 12 ? 'p. m.' : 'a. m.'}';
}
