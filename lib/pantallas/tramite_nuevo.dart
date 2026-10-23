import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/montos.dart';
import '../modelos/util.dart';
import '../ui/ficha_comun.dart';
import '../ui/tema.dart';

// Las tres herramientas de gastos del chat (fase 6, 22 oct 2026): «Solicitud de pago», «Presupuesto de compra» y
// «Registrar egreso», como las arma `chat/index.blade.php` (`renderizarFormSolicitudPago`,
// `renderizarFormPresupuesto` y el formulario del egreso) y contra el MISMO `ajax/ejecutar_integracion`.
//
// Lo que el servidor no perdona y no avisa (ver docs/modulos.md de sistema):
// - `payload` va en campos con corchetes (`payload[items][0][descripcion]`), nunca como un JSON;
// - la clave va en `clave_integracion`: sin ella, el servidor lo toma por un egreso;
// - los montos van sin separador de miles (lee «1.234,56» como 1,234): por eso `numeroParaServidor`;
// - la foto de un ítem va en base64 (`foto_base64`) y el comprobante del egreso en `archivo_soporte`, con su tipo.

/// Lo que devuelve: el texto del servidor al guardarlo, o null si se cerró sin guardar.
Future<String?> abrirTramiteNuevo(
  BuildContext context, {
  required Api api,
  required String clave,
  required int conv,
  String titulo = '',
  String icono = '',
}) {
  return Navigator.of(context).push<String>(MaterialPageRoute<String>(
    builder: (_) => TramiteNuevoPantalla(api: api, clave: clave, conv: conv, titulo: titulo, icono: icono),
  ));
}

/// Las formas de pago de un egreso (`sel_forma_pago_egreso`): qué campo lleva la cuenta, el monto y la tasa de
/// cada una. La comisión del pago móvil y de otros bancos la suma el servidor: nunca se manda.
typedef FormaEgreso = ({
  String clave,
  String texto,
  String? cuenta,
  String cuentaTexto,
  String monto,
  String? tasa,
  bool usd,
  bool comision,
  String faltaMonto,
});

const formasEgreso = <FormaEgreso>[
  (clave: 'transferencia', texto: 'Transferencia bancaria', cuenta: 'cuenta_bancaria_id', cuentaTexto: 'Banco origen', monto: 'total_bs_tr', tasa: 'tasa_tr', usd: false, comision: false, faltaMonto: 'Ingresa el monto total en Bs.'),
  (clave: 'pago_movil', texto: 'Pago móvil', cuenta: 'pm_cuenta_id', cuentaTexto: 'Banco emisor', monto: 'monto_pm', tasa: 'tasa_pm', usd: false, comision: true, faltaMonto: 'Ingresa el monto en Bs para Pago Móvil.'),
  (clave: 'transferencia_otros', texto: 'Transferencia a otros bancos', cuenta: 'tro_cuenta_id', cuentaTexto: 'Banco emisor', monto: 'monto_tro', tasa: 'tasa_tro', usd: false, comision: true, faltaMonto: 'Ingresa el monto en Bs.'),
  (clave: 'tarjeta_debito', texto: 'Tarjeta de débito (punto)', cuenta: 'td_cuenta_id', cuentaTexto: 'Cuenta / Punto', monto: 'total_bs_td', tasa: 'tasa_td', usd: false, comision: false, faltaMonto: 'Ingresa el total en Bs.'),
  (clave: 'bs_efectivo', texto: 'Bs efectivo', cuenta: null, cuentaTexto: '', monto: 'efectivo_bs', tasa: 'tasa_bs_ef', usd: false, comision: false, faltaMonto: 'Ingresa el total en Bs Efectivo.'),
  (clave: 'divisas', texto: '\$ efectivo', cuenta: null, cuentaTexto: '', monto: 'monto_divisas', tasa: null, usd: true, comision: false, faltaMonto: 'Ingresa el monto en \$ Efectivo.'),
  (clave: 'zelle', texto: 'Zelle', cuenta: null, cuentaTexto: '', monto: 'monto_usd_fp', tasa: null, usd: true, comision: false, faltaMonto: 'Ingresa el monto en USD (\$).'),
  (clave: 'banesco_panama', texto: 'Banesco Panamá', cuenta: null, cuentaTexto: '', monto: 'monto_usd_fp', tasa: null, usd: true, comision: false, faltaMonto: 'Ingresa el monto en USD (\$).'),
  (clave: 'binance', texto: 'Binance', cuenta: null, cuentaTexto: '', monto: 'monto_usd_fp', tasa: null, usd: true, comision: false, faltaMonto: 'Ingresa el monto en USD (\$).'),
  (clave: 'cashea', texto: 'Cashea', cuenta: null, cuentaTexto: '', monto: 'monto_usd_fp', tasa: null, usd: true, comision: false, faltaMonto: 'Ingresa el monto en USD (\$).'),
  (clave: 'otros', texto: 'Otros', cuenta: null, cuentaTexto: '', monto: 'total_bs_ot', tasa: 'tasa_ot', usd: false, comision: false, faltaMonto: 'Ingresa el total en Bs.'),
];

/// La comisión del pago móvil y de la transferencia a otros bancos: 0,3 %, como mínimo Bs 2 (la misma cuenta que el
/// servidor; aquí solo se enseña).
double comisionEgreso(double montoBs) => montoBs <= 0 ? 0 : math.max(r2(montoBs * 0.003), 2.0);

/// Los archivos que el servidor acepta como comprobante (los demás los ignora EN SILENCIO y guarda igual).
const tiposSoporte = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'webp': 'image/webp',
  'pdf': 'application/pdf',
  'doc': 'application/msword',
  'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
};

