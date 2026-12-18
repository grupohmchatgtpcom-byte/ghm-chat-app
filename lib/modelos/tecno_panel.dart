import 'util.dart';

class TecnoPeriodo {
  const TecnoPeriodo({
    required this.desde,
    required this.hasta,
    required this.etiqueta,
    this.enCurso = false,
  });

  factory TecnoPeriodo.fromJson(Map<String, dynamic> j) => TecnoPeriodo(
        desde: aTexto(j['desde']),
        hasta: aTexto(j['hasta']),
        etiqueta: aTexto(j['etiqueta']),
        enCurso: aBool(j['en_curso']),
      );

  final String desde;
  final String hasta;
  final String etiqueta;
  final bool enCurso;
}

class TecnoSecciones {
  const TecnoSecciones({
    this.ventas = false,
    this.comisiones = false,
    this.catalogo = false,
    this.estadisticas = false,
  });

  factory TecnoSecciones.fromJson(Map<String, dynamic> j) => TecnoSecciones(
        ventas: aBool(j['ventas']),
        comisiones: aBool(j['comisiones']),
        catalogo: aBool(j['catalogo']),
        estadisticas: aBool(j['estadisticas']),
      );

  final bool ventas;
  final bool comisiones;
  final bool catalogo;
  final bool estadisticas;
}

class TecnoVendedorOpcion {
  const TecnoVendedorOpcion({required this.id, required this.nombre});

  factory TecnoVendedorOpcion.fromJson(Map<String, dynamic> j) => TecnoVendedorOpcion(
        id: aInt(j['id']),
        nombre: aTexto(j['nombre']),
      );

  final int id;
  final String nombre;
}

class TecnoResumen {
  const TecnoResumen({
    required this.vendedorNombre,
    required this.vendedorRol,
    required this.secciones,
    required this.periodo,
    required this.periodos,
    required this.ventasNetas,
    required this.cobrado,
    required this.porCobrar,
    required this.tasaCobro,
    required this.facturasTotal,
    required this.facturasCanceladas,
    required this.facturasPendientes,
    required this.comisionGanada,
    required this.comisionPendiente,
    required this.pagar,
    required this.estadoPago,
    required this.productosConStock,
    this.esAdmin = false,
    this.vendedorId,
    this.vendedores = const [],
    this.porVendedor = const [],
  });

  factory TecnoResumen.fromJson(Map<String, dynamic> j) {
    final vend = aMapa(j['vendedor']);
    final k = aMapa(j['kpis']);
    final vid = aInt(j['vendedor_id']);
    return TecnoResumen(
      vendedorNombre: aTexto(vend['nombre']),
      vendedorRol: aTexto(vend['rol']),
      secciones: TecnoSecciones.fromJson(aMapa(j['secciones'])),
      periodo: TecnoPeriodo.fromJson(aMapa(j['periodo'])),
      periodos: aListaDeMapas(j['periodos']).map(TecnoPeriodo.fromJson).toList(),
      ventasNetas: aNum(k['ventas_netas']),
      cobrado: aNum(k['cobrado']),
      porCobrar: aNum(k['por_cobrar']),
      tasaCobro: aNum(k['tasa_cobro']),
      facturasTotal: aInt(k['facturas_total']),
      facturasCanceladas: aInt(k['facturas_canceladas']),
      facturasPendientes: aInt(k['facturas_pendientes']),
      comisionGanada: aNum(k['comision_ganada']),
      comisionPendiente: aNum(k['comision_pendiente']),
      pagar: aNum(k['pagar']),
      estadoPago: aTexto(k['estado_pago']),
      productosConStock: aInt(k['productos_con_stock']),
      esAdmin: aBool(j['es_admin']),
      vendedorId: vid > 0 ? vid : null,
      vendedores: aListaDeMapas(j['vendedores']).map(TecnoVendedorOpcion.fromJson).toList(),
      porVendedor: aListaDeMapas(j['por_vendedor']),
    );
  }

