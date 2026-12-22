import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/borradores.dart';
import '../api/cache_offline.dart';
import '../api/catalogo_offline.dart';
import '../api/hora_servidor.dart';
import '../api/pos_offline.dart';
import '../modelos/fichas.dart' show usd;
import '../modelos/util.dart';
import '../ui/filtros_vehiculo.dart';

/// El POS de la app (fase 6, `android_app/docs/PLAN.md`): el servidor calcula y la app solo muestra. El teléfono
/// nunca manda un precio: manda productos, cantidades y lo que se eligió, y `pos/guardar` arma en el servidor el
/// formulario del POS web y va por su `store()` (`App\PosApp\FormularioPos`).
///
/// - La Solicitud de POP y la de comodato van a 0 para el cliente: la app solo enseña el costo (el PD1).
/// - El pedido enseña el carrito que calcula `pos/carrito` (`App\PosApp\Carrito`): cada línea como la dejaría el POS
///   web, la negociación y el descuento ya recortado a su tope. Se vuelve a pedir a cada cambio.
/// - La venta es ese carrito más el cobro (`App\PosApp\Cobro`): la app manda qué métodos y cuánto escribió el cajero (en
///   Bs si el método es en Bs) y el servidor dice cuánto vale cada pago en $, qué falta o sobra y qué no dejaría pasar
///   `store()`. Sin caja abierta no se vende: se abre aquí mismo (`pos/caja`).
/// - Facturar un pedido (27 oct 2026, `App\PosApp\FacturarPedido`) es esa venta con el pedido cargado (`pedidoId`): su
///   cliente, sus líneas —cada una atada a la suya del pedido (`so_line_id`), con lo que queda por facturar de tope— y
///   su negociación. Cada línea cobra lo del pedido; se cobra en caja o, con el botón del rol, se deja a crédito.
/// - El pedido, la cotización y las solicitudes de POP y de comodato llevan borrador (29 oct 2026, como el cobro): lo
///   elegido se guarda en el teléfono a cada cambio y, al volver a abrir, se ofrece seguir con él. Se guarda lo que
///   eligió el vendedor, nunca un precio: al seguir, el carrito se vuelve a pedir al servidor. La venta y facturar un
///   pedido no lo llevan (van con la caja y el cobro).
/// - «Promociones» (0.9.36, el botón del POS web de 8019be82): enciende y apaga; encendido, el catálogo va con
///   `promociones=1` y el servidor trae solo los combos y lo marcado «¿Es promoción?», las que se pueden vender delante,
///   luego las de precio en 0 y al final las agotadas, todas en la página 1. El botón cuenta las que se pueden vender.
/// - Cashea en el cobro (0.9.36, como el POS web): el método es un candado, no un precio. Todo lo nuevo cuelga de
///   `cobro.cashea` (el contrato de la 0.9.36): si el servidor no lo manda, Cashea es un método más, como hasta la 0.9.35.

/// Una tarjeta del catálogo (`App\PosApp\Catalogo`, la de `product_list.blade.php`).
class ProductoPos {
  ProductoPos.desde(Map<String, dynamic> j)
      : variationId = aInt(j['variation_id']),
        productId = aInt(j['product_id']),
        nombre = aTexto(j['nombre']),
        sku = aTexto(j['sku']),
        tipo = aTexto(j['tipo']),
        imagen = aTexto(j['imagen']),
        manejaStock = aBool(j['maneja_stock']),
        stock = j['stock'] == null ? null : aNum(j['stock']),
        stockTexto = aTexto(j['stock_texto']),
        unidad = aTexto(j['unidad']),
        precios = aListaDeMapas(j['precios']),
        combo = aBool(j['combo']),
        precioCombo = j['precio_combo'] == null ? null : aNum(j['precio_combo']),
        comboPop = aBool(j['combo_pop']),
        comboAlcanza = j['combo_alcanza'] == null ? null : aNum(j['combo_alcanza']),
        agotado = aBool(j['agotado']),
        precioFicha = j['precio_ficha'] == null ? null : aNum(j['precio_ficha']),
        costo = j['costo'] == null ? null : aNum(j['costo']),
        enUbicacion = j.containsKey('en_ubicacion') ? aBool(j['en_ubicacion']) : true,
        soloCotizar = aBool(j['solo_cotizar']),
        sinPrecio = aBool(j['sin_precio']);

  final int variationId;
  final int productId;
  final String nombre;
  final String sku;
  final String tipo;
  final String imagen;
  final bool manejaStock;
  final double? stock;
  final String stockTexto;
  final String unidad;

  /// Los PD/PM que este usuario puede cobrar aquí, ya con el diferencial: `{tipo, nombre, monto}`.
  final List<Map<String, dynamic>> precios;
  final bool combo;
  final double? precioCombo;

  /// La promoción lleva material POP: máximo 2 por cliente al mes (7 nov 2026, `App\Ventas\ComboConPop`).
  final bool comboPop;

  /// Cuántas promociones alcanzan en esta tienda con lo que hay de sus productos (`App\Ventas\ComboAgotado`); null =
  /// sin límite (o un servidor de antes).
  final double? comboAlcanza;

  /// No alcanza ni una: no se vende ni se pide, y la tarjeta no la deja agregar.
  final bool agotado;
  final double? precioFicha;

  /// POP y comodato: su costo interno (el PD1). Para el cliente vale 0.
  final double? costo;
  final bool enUbicacion;
  final bool soloCotizar;
  final bool sinPrecio;

  /// Se puede vender: ni agotada ni «Sin precio» (la etiqueta roja de la tarjeta). Lo que cuenta el botón
  /// «Promociones», como `pintar_boton_promociones` de la web.
  bool get vendible => !agotado && (combo ? (precioCombo ?? 0) > 0 : (precios.isNotEmpty || precioFicha != null));

  /// Para el borrador: lo mismo que lee [ProductoPos.desde], para pintar la línea sin volver a buscarla.
  Map<String, dynamic> paraBorrador() => {
        'variation_id': variationId,
        'product_id': productId,
        'nombre': nombre,
        'sku': sku,
        'tipo': tipo,
        'imagen': imagen,
        'maneja_stock': manejaStock,
        'stock': stock,
        'stock_texto': stockTexto,
        'unidad': unidad,
        'precios': precios,
        'combo': combo,
        'precio_combo': precioCombo,
        'combo_pop': comboPop,
        'combo_alcanza': comboAlcanza,
        'agotado': agotado,
        'precio_ficha': precioFicha,
        'costo': costo,
        'en_ubicacion': enUbicacion,
        'solo_cotizar': soloCotizar,
        'sin_precio': sinPrecio,
      };
}

class LineaPos {
  LineaPos(this.producto, this.cantidad);

  final ProductoPos producto;
  double cantidad;
  String nota = '';

  /// Lo que eligió el vendedor en el pedido: un PD/PM (`pd1`…) o una Caja/Bulto (su `sub_unit_id`). Una cosa quita la
  /// otra, como en la fila del POS web.
  String? tipoPrecio;
  int? empaque;

  /// Que cambió la cantidad después de añadirla: en la web, solo entonces corre el paso solo a precio mayor.
  bool editada = false;

  /// En Pago múltiple (`mixta`), la moneda de esta línea (`'divisa'` | `'bcv'`).
  String negociacionMoneda = 'divisa';

  /// El «Dto %» escrito en la línea (descuento por producto; null = el automático) y su «Dto 2 %» (cliente especial).
  double? dtoPct;
  double? dto2Pct;

  /// La línea como la calculó el servidor (`pos/carrito`), o null mientras no ha llegado.
  Map<String, dynamic>? calculada;

  /// Al facturar un pedido: su línea del pedido y cuánto queda de ella por facturar (el tope de la cantidad).
  int? soLineId;
  double? pendiente;

  Map<String, dynamic> paraServidor({bool incluirMoneda = false}) => {
        'variation_id': producto.variationId,
        if (soLineId != null) 'so_line_id': soLineId,
        'cantidad': cantidad,
        if (tipoPrecio != null) 'tipo_precio': tipoPrecio,
        if (empaque != null) 'empaque': empaque,
        if (editada) 'editada': true,
        if (nota.trim().isNotEmpty) 'nota': nota.trim(),
        if (incluirMoneda || negociacionMoneda == 'bcv') 'negociacion_moneda': negociacionMoneda,
        if (dtoPct != null) 'dto_pct': dtoPct,
        if (dto2Pct != null) 'dto2_pct': dto2Pct,
      };

  /// Para el borrador: lo que eligió el vendedor en la línea, sin lo que calculó el servidor.
  Map<String, dynamic> paraBorrador() => {
        'producto': producto.paraBorrador(),
        'cantidad': cantidad,
        'nota': nota,
        'tipo_precio': tipoPrecio,
        'empaque': empaque,
        'editada': editada,
        'negociacion_moneda': negociacionMoneda,
        'dto_pct': dtoPct,
        'dto2_pct': dto2Pct,
      };

  /// La línea de un borrador; null si no trae producto o cantidad.
  static LineaPos? desdeBorrador(Map<String, dynamic> m) {
    final p = ProductoPos.desde(aMapa(m['producto']));
    final cantidad = aNum(m['cantidad']);
    if (p.variationId <= 0 || cantidad <= 0) return null;
    return LineaPos(p, cantidad)
      ..nota = aTexto(m['nota'])
      ..tipoPrecio = aTexto(m['tipo_precio']).isEmpty ? null : aTexto(m['tipo_precio'])
      ..empaque = aInt(m['empaque']) > 0 ? aInt(m['empaque']) : null
      ..editada = aBool(m['editada'])
      ..negociacionMoneda = aTexto(m['negociacion_moneda']) == 'bcv' ? 'bcv' : 'divisa'
      ..dtoPct = aNumONulo(m['dto_pct'])
      ..dto2Pct = aNumONulo(m['dto2_pct']);
  }
}

/// Método exclusivo que exige de 1 a 3 comprobantes (foto y/o PDF) en ventas finales de contado:
/// «Transferencia Banesco El Rey» (`custom_pay_8`).
const kMetodoBanescoElRey = 'custom_pay_8';
const kMinComprobantesBanescoRey = 1;
const kMaxComprobantesBanescoRey = 3;

/// Un comprobante pre-subido al servidor (`POST /pos/verificacion-pagos-tienda/subir-comprobante`) para `custom_pay_8`.
class ComprobanteVptPos {
  ComprobanteVptPos({
    required this.ruta,
    required this.nombre,
    required this.mime,
    required this.esPdf,
    this.url = '',
    this.previewUrl,
  });

  factory ComprobanteVptPos.fromJson(Map<String, dynamic> j, {String? nombreFallback}) {
    final ruta = aTexto(j['ruta']).trim();
    final nom = aTexto(j['nombre']).trim();
    final prev = aTexto(j['preview_url']).trim();
    return ComprobanteVptPos(
      ruta: ruta,
      nombre: nom.isNotEmpty ? nom : (nombreFallback?.trim().isNotEmpty == true ? nombreFallback!.trim() : 'Comprobante'),
      mime: aTexto(j['mime']).trim(),
      esPdf: aBool(j['es_pdf']) || ruta.toLowerCase().endsWith('.pdf'),
      url: aTexto(j['url']).trim(),
      previewUrl: prev.isEmpty ? null : prev,
    );
  }

  final String ruta;
  final String nombre;
  final String mime;
  final bool esPdf;
  final String url;
  final String? previewUrl;

  Map<String, dynamic> paraServidor() => {
        'ruta': ruta,
        'nombre': nombre,
        'mime': mime.isNotEmpty ? mime : (esPdf ? 'application/pdf' : 'image/jpeg'),
        'es_pdf': esPdf,
      };
}

/// Un pago de la venta, como lo escribe el cajero: el monto en Bs si el método es en Bs, en $ si no.
class PagoPos {
  PagoPos(this.metodo, {this.monto, this.auto = false});

  String metodo;
  double? monto;
  String referencia = '';
  int? puntoVentaId;

  /// Comprobantes (1 a 3 fotos y/o PDFs) exclusivos de `custom_pay_8` (Transferencia Banesco El Rey).
  final List<ComprobanteVptPos> comprobantesVpt = [];
  int subiendoComprobantesVpt = 0;
  String? errorComprobanteVpt;

  /// Campos extra para Banesco API (`custom_pay_11` / `custom_pay_12`) y Bancamiga El Rey (`custom_pay_10`).
  String banescoOrigenTipo = 'banesco';
  String banescoBancoOrigen = '';
  String banescoTelefono = '';
  String banescoClienteTipo = 'V';
  String banescoClienteNum = '';
  String bancamigaTelefono = '';
  String bancamigaBancoOrigen = '';

  /// El monto lo puso la app (lo que faltaba), no el cajero: la fila «sin tocar» del POS web. En una venta Cashea, la
  /// fila de la inicial que sigue así se rehace sola con lo que no financia Cashea.
  bool auto;

  /// La fila Cashea: el total con que tomó lo propuesto (el 60 %). Si el total cambia, vuelve a lo propuesto del total
  /// nuevo (`cashea_recalcular_si_cambio_total` de la web); con el mismo total se respeta lo que tecleó el cajero.
  double? casheaTotal;

  /// Sube cada vez que el estado cambia el monto por su cuenta (lo propuesto, el tope, el piso, la inicial): la pantalla
  /// repinta el campo con él.
  int version = 0;