/// Sin tildes ni mayúsculas, para buscar «Ferretería» escribiendo «ferreteria».
String textoPlano(String s) {
  const de = 'áàäâéèëêíìïîóòöôúùüûñÁÀÄÂÉÈËÊÍÌÏÎÓÒÖÔÚÙÜÛÑ';
  const a = 'aaaaeeeeiiiioooouuuunAAAAEEEEIIIIOOOOUUUUN';
  final b = StringBuffer();
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    final i = de.indexOf(c);
    b.write(i >= 0 ? a[i] : c);
  }
  return b.toString().toLowerCase().trim();
}

/// Un ítem de la solicitud o del presupuesto.
class ItemTramite {
  ItemTramite() {
    cantidad.text = '1';
  }

  String tipo = 'producto';
  final descripcion = TextEditingController();
  final marca = TextEditingController();
  final cantidad = TextEditingController();
  final precio = TextEditingController();
  final foco = FocusNode();

  /// La foto ya achicada (≤1200 px, JPEG 60 %), como la de la web.
  Uint8List? foto;

  double get total => r2(leerMonto(cantidad.text) * leerMonto(precio.text));

  void dispose() {
    descripcion.dispose();
    marca.dispose();
    cantidad.dispose();
    precio.dispose();
    foco.dispose();
  }
}

class TramiteNuevoPantalla extends StatefulWidget {
  const TramiteNuevoPantalla({super.key, required this.api, required this.clave, required this.conv, this.titulo = '', this.icono = ''});

  final Api api;

  /// `solicitud_pago`, `presupuesto` o `egreso`.
  final String clave;
  final int conv;
  final String titulo;
  final String icono;

  @override
  State<TramiteNuevoPantalla> createState() => _TramiteNuevoPantallaState();
}

class _TramiteNuevoPantallaState extends State<TramiteNuevoPantalla> {
  Map<String, dynamic>? _datos;
  String? _errorCarga;
  String? _error;
  bool _enviando = false;
  final _picker = ImagePicker();

  // ── Solicitud y presupuesto ──
  final _provNombre = TextEditingController();
  final _provDoc = TextEditingController();
  final _provTel = TextEditingController();
  final _provDir = TextEditingController();
  final _focoProv = FocusNode();
  int? _provId;
  String _metodoBanco = '';
  final _pmBanco = TextEditingController();
  final _pmCedula = TextEditingController();
  final _pmTel = TextEditingController();
  final _trBanco = TextEditingController();
  String _trTipo = 'corriente';
  final _trCuenta = TextEditingController();
  final _trTitular = TextEditingController();
  final _trCedula = TextEditingController();
  final _items = <ItemTramite>[ItemTramite()];
  final _obs = TextEditingController();

  // ── Egreso ──
  String _fecha = '';
  String _categoria = '';
  final _catOtro = TextEditingController();
  final _desc = TextEditingController();
  final _ref = TextEditingController();
  String _forma = 'transferencia';
  int? _cuenta;
  final _monto = TextEditingController();
  final _tasa = TextEditingController();
  final _obsEgreso = TextEditingController();
  File? _soporte;
  String _soporteNombre = '';
  String _soporteTipo = '';

  bool get _esEgreso => widget.clave == 'egreso';
  bool get _esPresupuesto => widget.clave == 'presupuesto';

  @override
  void initState() {
    super.initState();
    _focoProv.addListener(_repintar);
    _cargar();
  }

  @override
  void dispose() {
    _focoProv.removeListener(_repintar);
    for (final c in [_provNombre, _provDoc, _provTel, _provDir, _pmBanco, _pmCedula, _pmTel, _trBanco, _trCuenta, _trTitular, _trCedula, _obs, _catOtro, _desc, _ref, _monto, _tasa, _obsEgreso]) {
      c.dispose();
    }
    _focoProv.dispose();
    for (final i in _items) {
      i.foco.removeListener(_repintar);
      i.dispose();
    }
    super.dispose();
  }

  void _repintar() {
    if (mounted) setState(() {});
  }