  final String vendedorNombre;
  final String vendedorRol;
  final TecnoSecciones secciones;
  final TecnoPeriodo periodo;
  final List<TecnoPeriodo> periodos;
  final double ventasNetas;
  final double cobrado;
  final double porCobrar;
  final double tasaCobro;
  final int facturasTotal;
  final int facturasCanceladas;
  final int facturasPendientes;
  final double comisionGanada;
  final double comisionPendiente;
  final double pagar;
  final String estadoPago;
  final int productosConStock;
  final bool esAdmin;
  final int? vendedorId;
  final List<TecnoVendedorOpcion> vendedores;
  final List<Map<String, dynamic>> porVendedor;
}

class TecnoVentaItem {
  const TecnoVentaItem({
    required this.id,
    required this.factura,
    required this.fecha,
    required this.cliente,
    required this.bruto,
    required this.devuelto,
    required this.total,
    required this.pagado,
    required this.pendiente,
    required this.canceladoCompleto,
    required this.comisionGanada,
    required this.comisionPendiente,
    required this.productosResumen,
    this.vendedorId = 0,
    this.vendedor = '',
  });

  factory TecnoVentaItem.fromJson(Map<String, dynamic> j) => TecnoVentaItem(
        id: aInt(j['id']),
        factura: aTexto(j['factura']),
        fecha: aTexto(j['fecha']),
        cliente: aTexto(j['cliente']),
        bruto: aNum(j['bruto']),
        devuelto: aNum(j['devuelto']),
        total: aNum(j['total']),
        pagado: aNum(j['pagado']),
        pendiente: aNum(j['pendiente']),
        canceladoCompleto: aBool(j['cancelado_completo']),
        comisionGanada: aNum(j['comision_ganada']),
        comisionPendiente: aNum(j['comision_pendiente']),
        productosResumen: aTexto(j['productos_resumen']),
        vendedorId: aInt(j['vendedor_id']),
        vendedor: aTexto(j['vendedor']),
      );

  final int id;
  final String factura;
  final String fecha;
  final String cliente;
  final double bruto;
  final double devuelto;
  final double total;
  final double pagado;
  final double pendiente;
  final bool canceladoCompleto;
  final double comisionGanada;
  final double comisionPendiente;
  final String productosResumen;
  final int vendedorId;
  final String vendedor;
}

class TecnoVentasData {
  const TecnoVentasData({
    required this.periodo,
    required this.periodos,
    required this.totales,
    required this.facturas,
    this.esAdmin = false,
    this.vendedorId,
    this.vendedores = const [],
  });

  factory TecnoVentasData.fromJson(Map<String, dynamic> j) {
    final vid = aInt(j['vendedor_id']);
    return TecnoVentasData(
      periodo: TecnoPeriodo.fromJson(aMapa(j['periodo'])),
      periodos: aListaDeMapas(j['periodos']).map(TecnoPeriodo.fromJson).toList(),
      totales: aMapa(j['totales']),
      facturas: aListaDeMapas(j['facturas']).map(TecnoVentaItem.fromJson).toList(),
      esAdmin: aBool(j['es_admin']),
      vendedorId: vid > 0 ? vid : null,
      vendedores: aListaDeMapas(j['vendedores']).map(TecnoVendedorOpcion.fromJson).toList(),
    );
  }

  final TecnoPeriodo periodo;
  final List<TecnoPeriodo> periodos;
  final Map<String, dynamic> totales;
  final List<TecnoVentaItem> facturas;
  final bool esAdmin;
  final int? vendedorId;
  final List<TecnoVendedorOpcion> vendedores;
}

class TecnoLineaFactura {
  const TecnoLineaFactura({
    required this.producto,
    required this.sku,
    required this.cantidad,
    required this.precioUnitario,
    required this.subtotal,
    required this.etiquetaPrecio,
    required this.comisionGanada,
    required this.comisionPotencial,
    this.imagen,
  });

  factory TecnoLineaFactura.fromJson(Map<String, dynamic> j) => TecnoLineaFactura(
        producto: aTexto(j['producto']),
        sku: aTexto(j['sku']),
        cantidad: aNum(j['cantidad']),
        precioUnitario: aNum(j['precio_unitario']),
        subtotal: aNum(j['subtotal']),
        etiquetaPrecio: aTexto(j['etiqueta_precio']),
        comisionGanada: aNum(j['comision_ganada']),
        comisionPotencial: aNum(j['comision_potencial']),
        imagen: j['imagen'] is String && (j['imagen'] as String).isNotEmpty ? j['imagen'] as String : null,
      );