  Map<String, dynamic> paraServidor() => {
        'metodo': metodo,
        'monto': monto ?? 0,
        if (referencia.trim().isNotEmpty) 'referencia': referencia.trim(),
        if (puntoVentaId != null) 'punto_venta_id': puntoVentaId,
        if (metodo == kMetodoBanescoElRey && comprobantesVpt.isNotEmpty)
          'comprobantes_vpt': [for (final c in comprobantesVpt) c.paraServidor()],
        if (metodo == 'custom_pay_11' || metodo == 'custom_pay_12') ...{
          'banesco_origen_tipo': banescoOrigenTipo,
          if (banescoOrigenTipo == 'otro' && banescoBancoOrigen.isNotEmpty) 'banesco_banco_origen': banescoBancoOrigen,
          if (metodo == 'custom_pay_12') 'banesco_telefono': banescoTelefono.trim(),
          if (metodo == 'custom_pay_11')
            'banesco_cliente_id': banescoClienteNum.trim().isEmpty ? '' : '$banescoClienteTipo${banescoClienteNum.trim()}',
        },
        if (metodo == 'custom_pay_10') ...{
          if (bancamigaTelefono.trim().isNotEmpty) 'bancamiga_telefono': bancamigaTelefono.trim(),
          if (bancamigaBancoOrigen.isNotEmpty) 'bancamiga_banco_origen': bancamigaBancoOrigen,
        },
      };
}

class PosEstado extends ChangeNotifier {
  /// Con [local] y [miId] (los de la sesión), el pedido, la cotización y las solicitudes llevan su borrador; sin ellos,
  /// como antes.
  PosEstado({
    required this.api,
    required this.tipo,
    this.conv = 0,
    this.pedidoId = 0,
    this.desdeCotizacionId = 0,
    this.editarCotizacionId = 0,
    this.pedidoClientePortalId = 0,
    this.ubicacionInicial = 0,
    this.productosIniciales = const [],
    this.espera = const Duration(milliseconds: 400),
    AlmacenLocal? local,
    this.miId = 0,
    this.colaPedidos,
    this.clienteInicial,
  })  : _local = local,
        borrador = local != null && miId > 0 && desdeCotizacionId <= 0 && editarCotizacionId <= 0 && tiposConBorrador.contains(tipo)
            ? Borrador(local, clave: claveBorrador(miId, tipo, conv))
            : null {
    if (clienteInicial != null && clienteInicial!.isNotEmpty) {
      cliente = PosOffline.normalizarClienteParaPos(clienteInicial!);
    }
  }

  /// Los que llevan borrador: no la venta (ni facturar un pedido), que va con la caja y el cobro.
  static const tiposConBorrador = {'pedido', 'cotizacion', 'pop', 'comodato'};

  /// Uno por persona, por tipo y por la conversación desde la que se abre (0, ninguna): el pedido a medias de un grupo
  /// no sale en otro, ni una cotización en un pedido.
  static String claveBorrador(int miId, String tipo, int conv) => 'u${miId}_borrador_${tipo}_c$conv';

  final Api api;

  /// `pop`, `comodato`, `pedido`, `cotizacion` o `venta`.
  final String tipo;
  final int conv;

  /// El pedido que se factura (una venta con `pedidoId`), o 0.
  final int pedidoId;

  /// La cotización desde la que se arma este pedido («Pasar a pedido»), o 0.
  final int desdeCotizacionId;

  /// La cotización vigente que se está editando («Editar cotización»), o 0.
  final int editarCotizacionId;

  /// Pedido del portal de Revisión gratis que se monta al abrir el POS de tienda (`Montar en POS`), o 0.
  final int pedidoClientePortalId;

  /// Opcional: tienda y productos precargados desde el catálogo de chat.
  final int ubicacionInicial;
  final List<ProductoPos> productosIniciales;

  /// Cuánto se espera tras un cambio antes de pedir el carrito al servidor.
  final Duration espera;

  final AlmacenLocal? _local;
  final int miId;
  final ColaPedidosOffline? colaPedidos;
  final Map<String, dynamic>? clienteInicial;

  bool modoOffline = false;
  bool carritoEstimado = false;
  bool encoladoOffline = false;
  String guardadoOfflineEn = '';

  Map<String, dynamic>? inicio;
  String? error;
  int ubicacion = 0;

  /// El cliente elegido, como lo devuelve la búsqueda del POS (`id`, `text`, `mobile`, `pay_term_number`…).
  Map<String, dynamic>? cliente;

  List<ProductoPos> resultados = [];
  String termino = '';
  int pagina = 1;
  bool hayMas = false;
  bool buscando = false;
  String? errorBusqueda;
  int _busqueda = 0;

  // Los filtros del catálogo, como los del POS web (vacío = sin filtro). Categoría y referencia viajan por `category_id`:
  // elegir una quita la otra. `filtroProductos` selecciona existencia/precios/ubicación (`todos`, `sin_stock`, ...).
  String filtroCategoria = '';
  String filtroMarca = '';
  String filtroReferencia = '';
  String filtroProductos = 'todos';
  FiltroVehiculo filtroVehiculo = FiltroVehiculo.vacio;

  /// El botón «Promociones» encendido: el catálogo va con `promociones=1` (`App\Ventas\PromocionesDelPos`).
  bool soloPromociones = false;

  /// Descuento por ubicación (`App\Ventas\DescuentoUbicacion`), opt-in en ventas al contado.
  bool aplicarDescuentoUbicacion = false;

  final lineas = <LineaPos>[];
  String nota = '';
  String comodatoPlazo = 'indefinido';
  DateTime? comodatoRetorno;
  bool guardando = false;

  // El pedido: negociación, descuento, impuesto y el carrito del servidor.
  String condicion = 'contado';
  String moneda = 'divisa';
  int? dias;
  double descuentoPct = 0;

  /// El impuesto del pedido (`tax_rate_id` de `pos_form_totals` / `TaxRate`): null = Ninguno.
  int? taxRateId;

  /// La modalidad del contado (26 oct 2026, la barra Negociación de la web: «al tildar Contado se abren tres casillas
  /// más»): `prepagado`, `contado_oficina`, `contado_camion` o vacía; y la del crédito (7 nov 2026, «Crédito → Divisa o
  /// BCV → Oficina → días»): `credito_oficina`. Una o ninguna, y solo la de la condición elegida: al cambiarla se limpia.
  String modalidad = '';

  /// El panel de descuentos (`App\PosApp\Descuentos`, el de la web): el modo (`ninguno`, `producto`, `general`; null =
  /// sin elegir, arranca como la web), «Descuento: ON», el Desc.1 general y el Desc.2 (null = el de la ficha del
  /// cliente). El modo lo puede cambiar el servidor (Contado + BCV pasa a general, el cliente especial también) y la
  /// app se queda con el que devuelve, como las casillas del POS web.
  String? modoDescuento;
  bool automatico = false;
  double? desc1Pct;
  double? desc2Pct;

  /// Cuántas veces se cambió el cliente y cuántas ya vio el servidor: el cliente especial cambia el modo solo al
  /// elegirlo (`especialDelCliente`).
  int _clientesElegidos = 0;
  int _clientesVistos = 0;

  /// Cuántas veces se cambió la negociación y cuántas ya vio el servidor: Contado + BCV pasa a «general» al LLEGAR, como
  /// la web (`negociacionGeneral` corre al cambiarla), y después se puede pasar a «Por producto» (30 oct 2026).
  int _negociacionesElegidas = 0;
  int _negociacionesVistas = 0;

  Map<String, dynamic>? carrito;
  bool calculando = false;
  String? errorCarrito;
  Timer? _temporizador;
  int _calculo = 0;

  // La venta: los pagos, si lo de más queda como saldo del cliente y la venta hecha.
  final pagos = <PagoPos>[];
  bool anticipo = false;
  bool abriendoCaja = false;
  Map<String, dynamic>? ventaHecha;

  /// La clave de este envío (29 oct 2026, `App\PosApp\EnvioUnico` del servidor): la MISMA en cada reintento, también
  /// al seguir el borrador. Con internet malo, un envío que sí llegó puede perder su respuesta; al reintentarlo, el
  /// servidor contesta lo de la primera vez en vez de guardar otro pedido u otra venta. Cambia cuando un envío sale bien.
  String claveEnvio = nuevoUuid();

  /// Lo que dijo el servidor de un envío que ya estaba guardado y al que se le cambió algo después (`aviso`): lo cambiado
  /// no entró. Null si no.
  String? avisoEnvio;

  /// Lo que el cobro tiene que decir una vez (Cashea volvió a su tope o subió a su piso): la pantalla lo enseña y lo
  /// borra.
  String? avisoCobro;

  // ── El borrador (29 oct 2026) ──

  /// El de este pedido, cotización o solicitud; null en la venta o sin sesión.
  final Borrador? borrador;

  /// Ya se contestó «¿lo sigues?» (o no había nada que preguntar): desde aquí, cada cambio se guarda.
  bool _borradorListo = false;

  /// Hay algo guardado de este formulario: si se vacía (al cambiar de tienda), se borra.
  bool _hayGuardado = false;

  /// Ya se envió: no se guarda nada más.
  bool _enviado = false;

  /// El `inicio` que se ve es el que se guardó con el borrador: sin red, el del servidor no llegó.
  bool inicioDelBorrador = false;

  /// La tienda del borrador, para mirarla contra las del usuario cuando llegue el `inicio` del servidor.
  int? _tiendaDelBorrador;

  /// Se siguió un borrador: su negociación es la que eligió el vendedor (no la de por defecto) y, al cargar, se pide el
  /// carrito.
  bool _restaurado = false;
  bool _calcularAlCargar = false;

  /// Lo que la pantalla tiene que decir una vez del borrador (que su tienda ya no es de las del usuario).
  String? avisoBorrador;

  String get nombre => aTexto(inicio?['nombre']);
  List<Map<String, dynamic>> get ubicaciones => aListaDeMapas(inicio?['ubicaciones']);
  bool get cambiaUbicacion => aBool(inicio?['cambia_ubicacion']);
  String get nombreUbicacion => aTexto(ubicaciones.where((u) => aInt(u['id']) == ubicacion).firstOrNull?['nombre']);

  /// El «+» del buscador de clientes (`customer.create`, como el del POS web) y edición rápida desde la ficha.
  bool get puedeCrearCliente => aBool(inicio?['puede_crear_cliente']);
  bool get puedeEditarCliente => aBool(inicio?['puede_editar_cliente']);
  bool get clienteEsGenerico {
    final c = cliente;
    if (c == null) return false;
    return aBool(c['generico']) || aInt(c['is_default']) == 1 || aTexto(c['contact_type']) == 'default';
  }
  bool get esMaterial => tipo == 'pop' || tipo == 'comodato';
  /// El pedido y la cotización.
  bool get esPedido => tipo == 'pedido' || tipo == 'cotizacion';
  bool get esCotizacion => tipo == 'cotizacion';
  /// Cantidad de pedidos de clientes (Revisión gratis) pendientes en la tienda activa del POS.
  int pedidosClientesPendientes = 0;

  /// Carga el conteo de pedidos de clientes (Revisión gratis) pendientes en la tienda activa.
  Future<void> cargarConteoPedidosClientes() async {
    if (!esVenta || facturando || ubicacion <= 0 || modoOffline) {
      if (pedidosClientesPendientes != 0) {
        pedidosClientesPendientes = 0;
        notifyListeners();
      }
      return;
    }
    try {
      final r = await api.get(
        '/pos/pedidos-clientes',
        query: {
          'location_id': '$ubicacion',
          'desde_pos': '1',
          'solo_conteo': '1',
        },
      );
      if (r['ok'] == true) {
        pedidosClientesPendientes = aInt(r['pendientes']);
        notifyListeners();
      }
    } catch (_) {
      // Silencioso: no bloquear el POS si el servidor aún no expone esta ruta o sin señal.
    }
  }

  void actualizarConteoPedidosClientes(int n) {
    final limpio = n < 0 ? 0 : n;
    if (pedidosClientesPendientes == limpio) return;
    pedidosClientesPendientes = limpio;
    notifyListeners();
  }

  /// Monta en el POS de la tienda un pedido de cliente venido del portal de Revisión gratis.
  /// Devuelve la cantidad de productos agregados y si se pudo asignar la ficha del cliente.
  ({int agregados, bool clienteAsignado}) montarPedidoCliente(Map<String, dynamic> datos) {
    final cli = aMapa(datos['cliente']);
    var clienteAsignado = false;
    if (cli.isNotEmpty && aInt(cli['id']) > 0) {
      cliente = cli;
      clienteAsignado = true;
    }
    final pedInfo = aMapa(datos['pedido']);
    if (nota.trim().isEmpty && aTexto(pedInfo['nota']).trim().isNotEmpty) {
      nota = aTexto(pedInfo['nota']).trim();
    }
    var agregados = 0;
    for (final it in aListaDeMapas(datos['items'])) {
      final prodMap = aMapa(it['producto']);
      final vid = aInt(prodMap['variation_id'] ?? it['variation_id']);
      if (vid <= 0) continue;
      final cant = aNum(it['cantidad']);
      final qty = cant > 0 ? cant : 1.0;
      final existente = lineas.where((l) => l.producto.variationId == vid).firstOrNull;
      if (existente != null) {
        existente.cantidad += qty;
      } else {
        final prod = ProductoPos.desde(prodMap.isNotEmpty
            ? prodMap
            : {
                'variation_id': vid,
                'product_id': aInt(it['product_id']),
                'nombre': aTexto(it['nombre']),
                'sku': aTexto(it['sku']),
              });
        lineas.add(LineaPos(prod, qty)..negociacionMoneda = moneda == 'bcv' ? 'bcv' : 'divisa');
      }
      agregados++;
    }
    notifyListeners();
    if (conCarrito && lineas.isNotEmpty) {
      _cambioDelCarrito();
    }
    return (agregados: agregados, clienteAsignado: clienteAsignado);
  }

