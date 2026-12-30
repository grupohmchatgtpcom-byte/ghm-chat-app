import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/ficha_credito_offline.dart';
import '../api/pdf_ficha_credito.dart';
import '../estado/app_estado.dart';
import '../modelos/fichas.dart' show cantidad, usd;
import '../modelos/util.dart';
import 'abrir_archivo.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';
import 'tema.dart';

const _verde = Color(0xFF13753C);
const _ambar = Color(0xFF93540A);
const _rojo = Color(0xFFB42318);

const _tiposNegocioSugeridos = <String>[
  'Autorepuestos',
  'Lubricentro',
  'Taller mecánico',
  'Cauchos y baterías',
  'Distribuidor',
  'Ferretería',
];

const _cargosSugeridos = <String>[
  'Propietario',
  'Encargado',
  'Compras',
  'Administración',
];

const _diasCreditoSugeridos = <int>[7, 15, 21, 30];

class _RefComercialCtrls {
  _RefComercialCtrls({String marcas = '', String distribuidor = '', String confirmadaPor = ''})
      : marcas = TextEditingController(text: marcas),
        distribuidor = TextEditingController(text: distribuidor),
        confirmadaPor = TextEditingController(text: confirmadaPor);

  final TextEditingController marcas;
  final TextEditingController distribuidor;
  final TextEditingController confirmadaPor;

  bool get tieneDatos =>
      marcas.text.trim().isNotEmpty || distribuidor.text.trim().isNotEmpty || confirmadaPor.text.trim().isNotEmpty;

  bool get esValida => marcas.text.trim().isNotEmpty && distribuidor.text.trim().isNotEmpty;

  void limpiar() {
    marcas.clear();
    distribuidor.clear();
    confirmadaPor.clear();
  }

  void dispose() {
    marcas.dispose();
    distribuidor.dispose();
    confirmadaPor.dispose();
  }
}

class _PropuestaLineaCtrls {
  _PropuestaLineaCtrls({String nombre = '', String marca = '', String cant = '', String precioUnitario = ''})
      : nombre = TextEditingController(text: nombre),
        marca = TextEditingController(text: marca),
        cant = TextEditingController(text: cant),
        precioUnitario = TextEditingController(text: precioUnitario);

  final TextEditingController nombre;
  final TextEditingController marca;
  final TextEditingController cant;
  final TextEditingController precioUnitario;

  double get cantNum => double.tryParse(cant.text.trim().replaceAll(',', '.')) ?? 0;
  double get precioNum => double.tryParse(precioUnitario.text.trim().replaceAll(',', '.')) ?? 0;
  double get subtotal => (cantNum > 0 && precioNum > 0) ? (cantNum * precioNum) : 0;

  bool get tieneDatos =>
      nombre.text.trim().isNotEmpty || marca.text.trim().isNotEmpty || cantNum > 0 || precioNum > 0;

  void limpiar() {
    nombre.clear();
    marca.clear();
    cant.clear();
    precioUnitario.clear();
  }

  void dispose() {
    nombre.dispose();
    marca.dispose();
    cant.dispose();
    precioUnitario.dispose();
  }
}

/// Pestaña nativa «📝 Ficha de crédito» dentro de la ficha del cliente, diseñada siguiendo
/// Apple Human Interface Guidelines (tarjetas agrupadas tipo iOS, contraste accesible claro/oscuro,
/// objetivos táctiles >= 44 dp, validación progresiva en vivo y exportación nativa en PDF A4).
class FichaCreditoClienteTab extends StatefulWidget {
  const FichaCreditoClienteTab({
    super.key,
    required this.api,
    required this.clienteId,
    required this.datosFicha,
    required this.alActualizar,
    this.rutaGuardar,
    this.alExportarPdf,
    this.local,
    this.usuarioId = 0,
  });

  final Api api;
  final int clienteId;

  /// Respuesta completa de `GET /rutas/chat/ficha/{cliente}` (o equivalente normalizado de Mis Clientes).
  final Map<String, dynamic> datosFicha;

  /// Ruta opcional de guardado (por defecto `/clientes/{clienteId}/ficha-credito`).
  final String? rutaGuardar;

  /// Notifica al padre los nuevos mapas (`estado`, `ficha`, `credito`) tras guardar.
  final void Function({
    required Map<String, dynamic> estado,
    required Map<String, dynamic> ficha,
    Map<String, dynamic>? credito,
  }) alActualizar;

  /// Hook opcional para pruebas: intercepta los bytes del PDF generado al pulsar Exportar/Ver PDF.
  final Future<void> Function(Uint8List bytes, String nombreArchivo, bool compartir)? alExportarPdf;

  /// Almacén local e identificador de usuario opcionales para autoguardado de borrador y cola sin conexión.
  final AlmacenLocal? local;
  final int usuarioId;

  @override
  State<FichaCreditoClienteTab> createState() => _FichaCreditoClienteTabState();
}

class _FichaCreditoClienteTabState extends State<FichaCreditoClienteTab> {
  late String _fecha;
  final _vendedor = TextEditingController();
  final _codigo = TextEditingController();
  final _razonSocial = TextEditingController();
  final _rif = TextEditingController();
  final _tipoNegocio = TextEditingController();
  final _direccion = TextEditingController();
  final _puntoReferencia = TextEditingController();
  final _telefono1 = TextEditingController();
  final _telefono2 = TextEditingController();

  final _contacto1Nombre = TextEditingController();
  final _contacto1Cargo = TextEditingController();
  final _contacto2Nombre = TextEditingController();
  final _contacto2Cargo = TextEditingController();

  final _diasSolicitados = TextEditingController();
  final _montoSolicitado = TextEditingController();
  final _numeroCotizacion = TextEditingController();

  final _referencias = <_RefComercialCtrls>[];
  final _propuesta = <_PropuestaLineaCtrls>[];
  List<Map<String, dynamic>> _aprobadores = const [];

  bool _editadoEnSesion = false;
  bool _cargandoMapa = false;
  bool _guardando = false;
  bool _exportandoPdf = false;
  bool _propuestaAbierta = false;
  Timer? _debounceBorrador;

  int _resolverUid() {
    if (widget.usuarioId > 0) return widget.usuarioId;
    try {
      final uidApp = context.read<AppEstado?>()?.arranque?.usuarioId ?? 0;
      if (uidApp > 0) return uidApp;
    } catch (_) {}
    return widget.api.cacheOffline?.usuarioActual ?? 0;
  }

  AlmacenLocal? _resolverLocal() {
    if (widget.local != null) return widget.local;
    try {
      final locApp = context.read<AppEstado?>()?.local;
      if (locApp != null) return locApp;
    } catch (_) {}
    return widget.api.cacheOffline?.almacen;
  }

  String _claveBorrador(int uid) => 'u${uid}_borrador_ficha_credito_${widget.clienteId}';

  @override
  void initState() {
    super.initState();
    _cargarDesdeMapa(aMapa(widget.datosFicha['ficha_credito']), inicial: true);
    for (final c in _controladoresEscalares) {
      c.addListener(_alEditarCampo);
    }
    unawaited(_restaurarBorradorSiExiste());
  }

  List<TextEditingController> get _controladoresEscalares => [
        _vendedor,
        _codigo,
        _razonSocial,
        _rif,
        _tipoNegocio,
        _direccion,
        _puntoReferencia,
        _telefono1,
        _telefono2,
        _contacto1Nombre,
        _contacto1Cargo,
        _contacto2Nombre,
        _contacto2Cargo,
        _diasSolicitados,
        _montoSolicitado,
        _numeroCotizacion,
      ];