  final String producto;
  final String sku;
  final double cantidad;
  final double precioUnitario;
  final double subtotal;
  final String etiquetaPrecio;
  final double comisionGanada;
  final double comisionPotencial;
  final String? imagen;
}

class TecnoPagoFactura {
  const TecnoPagoFactura({
    required this.metodo,
    required this.monto,
    required this.esVuelto,
    required this.fecha,
  });

  factory TecnoPagoFactura.fromJson(Map<String, dynamic> j) => TecnoPagoFactura(
        metodo: aTexto(j['metodo']),
        monto: aNum(j['monto']),
        esVuelto: aBool(j['es_vuelto']),
        fecha: aTexto(j['fecha']),
      );

  final String metodo;
  final double monto;
  final bool esVuelto;
  final String fecha;
}

class TecnoFacturaDetalle {
  const TecnoFacturaDetalle({
    required this.id,
    required this.factura,
    required this.fecha,
    required this.cliente,
    required this.sede,
    required this.total,
    required this.pagado,
    required this.pendiente,
    required this.comisionGanada,
    required this.comisionPendiente,
    required this.lineas,
    required this.pagos,
  });

  factory TecnoFacturaDetalle.fromJson(Map<String, dynamic> j) => TecnoFacturaDetalle(
        id: aInt(j['id']),
        factura: aTexto(j['factura']),
        fecha: aTexto(j['fecha']),
        cliente: aTexto(j['cliente']),
        sede: aTexto(j['sede']),
        total: aNum(j['total']),
        pagado: aNum(j['pagado']),
        pendiente: aNum(j['pendiente']),
        comisionGanada: aNum(j['comision_ganada']),
        comisionPendiente: aNum(j['comision_pendiente']),
        lineas: aListaDeMapas(j['lineas']).map(TecnoLineaFactura.fromJson).toList(),
        pagos: aListaDeMapas(j['pagos']).map(TecnoPagoFactura.fromJson).toList(),
      );

  final int id;
  final String factura;
  final String fecha;
  final String cliente;
  final String sede;
  final double total;
  final double pagado;
  final double pendiente;
  final double comisionGanada;
  final double comisionPendiente;
  final List<TecnoLineaFactura> lineas;
  final List<TecnoPagoFactura> pagos;
}

class TecnoComisionProducto {
  const TecnoComisionProducto({
    required this.sku,
    required this.producto,
    required this.unidades,
    required this.montoVendido,
    required this.comisionGanada,
    required this.comisionPendiente,
    required this.comisionTotal,
    required this.preciosUsados,
  });

  factory TecnoComisionProducto.fromJson(Map<String, dynamic> j) => TecnoComisionProducto(
        sku: aTexto(j['sku']),
        producto: aTexto(j['producto']),
        unidades: aNum(j['unidades']),
        montoVendido: aNum(j['monto_vendido']),
        comisionGanada: aNum(j['comision_ganada']),
        comisionPendiente: aNum(j['comision_pendiente']),
        comisionTotal: aNum(j['comision_total']),
        preciosUsados: aListaDeMapas(j['precios_usados']),
      );

  final String sku;
  final String producto;
  final double unidades;
  final double montoVendido;
  final double comisionGanada;
  final double comisionPendiente;
  final double comisionTotal;
  final List<Map<String, dynamic>> preciosUsados;
}

class TecnoComisionesData {
  const TecnoComisionesData({
    required this.periodo,
    required this.periodos,
    required this.resumen,
    required this.porPrecio,
    required this.porVenta,
    required this.porProducto,
    this.esAdmin = false,
    this.vendedorId,
    this.vendedores = const [],
    this.porVendedor = const [],
  });