  /// Pide al servidor los datos enriquecidos del pedido del portal (`montar-datos`), lo monta en el carrito
  /// y lo marca como atendido (`marcar-montado`, lo cual refresca en vivo la ficha en el chat).
  Future<void> _cargarPedidoClientePortal() async {
    if (_yaMontoPedidoPortal || pedidoClientePortalId <= 0 || ubicacion <= 0) return;
    _yaMontoPedidoPortal = true;
    cargandoPedidoPortal = true;
    notifyListeners();
    try {
      final r = exigirExito(await api.get(
        '/pos/pedidos-clientes/$pedidoClientePortalId/montar-datos',
        query: {'location_id': '$ubicacion'},
      ));
      final datos = aMapa(r['datos']);
      final pedInfo = aMapa(datos['pedido']);
      final codigo = aTexto(pedInfo['codigo']).trim().isEmpty ? '#$pedidoClientePortalId' : aTexto(pedInfo['codigo']).trim();
      final cliNom = aTexto(pedInfo['cliente_nombre']).trim().isEmpty
          ? aTexto(aMapa(datos['contact'])['name']).trim()
          : aTexto(pedInfo['cliente_nombre']).trim();
      final res = montarPedidoCliente(datos);
      if (res.agregados == 0) {
        avisoBorrador = 'Este pedido no tiene productos disponibles para montar.';
        return;
      }
      try {
        final mr = await api.post(
          '/pos/pedidos-clientes/$pedidoClientePortalId/marcar-montado',
          {'location_id': '$ubicacion'},
        );
        if (mr['ok'] == true) {
          actualizarConteoPedidosClientes(aInt(mr['pendientes']));
        }
      } catch (_) {}
      final avisoCliente = res.clienteAsignado
          ? ''
          : (cliNom.isEmpty ? ' (selecciona al cliente por C.I.)' : ' (cliente $cliNom sin ficha enlazada: búscalo por C.I.)');
      avisoBorrador = 'Pedido $codigo montado en el POS (${res.agregados} producto${res.agregados == 1 ? '' : 's'})$avisoCliente.';
    } on ApiError catch (e) {
      avisoBorrador = e.sinRed ? '${e.avisoCorto}: no se pudo cargar el pedido del cliente.' : e.mensaje;
    } catch (e) {
      avisoBorrador = e.toString();
    } finally {
      cargandoPedidoPortal = false;
      notifyListeners();
    }
  }

  bool get esVenta => tipo == 'venta';

  /// Los tres con el carrito que calcula el servidor.
  bool get conCarrito => esPedido || esVenta;

  /// Facturar un pedido: lo que trajo `pos/inicio` de él (`folio`, `bloqueado`, `material`, `puede_credito`…).
  bool get facturando => esVenta && pedidoId > 0;
  bool get desdeCotizacion => tipo == 'pedido' && desdeCotizacionId > 0;
  bool get editandoCotizacion => tipo == 'cotizacion' && editarCotizacionId > 0;
  bool get montandoPedidoPortal => esVenta && pedidoClientePortalId > 0;
  bool cargandoPedidoPortal = false;
  bool _yaMontoPedidoPortal = false;
  Map<String, dynamic> get cotizacionOrigen => aMapa(inicio?['cotizacion']);
  String get folioCotizacion => aTexto(cotizacionOrigen['folio']);
  Map<String, dynamic> get pedido => aMapa(inicio?['pedido']);
  String get folio => aTexto(pedido['folio']);

  /// Autorizado y sin ser Admin: se cobra lo que aprobó el gerente, sin tocar el descuento de la factura.
  bool get bloqueado => aBool(pedido['bloqueado']);

  /// `pop` o `comodato`: se factura en 0, sin cobro.
  String? get materialPedido => aTexto(pedido['material']).isEmpty ? null : aTexto(pedido['material']);

  /// «Totalizar Pedido» del POS web: la factura a crédito, sin cobrar (`pos.boton_venta_credito`).
  bool get puedeCredito => aBool(pedido['puede_credito']);

  /// El pedido tal como quedó después de facturarlo (`folio`, `estado`).
  Map<String, dynamic>? pedidoFacturado;

  /// La caja del usuario (`abierta`, `ubicacion`, `desde`): sin ella no se vende.
  Map<String, dynamic> get caja => aMapa(inicio?['caja']);
  bool get cajaAbierta => !esVenta || aBool(caja['abierta']);

  /// El cobro que calculó el servidor con el carrito (`pagos`, `pagado`, `faltante`, `bloqueos`…).
  Map<String, dynamic> get cobro => aMapa(carrito?['cobro']);
  List<Map<String, dynamic>> get metodos => aListaDeMapas(cobro['metodos']);
  List<Map<String, dynamic>> get puntos => aListaDeMapas(cobro['puntos']);
  Map<String, dynamic>? metodoDe(String clave) => metodos.where((m) => aTexto(m['clave']) == clave).firstOrNull;

  /// El pago tal como lo calculó el servidor (`usd`, `tasa`), o null si aún no llegó o no cuenta (monto 0).
  Map<String, dynamic>? pagoCalculado(PagoPos p) {
    final i = pagos.indexOf(p);
    return aListaDeMapas(cobro['pagos']).where((c) => aInt(c['indice']) == i).firstOrNull;
  }

  // ── Cashea (0.9.36, el cobro del POS web: `pos.js`, «VENTA CASHEA», y `App\Ventas\VentaCashea`) ──

  /// Lo que el servidor dice de Cashea en este cobro (`cobro.cashea`): el método, si se puede elegir y por qué no, lo
  /// más y lo menos que financia, lo propuesto, lo que financia y la inicial. Null si no lo manda (un servidor de antes,
  /// o la tienda no cobra con Cashea): entonces Cashea es un método más, como hasta la 0.9.35, y lo que no valga lo dice
  /// `store()` al finalizar.
  Map<String, dynamic>? get cashea {
    final c = cobro['cashea'];
    return c is Map<String, dynamic> && aTexto(c['metodo']).isNotEmpty ? c : null;
  }

  /// ¿Es Cashea ese método? Solo lo sabe el servidor: sin `cobro.cashea`, ninguno lo es.
  bool esCashea(String metodo) => metodo.isNotEmpty && metodo == aTexto(cashea?['metodo']);

  /// Se puede elegir: tienda de contado y todas las líneas a su precio Cashea.
  bool get casheaDisponible => aBool(cashea?['disponible']);

  /// Por qué no se puede (los textos de la web: «Aceite» no tiene precio Cashea en PD1, la tienda vende a crédito…).
  List<String> get motivosCashea => [
        for (final m in (cashea?['motivos'] is List ? cashea!['motivos'] as List : const [])) aTexto(m),
      ].where((t) => t.trim().isNotEmpty).toList();

  /// La fila Cashea de la venta (una sola: el tope se mide sobre la suma), o null.
  PagoPos? get pagoCashea => pagos.where((p) => esCashea(p.metodo)).firstOrNull;

  /// Lo más y lo menos que financia Cashea, en $ (60 y 10 % del total, a centavos), y sus porcentajes.
  double get casheaMaximo => aNum(cashea?['maximo']);
  double get casheaMinimo => aNum(cashea?['minimo']);
  int get casheaPctMaximo => cashea?['pct_maximo'] != null ? aInt(cashea!['pct_maximo']) : pctDelTotal(casheaMaximo);
  int get casheaPctMinimo => cashea?['pct_minimo'] != null ? aInt(cashea!['pct_minimo']) : pctDelTotal(casheaMinimo);

  /// Qué parte del total es `usd`, en un % redondeado (para enseñarlo: la cuenta es del servidor).
  int pctDelTotal(double usd) {
    final total = aNum(cobro['total']);
    return total > 0 ? (usd / total * 100).round() : 0;
  }

  /// Lo que financia Cashea y la inicial del cliente según el último cálculo, en $.
  double get casheaFinancia => aNum(cashea?['financia']);
  double get casheaInicial => aNum(cashea?['inicial']);

  /// Un monto en $ en la moneda de `metodo` (Bs a la tasa de la venta), a centavos.
  double _enMoneda(String metodo, double usd) {
    final v = metodoDe(metodo)?['en_bs'] == true ? usd * aNum(cobro['tasa']) : usd;
    return (v * 100).round() / 100;
  }

  /// Lo que vale `monto` (en la moneda de `metodo`) en $.
  double _enDolares(String metodo, double monto) {
    if (metodoDe(metodo)?['en_bs'] != true) return monto;
    final tasa = aNum(cobro['tasa']);
    return tasa > 0 ? monto / tasa : 0;
  }

  /// Lo que la fila Cashea toma al elegirla: lo propuesto por el servidor (el 60 % del total), en su moneda.
  double? _propuestaCashea(String metodo) {
    final c = cashea;
    if (c == null) return null;
    final usd = c['propuesto'] != null ? aNum(c['propuesto']) : aNum(c['maximo']);
    return usd > 0 ? _enMoneda(metodo, usd) : null;
  }

  /// La inicial «sin tocar» sigue a Cashea: con UNA fila más que puso la app (la que abrió el cobro con lo que faltaba),
  /// esa fila es el total menos lo que financia Cashea, o el total entero si ya no hay Cashea. Una fila que el cajero
  /// escribió no se toca.
  void _seguirInicial() {
    final otras = pagos.where((p) => !esCashea(p.metodo)).toList();
    if (otras.length != 1 || !otras.first.auto || cobro.isEmpty) return;
    final c = pagoCashea;
    final financia = c == null ? 0.0 : _enDolares(c.metodo, c.monto ?? 0);
    final resto = ((aNum(cobro['total']) - financia) * 100).round() / 100;
    final o = otras.first;
    o.monto = resto > 0 ? _enMoneda(o.metodo, resto) : null;
    o.version++;
  }

  /// Al teclear el monto de la fila Cashea: si pasa del tope (con un centavo de tolerancia, `cashea_pasa_del_tope`),
  /// vuelve al tope y lo dice en ese momento, como `cashea_recortar_al_tope` de la web.
  void _recortarCashea(PagoPos p) {
    final tope = casheaMaximo;
    if (tope <= 0 || p.monto == null) return;
    if ((_enDolares(p.metodo, p.monto!) * 100).round() <= (tope * 100).round() + 1) return;
    p.monto = _enMoneda(p.metodo, tope);
    p.version++;
    avisoCobro = 'Cashea financia como máximo el $casheaPctMaximo % (${usd(tope)}): el cliente da el resto de inicial.';
  }

  /// Al salir del campo de la fila Cashea (nunca al teclear: el «5» de «50» quedaría debajo): por debajo del piso, sube
  /// al piso y lo dice, como `cashea_subir_al_minimo` de la web. Un monto vacío o en 0 lo dice el servidor.
  void alSalirDelMonto(PagoPos p) {
    if (!esCashea(p.metodo) || !pagos.contains(p)) return;
    final piso = casheaMinimo;
    final m = p.monto;
    if (piso <= 0 || m == null || m <= 0) return;
    if ((_enDolares(p.metodo, m) * 100).round() >= (piso * 100).round() - 1) return;
    p.monto = _enMoneda(p.metodo, piso);
    p.version++;
    avisoCobro = 'Cashea financia como mínimo el $casheaPctMinimo % (${usd(piso)}): baja la inicial o cobra sin Cashea.';
    _seguirInicial();
    _cambioDelCarrito();
  }

  /// Si cambió el total, la fila Cashea vuelve a lo propuesto del total nuevo y la inicial «sin tocar» la sigue. Devuelve
  /// si cambió algo: el cobro hay que volver a pedirlo con ella.
  bool _casheaAlTotal() {
    final p = pagoCashea;
    final antes = p?.casheaTotal;
    if (p == null || antes == null || cobro.isEmpty) return false;
    final total = aNum(cobro['total']);
    if ((total - antes).abs() < 0.005) return false;
    p.monto = _propuestaCashea(p.metodo);
    p.casheaTotal = total;
    p.version++;
    _seguirInicial();
    return true;
  }

  /// Si la venta tiene una única fila de pago automática (`auto`) y no coincide con el nuevo total, la ajusta en su moneda.
  bool _autoPagoAlTotal() {
    if (!esVenta || pagoCashea != null || pagos.length != 1 || cobro.isEmpty) return false;
    final p = pagos.first;
    if (!p.auto || metodoDe(p.metodo) == null) return false;
    final totalCobro = aNum(cobro['total']);
    if (totalCobro <= 0) return false;
    final esperado = _enMoneda(p.metodo, totalCobro);
    if ((esperado - (p.monto ?? 0)).abs() < 0.01) return false;
    p.monto = esperado;
    p.version++;
    return true;
  }

  bool get negociacionVisible => aBool(aMapa(inicio?['negociacion'])['visible']);

  /// Las casillas del contado que manda el servidor (`negociacion.modalidades`); sin ellas (uno de antes), las de la web.
  List<Map<String, dynamic>> get modalidades {
    final m = aListaDeMapas(aMapa(inicio?['negociacion'])['modalidades']);
    return m.isNotEmpty ? m : modalidadesDeLaWeb;
  }

  /// La casilla que se abre con Crédito (`negociacion.modalidades_credito`, 7 nov 2026: «Oficina», que aprueba
  /// Dirección y se entrega en Predespacho). Un servidor de antes no la manda, ni la guardaría: entonces no sale.
  List<Map<String, dynamic>> get modalidadesCredito => aListaDeMapas(aMapa(inicio?['negociacion'])['modalidades_credito']);

  /// Las casillas de la condición elegida.
  List<Map<String, dynamic>> get modalidadesDeLaCondicion => condicion == 'credito' ? modalidadesCredito : modalidades;