  Future<void> _cargar() async {
    setState(() => _errorCarga = null);
    try {
      final d = exigirExito(await widget.api.get('/ajax/form_data', query: {'clave': widget.clave}));
      if (!mounted) return;
      final tasa = aNum(d['tasa_bcv']);
      setState(() {
        _datos = d;
        _fecha = aTexto(d['fecha_hoy_iso']);
        if (tasa > 0) _tasa.text = formatoMonto(tasa);
      });
      for (final i in _items) {
        i.foco.addListener(_repintar);
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _errorCarga = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
  }

  List<Map<String, dynamic>> _lista(String k) => aListaDeMapas(_datos?[k]);
  double get _tasaBcv => aNum(_datos?['tasa_bcv']);
  double get _totalUsd => r2(_items.fold<double>(0, (a, i) => a + i.total));
  FormaEgreso get _formaActual => formasEgreso.firstWhere((f) => f.clave == _forma, orElse: () => formasEgreso.first);

  String get _titulo => widget.titulo.isNotEmpty
      ? widget.titulo
      : switch (widget.clave) {
          'presupuesto' => 'Presupuesto de compra',
          'egreso' => 'Registrar egreso',
          _ => 'Solicitud de pago',
        };

  // ── Proveedor ──

  void _alEscribirProveedor(String t) {
    final exacto = _lista('proveedores').where((p) => textoPlano(aTexto(p['proveedor_nombre'])) == textoPlano(t)).firstOrNull;
    if (exacto != null) {
      _elegirProveedor(exacto, escribir: false);
    } else if (_provId != null) {
      // El nombre ya no es el de ese contacto: un id viejo haría que el servidor le cambiara los datos a OTRO.
      _provId = null;
    }
    setState(() {});
  }

  void _elegirProveedor(Map<String, dynamic> p, {bool escribir = true}) {
    final id = aInt(p['proveedor_id']);
    _provId = id > 0 ? id : null;
    if (escribir) {
      _provNombre.text = aTexto(p['proveedor_nombre']);
      _provNombre.selection = TextSelection.collapsed(offset: _provNombre.text.length);
      _focoProv.unfocus();
    }
    void poner(TextEditingController c, String k) {
      final v = aTexto(p[k]).trim();
      if (v.isNotEmpty) c.text = v;
    }

    poner(_provTel, 'proveedor_telefono');
    poner(_provDoc, 'proveedor_documento');
    poner(_provDir, 'proveedor_direccion');
    poner(_pmBanco, 'pm_banco');
    poner(_pmCedula, 'pm_cedula');
    poner(_pmTel, 'pm_telefono');
    poner(_trBanco, 'transf_banco');
    poner(_trCuenta, 'transf_cuenta');
    poner(_trTitular, 'transf_titular');
    poner(_trCedula, 'transf_cedula');
    final tipo = aTexto(p['transf_tipo_cuenta']);
    if (tipo == 'corriente' || tipo == 'ahorro') _trTipo = tipo;
    if (aTexto(p['pm_banco']).isNotEmpty || aTexto(p['pm_telefono']).isNotEmpty) {
      _metodoBanco = 'pago_movil';
    } else if (aTexto(p['transf_banco']).isNotEmpty || aTexto(p['transf_cuenta']).isNotEmpty) {
      _metodoBanco = 'transferencia';
    }
    setState(() {});
  }

  // ── Ítems ──

  void _agregarItem() {
    final i = ItemTramite()..foco.addListener(_repintar);
    setState(() => _items.add(i));
  }

  void _quitarItem(ItemTramite i) {
    if (_items.length <= 1) {
      avisoCorto(context, 'Debes incluir al menos un ítem a pagar.', mal: true);
      return;
    }
    setState(() => _items.remove(i));
    i.foco.removeListener(_repintar);
    WidgetsBinding.instance.addPostFrameCallback((_) => i.dispose());
  }

  Future<void> _fotoItem(ItemTramite i) async {
    final fuente = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (h) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.photo_camera_rounded), title: const Text('Tomar foto'), onTap: () => Navigator.of(h).pop(ImageSource.camera)),
            ListTile(leading: const Icon(Icons.photo_library_rounded), title: const Text('Elegir de la galería'), onTap: () => Navigator.of(h).pop(ImageSource.gallery)),
            if (i.foto != null)
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded, color: Color(0xFFB91C1C)),
                title: const Text('Quitar la foto', style: TextStyle(color: Color(0xFFB91C1C))),
                onTap: () {
                  Navigator.of(h).pop();
                  setState(() => i.foto = null);
                },
              ),
          ],
        ),
      ),
    );
    if (fuente == null) return;
    try {
      final x = await _picker.pickImage(source: fuente, maxWidth: 1200, maxHeight: 1200, imageQuality: 60);
      if (x == null) return;
      final bytes = await x.readAsBytes();
      if (mounted) setState(() => i.foto = bytes);
    } on PlatformException {
      if (mounted) avisoCorto(context, 'No se pudo abrir la cámara o la galería.', mal: true);
    }
  }

  // ── Egreso ──

  void _gastoFijo(Map<String, dynamic> g) {
    final cat = aInt(g['categoria_id']);
    if (cat > 0 && _lista('categorias').any((c) => aInt(c['id']) == cat)) _categoria = '$cat';
    final desc = aTexto(g['descripcion']).trim();
    _desc.text = desc.isNotEmpty ? desc : aTexto(g['nombre']);
    final forma = aTexto(g['forma_pago']);
    if (formasEgreso.any((f) => f.clave == forma)) _forma = forma;
    final monto = _formaActual.usd ? aNum(g['monto_usd']) : aNum(g['monto_bs']);
    _monto.text = monto > 0 ? formatoMonto(monto) : '';
    setState(() {});
  }

  Future<void> _elegirFecha() async {
    final hoy = DateTime.tryParse(aTexto(_datos?['fecha_hoy_iso'])) ?? DateTime.now();
    final actual = DateTime.tryParse(_fecha) ?? hoy;
    final d = await showDatePicker(
      context: context,
      firstDate: hoy.subtract(const Duration(days: 365)),
      lastDate: hoy.add(const Duration(days: 60)),
      initialDate: actual,
    );
    if (d == null) return;
    setState(() => _fecha = '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}');
  }

  Future<void> _soporteDe(String origen) async {
    try {
      if (origen == 'archivo') {
        final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: tiposSoporte.keys.toList());
        final f = r?.files.firstOrNull;
        if (f?.path == null) return;
        _ponerSoporte(File(f!.path!), f.name);
      } else {
        final x = await _picker.pickImage(
          source: origen == 'camara' ? ImageSource.camera : ImageSource.gallery,
          maxWidth: 1600,
          maxHeight: 1600,
          imageQuality: 60,
        );
        if (x == null) return;
        _ponerSoporte(File(x.path), 'comprobante.jpg');
      }
    } on PlatformException {
      if (mounted) avisoCorto(context, 'No se pudo abrir el selector.', mal: true);
    }
  }

  void _ponerSoporte(File f, String nombre) {
    final ext = nombre.contains('.') ? nombre.split('.').last.toLowerCase() : '';
    final tipo = tiposSoporte[ext];
    if (tipo == null) {
      avisoCorto(context, 'Ese archivo no se puede adjuntar: solo fotos, PDF, Word o Excel.', mal: true);
      return;
    }
    final pesa = f.existsSync() ? f.lengthSync() : 0;
    if (pesa > 5 * 1048576) {
      avisoCorto(context, 'Ese archivo pesa más de 5 MB.', mal: true);
      return;
    }
    setState(() {
      _soporte = f;
      _soporteNombre = nombre;
      _soporteTipo = tipo;
    });
  }

  // ── Enviar ──

  String? _validarItems() {
    for (final i in _items) {
      if (i.descripcion.text.trim().isEmpty) return 'Cada ítem debe tener una descripción.';
      if (leerMonto(i.cantidad.text) <= 0) return 'La cantidad de cada ítem debe ser mayor a 0.';
      if (leerMonto(i.precio.text) <= 0) return 'El precio de cada ítem debe ser mayor a 0.';
    }
    if (_items.isEmpty) return _esPresupuesto ? 'Debes agregar al menos un ítem al presupuesto.' : 'Debes agregar al menos un ítem a la solicitud.';
    return null;
  }

  /// Los campos que manda la web (`submitTramiteModal`), con corchetes.
  Map<String, String> camposSolicitud({bool enviarAhora = true}) {
    final nombre = _provNombre.text.trim();
    return {
      'conversacion_id': '${widget.conv}',
      'clave_integracion': widget.clave,
      'payload[proveedor_id]': _provId?.toString() ?? '',
      'payload[proveedor_nombre]': nombre,
      'payload[proveedor_documento]': _provDoc.text.trim(),
      'payload[proveedor_telefono]': _provTel.text.trim(),
      'payload[proveedor_direccion]': _provDir.text.trim(),
      'payload[observaciones]': _obs.text.trim(),
      if (_metodoBanco.isNotEmpty) 'payload[metodo_bancario]': _metodoBanco,
      if (_metodoBanco == 'pago_movil') ...{
        'payload[pm_banco]': _pmBanco.text.trim(),
        'payload[pm_cedula]': _pmCedula.text.trim(),
        'payload[pm_telefono]': _pmTel.text.trim(),
      },
      if (_metodoBanco == 'transferencia') ...{
        'payload[transf_banco]': _trBanco.text.trim(),
        'payload[transf_tipo_cuenta]': _trTipo,
        'payload[transf_cuenta]': _trCuenta.text.trim(),
        'payload[transf_titular]': _trTitular.text.trim(),
        'payload[transf_cedula]': _trCedula.text.trim(),
      },
      for (var n = 0; n < _items.length; n++) ...{
        'payload[items][$n][tipo]': _items[n].tipo,
        'payload[items][$n][descripcion]': _items[n].descripcion.text.trim(),
        'payload[items][$n][marca]': _items[n].marca.text.trim(),
        'payload[items][$n][cantidad]': numeroParaServidor(leerMonto(_items[n].cantidad.text)),
        'payload[items][$n][precio_unitario]': numeroParaServidor(leerMonto(_items[n].precio.text)),
        if (_items[n].foto != null) 'payload[items][$n][foto_base64]': 'data:image/jpeg;base64,${base64Encode(_items[n].foto!)}',
      },
      if (_esPresupuesto) ...{
        'payload[titulo]': nombre.isNotEmpty ? 'Presupuesto - $nombre' : 'Presupuesto',
        // Sin estos dos, el servidor lo guarda como borrador.
        'payload[enviar_ahora]': enviarAhora ? '1' : '0',
        'payload[accion]': enviarAhora ? 'enviar' : 'borrador',
      },
    };
  }

  Map<String, String> camposEgreso() {
    final f = _formaActual;
    final tasa = leerMonto(_tasa.text);
    return {
      'conversacion_id': '${widget.conv}',
      'clave_integracion': 'egreso',
      'payload[fecha]': _fecha,
      'payload[categoria_id]': _categoria,
      'payload[categoria_otro_nombre]': _categoria == 'otro' ? _catOtro.text.trim() : '',
      'payload[descripcion]': _desc.text.trim(),
      'payload[referencia]': _ref.text.trim(),
      'payload[observacion]': _obsEgreso.text.trim(),
      'payload[forma_pago]': f.clave,
      if (f.cuenta != null) 'payload[${f.cuenta}]': _cuenta?.toString() ?? '',
      'payload[${f.monto}]': numeroParaServidor(leerMonto(_monto.text)),
      if (f.tasa != null) 'payload[${f.tasa}]': tasa > 0 ? numeroParaServidor(tasa) : '0',
    };
  }

  Future<void> _enviar({bool enviarAhora = true}) async {
    FocusScope.of(context).unfocus();
    String? error;
    if (_esEgreso) {
      final f = _formaActual;
      if (_fecha.isEmpty) {
        error = 'La fecha es obligatoria.';
      } else if (_categoria.isEmpty) {
        error = 'Selecciona una categoría de gasto.';
      } else if (_categoria == 'otro' && _catOtro.text.trim().isEmpty) {
        error = 'Ingresa el nombre de la nueva categoría.';
      } else if (_desc.text.trim().isEmpty) {
        error = 'La descripción del gasto es obligatoria.';
      } else if (leerMonto(_monto.text) <= 0) {
        error = f.faltaMonto;
      } else if (f.cuenta != null && _cuenta == null) {
        error = 'Selecciona el banco: sin él, el movimiento no entra en el saldo de ninguna cuenta.';
      }
    } else {
      if (!_esPresupuesto && _provNombre.text.trim().isEmpty) {
        error = 'El nombre del proveedor es obligatorio.';
      } else if (!_esPresupuesto && _provTel.text.trim().isEmpty) {
        error = 'El teléfono de contacto del proveedor es obligatorio.';
      } else {
        error = _validarItems();
      }
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final r = _esEgreso
          ? await widget.api.formulario('/ajax/ejecutar_integracion',
              campos: camposEgreso(), archivo: _soporte, campoArchivo: 'archivo_soporte', nombre: _soporteNombre, tipo: _soporteTipo.isEmpty ? null : _soporteTipo)
          : await widget.api.formulario('/ajax/ejecutar_integracion', campos: camposSolicitud(enviarAhora: enviarAhora));
      final ok = exigirExito(r);
      if (!mounted) return;
      Navigator.of(context).pop(aTexto(ok['mensaje']).isEmpty ? 'Listo.' : aTexto(ok['mensaje']));
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = e.sinRed ? 'Sin conexión: no se guardó. Revisa tu internet y vuelve a intentarlo.' : e.mensaje;
      });
    }
  }

  // ── Pintar ──

  @override
  Widget build(BuildContext context) {
    final d = _datos;
    final usuario = aMapa(d?['usuario']);
    return Scaffold(
      backgroundColor: superficie,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        foregroundColor: tinta,
        titleSpacing: 0,
        title: Row(
          children: [
            if (widget.icono.isNotEmpty) ...[Text(widget.icono, style: const TextStyle(fontSize: 22)), const SizedBox(width: 10)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  if (d != null)
                    Text('${aTexto(usuario['nombre'])} · ${aTexto(d['fecha_hoy_fmt'])}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: gris)),
                ],
              ),
            ),
          ],
        ),
      ),
      body: d == null
          ? CargandoFicha(error: _errorCarga, alReintentar: _errorCarga == null ? null : _cargar)
          : GestureDetector(
              onTap: () => FocusScope.of(context).unfocus(),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                children: _esEgreso ? _egreso() : _solicitud(),
              ),
            ),
      bottomNavigationBar: d == null ? null : _pie(),
    );
  }

  Widget _pie() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: borde))),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFFDEEED), borderRadius: BorderRadius.circular(12)),
                child: Text(_error!, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Color(0xFFB42318))),
              ),
            if (_esPresupuesto)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _enviando ? null : () => _enviar(enviarAhora: false),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50), foregroundColor: azulGhm, side: const BorderSide(color: borde, width: 1.5)),
                      child: const Text('Guardar borrador', textAlign: TextAlign.center),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(flex: 2, child: _botonPrincipal('Enviar como solicitud de pago')),
                ],
              )
            else
              _botonPrincipal(_esEgreso ? 'Registrar egreso' : 'Enviar solicitud de pago'),
          ],
        ),
      ),
    );
  }

  Widget _botonPrincipal(String texto) => FilledButton(
        onPressed: _enviando ? null : () => _enviar(),
        style: FilledButton.styleFrom(minimumSize: const Size(0, 50), backgroundColor: azulGhm),
        child: _enviando
            ? const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)),
                  SizedBox(width: 10),
                  Text('Procesando…'),
                ],
              )
            : Text(texto, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
      );

  // ── Solicitud de pago y presupuesto ──

  List<Widget> _solicitud() {
    final q = textoPlano(_provNombre.text);
    final sugerencias = _focoProv.hasFocus && q.isNotEmpty
        ? _lista('proveedores').where((p) {
            final n = textoPlano(aTexto(p['proveedor_nombre']));
            return n.contains(q) && n != q;
          }).take(5).toList()
        : const <Map<String, dynamic>>[];
    final total = _totalUsd;
    return [
      _Seccion(
        titulo: _esPresupuesto ? 'Proveedor (opcional)' : 'Proveedor o beneficiario',
        children: [
          _Campo(
            etiqueta: _esPresupuesto ? 'Nombre o razón social' : 'Nombre o razón social *',
            ctrl: _provNombre,
            foco: _focoProv,
            max: 255,
            mayusculas: TextCapitalization.words,
            alCambiar: _alEscribirProveedor,
          ),
          if (sugerencias.isNotEmpty)
            _ListaSugerencias(
              opciones: [
                for (final p in sugerencias)
                  (
                    aTexto(p['proveedor_nombre']),
                    [aTexto(p['proveedor_documento']), aTexto(p['proveedor_telefono'])].where((x) => x.trim().isNotEmpty).join(' · '),
                    () => _elegirProveedor(p),
                  ),
              ],
            ),
          if (_provId != null)
            const Padding(
              padding: EdgeInsets.only(top: 4, left: 2),
              child: Text('✓ Proveedor registrado: se completan sus datos.', style: TextStyle(fontSize: 12.5, color: Color(0xFF13753C), fontWeight: FontWeight.w600)),
            ),
          Row(
            children: [
              Expanded(child: _Campo(etiqueta: 'RIF / Cédula', ctrl: _provDoc, max: 35)),
              const SizedBox(width: 8),
              Expanded(child: _Campo(etiqueta: _esPresupuesto ? 'Teléfono' : 'Teléfono *', ctrl: _provTel, max: 50, teclado: TextInputType.phone)),
            ],
          ),
          _Campo(etiqueta: 'Dirección', ctrl: _provDir, max: 255),
        ],
      ),
      _Seccion(
        titulo: 'Datos para pagarle (opcional)',
        children: [
          Row(
            children: [
              Expanded(child: _Opcion(texto: 'Pago móvil', activa: _metodoBanco == 'pago_movil', alTocar: () => setState(() => _metodoBanco = _metodoBanco == 'pago_movil' ? '' : 'pago_movil'))),
              const SizedBox(width: 8),
              Expanded(child: _Opcion(texto: 'Transferencia', activa: _metodoBanco == 'transferencia', alTocar: () => setState(() => _metodoBanco = _metodoBanco == 'transferencia' ? '' : 'transferencia'))),
            ],
          ),
          if (_metodoBanco == 'pago_movil') ...[
            _Campo(etiqueta: 'Banco', ctrl: _pmBanco, max: 100),
            Row(
              children: [
                Expanded(child: _Campo(etiqueta: 'Cédula', ctrl: _pmCedula, max: 30)),
                const SizedBox(width: 8),
                Expanded(child: _Campo(etiqueta: 'Teléfono', ctrl: _pmTel, max: 30, teclado: TextInputType.phone)),
              ],
            ),
          ],
          if (_metodoBanco == 'transferencia') ...[
            _Campo(etiqueta: 'Banco', ctrl: _trBanco, max: 100),
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                children: [
                  Expanded(child: _Opcion(texto: 'Corriente', activa: _trTipo == 'corriente', alTocar: () => setState(() => _trTipo = 'corriente'))),
                  const SizedBox(width: 8),
                  Expanded(child: _Opcion(texto: 'Ahorro', activa: _trTipo == 'ahorro', alTocar: () => setState(() => _trTipo = 'ahorro'))),
                ],
              ),
            ),
            _Campo(etiqueta: 'Número de cuenta', ctrl: _trCuenta, max: 24, teclado: TextInputType.number, soloDigitos: true),
            Row(
              children: [
                Expanded(child: _Campo(etiqueta: 'Titular', ctrl: _trTitular, max: 255)),
                const SizedBox(width: 8),
                Expanded(child: _Campo(etiqueta: 'Cédula / RIF', ctrl: _trCedula, max: 30)),
              ],
            ),
          ],
        ],
      ),
      _Seccion(
        titulo: _esPresupuesto ? 'Qué se presupuesta' : 'Qué se paga',
        children: [
          for (var n = 0; n < _items.length; n++) _tarjetaItem(_items[n], n),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: OutlinedButton.icon(
              onPressed: _agregarItem,
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46), foregroundColor: azulGhm, side: const BorderSide(color: borde, width: 1.5)),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Agregar ítem'),
            ),
          ),
        ],
      ),
      Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: azulGhm, borderRadius: BorderRadius.circular(16)),
        child: Row(
          children: [
            const Expanded(child: Text('Total', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white70))),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(usd(total), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white, fontFeatures: [FontFeature.tabularFigures()])),
                if (_tasaBcv > 0)
                  Text('${bolivares(r2(total * _tasaBcv))} · tasa ${formatoMonto(_tasaBcv)}', style: const TextStyle(fontSize: 12.5, color: Colors.white70)),
              ],
            ),
          ],
        ),
      ),
      _Seccion(
        titulo: 'Observaciones',
        children: [_Campo(etiqueta: 'Algo que deba saber quien lo aprueba', ctrl: _obs, lineas: 3)],
      ),
      if (_esPresupuesto)
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Text('El borrador también queda en el chat; para terminarlo o enviarlo después, ábrelo en Presupuestos del sistema.',
              style: TextStyle(fontSize: 12.5, color: gris, height: 1.35)),
        ),
    ];
  }

  Widget _tarjetaItem(ItemTramite i, int n) {
    final q = textoPlano(i.descripcion.text);
    final productos = _esPresupuesto && i.foco.hasFocus && q.isNotEmpty
        ? _lista('productos').where((p) {
            final t = textoPlano(aTexto(p['nombre']));
            return t.contains(q) && t != q;
          }).take(5).toList()
        : const <Map<String, dynamic>>[];
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 12),
      decoration: BoxDecoration(color: superficie, borderRadius: BorderRadius.circular(14), border: Border.all(color: borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('Ítem ${n + 1}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: gris)),
              const SizedBox(width: 10),
              _Mini(texto: 'Producto', activa: i.tipo == 'producto', alTocar: () => setState(() => i.tipo = 'producto')),
              const SizedBox(width: 6),
              _Mini(texto: 'Servicio', activa: i.tipo == 'servicio', alTocar: () => setState(() => i.tipo = 'servicio')),
              const Spacer(),
              IconButton(
                tooltip: 'Quitar el ítem',
                onPressed: () => _quitarItem(i),
                icon: const Icon(Icons.delete_outline_rounded, color: gris),
              ),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Campo(etiqueta: 'Descripción *', ctrl: i.descripcion, foco: i.foco, max: 255, alCambiar: (_) => setState(() {})),
                    if (productos.isNotEmpty)
                      _ListaSugerencias(
                        opciones: [
                          for (final p in productos)
                            (
                              aTexto(p['nombre']),
                              [aTexto(p['marca']), if (aNum(p['precio_referencia']) > 0) usd(p['precio_referencia'])].where((x) => x.isNotEmpty).join(' — '),
                              () {
                                i.descripcion.text = aTexto(p['nombre']);
                                i.foco.unfocus();
                                setState(() {});
                              },
                            ),
                        ],
                      ),
                    _Campo(etiqueta: 'Marca', ctrl: i.marca, max: 100),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: GestureDetector(
                  onTap: () => _fotoItem(i),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      width: 76,
                      height: 76,
                      color: Colors.white,
                      child: i.foto != null
                          ? Image.memory(i.foto!, fit: BoxFit.cover)
                          : const Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.add_a_photo_outlined, color: gris),
                                SizedBox(height: 4),
                                Text('Foto', style: TextStyle(fontSize: 12, color: gris)),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(child: _Campo(etiqueta: 'Cantidad', ctrl: i.cantidad, teclado: const TextInputType.numberWithOptions(decimal: true), alCambiar: (_) => setState(() {}))),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: _Campo(etiqueta: 'Precio unitario (\$)', ctrl: i.precio, teclado: const TextInputType.numberWithOptions(decimal: true), alCambiar: (_) => setState(() {})),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8, right: 4),
            child: Text('Total del ítem: ${usd(i.total)}',
                textAlign: TextAlign.right, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: tinta)),
          ),
        ],
      ),
    );
  }

  // ── Egreso ──

  List<Widget> _egreso() {
    final d = _datos!;
    final f = _formaActual;
    final fijos = _lista('gastos_fijos');
    final categorias = _lista('categorias');
    final cuentas = _lista('cuentas_propias');
    final monto = leerMonto(_monto.text);
    final tasa = leerMonto(_tasa.text);
    final comision = f.comision ? comisionEgreso(monto) : 0.0;
    final totalBs = f.usd ? 0.0 : r2(monto + comision);
    final equivalente = f.usd
        ? (monto > 0 && _tasaBcv > 0 ? '≈ ${bolivares(r2(monto * _tasaBcv))}' : '')
        : (totalBs > 0 && tasa > 0 ? '≈ ${usd(r2(totalBs / tasa))}' : '');
    final hoy = aTexto(d['fecha_hoy_iso']);
    return [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: aBool(d['tiene_tasa_hoy']) ? const Color(0xFFE7F6ED) : const Color(0xFFFFF4E2),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          aBool(d['tiene_tasa_hoy'])
              ? 'Tasa diaria operativa: ${formatoMonto(_tasaBcv)} Bs/\$'
              : (_tasaBcv > 0 ? 'Hoy no hay tasa cargada: se usa la última (${formatoMonto(_tasaBcv)} Bs/\$).' : 'No hay tasa cargada: escríbela abajo.'),
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: aBool(d['tiene_tasa_hoy']) ? const Color(0xFF13753C) : const Color(0xFF93540A)),
        ),
      ),
      if (fijos.isNotEmpty)
        _Seccion(
          titulo: 'Cargar desde un gasto fijo',
          children: [
            _Desplegable<int>(
              etiqueta: 'Gasto fijo',
              valor: null,
              opciones: [for (final g in fijos) (aInt(g['id']), aTexto(g['nombre']))],
              alElegir: (id) {
                final g = fijos.where((x) => aInt(x['id']) == id).firstOrNull;
                if (g != null) _gastoFijo(g);
              },
            ),
          ],
        ),
      _Seccion(
        titulo: 'El gasto',
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: InkWell(
              onTap: _elegirFecha,
              borderRadius: BorderRadius.circular(12),
              child: InputDecorator(
                decoration: _decoracion('Fecha *').copyWith(suffixIcon: const Icon(Icons.calendar_today_rounded, size: 19)),
                child: Text(_fecha == hoy ? 'Hoy · ${fechaErp(_fecha)}' : fechaErp(_fecha), style: const TextStyle(fontSize: 15.5)),
              ),
            ),
          ),
          _Desplegable<String>(
            etiqueta: 'Categoría *',
            valor: _categoria.isEmpty ? null : _categoria,
            opciones: [
              for (final c in categorias) ('${aInt(c['id'])}', aTexto(c['nombre'])),
              ('otro', '➕ Crear nueva categoría…'),
            ],
            alElegir: (v) => setState(() => _categoria = v),
          ),
          if (_categoria == 'otro') _Campo(etiqueta: 'Nombre de la nueva categoría *', ctrl: _catOtro, max: 100),
          _Campo(etiqueta: 'Descripción *', ctrl: _desc, lineas: 2, mayusculas: TextCapitalization.sentences),
          _Campo(etiqueta: 'Referencia / comprobante', ctrl: _ref, max: 120),
        ],
      ),
      _Seccion(
        titulo: 'Cómo se pagó',
        children: [
          _Desplegable<String>(
            etiqueta: 'Forma de pago *',
            valor: _forma,
            opciones: [for (final x in formasEgreso) (x.clave, x.texto)],
            alElegir: (v) => setState(() => _forma = v),
          ),
          if (f.cuenta != null)
            _Desplegable<int>(
              etiqueta: '${f.cuentaTexto} *',
              valor: cuentas.any((c) => aInt(c['id']) == _cuenta) ? _cuenta : null,
              opciones: [for (final c in cuentas) (aInt(c['id']), aTexto(c['nombre']))],
              alElegir: (v) => setState(() => _cuenta = v),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: _Campo(
                  etiqueta: f.usd ? 'Monto en \$ *' : 'Monto en Bs *',
                  ctrl: _monto,
                  teclado: const TextInputType.numberWithOptions(decimal: true),
                  alCambiar: (_) => setState(() {}),
                ),
              ),
              if (f.tasa != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: _Campo(etiqueta: 'Tasa', ctrl: _tasa, teclado: const TextInputType.numberWithOptions(decimal: true), alCambiar: (_) => setState(() {})),
                ),
              ],
            ],
          ),
          if (f.comision && monto > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 2),
              child: Text('Comisión bancaria (0,3 %): ${bolivares(comision)} · Total a debitar: ${bolivares(totalBs)}',
                  style: const TextStyle(fontSize: 13, color: gris)),
            ),
          if (equivalente.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 2),
              child: Text(equivalente, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: tinta)),
            ),
        ],
      ),
      _Seccion(
        titulo: 'Comprobante',
        children: [
          if (_soporte != null)
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: superficie, borderRadius: BorderRadius.circular(12), border: Border.all(color: borde)),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _soporteTipo.startsWith('image/')
                        ? Image.file(_soporte!, width: 52, height: 52, fit: BoxFit.cover)
                        : Container(width: 52, height: 52, color: const Color(0xFFE9EFF9), child: const Icon(Icons.description_rounded, color: azulGhm)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(_soporteNombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  ),
                  IconButton(
                    tooltip: 'Quitar',
                    onPressed: () => setState(() {
                      _soporte = null;
                      _soporteNombre = '';
                      _soporteTipo = '';
                    }),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                Expanded(child: _BotonChico(icono: Icons.photo_camera_rounded, texto: 'Cámara', alTocar: () => _soporteDe('camara'))),
                const SizedBox(width: 8),
                Expanded(child: _BotonChico(icono: Icons.photo_library_rounded, texto: 'Galería', alTocar: () => _soporteDe('galeria'))),
                const SizedBox(width: 8),
                Expanded(child: _BotonChico(icono: Icons.attach_file_rounded, texto: 'Archivo', alTocar: () => _soporteDe('archivo'))),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(top: 6, left: 2),
            child: Text('Foto, PDF, Word o Excel, hasta 5 MB.', style: TextStyle(fontSize: 12.5, color: gris)),
          ),
        ],
      ),
      _Seccion(
        titulo: 'Observación',
        children: [_Campo(etiqueta: 'Opcional', ctrl: _obsEgreso, lineas: 2)],
      ),
    ];
  }
}