  factory TecnoComisionesData.fromJson(Map<String, dynamic> j) {
    final res = aMapa(j['resumen']);
    final vid = aInt(j['vendedor_id']);
    return TecnoComisionesData(
      periodo: TecnoPeriodo.fromJson(aMapa(j['periodo'])),
      periodos: aListaDeMapas(j['periodos']).map(TecnoPeriodo.fromJson).toList(),
      resumen: res,
      porPrecio: aListaDeMapas(res['por_precio']),
      porVenta: aListaDeMapas(j['por_venta']),
      porProducto: aListaDeMapas(j['por_producto']).map(TecnoComisionProducto.fromJson).toList(),
      esAdmin: aBool(j['es_admin']),
      vendedorId: vid > 0 ? vid : null,
      vendedores: aListaDeMapas(j['vendedores']).map(TecnoVendedorOpcion.fromJson).toList(),
      porVendedor: aListaDeMapas(j['por_vendedor']),
    );
  }

  final TecnoPeriodo periodo;
  final List<TecnoPeriodo> periodos;
  final Map<String, dynamic> resumen;
  final List<Map<String, dynamic>> porPrecio;
  final List<Map<String, dynamic>> porVenta;
  final List<TecnoComisionProducto> porProducto;
  final bool esAdmin;
  final int? vendedorId;
  final List<TecnoVendedorOpcion> vendedores;
  final List<Map<String, dynamic>> porVendedor;
}

class TecnoPrecioCatalogo {
  const TecnoPrecioCatalogo({
    required this.clave,
    required this.etiqueta,
    this.precio,
    this.comisionUsd = 0,
    this.comisionPct = 0,
  });

  factory TecnoPrecioCatalogo.fromJson(Map<String, dynamic> j) => TecnoPrecioCatalogo(
        clave: aTexto(j['clave']),
        etiqueta: aTexto(j['etiqueta']),
        precio: aNumONulo(j['precio']),
        comisionUsd: aNum(j['comision_usd']),
        comisionPct: aNum(j['comision_pct']),
      );

  final String clave;
  final String etiqueta;
  final double? precio;
  final double comisionUsd;
  final double comisionPct;
}

class TecnoProductoCatalogo {
  const TecnoProductoCatalogo({
    required this.id,
    required this.productId,
    required this.nombre,
    required this.sku,
    required this.modelo,
    required this.marca,
    required this.categoria,
    this.imagen,
    required this.stock,
    this.precioPrincipal,
    required this.precios,
    this.comisionMaxUsd = 0,
    this.tieneComision = false,
  });

  factory TecnoProductoCatalogo.fromJson(Map<String, dynamic> j) => TecnoProductoCatalogo(
        id: aInt(j['id']),
        productId: aInt(j['product_id']),
        nombre: aTexto(j['nombre']),
        sku: aTexto(j['sku']),
        modelo: aTexto(j['modelo']),
        marca: aTexto(j['marca']),
        categoria: aTexto(j['categoria']),
        imagen: j['imagen'] is String && (j['imagen'] as String).isNotEmpty ? j['imagen'] as String : null,
        stock: aNum(j['stock']),
        precioPrincipal: aNumONulo(j['precio_principal']),
        precios: aListaDeMapas(j['precios']).map(TecnoPrecioCatalogo.fromJson).toList(),
        comisionMaxUsd: aNum(j['comision_max_usd']),
        tieneComision: aBool(j['tiene_comision']),
      );

  final int id;
  final int productId;
  final String nombre;
  final String sku;
  final String modelo;
  final String marca;
  final String categoria;
  final String? imagen;
  final double stock;
  final double? precioPrincipal;
  final List<TecnoPrecioCatalogo> precios;
  final double comisionMaxUsd;
  final bool tieneComision;
}

class TecnoCatalogoData {
  const TecnoCatalogoData({
    required this.productos,
    required this.pagina,
    required this.ultima,
    required this.total,
    required this.preciosMeta,
    required this.marcas,
    required this.categorias,
    required this.ubicacionNombre,
    this.tasaBcv,
  });