  /// ¿Esa clave es de esa condición? Sin el inicio (un borrador de antes), las de la web y la del crédito conocida.
  bool _modalidadDe(String cond, String clave) {
    if (clave.isEmpty) return false;
    final lista = cond == 'credito'
        ? (inicio == null ? const <Map<String, dynamic>>[{'clave': 'credito_oficina'}] : modalidadesCredito)
        : (inicio == null ? modalidadesDeLaWeb : modalidades);
    return lista.any((m) => aTexto(m['clave']) == clave);
  }

  /// El nombre de la modalidad elegida («Contado oficina», «Crédito oficina»), o vacío.
  String get nombreModalidad => modalidad.isEmpty
      ? ''
      : aTexto(([...modalidades, ...modalidadesCredito].where((m) => aTexto(m['clave']) == modalidad).firstOrNull ??
              (modalidad == 'credito_oficina' ? const <String, dynamic>{'nombre': 'Crédito oficina'} : const <String, dynamic>{}))['nombre']);

  /// La negociación como la rotula la web: la modalidad, o Contado / Crédito.
  String get etiquetaNegociacion => nombreModalidad.isNotEmpty ? nombreModalidad : (condicion == 'contado' ? 'Contado' : 'Crédito');

  bool get esMixta => moneda == 'mixta';

  double get tramoBcv {
    final tr = carrito?['tramos'];
    if (tr is Map) return aNum(aMapa(tr)['bcv']);
    return lineas
        .where((l) => l.negociacionMoneda == 'bcv' && aTexto(l.calculada?['error']).isEmpty)
        .fold<double>(0, (a, l) => a + aNum(l.calculada?['total']));
  }

  double get tramoDivisa {
    final tr = carrito?['tramos'];
    if (tr is Map) return aNum(aMapa(tr)['divisa']);
    return lineas
        .where((l) => l.negociacionMoneda != 'bcv' && aTexto(l.calculada?['error']).isEmpty)
        .fold<double>(0, (a, l) => a + aNum(l.calculada?['total']));
  }

  /// Crédito oficina (7 nov 2026, `App\Pedidos\CreditoOficina`): el pedido no pasa por el gerente ni por la verificación
  /// de negociación, lo aprueba Dirección, y el cliente lo retira en la oficina.
  bool get creditoOficina => condicion == 'credito' && modalidad == 'credito_oficina';

  /// Prepagado y Contado oficina piden su cobro en CxC2 al agendar el pedido (`App\Pedidos\CobroAnticipado`).
  bool get modalidadConCobro => modalidad == 'prepagado' || modalidad == 'contado_oficina';

  /// El panel de descuentos como lo calculó el servidor (`modos`, `modo`, `desc1`, `especial`, `pronto_pago`…).
  Map<String, dynamic> get descuentos => aMapa(carrito?['descuentos']);
  bool get puedeDescuento => aBool(inicio?['puede_descuento']);
  bool get puedeDias => aBool(inicio?['puede_dias']);

  /// Configuración de «Impuesto del pedido(+)» que manda `pos/inicio` (`habilitado`, `defecto`, `opciones`).
  Map<String, dynamic> get configImpuesto => aMapa(inicio?['impuesto']);
  List<Map<String, dynamic>> get opcionesImpuesto => aListaDeMapas(configImpuesto['opciones']);
  bool get impuestoHabilitado => !esMaterial && materialPedido == null && aBool(configImpuesto['habilitado']) && opcionesImpuesto.isNotEmpty;
  Map<String, dynamic> get impuestoCalculado => aMapa(carrito?['impuesto']);
  double get unidades => lineas.fold<double>(0, (a, l) => a + l.cantidad);
  double get costoTotal => lineas.fold<double>(0, (a, l) => a + (l.producto.costo ?? 0) * l.cantidad);

  /// El total del pedido según el servidor, o null mientras no ha llegado el cálculo de lo que hay ahora.
  double? get total => carrito == null || calculando ? null : aNum(carrito!['total']);

  /// Para el aviso «Pedido sin descuento» (29 oct 2026, Marcos; 6a7a899c de la web): el pedido no lleva ningún
  /// descuento, ni Desc.1 (`descuento.monto`) ni Desc.2 (`dto2.pct`) en sus líneas, ni el de la factura
  /// (`descuento.pct`). Se mira el carrito del servidor, que ya los trae recortados como los guarda `store()`. Sin
  /// carrito no se sabe: false, para no estorbar.
  bool get sinDescuento {
    final c = carrito;
    if (c == null) return false;
    final enLineas = aListaDeMapas(c['lineas'])
        .where((l) => aTexto(l['error']).isEmpty)
        .any((l) => aNum(aMapa(l['descuento'])['monto']) > 0 || aNum(aMapa(l['dto2'])['pct']) > 0);
    return !enLineas && aNum(aMapa(c['descuento'])['pct']) <= 0;
  }

  @override
  void dispose() {
    _temporizador?.cancel();
    // Al cerrar la pantalla sin enviar, lo pendiente se guarda ya: no se espera al temporizador.
    final b = borrador;
    if (b != null) {
      if (_borradorListo && !_enviado && hayAlgoQueGuardar) unawaited(b.guardar(paraBorrador()));
      b.cerrar();
    }
    super.dispose();
  }

  // ── El borrador ──

  /// Solo si vale la pena: un cliente, un producto o la nota (la tienda sola no es un borrador).
  bool get hayAlgoQueGuardar => cliente != null || lineas.isNotEmpty || nota.trim().isNotEmpty;

  /// Lo que se guarda: lo que eligió el vendedor, nunca un precio ni el carrito (los calcula el servidor). Lleva el
  /// `inicio` para poder pintar la pantalla sin red.
  Map<String, dynamic> paraBorrador() => {
        if (inicio != null) 'inicio': inicio,
        'ubicacion': ubicacion,
        'cliente': cliente,
        // El cliente especial cambia el modo solo cuando el servidor lo ve recién elegido: si aún no lo vio, al seguir
        // se le avisa.
        'cliente_nuevo': _clientesElegidos != _clientesVistos,
        'lineas': [for (final l in lineas) l.paraBorrador()],
        'nota': nota,
        'condicion': condicion,
        'moneda': moneda,
        'modalidad': modalidad,
        'negociacion_nueva': _negociacionesElegidas != _negociacionesVistas,
        'dias': dias,
        'descuento_pct': descuentoPct,
        'tax_rate_id': taxRateId,
        'modo_descuento': modoDescuento,
        'automatico': automatico,
        'desc1_pct': desc1Pct,
        'desc2_pct': desc2Pct,
        if (tipo == 'comodato') ...{
          'comodato_plazo': comodatoPlazo,
          if (comodatoRetorno != null) 'comodato_retorno': _isoFecha(comodatoRetorno!),
        },
        // La del envío: si el pedido llegó y se perdió la respuesta, seguirlo y reenviarlo no lo duplica.
        'clave_envio': claveEnvio,
      };

  /// El borrador guardado, si hay y no caducó. Sin él, desde ya cada cambio se guarda; con él, después de
  /// [seguirBorrador] o [descartarBorrador].
  Future<Map<String, dynamic>?> leerBorrador() async {
    final b = await borrador?.leer();
    if (b == null) _borradorListo = true;
    return b;
  }

  /// «Seguir»: lo guardado tal cual. El `inicio` guardado pinta la pantalla hasta que llega el del servidor, y el
  /// carrito se vuelve a pedir al cargar: si un producto o el cliente ya no valen, lo dice el servidor, como siempre.
  void seguirBorrador(Map<String, dynamic> b) {
    final i = b['inicio'];
    if (inicio == null && i is Map<String, dynamic>) {
      inicio = i;
      inicioDelBorrador = true;
    }
    ubicacion = aInt(b['ubicacion']);
    _tiendaDelBorrador = ubicacion;
    final c = b['cliente'];
    cliente = c is Map<String, dynamic> && c.isNotEmpty
        ? c
        : (clienteInicial != null && clienteInicial!.isNotEmpty ? PosOffline.normalizarClienteParaPos(clienteInicial!) : null);
    if (aBool(b['cliente_nuevo'])) _clientesElegidos = _clientesVistos + 1;
    lineas
      ..clear()
      ..addAll(aListaDeMapas(b['lineas']).map(LineaPos.desdeBorrador).whereType<LineaPos>());
    nota = aTexto(b['nota']);
    final cond = aTexto(b['condicion']);
    if (cond == 'contado' || cond == 'credito') condicion = cond;
    final mon = aTexto(b['moneda']);
    if (mon == 'divisa' || mon == 'bcv' || mon == 'mixta') moneda = mon;
    modalidad = _modalidadDe(condicion, aTexto(b['modalidad'])) ? aTexto(b['modalidad']) : '';
    if (aBool(b['negociacion_nueva'])) _negociacionesElegidas = _negociacionesVistas + 1;
    dias = b['dias'] == null ? null : aInt(b['dias']);
    descuentoPct = aNum(b['descuento_pct']);
    final tax = aInt(b['tax_rate_id']);
    taxRateId = tax > 0 ? tax : null;
    modoDescuento = aTexto(b['modo_descuento']).isEmpty ? null : aTexto(b['modo_descuento']);
    automatico = aBool(b['automatico']);
    desc1Pct = aNumONulo(b['desc1_pct']);
    desc2Pct = aNumONulo(b['desc2_pct']);
    final plazoB = aTexto(b['comodato_plazo']);
    if (plazoB.isNotEmpty) comodatoPlazo = plazoB;
    final retB = aTexto(b['comodato_retorno']);
    comodatoRetorno = retB.isNotEmpty ? DateTime.tryParse(retB) : null;
    final clave = aTexto(b['clave_envio']);
    if (clave.isNotEmpty) claveEnvio = clave;
    _restaurado = true;
    _calcularAlCargar = true;
    _borradorListo = true;
    _hayGuardado = true;
    notifyListeners();
  }

  /// «Empezar otro»: fuera lo guardado (la pantalla no espera a que se borre del disco).
  void descartarBorrador() {
    _borradorListo = true;
    _hayGuardado = false;
    final b = borrador;
    if (b != null) unawaited(b.descartar());
  }

  /// A cada cambio, medio segundo después (los cambios seguidos se juntan). Si ya no queda nada, lo guardado se borra:
  /// no se ofrece un borrador vacío.
  void _guardarBorrador() {
    final b = borrador;
    if (b == null || !_borradorListo || _enviado) return;
    if (hayAlgoQueGuardar) {
      _hayGuardado = true;
      b.guardarPronto(paraBorrador);
    } else if (_hayGuardado) {
      _hayGuardado = false;
      unawaited(b.descartar());
    }
  }

  /// Enviado: lo guardado sobra, y ya no se guarda nada más.
  void _olvidarBorrador() {
    _enviado = true;
    final b = borrador;
    if (b == null) return;
    unawaited(b.descartar());
    b.cerrar();
  }

  /// La nota (se escribe en «Revisar»): no cambia el carrito, pero va al borrador.
  void cambiarNota(String t) {
    nota = t;
    _guardarBorrador();
  }

  /// «Reintentar» del catálogo. Si lo que se ve es el `inicio` del borrador (sin red), primero el del servidor.
  Future<void> reintentar() => inicioDelBorrador ? cargar() : buscar(termino);

  Future<void> cargar() async {
    try {
      final r = exigirExito(await api.get('/pos/inicio', query: {
        'tipo': tipo,
        if (facturando) 'pedido': '$pedidoId',
        if (desdeCotizacion) 'desde_cotizacion': '$desdeCotizacionId',
        if (editandoCotizacion) 'editar_cotizacion': '$editarCotizacionId',
      }));
      await _aplicarInicio(r);
      return;
    } on ApiError catch (e) {
      if (inicioDelBorrador && e.sinRed) {
        if (!esVenta && colaPedidos != null && miId > 0 && ubicacion > 0) {
          final localCat = await PosOffline.consultarProductosPos(
            usuarioId: miId,
            ubicacion: ubicacion,
            termino: termino,
            filtroCategoria: filtroCategoria,
            filtroReferencia: filtroReferencia,
            filtroMarca: filtroMarca,
            fv: filtroVehiculo,
            soloPromociones: soloPromociones,
            esMaterial: esMaterial,
          );
          if (localCat != null) {
            modoOffline = true;
            if (localCat.guardadoEn.isNotEmpty) guardadoOfflineEn = localCat.guardadoEn;
            resultados = localCat.productos;
            pagina = localCat.pagina;
            hayMas = localCat.hayMas;
            errorBusqueda = null;
            error = null;
            if (_calcularAlCargar && conCarrito && lineas.isNotEmpty) {
              _calcularAlCargar = false;
              await recalcular();
            } else {
              notifyListeners();
            }
            return;
          }
        }
        // Sin red, con el `inicio` del borrador y sin catálogo local: se ve lo guardado, y el catálogo dice que no hay conexión.
        errorBusqueda = 'Sin conexión: no se pudo buscar.';
      } else if (e.sinRed && !esVenta && !desdeCotizacion && !editandoCotizacion && colaPedidos != null && miId > 0) {
        final sint = await PosOffline.leerInicioCache(miId, tipo) ??
            await PosOffline.sintetizarInicio(
              usuarioId: miId,
              tipo: tipo,
              ubicacionPreferida: ubicacionInicial,
            );
        if (sint != null) {
          await _aplicarInicio(sint);
          return;
        }
        if (inicioDelBorrador) {
          inicio = null;
          inicioDelBorrador = false;
        }
        error = '${e.avisoCorto}. Inténtalo de nuevo.';
      } else {
        if (inicioDelBorrador) {
          inicio = null;
          inicioDelBorrador = false;
        }
        error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
      }
      notifyListeners();
    }
  }