InputDecoration _decoracion(String etiqueta) => InputDecoration(
      labelText: etiqueta,
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      counterText: '',
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: borde)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: borde)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: azulGhm, width: 1.6)),
    );

class _Seccion extends StatelessWidget {
  const _Seccion({required this.titulo, required this.children});

  final String titulo;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(titulo, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: tinta)),
          ...children,
        ],
      ),
    );
  }
}

class _Campo extends StatelessWidget {
  const _Campo({
    required this.etiqueta,
    required this.ctrl,
    this.foco,
    this.max,
    this.lineas = 1,
    this.teclado,
    this.mayusculas = TextCapitalization.none,
    this.soloDigitos = false,
    this.alCambiar,
  });

  final String etiqueta;
  final TextEditingController ctrl;
  final FocusNode? foco;

  /// Lo que cabe en la columna: MySQL corta en silencio lo que se pase.
  final int? max;
  final int lineas;
  final TextInputType? teclado;
  final TextCapitalization mayusculas;
  final bool soloDigitos;
  final ValueChanged<String>? alCambiar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: TextField(
        controller: ctrl,
        focusNode: foco,
        minLines: lineas,
        maxLines: lineas == 1 ? 1 : lineas + 2,
        keyboardType: lineas > 1 ? TextInputType.multiline : teclado,
        textCapitalization: mayusculas,
        inputFormatters: [
          if (soloDigitos) FilteringTextInputFormatter.digitsOnly,
          if (max != null) LengthLimitingTextInputFormatter(max),
        ],
        onChanged: alCambiar,
        style: const TextStyle(fontSize: 15.5),
        decoration: _decoracion(etiqueta),
      ),
    );
  }
}