  factory TecnoCatalogoData.fromJson(Map<String, dynamic> j) {
    final pag = aMapa(j['paginacion']);
    final ubi = aMapa(j['ubicacion']);
    return TecnoCatalogoData(
      productos: aListaDeMapas(j['productos']).map(TecnoProductoCatalogo.fromJson).toList(),
      pagina: aInt(pag['pagina']),
      ultima: aInt(pag['ultima']),
      total: aInt(pag['total']),
      preciosMeta: aListaDeMapas(j['precios_meta']),
      marcas: aListaDeMapas(j['marcas']),
      categorias: aListaDeMapas(j['categorias']),
      ubicacionNombre: aTexto(ubi['nombre']),
      tasaBcv: aNumONulo(j['tasa_bcv']),
    );
  }

  final List<TecnoProductoCatalogo> productos;
  final int pagina;
  final int ultima;
  final int total;
  final List<Map<String, dynamic>> preciosMeta;
  final List<Map<String, dynamic>> marcas;
  final List<Map<String, dynamic>> categorias;
  final String ubicacionNombre;
  final double? tasaBcv;
}

class TecnoEstadisticasData {
  const TecnoEstadisticasData({
    required this.periodo,
    required this.periodoAnterior,
    required this.periodos,
    required this.kpis,
    required this.deltas,
    required this.serie,
    required this.porTipoPrecio,
    required this.topProductosVentas,
    required this.topProductosComision,
    required this.topClientes,
    required this.insights,
    this.esAdmin = false,
    this.vendedorId,
    this.vendedores = const [],
    this.rankingVendedores = const [],
  });

  factory TecnoEstadisticasData.fromJson(Map<String, dynamic> j) {
    final k = aMapa(j['kpis']);
    final vid = aInt(j['vendedor_id']);
    return TecnoEstadisticasData(
      periodo: TecnoPeriodo.fromJson(aMapa(j['periodo'])),
      periodoAnterior: TecnoPeriodo.fromJson(aMapa(j['periodo_anterior'])),
      periodos: aListaDeMapas(j['periodos']).map(TecnoPeriodo.fromJson).toList(),
      kpis: k,
      deltas: aMapa(k['deltas']),
      serie: aListaDeMapas(j['serie']),
      porTipoPrecio: aListaDeMapas(j['por_tipo_precio']),
      topProductosVentas: aListaDeMapas(j['top_productos_ventas']),
      topProductosComision: aListaDeMapas(j['top_productos_comision']),
      topClientes: aListaDeMapas(j['top_clientes']),
      insights: aListaDeMapas(j['insights']),
      esAdmin: aBool(j['es_admin']),
      vendedorId: vid > 0 ? vid : null,
      vendedores: aListaDeMapas(j['vendedores']).map(TecnoVendedorOpcion.fromJson).toList(),
      rankingVendedores: aListaDeMapas(j['ranking_vendedores']),
    );
  }

  final TecnoPeriodo periodo;
  final TecnoPeriodo periodoAnterior;
  final List<TecnoPeriodo> periodos;
  final Map<String, dynamic> kpis;
  final Map<String, dynamic> deltas;
  final List<Map<String, dynamic>> serie;
  final List<Map<String, dynamic>> porTipoPrecio;
  final List<Map<String, dynamic>> topProductosVentas;
  final List<Map<String, dynamic>> topProductosComision;
  final List<Map<String, dynamic>> topClientes;
  final List<Map<String, dynamic>> insights;
  final bool esAdmin;
  final int? vendedorId;
  final List<TecnoVendedorOpcion> vendedores;
  final List<Map<String, dynamic>> rankingVendedores;
}

String tecnoUsd(double v) {
  final neg = v < 0;
  final abs = v.abs().toStringAsFixed(2);
  final partes = abs.split('.');
  final ent = partes[0].replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
  return '${neg ? '-' : ''}\$$ent.${partes[1]}';
}

String tecnoNum(double v) {
  if (v == v.roundToDouble()) return v.toInt().toString();
  return v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
}

String tecnoBs(double v) {
  final abs = v.abs().toStringAsFixed(2);
  final partes = abs.split('.');
  final ent = partes[0].replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]}.');
  return 'Bs. ${v < 0 ? '-' : ''}$ent,${partes[1]}';
}