  Future<void> _aplicarInicio(Map<String, dynamic> r) async {
    inicio = r;
    inicioDelBorrador = false;
    modoOffline = esRespuestaOffline(r);
    guardadoOfflineEn = fechaRespuestaOffline(r);
    if (!modoOffline && !esVenta && !facturando && colaPedidos != null && miId > 0) {
      unawaited(PosOffline.guardarInicioCache(miId, tipo, r));
    }
    ubicacion = aInt(r['ubicacion']);
    if (modoOffline && !esVenta && colaPedidos != null && miId > 0 && CatalogoOffline.instancia.listoParaConsultar) {
      try {
        final resumenes = await CatalogoOffline.instancia.listarResumenes(miId);
        if (ubicacionInicial > 0 && resumenes.containsKey(ubicacionInicial) && ubicaciones.any((u) => aInt(u['id']) == ubicacionInicial)) {
          ubicacion = ubicacionInicial;
        } else if (!resumenes.containsKey(ubicacion) && cambiaUbicacion && resumenes.isNotEmpty) {
          final compat = ubicaciones.where((u) => resumenes.containsKey(aInt(u['id']))).firstOrNull;
          if (compat != null) ubicacion = aInt(compat['id']);
        }
      } catch (_) {}
    }
    final tienda = _tiendaDelBorrador;
    _tiendaDelBorrador = null;
    if (productosIniciales.isNotEmpty) {
      if (ubicacionInicial > 0 && ubicacionInicial != ubicacion) {
        if (cambiaUbicacion && ubicaciones.any((u) => aInt(u['id']) == ubicacionInicial)) {
          ubicacion = ubicacionInicial;
        } else {
          avisoBorrador = 'Tu tienda asignada es otra: revisa la disponibilidad de los productos agregados.';
        }
      }
      lineas
        ..clear()
        ..addAll([for (final p in productosIniciales) LineaPos(p, 1)]);
      _calcularAlCargar = true;
    } else if (tienda != null && tienda != ubicacion) {
      if (cambiaUbicacion && ubicaciones.any((u) => aInt(u['id']) == tienda)) {
        ubicacion = tienda;
      } else {
        // La tienda del borrador ya no es de las suyas: el catálogo, los precios y los clientes son de cada tienda,
        // así que se vacía como al cambiar de tienda.
        lineas.clear();
        cliente = clienteInicial != null && clienteInicial!.isNotEmpty ? PosOffline.normalizarClienteParaPos(clienteInicial!) : null;
        carrito = null;
        avisoBorrador = 'La tienda de lo que tenías a medias ya no está entre las tuyas: se vació, como al cambiar de tienda.';
        _guardarBorrador();
      }
    }
    // La venta arranca con el cliente genérico, como el POS; en otros tipos, respeta clienteInicial si aún no se eligió cliente.
    if (esVenta && cliente == null && r['cliente_generico'] != null && !facturando) {
      cliente = aMapa(r['cliente_generico']);
    } else if (!esVenta && cliente == null && clienteInicial != null && clienteInicial!.isNotEmpty) {
      cliente = PosOffline.normalizarClienteParaPos(clienteInicial!);
    }
    final n = aMapa(r['negociacion']);
    // La de por defecto; la de un borrador es la que eligió el vendedor.
    if (!_restaurado) {
      if (aTexto(n['condicion']).isNotEmpty) condicion = aTexto(n['condicion']);
      if (aTexto(n['moneda']).isNotEmpty) moneda = aTexto(n['moneda']);
      final defTax = aInt(aMapa(r['impuesto'])['defecto']);
      if (defTax > 0) taxRateId = defTax;
    } else if (taxRateId != null && impuestoHabilitado && !opcionesImpuesto.any((o) => aInt(o['id']) == taxRateId)) {
      taxRateId = null;
    }
    if (facturando) {
      _cargarPedido(aMapa(r['pedido']));
      error = null;
      notifyListeners();
      return;
    }
    if ((desdeCotizacion || editandoCotizacion) && r['cotizacion'] is Map) {
      _cargarCotizacion(aMapa(r['cotizacion']));
      _calcularAlCargar = true;
    }
    if (montandoPedidoPortal && !_yaMontoPedidoPortal && ubicacionInicial > 0 && ubicacionInicial != ubicacion) {
      final cajaLoc = aInt(caja['ubicacion']);
      if ((!cajaAbierta || cajaLoc <= 0 || cajaLoc == ubicacionInicial) &&
          (cambiaUbicacion || !cajaAbierta) &&
          ubicaciones.any((u) => aInt(u['id']) == ubicacionInicial)) {
        ubicacion = ubicacionInicial;
      }
    }
    error = null;
    notifyListeners();
    if (_calcularAlCargar) {
      _calcularAlCargar = false;
      // Lo restaurado: el carrito se vuelve a pedir al servidor, como al cambiar algo.
      if (conCarrito && lineas.isNotEmpty) _cambioDelCarrito();
    }
    if (montandoPedidoPortal && !_yaMontoPedidoPortal && cajaAbierta) {
      await _cargarPedidoClientePortal();
    }
    await buscar('');
    unawaited(cargarConteoPedidosClientes());
  }

  /// El pedido que se factura, como lo carga el POS web con `?so_id=` (`auto_so_data` y sus líneas): su cliente, su
  /// negociación y sus días, su nota y cada línea con lo que queda por facturar. El descuento de la factura es el suyo.
  void _cargarPedido(Map<String, dynamic> p) {
    cliente = aMapa(p['cliente']);
    if (aTexto(p['condicion']).isNotEmpty) condicion = aTexto(p['condicion']);
    if (aTexto(p['moneda']).isNotEmpty) moneda = aTexto(p['moneda']);
    modalidad = aTexto(p['modalidad']);
    dias = aInt(p['dias']);
    nota = aTexto(p['nota']);
    descuentoPct = aNum(p['descuento_pct']);
    final taxPedido = aInt(p['tax_rate_id']);
    taxRateId = taxPedido > 0 ? taxPedido : null;
    lineas
      ..clear()
      ..addAll([
        for (final l in aListaDeMapas(p['lineas']))
          LineaPos(ProductoPos.desde(aMapa(l['producto'])), aNum(l['cantidad']))
            ..soLineId = aInt(l['so_line_id'])
            ..pendiente = aNum(l['pendiente'])
            ..negociacionMoneda = aTexto(l['negociacion_moneda']) == 'bcv' ? 'bcv' : 'divisa',
      ]);
  }

  /// Carga una cotización vigente para convertirla en pedido o editarla (`DesdeCotizacion`).
  void _cargarCotizacion(Map<String, dynamic> c) {
    final cli = aMapa(c['cliente']);
    if (cli.isNotEmpty) cliente = cli;
    final cond = aTexto(c['condicion']);
    if (cond == 'contado' || cond == 'credito') condicion = cond;
    final mon = aTexto(c['moneda']);
    if (mon == 'divisa' || mon == 'bcv' || mon == 'mixta') moneda = mon;
    final mod = aTexto(c['modalidad']);
    if (mod.isNotEmpty) modalidad = mod;
    final d = aInt(c['dias']);
    if (d > 0) dias = d;
    final dpct = aNum(c['descuento_pct']);
    if (dpct > 0) descuentoPct = dpct;
    final taxCot = aInt(c['tax_rate_id']);
    if (taxCot > 0) taxRateId = taxCot;
    nota = aTexto(c['nota']);
    lineas
      ..clear()
      ..addAll([
        for (final l in aListaDeMapas(c['lineas']))
          LineaPos(ProductoPos.desde(aMapa(l['producto'])), aNum(l['cantidad']))
            ..editada = true
            ..empaque = aInt(l['sub_unit_id']) > 0 ? aInt(l['sub_unit_id']) : null
            ..tipoPrecio = aTexto(l['price_type']).isEmpty ? null : aTexto(l['price_type'])
            ..dtoPct = aTexto(l['descuento_tipo']) == 'percentage' && aNum(l['descuento']) > 0 ? aNum(l['descuento']) : null
            ..negociacionMoneda = aTexto(l['negociacion_moneda']) == 'bcv' ? 'bcv' : 'divisa',
      ]);
    final hasDescLinea = lineas.any((l) => (l.dtoPct ?? 0) > 0);
    if (hasDescLinea || mon == 'mixta') {
      modoDescuento = 'producto';
    }
  }

  /// Lo que ofrecen los filtros (`pos/inicio`); una solicitud de material o un servidor de antes no los trae.
  Map<String, dynamic> get filtros => aMapa(inicio?['filtros']);
  Map<String, List<String>> get vehiculosFiltro => parsearVehiculos(filtros['vehiculos']);
  int get anioDesdeFiltro {
    final d = aInt(aMapa(filtros['anios'])['desde']);
    return d > 0 ? d : 1950;
  }

  int get anioHastaFiltro {
    final h = aInt(aMapa(filtros['anios'])['hasta']);
    return h > 0 ? h : DateTime.now().year + 1;
  }

  bool get ofreceFiltrosVehiculo => vehiculosFiltro.isNotEmpty;
  bool get conFiltros =>
      filtroCategoria.isNotEmpty || filtroMarca.isNotEmpty || filtroReferencia.isNotEmpty || filtroVehiculo.tieneAlgo || filtroProductos != 'todos';

  bool get puedeCotizarSinExistencia => aBool(inicio?['puede_cotizar_sin_existencia']);

  List<Map<String, dynamic>> get filtrosProductos {
    if (esMaterial) return const [];
    final delSrv = aListaDeMapas(inicio?['filtros_productos']);
    if (delSrv.isNotEmpty) return delSrv;
    return const [
      {'id': 'todos', 'nombre': 'Todos los productos'},
      {'id': 'sin_stock', 'nombre': 'Sin stock'},
      {'id': 'sin_precios', 'nombre': 'Sin precios'},
      {'id': 'sin_stock_sin_precios', 'nombre': 'Sin stock y sin precios'},
      {'id': 'no_en_ubicacion', 'nombre': 'No en esta ubicación'},
    ];
  }

  Map<String, dynamic> get descuentoUbicacion {
    final c = aMapa(cobro['descuento_ubicacion']);
    if (c.isNotEmpty) return c;
    final ca = aMapa(carrito?['descuento_ubicacion']);
    if (ca.isNotEmpty) return ca;
    final u = ubicaciones.where((x) => aInt(x['id']) == ubicacion).firstOrNull;
    final cfg = aMapa(u?['descuento_ubicacion']);
    final modo = aTexto(cfg['modo']);
    if (!esVenta || modo.isEmpty || modo == 'ninguno') {
      return const {'disponible': false};
    }
    return {
      'disponible': true,
      'aplicado': aplicarDescuentoUbicacion,
      'modo': modo,
      'pct': modo == 'general' ? aNum(cfg['general_pct']) : 0.0,
      'general_pct': aNum(cfg['general_pct']),
      'metodos': aMapa(cfg['metodos']),
      'motivo': null,
    };
  }

  void ponerFiltroProductos(String v) {
    final limpio = v.trim().isEmpty ? 'todos' : v.trim();
    if (limpio == filtroProductos) return;
    filtroProductos = limpio;
    buscar(termino);
  }

  void cambiarDescuentoUbicacion(bool v) {
    if (v == aplicarDescuentoUbicacion) return;
    aplicarDescuentoUbicacion = v;
    _cambioDelCarrito();
  }

  /// El botón «Promociones» (9 nov 2026 en la web): en el pedido, la cotización y la venta, no en la solicitud de POP o
  /// de comodato. El catálogo de producción ya entiende `promociones=1` (8019be82): sale salvo que `pos/inicio` diga
  /// `promociones: false`, que es como el servidor dice que el negocio no tiene ninguna (`PromocionesDelPos::hayEn`).
  bool get ofrecePromociones => inicio != null && !esMaterial && !facturando && inicio!['promociones'] != false;

  /// Enciende o apaga «Promociones». Al encenderlo se quitan categoría, marca y referencia, para que traiga todas, como
  /// la web; después se pueden volver a poner encima. La búsqueda escrita se respeta: está a la vista.
  void cambiarPromociones(bool encender) {
    if (encender == soloPromociones) return;
    soloPromociones = encender;
    if (encender) {
      filtroCategoria = '';
      filtroMarca = '';
      filtroReferencia = '';
      filtroVehiculo = FiltroVehiculo.vacio;
    }
    buscar(termino);
  }

  /// Lo que dice «Promociones» encendido, en largo y en corto (la pantalla enseña el que quepa): cuántas de la lista se
  /// pueden vender (`pintar_boton_promociones` de la web). Apagado, nada.
  ({String largo, String corto}) get cuentaPromociones {
    if (!soloPromociones) return (largo: '', corto: '');
    if (buscando) return (largo: 'Buscando…', corto: 'Buscando…');
    if (errorBusqueda != null) return (largo: 'Sin datos', corto: '—');
    if (resultados.isEmpty) return (largo: 'Ninguna', corto: 'Ninguna');
    final n = resultados.where((p) => p.vendible).length;
    if (n == 0) return (largo: 'Ninguna a la venta', corto: 'Ninguna');
    return (largo: n == 1 ? '1 disponible' : '$n disponibles', corto: 'Hay $n');
  }

  /// Cambia un filtro y vuelve a pedir la lista. Vacío lo quita.
  void ponerFiltro({String? categoria, String? marca, String? referencia}) {
    var activo = false;
    if (categoria != null) {
      filtroCategoria = categoria;
      if (categoria.isNotEmpty) {
        filtroReferencia = '';
        activo = true;
      }
    }
    if (referencia != null) {
      filtroReferencia = referencia;
      if (referencia.isNotEmpty) {
        filtroCategoria = '';
        activo = true;
      }
    }
    if (marca != null) {
      filtroMarca = marca;
      if (marca.isNotEmpty) activo = true;
    }
    if (activo) filtroVehiculo = FiltroVehiculo.vacio;
    buscar(termino);
  }