  @override
  void didUpdateWidget(covariant FichaCreditoClienteTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_editadoEnSesion && oldWidget.datosFicha['ficha_credito'] != widget.datosFicha['ficha_credito']) {
      _cargarDesdeMapa(aMapa(widget.datosFicha['ficha_credito']), inicial: false);
    }
  }

  @override
  void dispose() {
    _debounceBorrador?.cancel();
    for (final c in _controladoresEscalares) {
      c.removeListener(_alEditarCampo);
      c.dispose();
    }
    for (final r in _referencias) {
      _desconectarRef(r);
      r.dispose();
    }
    for (final p in _propuesta) {
      _desconectarProp(p);
      p.dispose();
    }
    super.dispose();
  }

  void _programarBorrador() {
    if (!_puedeLlenar || _cargandoMapa) return;
    final loc = _resolverLocal();
    final uid = _resolverUid();
    if (loc == null || uid <= 0) return;
    _debounceBorrador?.cancel();
    _debounceBorrador = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      final payload = <String, dynamic>{
        '_guardado': DateTime.now().toIso8601String(),
        'ficha': _armarMapaActualParaPdf(),
      };
      unawaited(loc.guardar(_claveBorrador(uid), jsonEncode(payload)));
    });
  }

  Future<void> _limpiarBorrador() async {
    _debounceBorrador?.cancel();
    final loc = _resolverLocal();
    final uid = _resolverUid();
    if (loc == null || uid <= 0) return;
    try {
      await loc.guardar(_claveBorrador(uid), '');
    } catch (_) {}
  }

  Future<void> _restaurarBorradorSiExiste() async {
    if (!_puedeLlenar) return;
    final loc = _resolverLocal();
    final uid = _resolverUid();
    if (loc == null || uid <= 0) return;
    try {
      final raw = await loc.leer(_claveBorrador(uid));
      if (raw == null || raw.isEmpty || !mounted || _editadoEnSesion) return;
      final dec = jsonDecode(raw);
      if (dec is! Map<String, dynamic>) return;
      final ts = DateTime.tryParse(aTexto(dec['_guardado']));
      if (ts == null || DateTime.now().difference(ts) > const Duration(days: 7)) {
        await loc.guardar(_claveBorrador(uid), '');
        return;
      }
      final fichaBorrador = aMapa(dec['ficha']);
      if (fichaBorrador.isEmpty || !mounted || _editadoEnSesion) return;
      setState(() {
        _cargarDesdeMapa(fichaBorrador, inicial: false);
        _editadoEnSesion = true;
      });
    } catch (_) {}
  }

  void _alEditarCampo() {
    if (!mounted || _cargandoMapa) return;
    setState(() => _editadoEnSesion = true);
    _programarBorrador();
  }

  void _conectarRef(_RefComercialCtrls r) {
    r.marcas.addListener(_alEditarCampo);
    r.distribuidor.addListener(_alEditarCampo);
    r.confirmadaPor.addListener(_alEditarCampo);
  }

  void _desconectarRef(_RefComercialCtrls r) {
    r.marcas.removeListener(_alEditarCampo);
    r.distribuidor.removeListener(_alEditarCampo);
    r.confirmadaPor.removeListener(_alEditarCampo);
  }

  void _conectarProp(_PropuestaLineaCtrls p) {
    p.nombre.addListener(_alEditarCampo);
    p.marca.addListener(_alEditarCampo);
    p.cant.addListener(_alEditarCampo);
    p.precioUnitario.addListener(_alEditarCampo);
  }

  void _desconectarProp(_PropuestaLineaCtrls p) {
    p.nombre.removeListener(_alEditarCampo);
    p.marca.removeListener(_alEditarCampo);
    p.cant.removeListener(_alEditarCampo);
    p.precioUnitario.removeListener(_alEditarCampo);
  }

  void _cargarDesdeMapa(Map<String, dynamic> fc, {required bool inicial}) {
    _cargandoMapa = true;
    try {
      _cargarDesdeMapaInterno(fc, inicial: inicial);
    } finally {
      _cargandoMapa = false;
    }
  }

  void _cargarDesdeMapaInterno(Map<String, dynamic> fc, {required bool inicial}) {
    final hoy = DateTime.now();
    final hoyYmd = '${hoy.year}-${hoy.month.toString().padLeft(2, '0')}-${hoy.day.toString().padLeft(2, '0')}';
    _fecha = aTexto(fc['fecha']).trim().isNotEmpty ? aTexto(fc['fecha']).trim() : hoyYmd;

    void ponerTexto(TextEditingController ctrl, String valor) {
      if (ctrl.text != valor) ctrl.text = valor;
    }

    ponerTexto(_vendedor, aTexto(fc['vendedor_nombre']));
    ponerTexto(_codigo, aTexto(fc['codigo_cliente']));
    ponerTexto(_razonSocial, aTexto(fc['razon_social']));
    ponerTexto(_rif, aTexto(fc['rif']));
    ponerTexto(_tipoNegocio, aTexto(fc['tipo_negocio']));
    ponerTexto(_direccion, aTexto(fc['direccion']));
    ponerTexto(_puntoReferencia, aTexto(fc['punto_referencia']));
    ponerTexto(_telefono1, aTexto(fc['telefono_1']));
    ponerTexto(_telefono2, aTexto(fc['telefono_2']));
    ponerTexto(_contacto1Nombre, aTexto(fc['contacto_1_nombre']));
    ponerTexto(_contacto1Cargo, aTexto(fc['contacto_1_cargo']));
    ponerTexto(_contacto2Nombre, aTexto(fc['contacto_2_nombre']));
    ponerTexto(_contacto2Cargo, aTexto(fc['contacto_2_cargo']));

    final diasRaw = fc['dias_solicitados'];
    ponerTexto(_diasSolicitados, diasRaw != null && aTexto(diasRaw).trim().isNotEmpty ? '${aInt(diasRaw)}' : '');
    final montoRaw = fc['monto_solicitado'];
    ponerTexto(
      _montoSolicitado,
      montoRaw != null && aTexto(montoRaw).trim().isNotEmpty ? aNum(montoRaw).toStringAsFixed(2) : '',
    );
    ponerTexto(_numeroCotizacion, aTexto(fc['numero_cotizacion']));

    for (final r in _referencias) {
      _desconectarRef(r);
      r.dispose();
    }
    _referencias.clear();
    final refsMapa = aListaDeMapas(fc['referencias_comerciales']);
    if (refsMapa.isEmpty) {
      final vacia = _RefComercialCtrls();
      _conectarRef(vacia);
      _referencias.add(vacia);
    } else {
      for (final m in refsMapa) {
        final item = _RefComercialCtrls(
          marcas: aTexto(m['marcas']),
          distribuidor: aTexto(m['distribuidor']),
          confirmadaPor: aTexto(m['confirmada_por']),
        );
        _conectarRef(item);
        _referencias.add(item);
      }
    }

    for (final p in _propuesta) {
      _desconectarProp(p);
      p.dispose();
    }
    _propuesta.clear();
    final propMapa = aListaDeMapas(fc['propuesta_venta']);
    if (propMapa.isEmpty) {
      final vacia = _PropuestaLineaCtrls();
      _conectarProp(vacia);
      _propuesta.add(vacia);
      if (inicial) _propuestaAbierta = false;
    } else {
      for (final m in propMapa) {
        final c = aNum(m['cant']);
        final u = aNum(m['precio_unitario']);
        final item = _PropuestaLineaCtrls(
          nombre: aTexto(m['nombre']),
          marca: aTexto(m['marca']),
          cant: c > 0 ? cantidad(c) : '',
          precioUnitario: u > 0 ? u.toStringAsFixed(2) : '',
        );
        _conectarProp(item);
        _propuesta.add(item);
      }
      if (inicial) _propuestaAbierta = true;
    }

    _aprobadores = aListaDeMapas(fc['aprobadores']);
    _editadoEnSesion = false;
  }

  bool get _puedeLlenar => aBool(widget.datosFicha['ficha_puede_llenar']);

  double get _totalPropuestaVivo => _propuesta.fold<double>(0, (s, p) => s + p.subtotal);

  int get _lineasPropuestaConDatos => _propuesta.where((p) => p.tieneDatos).length;

  /// Evalúa en vivo los 9 requisitos obligatorios (idéntico a `App\Clientes\FichaCredito::estado`).
  ({int llenos, int total, List<String> faltan}) _evaluarEnVivo() {
    final faltan = <String>[];
    if (_razonSocial.text.trim().isEmpty) faltan.add('Razón social / comercio');
    if (_direccion.text.trim().isEmpty) faltan.add('Dirección');
    if (_tipoNegocio.text.trim().isEmpty) faltan.add('Tipo de negocio');
    if (_puntoReferencia.text.trim().isEmpty) faltan.add('Punto de referencia');
    if (_rif.text.trim().isEmpty) faltan.add('RIF');
    if (_telefono1.text.trim().isEmpty) faltan.add('Teléfono 1');
    if (_contacto1Nombre.text.trim().isEmpty) faltan.add('Nombre del contacto 1');
    if (_contacto1Cargo.text.trim().isEmpty) faltan.add('Cargo del contacto 1');
    if (!_referencias.any((r) => r.esValida)) faltan.add('Referencia comercial (mín. 1)');
    const total = 9;
    return (llenos: total - faltan.length, total: total, faltan: faltan);
  }

  Map<String, dynamic> _armarMapaActualParaPdf() {
    final base = aMapa(widget.datosFicha['ficha_credito']);
    final diasTxt = _diasSolicitados.text.trim();
    final montoTxt = _montoSolicitado.text.trim().replaceAll(',', '.');
    return <String, dynamic>{
      ...base,
      'fecha': _fecha,
      'vendedor_nombre': _vendedor.text.trim(),
      'codigo_cliente': _codigo.text.trim(),
      'razon_social': _razonSocial.text.trim(),
      'rif': _rif.text.trim(),
      'tipo_negocio': _tipoNegocio.text.trim(),
      'direccion': _direccion.text.trim(),
      'punto_referencia': _puntoReferencia.text.trim(),
      'telefono_1': _telefono1.text.trim(),
      'telefono_2': _telefono2.text.trim(),
      'contacto_1_nombre': _contacto1Nombre.text.trim(),
      'contacto_1_cargo': _contacto1Cargo.text.trim(),
      'contacto_2_nombre': _contacto2Nombre.text.trim(),
      'contacto_2_cargo': _contacto2Cargo.text.trim(),
      'dias_solicitados': diasTxt.isEmpty ? null : int.tryParse(diasTxt),
      'monto_solicitado': montoTxt.isEmpty ? null : double.tryParse(montoTxt),
      'numero_cotizacion': _numeroCotizacion.text.trim(),
      'referencias_comerciales': [
        for (final r in _referencias)
          if (r.tieneDatos)
            {
              'marcas': r.marcas.text.trim(),
              'distribuidor': r.distribuidor.text.trim(),
              'confirmada_por': r.confirmadaPor.text.trim(),
            },
      ],
      'propuesta_venta': [
        for (final p in _propuesta)
          if (p.tieneDatos)
            {
              'nombre': p.nombre.text.trim(),
              'marca': p.marca.text.trim(),
              'cant': p.cantNum,
              'precio_unitario': p.precioNum,
              'total': p.subtotal,
            },
      ],
      'propuesta_total': _totalPropuestaVivo,
      'aprobadores': _aprobadores,
    };
  }

  Map<String, dynamic> _armarEstadoParaPdf() {
    final estSrv = aMapa(widget.datosFicha['ficha_estado']);
    if (!_editadoEnSesion && estSrv.isNotEmpty) return estSrv;
    final vivo = _evaluarEnVivo();
    return <String, dynamic>{
      'existe': aBool(estSrv['existe']) || vivo.llenos > 0,
      'completa': vivo.faltan.isEmpty,
      'faltan': vivo.faltan,
      'llenos': vivo.llenos,
      'total': vivo.total,
    };
  }

  Future<void> _elegirFecha() async {
    if (!_puedeLlenar) return;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(_fecha);
    final inicial = m != null
        ? DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!))
        : DateTime.now();
    final elegida = await showDatePicker(
      context: context,
      initialDate: inicial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      helpText: 'Fecha de la ficha de crédito',
    );
    if (elegida == null || !mounted) return;
    setState(() {
      _fecha = '${elegida.year}-${elegida.month.toString().padLeft(2, '0')}-${elegida.day.toString().padLeft(2, '0')}';
      _editadoEnSesion = true;
    });
    _programarBorrador();
  }

  void _agregarReferencia() {
    if (!_puedeLlenar || _referencias.length >= 20) return;
    final nueva = _RefComercialCtrls();
    _conectarRef(nueva);
    setState(() {
      _referencias.add(nueva);
      _editadoEnSesion = true;
    });
    _programarBorrador();
  }

  void _quitarOLimpiarReferencia(int idx) {
    if (!_puedeLlenar || idx < 0 || idx >= _referencias.length) return;
    setState(() {
      if (_referencias.length <= 1) {
        _referencias.first.limpiar();
      } else {
        final quitada = _referencias.removeAt(idx);
        _desconectarRef(quitada);
        quitada.dispose();
      }
      _editadoEnSesion = true;
    });
    _programarBorrador();
  }

  void _agregarLineaPropuesta() {
    if (!_puedeLlenar || _propuesta.length >= 50) return;
    final nueva = _PropuestaLineaCtrls();
    _conectarProp(nueva);
    setState(() {
      _propuesta.add(nueva);
      _propuestaAbierta = true;
      _editadoEnSesion = true;
    });
    _programarBorrador();
  }

  void _quitarOLimpiarPropuesta(int idx) {
    if (!_puedeLlenar || idx < 0 || idx >= _propuesta.length) return;
    setState(() {
      if (_propuesta.length <= 1) {
        _propuesta.first.limpiar();
      } else {
        final quitada = _propuesta.removeAt(idx);
        _desconectarProp(quitada);
        quitada.dispose();
      }
      _editadoEnSesion = true;
    });
    _programarBorrador();
  }

  Map<String, String> _construirCamposPost() {
    final campos = <String, String>{
      'fecha': _fecha.trim(),
      'vendedor_nombre': _vendedor.text.trim(),
      'codigo_cliente': _codigo.text.trim(),
      'razon_social': _razonSocial.text.trim(),
      'rif': _rif.text.trim(),
      'tipo_negocio': _tipoNegocio.text.trim(),
      'direccion': _direccion.text.trim(),
      'punto_referencia': _puntoReferencia.text.trim(),
      'telefono_1': _telefono1.text.trim(),
      'telefono_2': _telefono2.text.trim(),
      'contacto_1_nombre': _contacto1Nombre.text.trim(),
      'contacto_1_cargo': _contacto1Cargo.text.trim(),
      'contacto_2_nombre': _contacto2Nombre.text.trim(),
      'contacto_2_cargo': _contacto2Cargo.text.trim(),
      'dias_solicitados': _diasSolicitados.text.trim(),
      'monto_solicitado': _montoSolicitado.text.trim().replaceAll(',', '.'),
      'numero_cotizacion': _numeroCotizacion.text.trim(),
    };

    var iRef = 0;
    for (final r in _referencias) {
      if (!r.tieneDatos) continue;
      campos['referencias_comerciales[$iRef][marcas]'] = r.marcas.text.trim();
      campos['referencias_comerciales[$iRef][distribuidor]'] = r.distribuidor.text.trim();
      campos['referencias_comerciales[$iRef][confirmada_por]'] = r.confirmadaPor.text.trim();
      iRef++;
    }

    var iProp = 0;
    for (final p in _propuesta) {
      if (!p.tieneDatos) continue;
      campos['propuesta_venta[$iProp][nombre]'] = p.nombre.text.trim();
      campos['propuesta_venta[$iProp][marca]'] = p.marca.text.trim();
      campos['propuesta_venta[$iProp][cant]'] = p.cant.text.trim().replaceAll(',', '.');
      campos['propuesta_venta[$iProp][precio_unitario]'] = p.precioUnitario.text.trim().replaceAll(',', '.');
      iProp++;
    }

    // Preserva firmas previas de aprobadores también cuando edita un usuario administrativo desde la app.
    for (var i = 0; i < _aprobadores.length; i++) {
      final a = _aprobadores[i];
      final nom = aTexto(a['nombre_apellido']).trim();
      final ci = aTexto(a['firma_ci']).trim();
      if (nom.isEmpty && ci.isEmpty) continue;
      campos['aprobadores[$i][nombre_apellido]'] = nom;
      campos['aprobadores[$i][firma_ci]'] = ci;
    }

    return campos;
  }

  Future<bool> _encolarFichaOffline(Map<String, String> camposPost) async {
    final uid = _resolverUid();
    final loc = _resolverLocal();
    if (uid <= 0) return false;

    final vivo = _evaluarEnVivo();
    final nuevoEstado = <String, dynamic>{
      'existe': true,
      'completa': vivo.faltan.isEmpty,
      'faltan': vivo.faltan,
      'llenos': vivo.llenos,
      'total': vivo.total,
      'pendiente_offline': true,
    };
    final nuevaFicha = <String, dynamic>{
      ..._armarMapaActualParaPdf(),
      '_pendiente_offline': true,
    };
    final nomCliente = _razonSocial.text.trim().isNotEmpty
        ? _razonSocial.text.trim()
        : aTexto(aMapa(widget.datosFicha['cliente'])['nombre']);

    await ColaFichaCreditoOffline.instancia.encolar(
      usuarioId: uid,
      clienteId: widget.clienteId,
      clienteNombre: nomCliente,
      camposPost: camposPost,
      fichaMapa: nuevaFicha,
      estadoMapa: nuevoEstado,
      local: loc,
    );
    await _limpiarBorrador();
    if (!mounted) return true;
    _cargarDesdeMapa(nuevaFicha, inicial: false);
    widget.alActualizar(
      estado: nuevoEstado,
      ficha: nuevaFicha,
      credito: widget.datosFicha['ficha_credito_aprobado'] is Map
          ? aMapa(widget.datosFicha['ficha_credito_aprobado'])
          : null,
    );
    avisoCorto(
      context,
      'Ficha guardada sin conexión: se enviará sola al recuperar señal. Ya puedes exportar el PDF.',
    );
    return true;
  }

  Future<void> _guardar() async {
    if (!_puedeLlenar || _guardando) return;
    FocusScope.of(context).unfocus();
    final camposPost = _construirCamposPost();
    setState(() => _guardando = true);
    try {
      // Si el cliente acaba de crearse offline (`idTemporal < 0`), se encola directo esperando su ID definitivo.
      if (widget.clienteId < 0) {
        final ok = await _encolarFichaOffline(camposPost);
        if (!ok && mounted) {
          avisoCorto(context, 'Sin conexión: no se pudo guardar la ficha de crédito.', mal: true);
        }
        return;
      }
      final rutaPost = widget.rutaGuardar ?? '/clientes/${widget.clienteId}/ficha-credito';
      final res = exigirExito(
        await widget.api.post(rutaPost, camposPost),
      );
      await _limpiarBorrador();
      final uid = _resolverUid();
      if (uid > 0) {
        final pend = ColaFichaCreditoOffline.instancia.pendienteEnMemoriaDeCliente(uid, widget.clienteId);
        if (pend != null) {
          await ColaFichaCreditoOffline.instancia.eliminar(uid, pend.clave, local: _resolverLocal());
        }
      }
      if (!mounted) return;
      final nuevoEstado = res['estado'] is Map ? aMapa(res['estado']) : _armarEstadoParaPdf();
      final nuevaFicha = res['ficha'] is Map
          ? aMapa(res['ficha'])
          : (res['datos'] is Map ? aMapa(res['datos']) : _armarMapaActualParaPdf());
      final nuevoCredito = res['credito'] is Map ? aMapa(res['credito']) : null;

      _cargarDesdeMapa(nuevaFicha, inicial: false);
      widget.alActualizar(
        estado: nuevoEstado,
        ficha: nuevaFicha,
        credito: res.containsKey('credito') ? nuevoCredito : (widget.datosFicha['ficha_credito_aprobado'] is Map ? aMapa(widget.datosFicha['ficha_credito_aprobado']) : null),
      );
      final msg = aTexto(res['msg']).trim();
      avisoCorto(context, msg.isEmpty ? 'Ficha de crédito guardada.' : msg);
    } on ApiError catch (e) {
      if (e.sinRed && await _encolarFichaOffline(camposPost)) {
        return;
      }
      if (!mounted) return;
      avisoCorto(
        context,
        e.sinRed ? 'Sin conexión: no se pudo guardar la ficha de crédito.' : e.mensaje,
        mal: true,
      );
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _exportarPdf({required bool compartir}) async {
    if (_exportandoPdf) return;
    FocusScope.of(context).unfocus();
    setState(() => _exportandoPdf = true);
    try {
      final fichaPdf = _armarMapaActualParaPdf();
      final estadoPdf = _armarEstadoParaPdf();
      final cliente = aMapa(widget.datosFicha['cliente']);
      final credito = widget.datosFicha['ficha_credito_aprobado'] is Map
          ? aMapa(widget.datosFicha['ficha_credito_aprobado'])
          : null;
      final deuda = aNum(widget.datosFicha['deuda']);

      if (widget.alExportarPdf != null) {
        final bytes = PdfFichaCredito.generar(
          ficha: fichaPdf,
          estado: estadoPdf,
          cliente: cliente,
          creditoAprobado: credito,
          deudaActual: deuda,
        );
        final nombre = PdfFichaCredito.nombreArchivoSugerido(ficha: fichaPdf, cliente: cliente);
        await widget.alExportarPdf!(bytes, nombre, compartir);
        return;
      }

      final err = compartir
          ? await PdfFichaCredito.exportarYCompartir(
              ficha: fichaPdf,
              estado: estadoPdf,
              cliente: cliente,
              creditoAprobado: credito,
              deudaActual: deuda,
            )
          : await PdfFichaCredito.abrirParaVerOImprimir(
              ficha: fichaPdf,
              estado: estadoPdf,
              cliente: cliente,
              creditoAprobado: credito,
              deudaActual: deuda,
            );
      if (err != null && mounted) {
        avisoCorto(context, err, mal: true);
      }
    } finally {
      if (mounted) setState(() => _exportandoPdf = false);
    }
  }

  String _fechaLegible(String ymd) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(ymd.trim());
    if (m == null) return ymd.isEmpty ? 'Seleccionar fecha' : ymd;
    const meses = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
    final mesIdx = (int.tryParse(m.group(2)!) ?? 1).clamp(1, 12) - 1;
    return '${int.parse(m.group(3)!)} ${meses[mesIdx]} ${m.group(1)}';
  }

  @override
  Widget build(BuildContext context) {
    final fondoAgrupado = pal.pantalla(const Color(0xFFF2F4F7));
    return ColoredBox(
      color: fondoAgrupado,
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final escalaTexto = MediaQuery.textScalerOf(context).scale(1);
                final dosColumnas = constraints.maxWidth >= 340 && escalaTexto <= 1.25;
                return ListView(
                  key: const ValueKey('fc_lista'),
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                  children: [
                    _tarjetaCabeceraEstado(),
                    if (!_puedeLlenar) ...[
                      const SizedBox(height: 12),
                      _avisoSoloLectura(),
                    ],
                    const SizedBox(height: 18),
                    _encabezadoSeccion(
                      icono: Icons.storefront_rounded,
                      titulo: 'Datos del comercio y solicitud',
                      etiqueta: 'Obligatorio',
                      colorEtiqueta: _ambar,
                    ),
                    const SizedBox(height: 8),
                    _seccionComercio(dosColumnas: dosColumnas),
                    const SizedBox(height: 20),
                    _encabezadoSeccion(
                      icono: Icons.badge_rounded,
                      titulo: 'Personas de contacto',
                      etiqueta: 'Contacto 1 requerido',
                      colorEtiqueta: _ambar,
                    ),
                    const SizedBox(height: 8),
                    _seccionContactos(dosColumnas: dosColumnas),
                    const SizedBox(height: 20),
                    _encabezadoSeccion(
                      icono: Icons.handshake_rounded,
                      titulo: 'Referencias comerciales',
                      etiqueta: _referencias.any((r) => r.esValida) ? 'Lista' : 'Mín. 1 *',
                      colorEtiqueta: _referencias.any((r) => r.esValida) ? _verde : _ambar,
                    ),
                    const SizedBox(height: 8),
                    _seccionReferencias(),
                    const SizedBox(height: 20),
                    _encabezadoSeccion(
                      icono: Icons.credit_score_rounded,
                      titulo: 'Solicitud de crédito',
                      etiqueta: 'Dirección aprueba',
                      colorEtiqueta: azulPrimario,
                    ),
                    const SizedBox(height: 8),
                    _seccionSolicitudCredito(dosColumnas: dosColumnas),
                    const SizedBox(height: 20),
                    _encabezadoSeccion(
                      icono: Icons.inventory_2_outlined,
                      titulo: 'Propuesta de venta',
                      etiqueta: 'Opcional',
                      colorEtiqueta: pal.gris,
                    ),
                    const SizedBox(height: 8),
                    _seccionPropuestaVenta(dosColumnas: dosColumnas),
                  ],
                );
              },
            ),
          ),
          if (_puedeLlenar) _barraInferiorGuardar(),
        ],
      ),
    );
  }

  Widget _tarjetaCabeceraEstado() {
    final estSrv = aMapa(widget.datosFicha['ficha_estado']);
    final existeGuardada = aBool(estSrv['existe']);
    final fcGuardada = aMapa(widget.datosFicha['ficha_credito']);
    final enColaOffline = aBool(estSrv['pendiente_offline']) || aBool(fcGuardada['_pendiente_offline']);
    final actPor = aTexto(fcGuardada['actualizado_por']).trim();
    final actEn = aTexto(fcGuardada['actualizado_en']).trim();
    final imprimirUrl = aTexto(widget.datosFicha['ficha_imprimir_url']).trim();

    final vivo = _evaluarEnVivo();
    final total = _editadoEnSesion
        ? vivo.total
        : (aInt(estSrv['total']) > 0 ? aInt(estSrv['total']) : vivo.total);
    final llenos = _editadoEnSesion
        ? vivo.llenos
        : (estSrv.isNotEmpty ? aInt(estSrv['llenos']).clamp(0, total) : vivo.llenos);
    final faltan = _editadoEnSesion
        ? vivo.faltan
        : (estSrv['faltan'] is List
            ? [
                for (final x in estSrv['faltan'] as List)
                  if (aTexto(x).trim().isNotEmpty) aTexto(x).trim(),
              ]
            : vivo.faltan);
    final completa = _editadoEnSesion
        ? vivo.faltan.isEmpty
        : (aBool(estSrv['completa']) || (existeGuardada && llenos >= total));
    final sinLlenar = !existeGuardada && !_editadoEnSesion;

    final Color colorBase;
    final Color fondoSuave;
    final IconData iconoEstado;
    final String tituloEstado;
    final String subtituloEstado;

    if (completa) {
      colorBase = _verde;
      fondoSuave = pal.claro(const Color(0xFFE7F6ED));
      iconoEstado = Icons.verified_rounded;
      tituloEstado = _editadoEnSesion ? 'Lista para guardar' : 'Ficha de crédito completa';
      subtituloEstado = _editadoEnSesion
          ? 'Todos los requisitos obligatorios están llenos. Toca Guardar para registrar.'
          : 'Documentación comercial completa para pedidos a crédito.';
    } else if (sinLlenar) {
      colorBase = _rojo;
      fondoSuave = pal.claro(const Color(0xFFFDEEED));
      iconoEstado = Icons.assignment_late_rounded;
      tituloEstado = 'Ficha sin llenar';
      subtituloEstado = 'Completa los datos del comercio, contacto principal y al menos 1 referencia.';
    } else {
      colorBase = _ambar;
      fondoSuave = pal.claro(const Color(0xFFFFF4E2));
      iconoEstado = Icons.pending_actions_rounded;
      tituloEstado = 'Ficha incompleta';
      subtituloEstado = 'Faltan ${faltan.length} ${faltan.length == 1 ? 'dato obligatorio' : 'datos obligatorios'} para completarla:';
    }

    final tintaEstado = pal.oscuro(colorBase);
    final credRaw = widget.datosFicha['ficha_credito_aprobado'];
    final cred = credRaw is Map && credRaw.isNotEmpty ? aMapa(credRaw) : null;

    return Container(
      key: const ValueKey('fc_estado_banner'),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: pal.borde),
        boxShadow: [
          if (!pal.nocturno)
            const BoxShadow(
              color: Color(0x0A0F172A),
              blurRadius: 12,
              offset: Offset(0, 3),
            ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Franja superior de estado + barra de progreso de 9 segmentos
          Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 13),
            decoration: BoxDecoration(
              color: fondoSuave,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(17)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: tintaEstado.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(iconoEstado, size: 20, color: tintaEstado),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tituloEstado,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                              color: tintaEstado,
                            ),
                          ),
                          if (actPor.isNotEmpty || actEn.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Text(
                                [if (actPor.isNotEmpty) 'Por $actPor', if (actEn.isNotEmpty) actEn].join(' · '),
                                style: TextStyle(fontSize: 11.5, color: tintaEstado.withValues(alpha: 0.82)),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: pal.tarjeta.withValues(alpha: pal.nocturno ? 0.55 : 0.9),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: tintaEstado.withValues(alpha: 0.3)),
                      ),
                      child: Text(
                        '$llenos/$total',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: tintaEstado,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // Medidor segmentado de 9 pasos estilo iOS Health/Wallet
                Row(
                  children: [
                    for (var i = 0; i < total; i++) ...[
                      if (i > 0) const SizedBox(width: 4),
                      Expanded(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          height: 5,
                          decoration: BoxDecoration(
                            color: i < llenos ? tintaEstado : tintaEstado.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 9),
                Text(
                  subtituloEstado,
                  style: TextStyle(fontSize: 12.8, height: 1.35, fontWeight: FontWeight.w500, color: tintaEstado),
                ),
                if (enColaOffline) ...[
                  const SizedBox(height: 8),
                  Container(
                    key: const ValueKey('fc_pendiente_offline_badge'),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: pal.tarjeta.withValues(alpha: pal.nocturno ? 0.6 : 0.92),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: pal.oscuro(_ambar).withValues(alpha: 0.45)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.cloud_upload_outlined, size: 16, color: pal.oscuro(_ambar)),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            'Guardada sin conexión · se enviará sola al volver la señal',
                            style: TextStyle(
                              fontSize: 11.8,
                              fontWeight: FontWeight.w700,
                              color: pal.oscuro(_ambar),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (!completa && !sinLlenar && faltan.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final item in faltan)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 4),
                          decoration: BoxDecoration(
                            color: pal.tarjeta.withValues(alpha: pal.nocturno ? 0.5 : 0.85),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: tintaEstado.withValues(alpha: 0.28)),
                          ),
                          child: Text(
                            item,
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: tintaEstado),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),

          Divider(height: 1, thickness: 1, color: pal.rayaSuave),

          // Franja de aprobación de Dirección
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              children: [
                Icon(
                  cred != null ? Icons.workspace_premium_rounded : Icons.hourglass_bottom_rounded,
                  size: 20,
                  color: cred != null ? pal.oscuro(_verde) : pal.gris,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Aprobación de Dirección',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta),
                      ),
                      Text(
                        cred != null
                            ? [
                                if (aTexto(cred['por']).isNotEmpty) 'Por ${aTexto(cred['por'])}',
                                if (aTexto(cred['cuando']).isNotEmpty) aTexto(cred['cuando']),
                              ].join(' · ')
                            : 'Días y cupo máximo autorizados',
                        style: TextStyle(fontSize: 11.5, color: pal.gris),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  key: const ValueKey('fc_aprobacion_pill'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
                  decoration: BoxDecoration(
                    color: cred != null ? pal.claro(const Color(0xFFE7F6ED)) : pal.superficie,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: cred != null ? _verde.withValues(alpha: 0.45) : pal.borde,
                    ),
                  ),
                  child: Text(
                    cred != null ? '${aInt(cred['dias'])} días · ${usd(aNum(cred['monto']))}' : 'Sin aprobar',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: cred != null ? pal.oscuro(_verde) : pal.gris,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),

          Divider(height: 1, thickness: 1, color: pal.rayaSuave),

          // Acciones de exportación PDF e impresión (mín. 44 dp de alto según Apple HIG)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    key: const ValueKey('fc_btn_exportar_pdf'),
                    onPressed: _exportandoPdf ? null : () => _exportarPdf(compartir: true),
                    icon: _exportandoPdf
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: pal.azulPrimario),
                          )
                        : const Icon(Icons.picture_as_pdf_rounded, size: 18),
                    label: Text(_exportandoPdf ? 'Generando…' : 'Exportar PDF'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      backgroundColor: pal.seleccion,
                      foregroundColor: pal.oscuro(azulGhm),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('fc_btn_abrir_pdf'),
                    onPressed: _exportandoPdf ? null : () => _exportarPdf(compartir: false),
                    icon: const Icon(Icons.print_outlined, size: 18),
                    label: const Text('Ver / Imprimir'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      foregroundColor: pal.tinta,
                      side: BorderSide(color: pal.borde),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                if (imprimirUrl.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 44,
                    height: 44,
                    child: IconButton.outlined(
                      key: const ValueKey('fc_btn_imprimir_web'),
                      tooltip: 'Abrir versión imprimible web',
                      onPressed: () => abrirEnlace(context, imprimirUrl),
                      icon: Icon(Icons.open_in_new_rounded, size: 18, color: pal.gris),
                      style: IconButton.styleFrom(
                        side: BorderSide(color: pal.borde),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _avisoSoloLectura() {
    return Container(
      key: const ValueKey('fc_solo_lectura_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.borde),
      ),
      child: Row(
        children: [
          Icon(Icons.lock_outline_rounded, size: 19, color: pal.gris),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Modo solo lectura: solo el vendedor asignado, Dirección o personal autorizado puede editar esta ficha. Puedes revisar los datos y exportar el PDF.',
              style: TextStyle(fontSize: 12.5, height: 1.35, color: pal.gris),
            ),
          ),
        ],
      ),
    );
  }

  Widget _encabezadoSeccion({
    required IconData icono,
    required String titulo,
    required String etiqueta,
    required Color colorEtiqueta,
  }) {
    final colorTxt = colorEtiqueta == pal.gris ? pal.gris : pal.oscuro(colorEtiqueta);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Icon(icono, size: 17, color: pal.oscuro(azulGhm)),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              titulo,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
                color: pal.tinta,
              ),
            ),
          ),
          Text(
            etiqueta,
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: colorTxt),
          ),
        ],
      ),
    );
  }

  Widget _contenedorGrupo(List<Widget> hijos) {
    return Container(
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: hijos,
      ),
    );
  }

  Widget _divisorGrupo() => Divider(height: 1, thickness: 1, indent: 16, color: pal.rayaSuave);

  Widget _seccionComercio({required bool dosColumnas}) {
    return _contenedorGrupo([
      // Selector de fecha estilo fila nativa iOS (mínimo 48 dp de alto)
      InkWell(
        key: const ValueKey('fc_selector_fecha'),
        onTap: _puedeLlenar ? _elegirFecha : null,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Fecha de solicitud', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.gris)),
                      const SizedBox(height: 2),
                      Text(
                        '${_fechaLegible(_fecha)}  ($_fecha)',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: pal.tinta,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                if (_puedeLlenar)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.calendar_today_rounded, size: 17, color: pal.azulPrimario),
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right_rounded, size: 20, color: pal.gris2),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
      _divisorGrupo(),
      _parAdaptable(
        dosColumnas: dosColumnas,
        izquierdo: _campoGrupo(
          campoKey: const ValueKey('fc_vendedor'),
          etiqueta: 'Vendedor',
          controlador: _vendedor,
          hint: 'Nombre del asesor',
          capitalizacion: TextCapitalization.words,
        ),
        derecho: _campoGrupo(
          campoKey: const ValueKey('fc_codigo'),
          etiqueta: 'Código de cliente',
          controlador: _codigo,
          hint: 'Ej. CO0045',
        ),
      ),
      _divisorGrupo(),
      _campoGrupo(
        campoKey: const ValueKey('fc_razon_social'),
        etiqueta: 'Razón social o nombre del comercio',
        obligatorio: true,
        controlador: _razonSocial,
        hint: 'Nombre legal o comercial del cliente',
        capitalizacion: TextCapitalization.words,
      ),
      _divisorGrupo(),
      _campoGrupo(
        campoKey: const ValueKey('fc_rif'),
        etiqueta: 'RIF / Documento fiscal',
        obligatorio: true,
        controlador: _rif,
        hint: 'Ej. J-12345678-9',
        capitalizacion: TextCapitalization.characters,
      ),
      _divisorGrupo(),
      _campoGrupo(
        campoKey: const ValueKey('fc_tipo_negocio'),
        etiqueta: 'Tipo de negocio',
        obligatorio: true,
        controlador: _tipoNegocio,
        hint: 'Ej. Autorepuestos, Lubricentro, Taller…',
        capitalizacion: TextCapitalization.sentences,
        pieOpcional: _puedeLlenar
            ? _chipsSugerencias(
                opciones: _tiposNegocioSugeridos,
                valorActual: _tipoNegocio.text,
                alElegir: (v) => _tipoNegocio.text = v,
              )
            : null,
      ),
      _divisorGrupo(),
      _campoGrupo(
        campoKey: const ValueKey('fc_direccion'),
        etiqueta: 'Dirección fiscal o del local',
        obligatorio: true,
        controlador: _direccion,
        hint: 'Avenida, calle, local, sector y ciudad',
        capitalizacion: TextCapitalization.sentences,
        maxLines: 3,
      ),
      _divisorGrupo(),
      _campoGrupo(
        campoKey: const ValueKey('fc_punto_referencia'),
        etiqueta: 'Punto de referencia',
        obligatorio: true,
        controlador: _puntoReferencia,
        hint: 'Frente a, al lado de, esquina cercana…',
        capitalizacion: TextCapitalization.sentences,
        maxLines: 2,
      ),
      _divisorGrupo(),
      _parAdaptable(
        dosColumnas: dosColumnas,
        izquierdo: _campoGrupo(
          campoKey: const ValueKey('fc_telefono_1'),
          etiqueta: 'Teléfono 1',
          obligatorio: true,
          controlador: _telefono1,
          hint: '0414-0000000',
          teclado: TextInputType.phone,
        ),
        derecho: _campoGrupo(
          campoKey: const ValueKey('fc_telefono_2'),
          etiqueta: 'Teléfono 2',
          controlador: _telefono2,
          hint: 'Opcional',
          teclado: TextInputType.phone,
        ),
      ),
    ]);
  }

  Widget _seccionContactos({required bool dosColumnas}) {
    return _contenedorGrupo([
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
        child: Text(
          'CONTACTO PRINCIPAL',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: pal.oscuro(azulGhm)),
        ),
      ),
      _campoGrupo(
        campoKey: const ValueKey('fc_contacto_1_nombre'),
        etiqueta: 'Nombre y apellido (Contacto 1)',
        obligatorio: true,
        controlador: _contacto1Nombre,
        hint: 'Quién autoriza o recibe',
        capitalizacion: TextCapitalization.words,
      ),
      _divisorGrupo(),
      _campoGrupo(
        campoKey: const ValueKey('fc_contacto_1_cargo'),
        etiqueta: 'Cargo (Contacto 1)',
        obligatorio: true,
        controlador: _contacto1Cargo,
        hint: 'Ej. Propietario, Encargado, Compras',
        capitalizacion: TextCapitalization.words,
        pieOpcional: _puedeLlenar
            ? _chipsSugerencias(
                opciones: _cargosSugeridos,
                valorActual: _contacto1Cargo.text,
                alElegir: (v) => _contacto1Cargo.text = v,
              )
            : null,
      ),
      _divisorGrupo(),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
        child: Text(
          'SEGUNDO CONTACTO (OPCIONAL)',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: pal.gris),
        ),
      ),
      _parAdaptable(
        dosColumnas: dosColumnas,
        izquierdo: _campoGrupo(
          campoKey: const ValueKey('fc_contacto_2_nombre'),
          etiqueta: 'Nombre y apellido',
          controlador: _contacto2Nombre,
          hint: 'Opcional',
          capitalizacion: TextCapitalization.words,
        ),
        derecho: _campoGrupo(
          campoKey: const ValueKey('fc_contacto_2_cargo'),
          etiqueta: 'Cargo',
          controlador: _contacto2Cargo,
          hint: 'Opcional',
          capitalizacion: TextCapitalization.words,
        ),
      ),
    ]);
  }

  Widget _seccionReferencias() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < _referencias.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _tarjetaReferencia(i, _referencias[i]),
        ],
        if (_puedeLlenar) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const ValueKey('fc_agregar_referencia'),
            onPressed: _agregarReferencia,
            icon: const Icon(Icons.add_circle_outline_rounded, size: 19),
            label: const Text('Agregar referencia comercial'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
              backgroundColor: pal.tarjeta,
              foregroundColor: pal.oscuro(azulGhm),
              side: BorderSide(color: pal.borde),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 13.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ],
    );
  }

  Widget _tarjetaReferencia(int idx, _RefComercialCtrls ref) {
    final esUnica = _referencias.length == 1;
    final habilitarQuitar = _puedeLlenar && (!esUnica || ref.tieneDatos);

    return _contenedorGrupo([
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 8, 2),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: ref.esValida ? pal.claro(const Color(0xFFE7F6ED)) : pal.superficie,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Referencia #${idx + 1}${idx == 0 ? ' *' : ''}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: ref.esValida ? pal.oscuro(_verde) : pal.tinta2,
                ),
              ),
            ),
            const Spacer(),
            if (_puedeLlenar)
              SizedBox(
                width: 44,
                height: 44,
                child: IconButton(
                  key: ValueKey('fc_quitar_ref_$idx'),
                  tooltip: esUnica ? 'Limpiar referencia' : 'Eliminar referencia',
                  onPressed: habilitarQuitar ? () => _quitarOLimpiarReferencia(idx) : null,
                  icon: Icon(
                    esUnica ? Icons.backspace_outlined : Icons.delete_outline_rounded,
                    size: 19,
                    color: habilitarQuitar ? pal.oscuro(_rojo) : pal.gris2,
                  ),
                ),
              ),
          ],
        ),
      ),
      _campoGrupo(
        campoKey: ValueKey('fc_ref_${idx}_marcas'),
        etiqueta: 'Marcas que comercializa',
        obligatorio: idx == 0,
        controlador: ref.marcas,
        hint: 'Ej. Shell, Mobil, Bosch, Duncan…',
        capitalizacion: TextCapitalization.words,
      ),
      _divisorGrupo(),
      _campoGrupo(
        campoKey: ValueKey('fc_ref_${idx}_distribuidor'),
        etiqueta: 'Distribuidor / Proveedor',
        obligatorio: idx == 0,
        controlador: ref.distribuidor,
        hint: 'Nombre de la casa distribuidora',
        capitalizacion: TextCapitalization.words,
      ),
      _divisorGrupo(),
      _campoGrupo(
        campoKey: ValueKey('fc_ref_${idx}_confirmada'),
        etiqueta: 'Confirmada por (teléfono o persona)',
        controlador: ref.confirmadaPor,
        hint: 'Opcional · quién validó la referencia',
        capitalizacion: TextCapitalization.words,
      ),
    ]);
  }

  Widget _seccionSolicitudCredito({required bool dosColumnas}) {
    final diasActual = int.tryParse(_diasSolicitados.text.trim());
    return _contenedorGrupo([
      _parAdaptable(
        dosColumnas: dosColumnas,
        izquierdo: _campoGrupo(
          campoKey: const ValueKey('fc_dias_solicitados'),
          etiqueta: 'Días solicitados',
          controlador: _diasSolicitados,
          hint: 'Ej. 15',
          teclado: TextInputType.number,
          formatters: [FilteringTextInputFormatter.digitsOnly],
          sufijoTexto: 'días',
        ),
        derecho: _campoGrupo(
          campoKey: const ValueKey('fc_monto_solicitado'),
          etiqueta: 'Monto solicitado (\$)',
          controlador: _montoSolicitado,
          hint: '0.00',
          teclado: const TextInputType.numberWithOptions(decimal: true),
          prefijoTexto: '\$ ',
        ),
      ),
      if (_puedeLlenar)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final d in _diasCreditoSugeridos)
                _ChipOpcionRapida(
                  etiqueta: '$d días',
                  activo: diasActual == d,
                  alTocar: () => _diasSolicitados.text = '$d',
                ),
            ],
          ),
        ),
      _divisorGrupo(),
      _campoGrupo(
        campoKey: const ValueKey('fc_numero_cotizacion'),
        etiqueta: 'N.º de cotización vinculada',
        controlador: _numeroCotizacion,
        hint: 'Opcional · Ej. COT-2026/0150',
      ),
      _divisorGrupo(),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 11, 16, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, size: 16, color: pal.gris),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Estos montos representan la solicitud comercial. La aprobación definitiva de días y límite de crédito la realiza Dirección.',
                style: TextStyle(fontSize: 12, height: 1.35, color: pal.gris),
              ),
            ),
          ],
        ),
      ),
      if (_aprobadores.any((a) => aTexto(a['nombre_apellido']).trim().isNotEmpty || aTexto(a['firma_ci']).trim().isNotEmpty)) ...[
        _divisorGrupo(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 11, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'FIRMAS REGISTRADAS EN PLANILLA',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.4, color: pal.gris),
              ),
              const SizedBox(height: 6),
              for (final a in _aprobadores)
                if (aTexto(a['nombre_apellido']).trim().isNotEmpty || aTexto(a['firma_ci']).trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      [
                        if (aTexto(a['nombre_apellido']).trim().isNotEmpty) aTexto(a['nombre_apellido']).trim(),
                        if (aTexto(a['firma_ci']).trim().isNotEmpty) 'C.I./Firma: ${aTexto(a['firma_ci']).trim()}',
                      ].join(' · '),
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.tinta),
                    ),
                  ),
            ],
          ),
        ),
      ],
    ]);
  }

  Widget _seccionPropuestaVenta({required bool dosColumnas}) {
    final cantLineas = _lineasPropuestaConDatos;
    final total = _totalPropuestaVivo;
    final subtitulo = cantLineas > 0
        ? '$cantLineas ${cantLineas == 1 ? 'producto' : 'productos'} · Total ${usd(total)}'
        : 'Detalla productos, cantidades y precios si aplica';

    return Container(
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borde),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const ValueKey('fc_expansion_propuesta'),
          initiallyExpanded: _propuestaAbierta,
          onExpansionChanged: (v) => setState(() => _propuestaAbierta = v),
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
          title: Text(
            'Productos de la propuesta',
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta),
          ),
          subtitle: Text(
            subtitulo,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: cantLineas > 0 ? FontWeight.w700 : FontWeight.w500,
              color: cantLineas > 0 ? pal.oscuro(_verde) : pal.gris,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          children: [
            for (var i = 0; i < _propuesta.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _tarjetaProductoPropuesta(i, _propuesta[i], dosColumnas: dosColumnas),
            ],
            if (_puedeLlenar) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const ValueKey('fc_agregar_producto'),
                onPressed: _agregarLineaPropuesta,
                icon: const Icon(Icons.add_rounded, size: 19),
                label: const Text('Agregar producto a la propuesta'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                  foregroundColor: pal.oscuro(azulGhm),
                  side: BorderSide(color: pal.borde),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Container(
              key: const ValueKey('fc_propuesta_total_box'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: pal.superficie,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: pal.borde),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Total propuesta estimada',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta2),
                    ),
                  ),
                  Text(
                    usd(total),
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: pal.oscuro(azulGhm),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tarjetaProductoPropuesta(int idx, _PropuestaLineaCtrls p, {required bool dosColumnas}) {
    final esUnica = _propuesta.length == 1;
    final habilitarQuitar = _puedeLlenar && (!esUnica || p.tieneDatos);
    final sub = p.subtotal;

    return Container(
      decoration: BoxDecoration(
        color: pal.superficie.withValues(alpha: pal.nocturno ? 0.45 : 0.7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 6, 0),
            child: Row(
              children: [
                Text(
                  'Ítem #${idx + 1}',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.gris),
                ),
                if (sub > 0) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: pal.claro(const Color(0xFFE7F6ED)),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      usd(sub),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: pal.oscuro(_verde),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                if (_puedeLlenar)
                  SizedBox(
                    width: 44,
                    height: 44,
                    child: IconButton(
                      key: ValueKey('fc_quitar_prop_$idx'),
                      tooltip: esUnica ? 'Limpiar producto' : 'Quitar producto',
                      onPressed: habilitarQuitar ? () => _quitarOLimpiarPropuesta(idx) : null,
                      icon: Icon(
                        esUnica ? Icons.backspace_outlined : Icons.delete_outline_rounded,
                        size: 18,
                        color: habilitarQuitar ? pal.oscuro(_rojo) : pal.gris2,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          _campoGrupo(
            campoKey: ValueKey('fc_prop_${idx}_nombre'),
            etiqueta: 'Producto',
            controlador: p.nombre,
            hint: 'Descripción del producto',
            capitalizacion: TextCapitalization.sentences,
          ),
          _divisorGrupo(),
          _campoGrupo(
            campoKey: ValueKey('fc_prop_${idx}_marca'),
            etiqueta: 'Marca',
            controlador: p.marca,
            hint: 'Marca comercial',
            capitalizacion: TextCapitalization.words,
          ),
          _divisorGrupo(),
          _parAdaptable(
            dosColumnas: dosColumnas,
            izquierdo: _campoGrupo(
              campoKey: ValueKey('fc_prop_${idx}_cant'),
              etiqueta: 'Cantidad',
              controlador: p.cant,
              hint: '0',
              teclado: const TextInputType.numberWithOptions(decimal: true),
            ),
            derecho: _campoGrupo(
              campoKey: ValueKey('fc_prop_${idx}_precio'),
              etiqueta: 'Precio unit. (\$)',
              controlador: p.precioUnitario,
              hint: '0.00',
              teclado: const TextInputType.numberWithOptions(decimal: true),
              prefijoTexto: '\$ ',
            ),
          ),
        ],
      ),
    );
  }

  Widget _parAdaptable({
    required bool dosColumnas,
    required Widget izquierdo,
    required Widget derecho,
  }) {
    if (!dosColumnas) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          izquierdo,
          _divisorGrupo(),
          derecho,
        ],
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: izquierdo),
          VerticalDivider(width: 1, thickness: 1, color: pal.rayaSuave),
          Expanded(child: derecho),
        ],
      ),
    );
  }

  Widget _campoGrupo({
    Key? campoKey,
    required String etiqueta,
    required TextEditingController controlador,
    String? hint,
    bool obligatorio = false,
    TextInputType teclado = TextInputType.text,
    TextCapitalization capitalizacion = TextCapitalization.none,
    List<TextInputFormatter>? formatters,
    int maxLines = 1,
    String? prefijoTexto,
    String? sufijoTexto,
    Widget? pieOpcional,
  }) {
    final vacioObligatorio = obligatorio && controlador.text.trim().isEmpty;
    final tecladoEfectivo = (maxLines > 1 && teclado == TextInputType.text) ? TextInputType.multiline : teclado;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  etiqueta,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: vacioObligatorio && _puedeLlenar ? pal.oscuro(_ambar) : pal.gris,
                  ),
                ),
              ),
              if (obligatorio)
                Text(
                  ' *',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: vacioObligatorio ? pal.oscuro(_rojo) : pal.oscuro(_verde),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          TextField(
            key: campoKey,
            controller: controlador,
            readOnly: !_puedeLlenar,
            keyboardType: tecladoEfectivo,
            textCapitalization: capitalizacion,
            inputFormatters: formatters,
            minLines: 1,
            maxLines: maxLines,
            textInputAction: maxLines > 1 ? TextInputAction.newline : TextInputAction.next,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: pal.tinta,
              fontFeatures: teclado == TextInputType.number ||
                      teclado == const TextInputType.numberWithOptions(decimal: true)
                  ? const [FontFeature.tabularFigures()]
                  : null,
            ),
            decoration: InputDecoration(
              isDense: true,
              hintText: _puedeLlenar ? hint : '—',
              hintStyle: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w400, color: pal.gris2),
              prefixText: prefijoTexto,
              prefixStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.gris),
              suffixText: sufijoTexto,
              suffixStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.gris),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 4),
            ),
          ),
          if (pieOpcional != null) ...[
            const SizedBox(height: 6),
            pieOpcional,
          ],
        ],
      ),
    );
  }

  Widget _chipsSugerencias({
    required List<String> opciones,
    required String valorActual,
    required ValueChanged<String> alElegir,
  }) {
    final limpio = valorActual.trim().toLowerCase();
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final op in opciones)
          _ChipOpcionRapida(
            etiqueta: op,
            activo: limpio == op.toLowerCase(),
            alTocar: () => alElegir(op),
          ),
      ],
    );
  }

  Widget _barraInferiorGuardar() {
    final vivo = _evaluarEnVivo();
    return Container(
      decoration: BoxDecoration(
        color: pal.tarjeta,
        border: Border(top: BorderSide(color: pal.borde)),
        boxShadow: [
          if (!pal.nocturno)
            const BoxShadow(
              color: Color(0x120F172A),
              blurRadius: 12,
              offset: Offset(0, -3),
            ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('fc_btn_guardar'),
              onPressed: _guardando ? null : _guardar,
              icon: _guardando
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                    )
                  : Icon(
                      vivo.faltan.isEmpty ? Icons.check_circle_rounded : Icons.save_rounded,
                      size: 19,
                    ),
              label: Text(
                _guardando
                    ? 'Guardando ficha…'
                    : (vivo.faltan.isEmpty
                        ? 'Guardar ficha de crédito (${vivo.llenos}/${vivo.total})'
                        : 'Guardar ficha de crédito (${vivo.llenos}/${vivo.total})'),
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                backgroundColor: vivo.faltan.isEmpty ? _verde : pal.azulPrimario,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChipOpcionRapida extends StatelessWidget {
  const _ChipOpcionRapida({
    required this.etiqueta,
    required this.activo,
    required this.alTocar,
  });

  final String etiqueta;
  final bool activo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: activo ? pal.seleccion : pal.superficie,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: activo ? pal.azulPrimario : pal.borde),
      ),
      child: InkWell(
        onTap: alTocar,
        borderRadius: BorderRadius.circular(999),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 30),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Text(
              etiqueta,
              style: TextStyle(
                fontSize: 12,
                fontWeight: activo ? FontWeight.w700 : FontWeight.w600,
                color: activo ? pal.oscuro(azulGhm) : pal.tinta2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