class _Desplegable<T> extends StatelessWidget {
  const _Desplegable({required this.etiqueta, required this.valor, required this.opciones, required this.alElegir});

  final String etiqueta;
  final T? valor;
  final List<(T, String)> opciones;
  final ValueChanged<T> alElegir;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: InputDecorator(
        decoration: _decoracion(etiqueta).copyWith(contentPadding: const EdgeInsets.fromLTRB(12, 4, 6, 4)),
        isEmpty: valor == null,
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: valor,
            isExpanded: true,
            isDense: false,
            items: [
              for (final o in opciones) DropdownMenuItem<T>(value: o.$1, child: Text(o.$2, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) {
              if (v != null) alElegir(v);
            },
          ),
        ),
      ),
    );
  }
}

class _ListaSugerencias extends StatelessWidget {
  const _ListaSugerencias({required this.opciones});

  /// El nombre, la línea de debajo y qué hacer al tocarla.
  final List<(String, String, VoidCallback)> opciones;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 4),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: borde), boxShadow: sombraSuave),
      child: Column(
        children: [
          for (var i = 0; i < opciones.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: borde),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: opciones[i].$3,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    children: [
                      const Icon(Icons.north_west_rounded, size: 16, color: gris2),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(opciones[i].$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: tinta)),
                            if (opciones[i].$2.isNotEmpty)
                              Text(opciones[i].$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: gris)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Opcion extends StatelessWidget {
  const _Opcion({required this.texto, required this.activa, required this.alTocar});

  final String texto;
  final bool activa;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: activa ? const Color(0xFFE9EFF9) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: activa ? azulGhm : borde, width: activa ? 2 : 1.5)),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: alTocar,
          child: Container(
            height: 46,
            alignment: Alignment.center,
            child: Text(texto, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: activa ? azulGhm : tinta2)),
          ),
        ),
      ),
    );
  }
}

class _Mini extends StatelessWidget {
  const _Mini({required this.texto, required this.activa, required this.alTocar});

  final String texto;
  final bool activa;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: alTocar,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: activa ? azulGhm : Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: activa ? azulGhm : borde)),
        child: Text(texto, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: activa ? Colors.white : gris)),
      ),
    );
  }
}

class _BotonChico extends StatelessWidget {
  const _BotonChico({required this.icono, required this.texto, required this.alTocar});

  final IconData icono;
  final String texto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: alTocar,
      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52), foregroundColor: azulGhm, side: const BorderSide(color: borde, width: 1.5), padding: EdgeInsets.zero),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(icono, size: 20), const SizedBox(height: 2), Text(texto, style: const TextStyle(fontSize: 12.5))],
      ),
    );
  }
}