  /// Aplica filtros de vehículo/equivalencia y limpia categoría, marca, referencia y promociones.
  void ponerFiltroVehiculo(FiltroVehiculo f) {
    filtroVehiculo = f;
    if (f.tieneAlgo) {
      filtroCategoria = '';
      filtroMarca = '';
      filtroReferencia = '';
      soloPromociones = false;
    }
    buscar(termino);
  }

  /// El catálogo (`pos/productos`, la consulta del POS web).
  Future<void> buscar(String t, {bool mas = false}) async {
    final n = ++_busqueda;
    termino = t;
    if (!mas) pagina = 1;
    buscando = true;
    errorBusqueda = null;
    notifyListeners();
    try {
      final r = exigirExito(await api.get('/pos/productos', query: {
        'formato': 'json',
        'location_id': '$ubicacion',
        'term': t.trim(),
        if (filtroReferencia.isNotEmpty) 'category_id': filtroReferencia else if (filtroCategoria.isNotEmpty) 'category_id': filtroCategoria,
        if (filtroMarca.isNotEmpty) 'brand_id': filtroMarca,
        ...filtroVehiculo.parametrosQuery(incluirMotor: false),
        // «Promociones»: el servidor deja solo las promociones, ordenadas, todas en la página 1 (`hay_mas` = false).
        if (soloPromociones) 'promociones': '1',
        // Un pedido enseña también lo que no tiene stock; una venta, lo que se puede vender.
        if (!esVenta) 'is_sales_order': '1',
        if (!esMaterial) 'filtro_productos': filtroProductos,
        if (esCotizacion && puedeCotizarSinExistencia) 'cotizar_sin_existencia': '1',
        if (aTexto(inicio?['parametro']).isNotEmpty) aTexto(inicio?['parametro']): '1',
        'page': '${mas ? pagina + 1 : 1}',
      }));
      if (n != _busqueda) return;
      final nuevos = [for (final p in aListaDeMapas(r['productos'])) ProductoPos.desde(p)];
      resultados = mas ? [...resultados, ...nuevos] : nuevos;
      pagina = aInt(r['pagina']) > 0 ? aInt(r['pagina']) : pagina;
      hayMas = aBool(r['hay_mas']);
    } on ApiError catch (e) {
      if (n != _busqueda) return;
      if (e.sinRed && !esVenta && colaPedidos != null && miId > 0 && ubicacion > 0) {
        final localCat = await PosOffline.consultarProductosPos(
          usuarioId: miId,
          ubicacion: ubicacion,
          termino: t,
          filtroCategoria: filtroCategoria,
          filtroReferencia: filtroReferencia,
          filtroMarca: filtroMarca,
          fv: filtroVehiculo,
          soloPromociones: soloPromociones,
          pagina: mas ? pagina + 1 : 1,
          esMaterial: esMaterial,
        );
        if (n != _busqueda) return;
        if (localCat != null) {
          modoOffline = true;
          if (localCat.guardadoEn.isNotEmpty) guardadoOfflineEn = localCat.guardadoEn;
          resultados = mas ? [...resultados, ...localCat.productos] : localCat.productos;
          pagina = localCat.pagina;
          hayMas = localCat.hayMas;
          errorBusqueda = null;
          buscando = false;
          notifyListeners();
          return;
        }
      }
      errorBusqueda = e.sinRed ? 'Sin conexión: no se pudo buscar.' : e.mensaje;
    }
    if (n == _busqueda) {
      buscando = false;
      notifyListeners();
    }
  }

  /// Cambiar de tienda vacía el carrito y el cliente, como en el POS web: precio, stock y clientes son de la tienda.
  Future<void> cambiarUbicacion(int id) async {
    if (id == ubicacion) return;
    ubicacion = id;
    lineas.clear();
    cliente = esVenta && inicio?['cliente_generico'] != null ? aMapa(inicio!['cliente_generico']) : null;
    carrito = null;
    // Los métodos de pago y los puntos de venta son de cada tienda.
    pagos.clear();
    aplicarDescuentoUbicacion = false;
    filtroProductos = 'todos';
    pedidosClientesPendientes = 0;
    notifyListeners();
    _guardarBorrador();
    await buscar(termino);
    unawaited(cargarConteoPedidosClientes());
  }

  /// «Abrir caja» (`pos/caja`): la tienda y el efectivo con que arranca. Lanza [ApiError] con su motivo.
  Future<void> abrirCaja(int tienda, double monto) async {
    abriendoCaja = true;
    notifyListeners();
    try {
      final r = exigirExito(await api.postJson('/pos/caja', {'location_id': tienda, 'monto': monto}));
      inicio = {...?inicio, 'caja': aMapa(r['caja'])};
      if (tienda != ubicacion) {
        await cambiarUbicacion(tienda);
      }
      if (montandoPedidoPortal && !_yaMontoPedidoPortal && cajaAbierta) {
        await _cargarPedidoClientePortal();
      }
    } finally {
      abriendoCaja = false;
      notifyListeners();
    }
  }

  /// Un pago nuevo con lo que falta, en la moneda del método (el POS lo rellena igual al abrir el cobro).
  ///
  /// Cashea no: entra con lo propuesto (el 60 % del total) y la inicial «sin tocar» se rehace con el resto, como el
  /// mosaico de la web («Cashea nunca convierte la fila sin tocar: siempre añade la suya y la primera queda de inicial»).
  /// Va una sola fila Cashea, y solo si el servidor la deja elegir. Devuelve si se agregó.
  bool agregarPago(String metodo) {
    if (esCashea(metodo)) {
      if (!casheaDisponible || pagoCashea != null) return false;
      pagos.add(PagoPos(metodo, monto: _propuestaCashea(metodo))..casheaTotal = aNum(cobro['total']));
      _seguirInicial();
      _cambioDelCarrito();
      return true;
    }
    final falta = _loQueFalta(metodo);
    pagos.add(PagoPos(metodo, monto: falta, auto: falta != null));
    if (metodoDe(metodo)?['pide_punto'] == true && puntos.isNotEmpty) pagos.last.puntoVentaId = aInt(puntos.first['id']);
    _cambioDelCarrito();
    return true;
  }

  double? _loQueFalta(String metodo) {
    final falta = aNum(cobro['faltante']);
    if (carrito == null || falta <= 0) return null;
    return _enMoneda(metodo, falta);
  }

  /// Cambiar el método vacía el monto, como el POS: la cifra estaba en la otra moneda.
  ///
  /// A Cashea (si el servidor la deja elegir, y si no hay otra fila Cashea): lo propuesto, y la inicial «sin tocar» se
  /// rehace. En una venta Cashea, la fila que pasa a otro método vuelve con lo que falta de la inicial, ya en la moneda
  /// del método nuevo (`cashea_fila_inicial` de la web). Devuelve si cambió.
  bool cambiarMetodo(PagoPos p, String metodo) {
    if (p.metodo == metodo) return false;
    final aCashea = esCashea(metodo);
    if (aCashea && (!casheaDisponible || pagos.any((o) => o != p && esCashea(o.metodo)))) return false;
    // Lo que faltaría de la inicial sin esta fila: lo que falta ahora más lo que ella cubría.
    final sinEsta = aNum(cobro['faltante']) + aNum(pagoCalculado(p)?['usd']);
    final eraCashea = esCashea(p.metodo);
    p.metodo = metodo;
    p.referencia = '';
    p.puntoVentaId = metodoDe(metodo)?['pide_punto'] == true && puntos.isNotEmpty ? aInt(puntos.first['id']) : null;
    p.comprobantesVpt.clear();
    p.subiendoComprobantesVpt = 0;
    p.errorComprobanteVpt = null;
    p.banescoOrigenTipo = 'banesco';
    p.banescoBancoOrigen = '';
    p.banescoTelefono = '';
    p.banescoClienteTipo = 'V';
    p.banescoClienteNum = '';
    p.bancamigaTelefono = '';
    p.bancamigaBancoOrigen = '';
    p.casheaTotal = null;
    p.auto = false;
    if (aCashea) {
      p.monto = _propuestaCashea(metodo);
      p.casheaTotal = aNum(cobro['total']);
      _seguirInicial();
    } else if (!eraCashea && pagoCashea != null && sinEsta > 0.004) {
      p.monto = _enMoneda(metodo, sinEsta);
      p.auto = true;
    } else {
      p.monto = null;
    }
    p.version++;
    _cambioDelCarrito();
    return true;
  }

  void cambiarPago(PagoPos p, {double? monto, bool borrarMonto = false, String? referencia, int? punto}) {
    if (monto != null || borrarMonto) {
      p.monto = monto;
      // Lo escribió el cajero: ya no es la fila «sin tocar».
      p.auto = false;
      if (esCashea(p.metodo)) {
        _recortarCashea(p);
        _seguirInicial();
      }
    }
    if (referencia != null) p.referencia = referencia;
    if (punto != null) p.puntoVentaId = punto;
    _cambioDelCarrito();
  }

  void cambiarPagoBanco(
    PagoPos p, {
    String? banescoOrigenTipo,
    String? banescoBancoOrigen,
    String? banescoTelefono,
    String? banescoClienteTipo,
    String? banescoClienteNum,
    String? bancamigaTelefono,
    String? bancamigaBancoOrigen,
  }) {
    if (banescoOrigenTipo != null) {
      p.banescoOrigenTipo = banescoOrigenTipo;
      if (banescoOrigenTipo != 'otro') p.banescoBancoOrigen = '';
    }
    if (banescoBancoOrigen != null) p.banescoBancoOrigen = banescoBancoOrigen;
    if (banescoTelefono != null) p.banescoTelefono = banescoTelefono;
    if (banescoClienteTipo != null) p.banescoClienteTipo = banescoClienteTipo;
    if (banescoClienteNum != null) p.banescoClienteNum = banescoClienteNum;
    if (bancamigaTelefono != null) p.bancamigaTelefono = bancamigaTelefono;
    if (bancamigaBancoOrigen != null) p.bancamigaBancoOrigen = bancamigaBancoOrigen;
    _cambioDelCarrito();
  }

  void quitarPago(PagoPos p) {
    final eraCashea = esCashea(p.metodo);
    pagos.remove(p);
    // Sin Cashea, la inicial «sin tocar» vuelve a ser el total.
    if (eraCashea) _seguirInicial();
    _cambioDelCarrito();
  }

  void cambiarAnticipo(bool v) {
    anticipo = v;
    _cambioDelCarrito();
  }

  /// Exclusivo para `custom_pay_8` (Transferencia Banesco El Rey) en venta final de contado (no crédito, no cotización, no pedido).
  bool pideComprobantesBanescoRey(PagoPos p) => esVenta && condicion != 'credito' && p.metodo == kMetodoBanescoElRey;

  bool get subiendoComprobantesVpt => pagos.any((p) => pideComprobantesBanescoRey(p) && p.subiendoComprobantesVpt > 0);

  List<String> bloqueosComprobantesVpt() {
    if (!esVenta || condicion == 'credito') return const [];
    final out = <String>[];
    for (final p in pagos) {
      if (p.metodo != kMetodoBanescoElRey || (p.monto ?? 0) <= 0) continue;
      final etiqueta = aTexto(metodoDe(p.metodo)?['nombre']).trim().isNotEmpty
          ? aTexto(metodoDe(p.metodo)?['nombre']).trim()
          : 'Transferencia Banesco El Rey';
      if (p.subiendoComprobantesVpt > 0) {
        out.add('Espera un segundo mientras termina de subir el comprobante de $etiqueta.');
      } else if (p.comprobantesVpt.length < kMinComprobantesBanescoRey) {
        out.add('Para cobrar con «$etiqueta» debes adjuntar al menos $kMinComprobantesBanescoRey comprobante (foto o PDF, máximo $kMaxComprobantesBanescoRey) al lado de la referencia.');
      } else if (p.comprobantesVpt.length > kMaxComprobantesBanescoRey) {
        out.add('En «$etiqueta» puedes adjuntar como máximo $kMaxComprobantesBanescoRey comprobantes por pago.');
      }
    }
    return out;
  }

  static String? _mimeComprobanteVpt(String nombre) {
    final ext = nombre.split('.').last.toLowerCase();
    return switch (ext) {
      'pdf' => 'application/pdf',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'jpg' || 'jpeg' => 'image/jpeg',
      _ => null,
    };
  }

  /// Sube una foto (`jpg`, `jpeg`, `png`, `webp`) o `pdf` (máx. 15 MB) para una fila `custom_pay_8`.
  Future<bool> subirComprobanteBanescoRey(PagoPos p, File archivo, {String? nombreOriginal}) async {
    if (p.metodo != kMetodoBanescoElRey) return false;
    if (p.comprobantesVpt.length + p.subiendoComprobantesVpt >= kMaxComprobantesBanescoRey) {
      p.errorComprobanteVpt = 'Máximo $kMaxComprobantesBanescoRey comprobantes por pago.';
      notifyListeners();
      return false;
    }
    final nombre = (nombreOriginal ?? archivo.uri.pathSegments.last).trim();
    final mime = _mimeComprobanteVpt(nombre);
    if (mime == null) {
      p.errorComprobanteVpt = 'Formato no permitido. Usa JPG, PNG, WEBP o PDF.';
      notifyListeners();
      return false;
    }
    try {
      final tam = await archivo.length();
      if (tam <= 0) {
        p.errorComprobanteVpt = 'El archivo seleccionado está vacío.';
        notifyListeners();
        return false;
      }
      if (tam > 15 * 1024 * 1024) {
        p.errorComprobanteVpt = 'El archivo supera el límite de 15 MB.';
        notifyListeners();
        return false;
      }
    } on FileSystemException {
      p.errorComprobanteVpt = 'No se pudo leer el archivo del teléfono.';
      notifyListeners();
      return false;
    }

    p.subiendoComprobantesVpt++;
    p.errorComprobanteVpt = null;
    notifyListeners();
    try {
      final r = await api.formulario(
        '/pos/verificacion-pagos-tienda/subir-comprobante',
        campos: const {},
        archivo: archivo,
        campoArchivo: 'archivo',
        nombre: nombre,
        tipo: mime,
      );
      if (!aBool(r['ok']) || aTexto(r['ruta']).trim().isEmpty) {
        final msg = aTexto(r['error']).isNotEmpty ? aTexto(r['error']) : (aTexto(r['message']).isNotEmpty ? aTexto(r['message']) : 'No se pudo subir el comprobante.');
        throw ApiError(422, msg, null, r);
      }
      if (p.metodo == kMetodoBanescoElRey && p.comprobantesVpt.length < kMaxComprobantesBanescoRey) {
        p.comprobantesVpt.add(ComprobanteVptPos.fromJson(r, nombreFallback: nombre));
      }
      p.subiendoComprobantesVpt = (p.subiendoComprobantesVpt - 1).clamp(0, 99);
      _cambioDelCarrito();
      return true;
    } on ApiError catch (e) {
      p.subiendoComprobantesVpt = (p.subiendoComprobantesVpt - 1).clamp(0, 99);
      p.errorComprobanteVpt = e.sinRed ? 'Sin conexión al subir el comprobante.' : e.mensaje;
      notifyListeners();
      return false;
    } catch (_) {
      p.subiendoComprobantesVpt = (p.subiendoComprobantesVpt - 1).clamp(0, 99);
      p.errorComprobanteVpt = 'Error al subir el comprobante.';
      notifyListeners();
      return false;
    }
  }

  void quitarComprobanteBanescoRey(PagoPos p, int indice) {
    if (indice < 0 || indice >= p.comprobantesVpt.length) return;
    p.comprobantesVpt.removeAt(indice);
    p.errorComprobanteVpt = null;
    _cambioDelCarrito();
  }

  /// Otro cliente: su Desc.2 vuelve al de su ficha y el «Dto 2 %» de cada línea se olvida, como en la web.
  void elegirCliente(Map<String, dynamic> c) {
    if (aInt(c['id']) != aInt(cliente?['id'])) {
      _clientesElegidos++;
      desc2Pct = null;
      for (final l in lineas) {
        l.dto2Pct = null;
      }
    }
    cliente = c;
    _cambioDelCarrito();
  }

  List<LineaPos> lineasDe(ProductoPos p) => lineas.where((l) => l.producto.variationId == p.variationId).toList();
  double cantidadTotalDe(ProductoPos p) => lineasDe(p).fold<double>(0, (a, l) => a + l.cantidad);
  LineaPos? lineaDe(ProductoPos p) => lineas.where((l) => l.producto.variationId == p.variationId).firstOrNull;

  void agregar(ProductoPos p, [double cantidad = 1]) {
    final l = lineaDe(p);
    if (l == null) {
      lineas.add(LineaPos(p, cantidad));
    } else {
      l.cantidad += cantidad;
      l.editada = true;
    }
    _cambioDelCarrito();
  }

  void cambiarCantidad(LineaPos l, double cantidad) {
    // La línea de un pedido no pasa de lo que queda por facturar de ella (la web la deja hasta ahí, `max-value`).
    final tope = l.pendiente;
    if (tope != null && cantidad > tope) cantidad = tope;
    if (cantidad <= 0) {
      lineas.remove(l);
    } else {
      l.cantidad = cantidad;
      l.editada = true;
    }
    _cambioDelCarrito();
  }

  void quitar(LineaPos l) {
    lineas.remove(l);
    _cambioDelCarrito();
  }

  /// Un botón PD/PM de la línea; tocar el elegido lo quita y vuelve a la cascada.
  void elegirPrecio(LineaPos l, String tipo) {
    l.tipoPrecio = l.tipoPrecio == tipo ? null : tipo;
    l.empaque = null;
    _cambioDelCarrito();
  }

  /// Caja o Bulto (`sub_unit_id`); null = la unidad.
  void elegirEmpaque(LineaPos l, int? empaque) {
    l.empaque = empaque;
    if (empaque != null) l.tipoPrecio = null;
    _cambioDelCarrito();
  }

  void cambiarNegociacion({String? condicion, String? moneda}) {
    if (condicion != null) this.condicion = condicion;
    if (moneda != null) this.moneda = moneda;
    if (this.moneda == 'mixta') {
      descuentoPct = 0;
      if (modoDescuento == 'general') {
        modoDescuento = 'producto';
        desc1Pct = null;
      }
    }
    // La modalidad es de una condición: la del contado no vale con Crédito, ni «Oficina» del crédito con Contado.
    if (!_modalidadDe(this.condicion, modalidad)) modalidad = '';
    _negociacionesElegidas++;
    _cambioDelCarrito();
  }

  /// En Pago múltiple, cambia la moneda de una línea (`'divisa'` | `'bcv'`).
  void cambiarMonedaLinea(LineaPos l, String mon) {
    final norm = mon == 'bcv' ? 'bcv' : 'divisa';
    if (l.negociacionMoneda == norm) return;
    l.negociacionMoneda = norm;
    _cambioDelCarrito();
  }

  /// Divide una línea en dos filas (una en BCV y otra en Divisa) pasando [pasar] unidades a la otra moneda.
  void dividirLinea(LineaPos l, double pasar) {
    if (pasar <= 0 || pasar >= l.cantidad) return;
    final idx = lineas.indexOf(l);
    if (idx < 0) return;
    l.cantidad = ((l.cantidad - pasar) * 10000).round() / 10000;
    l.editada = true;
    final nueva = LineaPos(l.producto, pasar)
      ..negociacionMoneda = l.negociacionMoneda == 'bcv' ? 'divisa' : 'bcv'
      ..editada = true
      ..tipoPrecio = l.tipoPrecio
      ..empaque = l.empaque
      ..nota = l.nota;
    lineas.insert(idx + 1, nueva);
    _cambioDelCarrito();
  }

  /// Una casilla de la condición elegida, o ninguna: tocar la marcada la quita, como la web (`modalidades`).
  void cambiarModalidad(String clave) {
    if (!_modalidadDe(condicion, clave)) return;
    modalidad = modalidad == clave ? '' : clave;
    _cambioDelCarrito();
  }

  void cambiarDias(int? d) {
    dias = d;
    _cambioDelCarrito();
  }

  void cambiarDescuento(double pct) {
    descuentoPct = pct < 0 ? 0 : (pct > 100 ? 100 : pct);
    _cambioDelCarrito();
  }

  /// El impuesto del pedido (`tax_rate_id`): null o <= 0 lo deja en Ninguno.
  void cambiarImpuesto(int? id) {
    final nuevo = id != null && id > 0 ? id : null;
    if (nuevo == taxRateId) return;
    taxRateId = nuevo;
    _cambioDelCarrito();
  }

  /// Otra casilla de modo (`cambiarModo` de la web): lo escrito en las líneas se olvida y, fuera de general, el Desc.1.
  void cambiarModoDescuento(String modo) {
    if (modo == (modoDescuento ?? aTexto(descuentos['modo']))) return;
    modoDescuento = modo;
    _olvidarLoEscrito(modo);
    _cambioDelCarrito();
  }

  void _olvidarLoEscrito(String modo) {
    for (final l in lineas) {
      l.dtoPct = null;
      l.dto2Pct = null;
    }
    if (modo != 'general') desc1Pct = null;
  }

  void cambiarAutomatico(bool v) {
    automatico = v;
    _cambioDelCarrito();
  }

  void cambiarDesc1(double? pct) {
    desc1Pct = pct;
    _cambioDelCarrito();
  }

  void cambiarDesc2(double? pct) {
    desc2Pct = pct;
    _cambioDelCarrito();
  }

  /// El «Dto %» de una línea; vacío (null) = vuelve al automático.
  void cambiarDto(LineaPos l, double? pct) {
    l.dtoPct = pct;
    _cambioDelCarrito();
  }

  /// El «Dto 2 %» de una línea (cliente especial, por producto).
  void cambiarDto2(LineaPos l, double? pct) {
    l.dto2Pct = pct;
    _cambioDelCarrito();
  }

  void cambio() => notifyListeners();

  /// En un pedido o una venta, cada cambio vuelve a pedir el carrito al servidor (tras [espera], para no pedir en cada
  /// toque). Y va al borrador.
  void _cambioDelCarrito() {
    if (conCarrito && lineas.isNotEmpty) {
      calculando = true;
      _temporizador?.cancel();
      _temporizador = Timer(espera, recalcular);
    } else if (conCarrito) {
      carrito = null;
      calculando = false;
    }
    notifyListeners();
    _guardarBorrador();
  }

  void cambiarComodatoPlazo(String plazo) {
    comodatoPlazo = plazo;
    if (plazo != 'fecha') comodatoRetorno = null;
    notifyListeners();
    _guardarBorrador();
  }

  void cambiarComodatoRetorno(DateTime? fecha) {
    comodatoRetorno = fecha;
    notifyListeners();
    _guardarBorrador();
  }

  String _isoFecha(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

  Map<String, dynamic> _cabecera() => {
        'tipo': tipo,
        'location_id': ubicacion,
        if (cliente != null) 'contact_id': aInt(cliente!['id']),
        'condicion': condicion,
        'moneda': moneda,
        // La del contado o «Crédito oficina»: el servidor solo toma la de su condición (`Carrito::modalidadValida`).
        if (modalidad.isNotEmpty) 'modalidad': modalidad,
        if (_negociacionesElegidas != _negociacionesVistas) 'negociacion_nueva': true,
        if (dias != null) 'dias': dias,
        // Al facturar va siempre: un 0 del Admin quita el descuento del pedido, y sin él el servidor pone el del pedido.
        if (descuentoPct > 0 || facturando) 'descuento_pct': descuentoPct,
        if (impuestoHabilitado || taxRateId != null) 'tax_rate_id': taxRateId,
        if (facturando) 'pedido_id': pedidoId,
        if (desdeCotizacion) 'desde_cotizacion': desdeCotizacionId,
        if (editandoCotizacion) 'editar_cotizacion': editarCotizacionId,
        if (modoDescuento != null) 'descuento_modo': modoDescuento,
        if (_clientesElegidos != _clientesVistos) 'cliente_nuevo': true,
        if (automatico) 'automatico': true,
        if (desc1Pct != null) 'desc1_pct': desc1Pct,
        if (desc2Pct != null) 'desc2_pct': desc2Pct,
        if (esVenta) 'pagos': [for (final p in pagos) p.paraServidor()],
        if (esVenta && anticipo) 'anticipo': true,
        if (esVenta && aplicarDescuentoUbicacion) 'descuento_ubicacion_aplicado': true,
        if (tipo == 'comodato') ...{
          'comodato_plazo': comodatoPlazo,
          if (comodatoPlazo == 'fecha' && comodatoRetorno != null) 'comodato_retorno': _isoFecha(comodatoRetorno!),
        },
      };

  /// El carrito del pedido o de la venta, calculado por el servidor (`pos/carrito`); en la venta, con su cobro.
  Future<void> recalcular({bool permitirReajusteAuto = true}) async {
    if (!conCarrito || lineas.isEmpty) return;
    _temporizador?.cancel();
    final n = ++_calculo;
    final enviadas = List<LineaPos>.of(lineas);
    final clientes = _clientesElegidos;
    final negociaciones = _negociacionesElegidas;
    calculando = true;
    errorCarrito = null;
    notifyListeners();
    try {
      final r = exigirExito(await api.postJson('/pos/carrito', {..._cabecera(), 'lineas': [for (final l in enviadas) l.paraServidor(incluirMoneda: esMixta)]}));
      if (n != _calculo) return;
      _clientesVistos = clientes;
      _negociacionesVistas = negociaciones;
      carritoEstimado = false;
      modoOffline = false;
      _aplicar(r, enviadas);
      // El modo que dejó el servidor (y lo que olvidó con él) también va al borrador.
      _guardarBorrador();
      // Cambió el total con una fila Cashea: volvió a lo propuesto del total nuevo, y el cobro se pide otra vez con ella.
      if (_casheaAlTotal()) {
        await recalcular(permitirReajusteAuto: false);
        return;
      }
      // Si hay una sola fila de pago «sin tocar» (auto) y cambió el total (p. ej. por descuento de ubicación), se reajusta 1 vez.
      if (permitirReajusteAuto && _autoPagoAlTotal()) {
        await recalcular(permitirReajusteAuto: false);
        return;
      }
    } on ApiError catch (e) {
      if (n != _calculo) return;
      if (e.sinRed && !esVenta && colaPedidos != null) {
        final est = PosOffline.calcularCarritoEstimado(
          lineas: enviadas,
          moneda: moneda,
          descuentoPct: descuentoPct,
          modoDescuento: modoDescuento,
          desc1Pct: desc1Pct,
          taxRateId: taxRateId,
          opcionesImpuesto: opcionesImpuesto,
          puedeDescuento: puedeDescuento,
        );
        carritoEstimado = true;
        modoOffline = true;
        errorCarrito = null;
        _aplicar(est, enviadas);
        _guardarBorrador();
      } else {
        errorCarrito = e.sinRed ? 'Sin conexión: no se pudo calcular el pedido.' : e.mensaje;
      }
    }
    if (n == _calculo) {
      calculando = false;
      notifyListeners();
    }
  }

  void _aplicar(Map<String, dynamic> r, List<LineaPos> enviadas) {
    carrito = r;
    final calc = aListaDeMapas(r['lineas']);
    for (var i = 0; i < enviadas.length && i < calc.length; i++) {
      enviadas[i].calculada = calc[i];
    }
    // El modo en que quedó el panel: si el servidor lo cambió (Contado + BCV, el cliente especial), lo escrito con el
    // modo anterior se olvida, como cuando la web marca la casilla sola.
    final modo = aTexto(aMapa(r['descuentos'])['modo']);
    if (modo.isNotEmpty) {
      if (modoDescuento != null && modo != modoDescuento) _olvidarLoEscrito(modo);
      modoDescuento = modo;
    }
    // Con un modo de descuento el de la factura vuelve a 0, como `aplicar()` de la web (30 oct 2026: no se suman): lo
    // escrito se olvida, y al volver a «Ninguno» no reaparece solo.
    if (!facturando && aTexto(aMapa(r['descuento'])['bloqueado']).isNotEmpty) descuentoPct = 0;
  }

  List<String> faltantes() => [
        if (cliente == null) 'Elige el cliente.',
        if (lineas.isEmpty) 'Añade al menos un producto.',
        if (tipo == 'comodato' && comodatoPlazo == 'fecha' && comodatoRetorno == null) 'Elige la fecha de retorno del comodato.',
        if (conCarrito) ...[for (final l in lineas) if (aTexto(l.calculada?['error']).isNotEmpty) '${l.producto.nombre}: ${aTexto(l.calculada!['error'])}'],
      ];

  /// Finaliza la venta (`pos/guardar` con `tipo = venta`). Devuelve la factura (`venta`: id, folio, total, url).
  ///
  /// Lanza [ApiError] con el motivo; con un 409 (`codigo`: `tasa`, `stock` o `sin_caja`) el cuerpo trae el carrito
  /// y el cobro nuevos, que quedan aplicados para que la pantalla los enseñe.
  ///
  /// Al facturar un pedido, [aCredito] es «Totalizar Pedido» (la factura queda por cobrar, sin pagos) y la
  /// conversación de donde se abrió va con ella: ahí la ficha del pedido pasa a Facturado, como en la web.
  Future<Map<String, dynamic>> finalizarVenta({bool confirmarStock = false, bool aCredito = false}) async {
    if (!aCredito) {
      final blVpt = bloqueosComprobantesVpt();
      if (blVpt.isNotEmpty) throw ApiError(422, blVpt.first);
    }
    guardando = true;
    notifyListeners();
    final enviadas = List<LineaPos>.of(lineas);
    try {
      final r = exigirExito(await api.postJson('/pos/guardar', {
        ..._cabecera(),
        'contact_id': aInt(cliente?['id']),
        'lineas': [for (final l in enviadas) l.paraServidor(incluirMoneda: esMixta)],
        if (cobro['tasa'] != null) 'tasa': aNum(cobro['tasa']),
        if (confirmarStock) 'confirmar_stock': true,
        if (nota.trim().isNotEmpty) 'nota': nota.trim(),
        if (aCredito) 'a_credito': true,
        if (facturando && conv > 0) 'conv': conv,
        'clave_envio': claveEnvio,
      }));
      _envioHecho(r);
      if (r['pedido'] is Map) pedidoFacturado = aMapa(r['pedido']);
      ventaHecha = aMapa(r['venta']);
      return ventaHecha!;
    } on ApiError catch (e) {
      final c = e.cuerpo;
      if (c != null && c['carrito'] is Map) {
        _aplicar(aMapa(c['carrito']), enviadas);
        if (_casheaAlTotal()) _cambioDelCarrito();
      }
      if (c != null && c['caja'] is Map) inicio = {...?inicio, 'caja': aMapa(c['caja'])};
      rethrow;
    } finally {
      guardando = false;
      notifyListeners();
    }
  }

  /// Último pedido/cotización/solicitud guardado en la cola offline durante esta sesión (para compartir su PDF provisional).
  PedidoPendiente? ultimoPedidoOffline;

  List<Map<String, dynamic>> _armarLineasResumen() {
    final res = <Map<String, dynamic>>[];
    for (final l in lineas) {
      final calc = l.calculada;
      final precioBase = aNumONulo(calc?['precio_unitario']) ??
          aNumONulo(calc?['precio']) ??
          l.producto.precioCombo ??
          (l.producto.precios.isNotEmpty
              ? aNumONulo((l.producto.precios.where((o) => aTexto(o['tipo']) == l.tipoPrecio).firstOrNull ?? l.producto.precios.first)['monto'])
              : null) ??
          l.producto.precioFicha ??
          l.producto.costo ??
          0.0;
      final dto = l.dtoPct ?? aNum(calc?['dto_pct']);
      final sub = aNumONulo(calc?['subtotal']) ??
          aNumONulo(calc?['total']) ??
          ((precioBase * l.cantidad * (1 - (dto.clamp(0, 100) / 100))) * 100).roundToDouble() / 100;
      res.add({
        'variation_id': l.producto.variationId,
        'nombre': l.producto.nombre,
        'sku': l.producto.sku,
        'unidad': l.producto.unidad,
        'cantidad': l.cantidad,
        'precio_unit': (precioBase * 100).roundToDouble() / 100,
        if (dto > 0) 'dto_pct': dto,
        'subtotal': sub,
        if (l.nota.trim().isNotEmpty) 'nota': l.nota.trim(),
      });
    }
    return res;
  }

  /// Guarda. Devuelve el mensaje del servidor (o el de cola offline si se guardó sin red); lanza [ApiError] con su motivo.
  Future<String> guardar() async {
    guardando = true;
    ultimoPedidoOffline = null;
    notifyListeners();
    final payload = <String, dynamic>{
      ..._cabecera(),
      'contact_id': aInt(cliente?['id']),
      'lineas': [for (final l in lineas) l.paraServidor(incluirMoneda: esMixta)],
      if (nota.trim().isNotEmpty) 'nota': nota.trim(),
      if (conv > 0) 'conv': conv,
      'clave_envio': claveEnvio,
    };
    if (aInt(cliente?['id']) < 0 && !esVenta && !editandoCotizacion && colaPedidos != null && miId > 0) {
      try {
        final ahoraSql = HoraServidor.formatoSql();
        final nombreCli = aTexto(cliente?['customer_name']).isNotEmpty ? aTexto(cliente?['customer_name']) : aTexto(cliente?['text']);
        final pendiente = PedidoPendiente(
          claveEnvio: claveEnvio,
          usuarioId: miId,
          tipo: tipo,
          ubicacionId: ubicacion,
          ubicacionNombre: nombreUbicacion,
          clienteId: aInt(cliente?['id']),
          clienteNombre: nombreCli,
          conv: conv,
          unidades: unidades,
          totalEstimado: total ?? 0,
          costoEstimado: costoTotal,
          condicion: condicion,
          moneda: moneda,
          creadoEn: ahoraSql,
          timestampMs: HoraServidor.ahora().millisecondsSinceEpoch,
          payload: payload,
          lineasResumen: _armarLineasResumen(),
        );
        await colaPedidos!.encolar(pendiente, local: _local);
        ultimoPedidoOffline = pendiente;
        encoladoOffline = true;
        _envioHecho(const {});
        _olvidarBorrador();
        unawaited(colaPedidos!.sincronizar(api, miId, local: _local));
        final quien = esCotizacion ? 'cotización guardada' : (esPedido ? 'pedido guardado' : 'solicitud guardada');
        return '📥 Cliente nuevo pendiente de señal: $quien en el teléfono (${pendiente.horaCorta}). Se enviará apenas se registre el cliente.';
      } finally {
        guardando = false;
        notifyListeners();
      }
    }
    try {
      final r = exigirExito(await api.postJson('/pos/guardar', payload));
      encoladoOffline = false;
      _envioHecho(r);
      // Enviado: el borrador sobra. Si falló (sin señal), se queda para la próxima.
      _olvidarBorrador();
      return aTexto(r['msg']).isEmpty
          ? (editandoCotizacion ? 'Cotización actualizada.' : (esCotizacion ? 'Cotización guardada.' : (esPedido ? 'Pedido registrado.' : 'Solicitud registrada.')))
          : aTexto(r['msg']);
    } on ApiError catch (e) {
      if (e.sinRed && !esVenta && !editandoCotizacion && colaPedidos != null && miId > 0) {
        final ahoraSql = HoraServidor.formatoSql();
        final nombreCli = aTexto(cliente?['customer_name']).isNotEmpty ? aTexto(cliente?['customer_name']) : aTexto(cliente?['text']);
        final pendiente = PedidoPendiente(
          claveEnvio: claveEnvio,
          usuarioId: miId,
          tipo: tipo,
          ubicacionId: ubicacion,
          ubicacionNombre: nombreUbicacion,
          clienteId: aInt(cliente?['id']),
          clienteNombre: nombreCli,
          conv: conv,
          unidades: unidades,
          totalEstimado: total ?? 0,
          costoEstimado: costoTotal,
          condicion: condicion,
          moneda: moneda,
          creadoEn: ahoraSql,
          timestampMs: HoraServidor.ahora().millisecondsSinceEpoch,
          payload: payload,
          lineasResumen: _armarLineasResumen(),
        );
        await colaPedidos!.encolar(pendiente, local: _local);
        ultimoPedidoOffline = pendiente;
        encoladoOffline = true;
        _envioHecho(const {});
        _olvidarBorrador();
        final quien = esCotizacion ? 'cotización guardada' : (esPedido ? 'pedido guardado' : 'solicitud guardada');
        return '📥 Sin conexión: $quien en el teléfono (${pendiente.horaCorta}). Se enviará automáticamente al volver internet.';
      }
      rethrow;
    } finally {
      guardando = false;
      notifyListeners();
    }
  }

  /// Salió bien: el aviso de un envío repetido con cambios (si lo hubo) y otra clave para el siguiente.
  void _envioHecho(Map<String, dynamic> r) {
    final aviso = aTexto(r['aviso']);
    avisoEnvio = aviso.isEmpty ? null : aviso;
    claveEnvio = nuevoUuid();
  }

  Future<List<Map<String, dynamic>>> buscarClientes(String q) async {
    try {
      final r = await api.get('/pos/clientes', query: {'q': q.trim(), 'location_id': '$ubicacion', 'limit': '30'});
      final remotos = aListaDeMapas(r['lista']);
      if (!esRespuestaOffline(r) && !esVenta && colaPedidos != null && miId > 0 && remotos.isNotEmpty) {
        unawaited(PosOffline.guardarClientesCache(miId, ubicacion, remotos));
      }
      return remotos;
    } on ApiError catch (e) {
      if (e.sinRed && !esVenta && colaPedidos != null && miId > 0) {
        final cached = await PosOffline.leerClientesCache(miId, ubicacion, q);
        final locales = await PosOffline.buscarClientesLocal(usuarioId: miId, q: q);
        if (cached != null || locales != null) {
          final combinados = <Map<String, dynamic>>[...?cached];
          final vistos = {for (final c in combinados) aInt(c['id'])};
          if (locales != null) {
            for (final c in locales) {
              if (!vistos.contains(aInt(c['id']))) combinados.add(c);
            }
          }
          return combinados;
        }
      }
      rethrow;
    }
  }

  /// Registra un cliente en la tienda del pedido (27 oct 2026, `POST pos/clientes`: el `ContactController::store`
  /// del «+» del POS web, que decide lo obligatorio, el teléfono repetido y el código del depósito). Devuelve el
  /// cliente como una fila de [buscarClientes]; si no se pudo, lanza [ApiError] con el motivo del servidor.
  Future<Map<String, dynamic>> crearCliente({
    required String nombre,
    String apellido = '',
    String cedula = '',
    required String telefono,
    required String direccion,
    String correo = '',
  }) async {
    final r = exigirExito(await api.postJson('/pos/clientes', {
      'location_id': ubicacion,
      'nombre': nombre.trim(),
      'apellido': apellido.trim(),
      'cedula': cedula.trim(),
      'telefono': telefono.trim(),
      'direccion': direccion.trim(),
      'correo': correo.trim(),
    }));
    return aMapa(r['cliente']);
  }

  /// Actualiza los datos fiscales/contacto del cliente elegido desde el POS nativo (`POST pos/clientes/{id}/actualizar-datos`).
  Future<String> actualizarDatosCliente({
    required String taxPrefix,
    required String taxNumber,
    String firstName = '',
    String lastName = '',
    String supplierBusinessName = '',
    required String mobile,
    required String addressLine1,
  }) async {
    final id = aInt(cliente?['id']);
    if (id <= 0) throw ApiError(422, 'Elige un cliente para editar sus datos.');
    final r = exigirExito(await api.postJson('/pos/clientes/$id/actualizar-datos', {
      'tax_prefix': taxPrefix.trim().toUpperCase(),
      'tax_number': taxNumber.trim(),
      if (firstName.trim().isNotEmpty) 'first_name': firstName.trim(),
      if (lastName.trim().isNotEmpty) 'last_name': lastName.trim(),
      if (supplierBusinessName.trim().isNotEmpty) 'supplier_business_name': supplierBusinessName.trim(),
      'mobile': mobile.trim(),
      'address_line_1': addressLine1.trim(),
    }));
    final actualizado = aMapa(r['cliente']);
    if (actualizado.isNotEmpty) {
      cliente = {...?cliente, ...actualizado};
      _guardarBorrador();
      notifyListeners();
    }
    return aTexto(r['msg']).isEmpty ? 'Datos del cliente actualizados.' : aTexto(r['msg']);
  }
}

/// Las casillas del contado de la web (`SellPosController::MODALIDADES_CONTADO`), por si el servidor no las manda.
const List<Map<String, dynamic>> modalidadesDeLaWeb = [
  {'clave': 'prepagado', 'nombre': 'Prepagado'},
  {'clave': 'contado_oficina', 'nombre': 'Contado oficina'},
  {'clave': 'contado_camion', 'nombre': 'Contado contra camión'},
];
