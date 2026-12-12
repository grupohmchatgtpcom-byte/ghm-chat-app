import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../api/borradores.dart';
import '../estado/app_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/montos.dart';
import '../modelos/util.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart';
import '../ui/tema.dart';
import '../ui/apariencia.dart';

// Las tres herramientas de gastos del chat (fase 6, 22 oct 2026): «Solicitud de pago», «Presupuesto de compra» y
// «Registrar egreso», como las arma `chat/index.blade.php` (`renderizarFormSolicitudPago`,
// `renderizarFormPresupuesto` y el formulario del egreso) y contra el MISMO `ajax/ejecutar_integracion`.
//
// Lo que el servidor no perdona y no avisa (ver docs/modulos.md de sistema):
// - `payload` va en campos con corchetes (`payload[items][0][descripcion]`), nunca como un JSON;
// - la clave va en `clave_integracion`: sin ella, el servidor lo toma por un egreso;
// - los montos van sin separador de miles (lee «1.234,56» como 1,234): por eso `numeroParaServidor`;
// - la foto de un ítem va en base64 (`foto_base64`) y el comprobante del egreso en `archivo_soporte`, con su tipo.
//
// «Nuevo ingreso» (26 oct 2026) guarda por otro lado: en la web es la pantalla de Flujo de caja dentro del chat
// (`gastos/partials/form_ingreso`), así que va al MISMO `storeIngreso` (`gastos/registrar-ingreso`, con `desde_chat`),
// con los campos de la forma de pago del egreso SIN corchetes y sus soportes, de 1 a 4, en `soportes[]`.
//
// Desde el 29 oct 2026 cada uno guarda su borrador en el teléfono, como el cobro: lo escrito, los ítems con su foto y
// los soportes (copiados fuera de la caché, que Android vacía). Si el envío falla sin señal y se sale, o Android cierra
// la app, al volver a abrirlo se ofrece seguir con él.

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

/// Los 5 tipos de retiro permitidos en el formulario de egreso (`GastosUtil::TIPOS_RETIRO`).
const tiposRetiroEgreso = <({String clave, String texto, bool cuentaGastoFinal})>[
  (clave: 'egreso', texto: 'Egreso', cuentaGastoFinal: true),
  (clave: 'retiro', texto: 'Retiro', cuentaGastoFinal: false),
  (clave: 'reembolso', texto: 'Reembolso', cuentaGastoFinal: false),
  (clave: 'pago_atrasado', texto: 'Pago atrasado', cuentaGastoFinal: true),
  (clave: 'deposito_bancario_hm', texto: 'Depósito bancario HM', cuentaGastoFinal: false),
];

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

/// Las del ingreso (`sel_forma_pago` de `form_ingreso`): las mismas claves y campos que el egreso, sin la
/// transferencia a otros bancos ni el punto y sin comisión. La cuenta es el banco DESTINO y no se exige: el
/// `storeIngreso` de producción la dejó opcional (24 oct 2026, Marcos).
const formasIngreso = <FormaEgreso>[
  (clave: 'transferencia', texto: 'Transferencia bancaria', cuenta: 'cuenta_bancaria_id', cuentaTexto: 'Banco destino', monto: 'total_bs_tr', tasa: 'tasa_tr', usd: false, comision: false, faltaMonto: 'El monto en Bs debe ser mayor a 0.'),
  (clave: 'pago_movil', texto: 'Pago móvil', cuenta: 'pm_cuenta_id', cuentaTexto: 'Banco destino', monto: 'monto_pm', tasa: 'tasa_pm', usd: false, comision: false, faltaMonto: 'El monto en Bs debe ser mayor a 0.'),
  (clave: 'bs_efectivo', texto: 'Bs efectivo', cuenta: null, cuentaTexto: '', monto: 'efectivo_bs', tasa: 'tasa_bs_ef', usd: false, comision: false, faltaMonto: 'El monto en Bs debe ser mayor a 0.'),
  (clave: 'divisas', texto: '\$ efectivo', cuenta: null, cuentaTexto: '', monto: 'monto_divisas', tasa: null, usd: true, comision: false, faltaMonto: 'El monto en USD debe ser mayor a 0.'),
  (clave: 'zelle', texto: 'Zelle', cuenta: null, cuentaTexto: '', monto: 'monto_usd_fp', tasa: null, usd: true, comision: false, faltaMonto: 'El monto en USD debe ser mayor a 0.'),
  (clave: 'banesco_panama', texto: 'Banesco Panamá', cuenta: null, cuentaTexto: '', monto: 'monto_usd_fp', tasa: null, usd: true, comision: false, faltaMonto: 'El monto en USD debe ser mayor a 0.'),
  (clave: 'binance', texto: 'Binance', cuenta: null, cuentaTexto: '', monto: 'monto_usd_fp', tasa: null, usd: true, comision: false, faltaMonto: 'El monto en USD debe ser mayor a 0.'),
  (clave: 'cashea', texto: 'Cashea', cuenta: null, cuentaTexto: '', monto: 'monto_usd_fp', tasa: null, usd: true, comision: false, faltaMonto: 'El monto en USD debe ser mayor a 0.'),
  (clave: 'otros', texto: 'Otros', cuenta: null, cuentaTexto: '', monto: 'total_bs_ot', tasa: 'tasa_ot', usd: false, comision: false, faltaMonto: 'El monto en Bs debe ser mayor a 0.'),
];

/// Los campos de `form_ingreso`, tal cual los lee `storeIngreso` (sin corchetes, a diferencia del egreso). Los montos
/// van sin miles (`numeroParaServidor`): el servidor lee «1.234,56» como 1,234. Si hay tasa del día, usa esa y no la
/// que se manda. Sin categoría (31 oct 2026, Marcos): el ingreso ya no la lleva; el servidor la guarda en null.
Map<String, String> camposDeIngreso({
  required FormaEgreso forma,
  required int conv,
  required String fecha,
  required String descripcion,
  String referencia = '',
  String observacion = '',
  int? cuenta,
  required double monto,
  double tasa = 0,
}) {
  final campoCuenta = forma.cuenta;
  final campoTasa = forma.tasa;
  return {
    'desde_chat': '1',
    // Su ficha queda en este chat (el grupo, si tiene la herramienta; si no, «Tú»): `IngresoDelChat::dejarFicha`.
    'conversacion_id': '$conv',
    'fecha': fecha,
    'descripcion': descripcion,
    'referencia': referencia,
    'observacion': observacion,
    'forma_pago': forma.clave,
    if (campoCuenta != null) campoCuenta: cuenta?.toString() ?? '',
    forma.monto: numeroParaServidor(monto),
    if (campoTasa != null) campoTasa: tasa > 0 ? numeroParaServidor(tasa, 4) : '0',
  };
}

/// Los soportes del ingreso, como `GastosUtil::guardarSoportes`: de 1 a 4, cada uno de hasta 10 MB y, entre todos,
/// por debajo de los 32 MB de `post_max_size` (pasado eso PHP tira el envío ENTERO sin decir nada).
const maxSoportesIngreso = 4;
const maxBytesSoporteIngreso = 10 * 1048576;
const maxBytesSoportesIngreso = 30 * 1048576;

/// Un soporte del ingreso listo para subir. El servidor decide el tipo por la EXTENSIÓN del nombre
/// (`COMPROBANTE_EXT`): por eso la lleva aparte, sacada de lo que el archivo ES, no de cómo se llamaba.
class SoporteIngreso {
  const SoporteIngreso(this.archivo, this.extension);

  final File archivo;
  final String extension;

  bool get pdf => extension == 'pdf';
}

/// La extensión que de verdad tiene una foto, por sus primeros bytes: JPEG, PNG o WEBP, o null si no es ninguna. El
/// selector de fotos achica y vuelve a guardar la imagen (casi siempre en JPEG) pero conserva el nombre de la
/// original, que puede ser un `.heic` que el servidor rechazaría.
Future<String?> extensionDeImagen(File f) async {
  final List<int> b;
  try {
    final archivo = await f.open();
    try {
      b = await archivo.read(12);
    } finally {
      await archivo.close();
    }
  } on FileSystemException {
    return null;
  }
  if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'jpg';
  if (b.length >= 4 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return 'png';
  if (b.length >= 12 && b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 && b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50) {
    return 'webp';
  }
  return null;
}

/// La comisión del pago móvil y de la transferencia a otros bancos: 0,3 %, como mínimo Bs 2 (la misma cuenta que el
/// servidor; aquí solo se enseña).
double comisionEgreso(double montoBs) => montoBs <= 0 ? 0 : math.max(r2(montoBs * 0.003), 2.0);

/// Los archivos que el servidor acepta en solicitudes generales. En egresos el backend acepta fotos y PDF (`_tiposSoporteEgreso`).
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

const _tiposSoporteEgreso = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'webp': 'image/webp',
  'pdf': 'application/pdf',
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

  /// El ítem de un borrador (29 oct 2026), con su foto si su copia sigue en el teléfono.
  factory ItemTramite.desdeBorrador(Map<String, dynamic> m) {
    final i = ItemTramite();
    final tipo = aTexto(m['tipo']);
    if (tipo == 'producto' || tipo == 'servicio') i.tipo = tipo;
    i.descripcion.text = aTexto(m['descripcion']);
    i.marca.text = aTexto(m['marca']);
    if (m['cantidad'] != null) i.cantidad.text = aTexto(m['cantidad']);
    i.precio.text = aTexto(m['precio']);
    final ruta = aTexto(m['foto']);
    if (Borrador.queExisten([ruta]).isNotEmpty) {
      try {
        i.foto = File(ruta).readAsBytesSync();
        i.fotoRuta = ruta;
      } on FileSystemException {
        // Sin ella, como si no la hubiera tomado.
      }
    }
    return i;
  }

  String tipo = 'producto';
  final descripcion = TextEditingController();
  final marca = TextEditingController();
  final cantidad = TextEditingController();
  final precio = TextEditingController();
  final foco = FocusNode();

  /// La foto ya achicada (≤1200 px, JPEG 60 %), como la de la web.
  Uint8List? foto;

  /// Dónde está esa foto en el teléfono (la copia del borrador), para guardarla con él.
  String? fotoRuta;

  double get total => r2(leerMonto(cantidad.text) * leerMonto(precio.text));

  /// Algo escrito o elegido en él (el ítem recién puesto, con su cantidad 1, no cuenta).
  bool get tieneAlgo =>
      tipo != 'producto' ||
      foto != null ||
      descripcion.text.trim().isNotEmpty ||
      marca.text.trim().isNotEmpty ||
      precio.text.trim().isNotEmpty ||
      !const ['', '1'].contains(cantidad.text.trim());

  Map<String, dynamic> paraBorrador() => {
        'tipo': tipo,
        'descripcion': descripcion.text,
        'marca': marca.text,
        'cantidad': cantidad.text,
        'precio': precio.text,
        'foto': foto == null ? null : fotoRuta,
      };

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

  /// `solicitud_pago`, `presupuesto`, `egreso` o `ingreso`.
  final String clave;
  final int conv;
  final String titulo;
  final String icono;

  /// La clave de su borrador: uno por persona, por trámite y por la conversación desde la que se abre (0, ninguna).
  static String claveBorrador(int miId, String clave, int conv) => 'u${miId}_borrador_${clave}_c$conv';

  /// Las pruebas no tienen cámara, galería ni selector de archivos: si se pone, da lo que «elige» la persona (las rutas;
  /// vacía = no eligió nada). [origen] es `camara`, `galeria` o `archivo`.
  @visibleForTesting
  static Future<List<String>> Function(String origen)? elegirDePrueba;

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
  String _tipoRetiro = 'egreso';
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
  File? _factura;
  String _facturaNombre = '';
  String _facturaTipo = '';

  // ── Ingreso: los campos del egreso de arriba, más estos ──
  final _montoUsd = TextEditingController();
  String _origenMonto = 'bs';
  final _soportes = <SoporteIngreso>[];
  double? _progreso;

  // ── El borrador (29 oct 2026) ──
  Borrador? _borrador;

  /// Ya se contestó «¿lo sigues?» (o no había nada que preguntar): desde aquí, cada cambio se guarda.
  bool _borradorListo = false;

  /// Hay algo guardado de este trámite: si se vacía del todo, se borra.
  bool _hayGuardado = false;

  /// Ya se envió: no se guarda nada más.
  bool _enviado = false;

  /// Mientras sale «Tienes … a medias», detrás no gira nada.
  bool _preguntando = false;

  /// Lo que se ve de `ajax/form_data` es lo que se guardó con el borrador: sin red, el del servidor no llegó.
  bool _datosDelBorrador = false;

  /// La tasa que trajo el servidor, como se escribe en la casilla: si la de la casilla es otra, se escribió a mano.
  String? _tasaInicial;

  /// La del borrador se escribió a mano: se respeta al llegar la del día.
  bool _tasaDelBorrador = false;

  static const _avisoSinRed = 'Sin conexión: se abrió lo que tenías guardado. Para enviarlo hace falta internet.';

  bool get _esEgreso => widget.clave == 'egreso';
  bool get _esIngreso => widget.clave == 'ingreso';
  bool get _esPresupuesto => widget.clave == 'presupuesto';

  /// Lo que dice «Tienes … a medias».
  String get _queEs => switch (widget.clave) {
        'presupuesto' => 'un presupuesto',
        'egreso' => 'un egreso',
        'ingreso' => 'un ingreso',
        _ => 'una solicitud de pago',
      };

  /// Los campos de texto de la pantalla (los de cada ítem van con él).
  List<TextEditingController> get _campos =>
      [_provNombre, _provDoc, _provTel, _provDir, _pmBanco, _pmCedula, _pmTel, _trBanco, _trCuenta, _trTitular, _trCedula, _obs, _catOtro, _desc, _ref, _monto, _tasa, _obsEgreso, _montoUsd];

  @override
  void initState() {
    super.initState();
    _focoProv.addListener(_repintar);
    // El borrador va con la sesión (su almacén y quién es). Sin ella (una prueba suelta), sin borrador, como antes.
    AppEstado? app;
    try {
      app = context.read<AppEstado>();
    } on ProviderNotFoundException {
      app = null;
    }
    final local = app?.local;
    final miId = app?.arranque?.usuarioId ?? 0;
    if (local != null && miId > 0) _borrador = Borrador(local, clave: TramiteNuevoPantalla.claveBorrador(miId, widget.clave, widget.conv));
    for (final c in _campos) {
      c.addListener(_guardarBorrador);
    }
    for (final i in _items) {
      _escucharItem(i);
    }
    _abrir();
  }

  @override
  void dispose() {
    // Al cerrar la pantalla sin enviar, lo pendiente se guarda ya: no se espera al temporizador.
    final b = _borrador;
    if (b != null) {
      if (_borradorListo && !_enviado && _hayAlgo) unawaited(b.guardar(_paraBorrador()));
      b.cerrar();
    }
    _focoProv.removeListener(_repintar);
    for (final c in _campos) {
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

  /// Cada cambio de la pantalla (lo elegido, un ítem, un soporte) va también al borrador; lo que se escribe, por los
  /// oyentes de cada campo.
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _guardarBorrador();
  }

  /// Lo que escucha cada ítem: su foco (las sugerencias) y lo que se escribe en él (el borrador).
  void _escucharItem(ItemTramite i) {
    i.foco.addListener(_repintar);
    for (final c in [i.descripcion, i.marca, i.cantidad, i.precio]) {
      c.addListener(_guardarBorrador);
    }
  }

  /// Si hay uno a medias, «¿lo sigues o empiezas otro?» antes de cargar: con «Seguir», lo guardado se ve aunque no haya
  /// red, y el servidor completa lo demás al llegar.
  Future<void> _abrir() async {
    final b = await _borrador?.leer();
    if (!mounted) return;
    if (b != null) {
      setState(() => _preguntando = true);
      final seguir = await preguntarSiSeguirBorrador(context, titulo: _queEs);
      if (!mounted) return;
      if (seguir) {
        setState(() => _restaurar(b));
        _hayGuardado = true;
      } else {
        unawaited(_borrador!.descartar());
      }
      setState(() => _preguntando = false);
    }
    _borradorListo = true;
    await _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _errorCarga = null);
    try {
      final d = exigirExito(await widget.api.get('/ajax/form_data', query: {'clave': widget.clave}));
      if (!mounted) return;
      setState(() {
        _aplicarDatos(d);
        _datosDelBorrador = false;
        if (_error == _avisoSinRed) _error = null;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        if (_datosDelBorrador && e.sinRed) {
          // Sin red, con un borrador: se ve lo guardado, y al enviar se verá si ya hay señal.
          _error = _avisoSinRed;
        } else {
          if (_datosDelBorrador) {
            _datos = null;
            _datosDelBorrador = false;
          }
          _errorCarga = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
        }
      });
    }
  }

  /// Lo que trae `ajax/form_data` (o, sin red, lo que se guardó con el borrador). Lo restaurado que ya no vale (una
  /// categoría o una cuenta que ya no está) se suelta, en vez de dejar un desplegable sin su opción.
  void _aplicarDatos(Map<String, dynamic> d) {
    _datos = d;
    if (_fecha.isEmpty) _fecha = aTexto(d['fecha_hoy_iso']);
    final tasa = aNum(d['tasa_bcv']);
    if (tasa > 0) {
      final delDia = formatoMonto(tasa);
      _tasaInicial = delDia;
      // La escrita a mano se respeta; la que solo era la del día pasa a la de hoy. En el ingreso con tasa del día manda
      // la del servidor aunque se escriba otra.
      if (!_tasaDelBorrador || (_esIngreso && aBool(d['tiene_tasa_hoy']))) _tasa.text = delDia;
    }
    if (_categoria.isNotEmpty && (_categoria == 'otro' || !_lista('categorias').any((c) => '${aInt(c['id'])}' == _categoria))) _categoria = '';
    if (!tiposRetiroEgreso.any((t) => t.clave == _tipoRetiro)) _tipoRetiro = 'egreso';
    if (_cuenta != null && !_lista('cuentas_propias').any((c) => aInt(c['id']) == _cuenta)) _cuenta = null;
    if (!_formas.any((f) => f.clave == _forma)) _forma = _formas.first.clave;
  }

  // ── El borrador ──

  /// Solo si vale la pena guardarlo: algo escrito o elegido, o un soporte. Lo que ya viene puesto (la fecha de hoy, la
  /// tasa del día, el ítem vacío con su cantidad 1) no cuenta.
  bool get _hayAlgo =>
      [_provNombre, _provDoc, _provTel, _provDir, _pmBanco, _pmCedula, _pmTel, _trBanco, _trCuenta, _trTitular, _trCedula, _obs, _catOtro, _desc, _ref, _monto, _obsEgreso, _montoUsd]
          .any((c) => c.text.trim().isNotEmpty) ||
      _metodoBanco.isNotEmpty ||
      _items.length > 1 ||
      _items.any((i) => i.tieneAlgo) ||
      _categoria.isNotEmpty ||
      _tipoRetiro != 'egreso' ||
      _cuenta != null ||
      _forma != 'transferencia' ||
      _soporte != null ||
      _factura != null ||
      _soportes.isNotEmpty;

  /// Lo de `ajax/form_data` que va con el borrador, para pintar el formulario sin red: sin las listas largas, que solo
  /// dan sugerencias (proveedores, productos, gastos fijos).
  static Map<String, dynamic> _datosParaBorrador(Map<String, dynamic> d) =>
      {for (final e in d.entries) if (!const {'proveedores', 'productos', 'gastos_fijos', 'bancos_nacionales'}.contains(e.key)) e.key: e.value};

  /// Todo lo del trámite: los campos de su modo y de los demás (vacíos), los ítems y los soportes (sus copias).
  Map<String, dynamic> _paraBorrador() {
    final d = _datos;
    final soporte = _soporte;
    final factura = _factura;
    return {
      if (d != null) 'datos': _datosDelBorrador ? d : _datosParaBorrador(d),
      // Solicitud de pago y presupuesto.
      'prov_nombre': _provNombre.text,
      'prov_doc': _provDoc.text,
      'prov_tel': _provTel.text,
      'prov_dir': _provDir.text,
      'prov_id': _provId,
      'metodo_banco': _metodoBanco,
      'pm_banco': _pmBanco.text,
      'pm_cedula': _pmCedula.text,
      'pm_tel': _pmTel.text,
      'tr_banco': _trBanco.text,
      'tr_tipo': _trTipo,
      'tr_cuenta': _trCuenta.text,
      'tr_titular': _trTitular.text,
      'tr_cedula': _trCedula.text,
      'items': [for (final i in _items) i.paraBorrador()],
      'obs': _obs.text,
      // Egreso e ingreso.
      'fecha': _fecha,
      'categoria': _categoria,
      'tipo_retiro': _tipoRetiro,
      'cat_otro': _catOtro.text,
      'desc': _desc.text,
      'ref': _ref.text,
      'forma': _forma,
      'cuenta': _cuenta,
      'monto': _monto.text,
      'tasa': _tasa.text,
      'tasa_tocada': _tasaInicial == null ? _tasa.text.trim().isNotEmpty : _tasa.text != _tasaInicial,
      'obs_egreso': _obsEgreso.text,
      if (soporte != null) 'soporte': {'ruta': soporte.path, 'nombre': _soporteNombre, 'tipo': _soporteTipo},
      if (factura != null) 'factura': {'ruta': factura.path, 'nombre': _facturaNombre, 'tipo': _facturaTipo},
      'monto_usd': _montoUsd.text,
      'origen_monto': _origenMonto,
      'soportes': [for (final s in _soportes) {'ruta': s.archivo.path, 'extension': s.extension}],
    };
  }

  /// «Seguir»: todo lo guardado. Un soporte o una foto cuya copia ya no está en el teléfono, fuera. Con los datos del
  /// servidor que se guardaron, el formulario se pinta aunque no haya red.
  void _restaurar(Map<String, dynamic> b) {
    String t(String k) => aTexto(b[k]);
    _provNombre.text = t('prov_nombre');
    _provDoc.text = t('prov_doc');
    _provTel.text = t('prov_tel');
    _provDir.text = t('prov_dir');
    _provId = aInt(b['prov_id']) > 0 ? aInt(b['prov_id']) : null;
    final metodo = t('metodo_banco');
    _metodoBanco = metodo == 'pago_movil' || metodo == 'transferencia' ? metodo : '';
    _pmBanco.text = t('pm_banco');
    _pmCedula.text = t('pm_cedula');
    _pmTel.text = t('pm_tel');
    _trBanco.text = t('tr_banco');
    if (t('tr_tipo') == 'corriente' || t('tr_tipo') == 'ahorro') _trTipo = t('tr_tipo');
    _trCuenta.text = t('tr_cuenta');
    _trTitular.text = t('tr_titular');
    _trCedula.text = t('tr_cedula');
    final items = [for (final m in aListaDeMapas(b['items'])) ItemTramite.desdeBorrador(m)];
    if (items.isNotEmpty) {
      final viejos = List<ItemTramite>.of(_items);
      _items
        ..clear()
        ..addAll(items);
      items.forEach(_escucharItem);
      for (final i in viejos) {
        i.foco.removeListener(_repintar);
        WidgetsBinding.instance.addPostFrameCallback((_) => i.dispose());
      }
    }
    _obs.text = t('obs');
    _fecha = t('fecha');
    _categoria = t('categoria');
    final tr = t('tipo_retiro');
    if (tiposRetiroEgreso.any((x) => x.clave == tr)) _tipoRetiro = tr;
    _catOtro.text = t('cat_otro');
    _desc.text = t('desc');
    _ref.text = t('ref');
    if (t('forma').isNotEmpty) _forma = t('forma');
    _cuenta = aInt(b['cuenta']) > 0 ? aInt(b['cuenta']) : null;
    _monto.text = t('monto');
    if (aBool(b['tasa_tocada'])) {
      _tasa.text = t('tasa');
      _tasaDelBorrador = true;
    }
    _obsEgreso.text = t('obs_egreso');
    final s = aMapa(b['soporte']);
    final ruta = aTexto(s['ruta']);
    if (Borrador.queExisten([ruta]).isNotEmpty && tiposSoporte.containsValue(aTexto(s['tipo']))) {
      _soporte = File(ruta);
      _soporteNombre = aTexto(s['nombre']);
      _soporteTipo = aTexto(s['tipo']);
    }
    final fac = aMapa(b['factura']);
    final rutaFac = aTexto(fac['ruta']);
    if (Borrador.queExisten([rutaFac]).isNotEmpty && tiposSoporte.containsValue(aTexto(fac['tipo']))) {
      _factura = File(rutaFac);
      _facturaNombre = aTexto(fac['nombre']);
      _facturaTipo = aTexto(fac['tipo']);
    }
    _montoUsd.text = t('monto_usd');
    if (t('origen_monto') == 'usd') _origenMonto = 'usd';
    final soportes = aListaDeMapas(b['soportes']);
    final siguen = Borrador.queExisten(soportes.map((m) => aTexto(m['ruta']))).toSet();
    _soportes
      ..clear()
      ..addAll([
        for (final m in soportes)
          if (siguen.contains(aTexto(m['ruta'])) && aTexto(m['extension']).isNotEmpty) SoporteIngreso(File(aTexto(m['ruta'])), aTexto(m['extension'])),
      ].take(maxSoportesIngreso));
    final datos = b['datos'];
    if (_datos == null && datos is Map<String, dynamic> && datos.isNotEmpty) {
      _aplicarDatos(datos);
      _datosDelBorrador = true;
    }
  }

  /// A cada cambio, medio segundo después (los cambios seguidos se juntan). Si ya no queda nada, lo guardado se borra:
  /// no se ofrece un borrador vacío.
  void _guardarBorrador() {
    final b = _borrador;
    if (b == null || !_borradorListo || _enviado) return;
    if (_hayAlgo) {
      _hayGuardado = true;
      b.guardarPronto(_paraBorrador);
    } else if (_hayGuardado) {
      _hayGuardado = false;
      unawaited(b.descartar());
    }
  }

  /// Enviado: lo guardado y sus copias sobran, y ya no se guarda nada más. Vale aunque ya se haya salido de la pantalla
  /// mientras se enviaba: lo enviado no se vuelve a ofrecer.
  void _olvidarBorrador() {
    _enviado = true;
    final b = _borrador;
    if (b == null) return;
    unawaited(b.descartar());
    b.cerrar();
  }

  /// La copia del archivo en la carpeta del borrador (la cámara y el selector lo dejan en la caché, que Android vacía);
  /// si no se pudo copiar, o no hay borrador, el original, como antes.
  Future<File> _copiar(File f) async {
    final b = _borrador;
    if (b == null) return f;
    try {
      return File(await b.copiar(f.path));
    } catch (_) {
      return f;
    }
  }

  List<Map<String, dynamic>> _lista(String k) => aListaDeMapas(_datos?[k]);
  double get _tasaBcv => aNum(_datos?['tasa_bcv']);
  double get _totalUsd => r2(_items.fold<double>(0, (a, i) => a + i.total));
  List<FormaEgreso> get _formas => _esIngreso ? formasIngreso : formasEgreso;
  FormaEgreso get _formaActual => _formas.firstWhere((f) => f.clave == _forma, orElse: () => _formas.first);

  /// El efectivo no tiene referencia (7 nov 2026): el egreso no la pide ni la manda.
  bool get _efectivo => _forma == 'divisas' || _forma == 'bs_efectivo';

  String get _titulo => widget.titulo.isNotEmpty
      ? widget.titulo
      : switch (widget.clave) {
          'presupuesto' => 'Presupuesto de compra',
          'egreso' => 'Registrar egreso',
          'ingreso' => 'Nuevo ingreso',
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
    final i = ItemTramite();
    _escucharItem(i);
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
                leading: Icon(Icons.delete_outline_rounded, color: pal.oscuro(Color(0xFFB91C1C))),
                title: Text('Quitar la foto', style: TextStyle(color: pal.oscuro(Color(0xFFB91C1C)))),
                onTap: () {
                  Navigator.of(h).pop();
                  setState(() {
                    i.foto = null;
                    i.fotoRuta = null;
                  });
                },
              ),
          ],
        ),
      ),
    );
    if (fuente == null || !mounted) return;
    try {
      final XFile? x;
      final prueba = TramiteNuevoPantalla.elegirDePrueba;
      if (prueba != null) {
        final rutas = await prueba(fuente == ImageSource.camera ? 'camara' : 'galeria');
        x = rutas.isEmpty ? null : XFile(rutas.first);
      } else {
        x = await pedirFoto(context, fuente, lado: 1200, calidad: 60);
      }
      if (x == null) return;
      final bytes = await x.readAsBytes();
      // La copia, fuera de la caché: con ella, el borrador conserva la foto.
      final copia = await _copiar(File(x.path));
      if (mounted) {
        setState(() {
          i.foto = bytes;
          i.fotoRuta = copia.path;
        });
      }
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

  Future<void> _soporteDe(String origen, {bool esFactura = false}) async {
    try {
      final prueba = TramiteNuevoPantalla.elegirDePrueba;
      if (prueba != null) {
        final rutas = await prueba(origen);
        if (rutas.isEmpty) return;
        final defNombre = esFactura ? 'factura.jpg' : 'comprobante.jpg';
        await _ponerSoporte(File(rutas.first), origen == 'archivo' ? rutas.first.split(RegExp(r'[/\\]')).last : defNombre, esFactura: esFactura);
      } else if (origen == 'archivo') {
        final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: _tiposSoporteEgreso.keys.toList());
        final f = r?.files.firstOrNull;
        if (f?.path == null) return;
        await _ponerSoporte(File(f!.path!), f.name, esFactura: esFactura);
      } else {
        final x = await pedirFoto(context, origen == 'camara' ? ImageSource.camera : ImageSource.gallery, lado: 1600, calidad: 60);
        if (x == null) return;
        await _ponerSoporte(File(x.path), esFactura ? 'factura.jpg' : 'comprobante.jpg', esFactura: esFactura);
      }
    } on PlatformException {
      if (mounted) avisoCorto(context, 'No se pudo abrir el selector.', mal: true);
    }
  }

  Future<void> _ponerSoporte(File f, String nombre, {bool esFactura = false}) async {
    final ext = nombre.contains('.') ? nombre.split('.').last.toLowerCase() : '';
    final tipo = _tiposSoporteEgreso[ext];
    if (tipo == null) {
      avisoCorto(
        context,
        esFactura ? 'El soporte de factura debe ser una imagen (JPG, PNG, WEBP) o PDF.' : 'El soporte de pago / referencia debe ser una imagen (JPG, PNG, WEBP) o PDF.',
        mal: true,
      );
      return;
    }
    final pesa = f.existsSync() ? f.lengthSync() : 0;
    if (pesa > 5 * 1048576) {
      avisoCorto(context, 'Ese archivo pesa más de 5 MB.', mal: true);
      return;
    }
    // La copia, fuera de la caché: con ella, el borrador conserva el comprobante.
    final copia = await _copiar(f);
    if (!mounted) return;
    setState(() {
      if (esFactura) {
        _factura = copia;
        _facturaNombre = nombre;
        _facturaTipo = tipo;
      } else {
        _soporte = copia;
        _soporteNombre = nombre;
        _soporteTipo = tipo;
      }
    });
  }

  // ── Ingreso ──

  /// Los soportes, fotos o PDF. Las fotos salen achicadas (lado mayor 1600 px, JPEG 80 %), como las achica la web
  /// antes de subirlas; el PDF va tal cual.
  Future<void> _agregarSoportes(String origen) async {
    final libres = maxSoportesIngreso - _soportes.length;
    if (libres <= 0) {
      avisoCorto(context, 'Como mucho $maxSoportesIngreso soportes.');
      return;
    }
    final elegidos = <(File, String?)>[];
    try {
      final prueba = TramiteNuevoPantalla.elegirDePrueba;
      if (prueba != null) {
        for (final r in await prueba(origen)) {
          elegidos.add((File(r), r.toLowerCase().endsWith('.pdf') ? 'pdf' : null));
        }
      } else if (origen == 'archivo') {
        final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp'], allowMultiple: libres > 1);
        for (final f in r?.files ?? const <PlatformFile>[]) {
          final ext = f.name.contains('.') ? f.name.split('.').last.toLowerCase() : '';
          if (f.path != null) elegidos.add((File(f.path!), ext == 'pdf' ? 'pdf' : null));
        }
      } else if (origen == 'camara') {
        final x = await tomarFotoEnLaApp(context, lado: 1600, calidad: 80);
        if (x != null) elegidos.add((File(x.path), null));
      } else {
        final xs = await _picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 80, limit: libres > 1 ? libres : null);
        elegidos.addAll(xs.map((x) => (File(x.path), null)));
      }
    } on PlatformException {
      if (mounted) avisoCorto(context, 'No se pudo abrir la cámara o la galería.', mal: true);
      return;
    }
    if (elegidos.isEmpty) return;
    var total = 0;
    for (final s in _soportes) {
      total += s.archivo.existsSync() ? s.archivo.lengthSync() : 0;
    }
    final listos = <SoporteIngreso>[];
    String? problema;
    if (elegidos.length > libres) problema = 'Como mucho $maxSoportesIngreso soportes: se tomaron los primeros.';
    for (final (archivo, pdf) in elegidos.take(libres)) {
      final ext = pdf ?? await extensionDeImagen(archivo);
      if (ext == null) {
        problema = 'Ese archivo no es una foto JPG, PNG o WEBP ni un PDF.';
        continue;
      }
      final pesa = archivo.existsSync() ? archivo.lengthSync() : 0;
      if (pesa <= 0 || pesa > maxBytesSoporteIngreso || total + pesa > maxBytesSoportesIngreso) {
        problema = 'Un soporte pesa demasiado: máximo 10 MB cada uno y 30 MB entre todos.';
        continue;
      }
      total += pesa;
      // La copia, fuera de la caché: con ella, el borrador conserva el soporte.
      listos.add(SoporteIngreso(await _copiar(archivo), ext));
    }
    if (!mounted) return;
    setState(() => _soportes.addAll(listos));
    if (problema != null) avisoCorto(context, problema, mal: true);
  }

  /// «Monto en $» ↔ «Total Bs» con la tasa, como el formulario web (`sincronizarMonto`): se recalcula el que NO se
  /// escribió. Al servidor solo va el de Bs; el de dólares es para teclear.
  void _sincronizarMonto([String? origen]) {
    if (origen != null) _origenMonto = origen;
    final f = _formaActual;
    final tasa = leerMonto(_tasa.text);
    if (!f.usd && tasa > 0) {
      if (_origenMonto == 'usd') {
        final usd = leerMonto(_montoUsd.text);
        _monto.text = usd > 0 ? formatoMonto(r2(usd * tasa)) : '';
      } else {
        final bs = leerMonto(_monto.text);
        _montoUsd.text = bs > 0 ? formatoMonto(r2(bs / tasa)) : '';
      }
    }
    setState(() {});
  }

  /// Pasar de una forma en Bs a una en dólares (o al revés) no reinterpreta el número: 100 Bs no se vuelven 100 $.
  /// Se queda lo que vale en dólares.
  void _cambiarFormaIngreso(String clave) {
    final antes = _formaActual;
    _forma = clave;
    final ahora = _formaActual;
    if (antes.usd && !ahora.usd) {
      final enUsd = leerMonto(_monto.text);
      _montoUsd.text = enUsd > 0 ? formatoMonto(enUsd) : '';
      _origenMonto = 'usd';
    } else if (!antes.usd && ahora.usd) {
      final enUsd = _totalUsdDe(antes);
      _monto.text = enUsd > 0 ? formatoMonto(enUsd) : '';
    }
    _sincronizarMonto();
  }

  double _totalUsdDe(FormaEgreso f) {
    if (f.usd) return leerMonto(_monto.text);
    final tasa = leerMonto(_tasa.text);
    return tasa > 0 ? r2(leerMonto(_monto.text) / tasa) : 0;
  }

  Map<String, String> camposIngreso() => camposDeIngreso(
        forma: _formaActual,
        conv: widget.conv,
        fecha: _fecha,
        descripcion: _desc.text.trim(),
        referencia: _ref.text.trim(),
        observacion: _obsEgreso.text.trim(),
        cuenta: _cuenta,
        monto: leerMonto(_monto.text),
        tasa: leerMonto(_tasa.text),
      );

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
      'payload[categoria_otro_nombre]': '',
      'payload[tipo_retiro]': _tipoRetiro,
      'payload[descripcion]': _desc.text.trim(),
      'payload[referencia]': _efectivo ? '' : _ref.text.trim(),
      'payload[forma_pago]': f.clave,
      if (f.cuenta != null) 'payload[${f.cuenta}]': _cuenta?.toString() ?? '',
      'payload[${f.monto}]': numeroParaServidor(leerMonto(_monto.text)),
      if (f.tasa != null) 'payload[${f.tasa}]': tasa > 0 ? numeroParaServidor(tasa) : '0',
    };
  }

  Future<void> _enviar({bool enviarAhora = true}) async {
    FocusScope.of(context).unfocus();
    String? error;
    if (_esIngreso) {
      if (_fecha.isEmpty) {
        error = 'La fecha es obligatoria.';
      } else if (_desc.text.trim().isEmpty) {
        error = 'La descripción es obligatoria.';
      } else if (leerMonto(_monto.text) <= 0) {
        error = _formaActual.faltaMonto;
      } else if (_soportes.isEmpty) {
        error = 'Adjunta por lo menos un soporte del ingreso (foto o PDF).';
      }
    } else if (_esEgreso) {
      final f = _formaActual;
      if (_fecha.isEmpty) {
        error = 'La fecha es obligatoria.';
      } else if (_categoria.isEmpty || _categoria == 'otro') {
        error = 'Selecciona un origen.';
      } else if (_desc.text.trim().isEmpty) {
        error = 'La descripción es obligatoria.';
      } else if (leerMonto(_monto.text) <= 0) {
        error = f.faltaMonto;
      } else if (f.cuenta != null && _cuenta == null) {
        error = 'Selecciona el banco: sin él, el movimiento no entra en el saldo de ninguna cuenta.';
      } else if (_soporte == null) {
        error = 'Debes adjuntar el soporte de pago / referencia para registrar el egreso.';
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
      if (_esIngreso) {
        var pintado = -1;
        final ok = exigirExito(await widget.api.enviarConFotos(
          '/gastos/registrar-ingreso',
          campos: camposIngreso(),
          fotos: [for (final s in _soportes) s.archivo],
          campo: 'soportes[]',
          nombres: [for (var i = 0; i < _soportes.length; i++) 'soporte-${i + 1}.${_soportes[i].extension}'],
          alProgreso: (p) {
            // Una vez por cada 1 %, no por cada trozo.
            final ahora = (p * 100).floor();
            if (ahora == pintado || !mounted) return;
            pintado = ahora;
            setState(() => _progreso = p);
          },
        ));
        // Guardado: el borrador sobra (aunque ya se haya salido de la pantalla). Si falló, se queda.
        _olvidarBorrador();
        if (!mounted) return;
        final en = aTexto(ok['ficha_en']);
        Navigator.of(context).pop('Ingreso #${aInt(ok['id'])} registrado en el Flujo de Caja.${en.isEmpty ? '' : ' Su ficha quedó en $en.'}');
        return;
      }
      final Map<String, dynamic> r;
      if (_esEgreso) {
        var pintado = -1;
        r = await widget.api.enviarConArchivos(
          '/ajax/ejecutar_integracion',
          campos: camposEgreso(),
          archivos: [
            (campo: 'archivo_soporte', archivo: _soporte!, nombre: _soporteNombre, tipo: _soporteTipo.isEmpty ? null : _soporteTipo),
            if (_factura != null) (campo: 'archivo_factura', archivo: _factura!, nombre: _facturaNombre, tipo: _facturaTipo.isEmpty ? null : _facturaTipo),
          ],
          alProgreso: (p) {
            final ahora = (p * 100).floor();
            if (ahora == pintado || !mounted) return;
            pintado = ahora;
            setState(() => _progreso = p);
          },
        );
      } else {
        r = await widget.api.formulario('/ajax/ejecutar_integracion', campos: camposSolicitud(enviarAhora: enviarAhora));
      }
      final ok = exigirExito(r);
      _olvidarBorrador();
      if (!mounted) return;
      Navigator.of(context).pop(aTexto(ok['mensaje']).isEmpty ? 'Listo.' : aTexto(ok['mensaje']));
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _progreso = null;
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
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.fondo,
        surfaceTintColor: Colors.white,
        foregroundColor: pal.tinta,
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
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                ],
              ),
            ),
          ],
        ),
      ),
      body: d == null
          ? (_preguntando ? const SizedBox.shrink() : CargandoFicha(error: _errorCarga, alReintentar: _errorCarga == null ? null : _cargar))
          : GestureDetector(
              onTap: () => FocusScope.of(context).unfocus(),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                children: _esIngreso
                    ? _ingreso()
                    : _esEgreso
                        ? _egreso()
                        : _solicitud(),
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
        decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: pal.claro(Color(0xFFFDEEED)), borderRadius: BorderRadius.circular(12)),
                child: Text(_error!, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.oscuro(Color(0xFFB42318)))),
              ),
            if (_esPresupuesto)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _enviando ? null : () => _enviar(enviarAhora: false),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50), foregroundColor: pal.oscuro(azulGhm), side: BorderSide(color: pal.borde, width: 1.5)),
                      child: const Text('Guardar borrador', textAlign: TextAlign.center),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(flex: 2, child: _botonPrincipal('Enviar como solicitud de pago')),
                ],
              )
            else
              _botonPrincipal(_esIngreso
                  ? 'Guardar ingreso'
                  : _esEgreso
                      ? 'Registrar egreso'
                      : 'Enviar solicitud de pago'),
          ],
        ),
      ),
    );
  }

  Widget _botonPrincipal(String texto) => FilledButton(
        onPressed: _enviando ? null : () => _enviar(),
        // El ingreso, en el verde de la web («Guardar Ingreso»).
        style: FilledButton.styleFrom(minimumSize: const Size(0, 50), backgroundColor: _esIngreso ? const Color(0xFF16A34A) : azulGhm),
        child: _enviando
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)),
                  const SizedBox(width: 10),
                  Text(_progreso != null && _progreso! < 1 ? 'Subiendo los soportes… ${(_progreso! * 100).floor()} %' : 'Procesando…'),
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
            Padding(
              padding: EdgeInsets.only(top: 4, left: 2),
              child: Text('✓ Proveedor registrado: se completan sus datos.', style: TextStyle(fontSize: 12.5, color: pal.oscuro(Color(0xFF13753C)), fontWeight: FontWeight.w600)),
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
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46), foregroundColor: pal.oscuro(azulGhm), side: BorderSide(color: pal.borde, width: 1.5)),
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
        Padding(
          padding: EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Text('El borrador también queda en el chat; para terminarlo o enviarlo después, ábrelo en Presupuestos del sistema.',
              style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.35)),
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
      decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('Ítem ${n + 1}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.gris)),
              const SizedBox(width: 10),
              _Mini(texto: 'Producto', activa: i.tipo == 'producto', alTocar: () => setState(() => i.tipo = 'producto')),
              const SizedBox(width: 6),
              _Mini(texto: 'Servicio', activa: i.tipo == 'servicio', alTocar: () => setState(() => i.tipo = 'servicio')),
              const Spacer(),
              IconButton(
                tooltip: 'Quitar el ítem',
                onPressed: () => _quitarItem(i),
                icon: Icon(Icons.delete_outline_rounded, color: pal.gris),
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
                      color: pal.tarjeta,
                      child: i.foto != null
                          ? Image.memory(i.foto!, fit: BoxFit.cover)
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.add_a_photo_outlined, color: pal.gris),
                                SizedBox(height: 4),
                                Text('Foto', style: TextStyle(fontSize: 12, color: pal.gris)),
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
                textAlign: TextAlign.right, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta)),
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
      _avisoTasa(d),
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
          _campoFecha(hoy),
          _Desplegable<String>(
            etiqueta: 'Orígenes *',
            valor: _categoria.isEmpty || _categoria == 'otro' ? null : _categoria,
            opciones: [
              for (final c in categorias) ('${aInt(c['id'])}', aTexto(c['nombre'])),
            ],
            alElegir: (v) => setState(() => _categoria = v),
          ),
          _Desplegable<String>(
            etiqueta: 'Tipo de retiro *',
            valor: tiposRetiroEgreso.any((t) => t.clave == _tipoRetiro) ? _tipoRetiro : 'egreso',
            opciones: [
              for (final t in tiposRetiroEgreso) (t.clave, t.texto),
            ],
            alElegir: (v) => setState(() => _tipoRetiro = v),
          ),
          if (!tiposRetiroEgreso.firstWhere((t) => t.clave == _tipoRetiro, orElse: () => tiposRetiroEgreso.first).cuentaGastoFinal)
            Container(
              key: const ValueKey('aviso_no_gasto_egreso'),
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: pal.claro(const Color(0xFFEFF6FF)),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: pal.claro(const Color(0xFFBFDBFE))),
              ),
              child: Text(
                'ℹ️ Este tipo de retiro descuenta del saldo de la cuenta/canal, pero no cuenta como un egreso para el gasto final.',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.oscuro(const Color(0xFF1E40AF)), height: 1.35),
              ),
            ),
          _Campo(etiqueta: 'Descripción *', ctrl: _desc, lineas: 2, mayusculas: TextCapitalization.sentences),
          if (!_efectivo) _Campo(etiqueta: 'Referencia / comprobante', ctrl: _ref, max: 120),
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
                  style: TextStyle(fontSize: 13, color: pal.gris)),
            ),
          if (equivalente.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 2),
              child: Text(equivalente, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta)),
            ),
        ],
      ),
      _bloqueArchivoEgreso(
        titulo: 'Soporte de pago / referencia *',
        ayuda: 'Captura de transferencia, pago móvil o recibo (JPG, PNG, WEBP o PDF, hasta 5 MB).',
        archivo: _soporte,
        nombre: _soporteNombre,
        tipo: _soporteTipo,
        prefijoKey: 'egreso_soporte',
        tooltipQuitar: 'Quitar soporte',
        alElegir: (origen) => _soporteDe(origen),
        alQuitar: () => setState(() {
          _soporte = null;
          _soporteNombre = '';
          _soporteTipo = '';
        }),
      ),
      _bloqueArchivoEgreso(
        titulo: 'Soporte de factura (opcional)',
        ayuda: 'Foto o PDF de la factura del proveedor (también saldrá en la ficha del chat).',
        archivo: _factura,
        nombre: _facturaNombre,
        tipo: _facturaTipo,
        prefijoKey: 'egreso_factura',
        tooltipQuitar: 'Quitar factura',
        alElegir: (origen) => _soporteDe(origen, esFactura: true),
        alQuitar: () => setState(() {
          _factura = null;
          _facturaNombre = '';
          _facturaTipo = '';
        }),
      ),
      // 7 nov 2026: el egreso ya no lleva «Observación» (pedido del usuario, como la web y el chat). El ingreso sí.
    ];
  }

  Widget _bloqueArchivoEgreso({
    required String titulo,
    required String ayuda,
    required File? archivo,
    required String nombre,
    required String tipo,
    required String prefijoKey,
    required String tooltipQuitar,
    required void Function(String origen) alElegir,
    required VoidCallback alQuitar,
  }) {
    return _Seccion(
      titulo: titulo,
      children: [
        if (archivo != null)
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: tipo.startsWith('image/')
                      ? Image.file(archivo, width: 52, height: 52, fit: BoxFit.cover)
                      : Container(width: 52, height: 52, color: pal.claro(const Color(0xFFE9EFF9)), child: Icon(Icons.description_rounded, color: pal.oscuro(azulGhm))),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                ),
                IconButton(
                  tooltip: tooltipQuitar,
                  onPressed: alQuitar,
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(
            children: [
              Expanded(child: _BotonChico(key: ValueKey('${prefijoKey}_camara'), icono: Icons.photo_camera_rounded, texto: 'Cámara', alTocar: () => alElegir('camara'))),
              const SizedBox(width: 8),
              Expanded(child: _BotonChico(key: ValueKey('${prefijoKey}_galeria'), icono: Icons.photo_library_rounded, texto: 'Galería', alTocar: () => alElegir('galeria'))),
              const SizedBox(width: 8),
              Expanded(child: _BotonChico(key: ValueKey('${prefijoKey}_archivo'), icono: Icons.attach_file_rounded, texto: 'Archivo', alTocar: () => alElegir('archivo'))),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6, left: 2),
          child: Text(ayuda, style: TextStyle(fontSize: 12.5, color: pal.gris)),
        ),
      ],
    );
  }

  Widget _avisoTasa(Map<String, dynamic> d) {
    final delDia = aBool(d['tiene_tasa_hoy']);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: delDia ? pal.claro(Color(0xFFE7F6ED)) : pal.claro(Color(0xFFFFF4E2)), borderRadius: BorderRadius.circular(12)),
      child: Text(
        delDia
            ? 'Tasa diaria operativa: ${formatoMonto(_tasaBcv)} Bs/\$'
            : (_tasaBcv > 0 ? 'Hoy no hay tasa cargada: se usa la última (${formatoMonto(_tasaBcv)} Bs/\$).' : 'No hay tasa cargada: escríbela abajo.'),
        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: delDia ? pal.oscuro(Color(0xFF13753C)) : pal.oscuro(Color(0xFF93540A))),
      ),
    );
  }

  Widget _campoFecha(String hoy) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: InkWell(
          onTap: _elegirFecha,
          borderRadius: BorderRadius.circular(12),
          child: InputDecorator(
            decoration: _decoracion('Fecha *').copyWith(suffixIcon: const Icon(Icons.calendar_today_rounded, size: 19)),
            child: Text(_fecha == hoy ? 'Hoy · ${fechaErp(_fecha)}' : fechaErp(_fecha), style: const TextStyle(fontSize: 15.5)),
          ),
        ),
      );

  /// «Nuevo ingreso», como `form_ingreso` de la web: qué entró, cómo, cuánto (en $ o en Bs, con la tasa) y sus
  /// soportes.
  List<Widget> _ingreso() {
    final d = _datos!;
    final f = _formaActual;
    final cuentas = _lista('cuentas_propias');
    final hoy = aTexto(d['fecha_hoy_iso']);
    final total = _totalUsdDe(f);
    // Con tasa del día, el servidor usa esa aunque se escriba otra: no se deja cambiar.
    final tasaFija = aBool(d['tiene_tasa_hoy']) && _tasaBcv > 0;
    const decimal = TextInputType.numberWithOptions(decimal: true);
    return [
      _avisoTasa(d),
      _Seccion(
        titulo: 'El ingreso',
        children: [
          _campoFecha(hoy),
          _Campo(etiqueta: 'Descripción del ingreso *', ctrl: _desc, lineas: 2, mayusculas: TextCapitalization.sentences),
          _Campo(etiqueta: 'Referencia / comprobante', ctrl: _ref, max: 120),
        ],
      ),
      _Seccion(
        titulo: 'Cómo entró',
        children: [
          _Desplegable<String>(
            etiqueta: 'Forma de pago *',
            valor: _forma,
            opciones: [for (final x in formasIngreso) (x.clave, x.texto)],
            alElegir: _cambiarFormaIngreso,
          ),
          if (f.cuenta != null)
            _Desplegable<int>(
              etiqueta: f.cuentaTexto,
              valor: cuentas.any((c) => aInt(c['id']) == _cuenta) ? _cuenta : null,
              opciones: [for (final c in cuentas) (aInt(c['id']), aTexto(c['nombre']))],
              alElegir: (v) => setState(() => _cuenta = v),
            ),
          if (f.usd)
            _Campo(
              etiqueta: f.clave == 'divisas' ? 'Monto \$ efectivo *' : 'Monto en USD (\$) *',
              ctrl: _monto,
              teclado: decimal,
              alCambiar: (_) => setState(() {}),
            )
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _Campo(etiqueta: 'Monto en \$', ctrl: _montoUsd, teclado: decimal, alCambiar: (_) => _sincronizarMonto('usd'))),
                const SizedBox(width: 8),
                Expanded(
                  child: _Campo(
                    etiqueta: f.clave == 'bs_efectivo' ? 'Total Bs efectivo *' : 'Total Bs *',
                    ctrl: _monto,
                    teclado: decimal,
                    alCambiar: (_) => _sincronizarMonto('bs'),
                  ),
                ),
              ],
            ),
            if (tasaFija)
              Padding(
                padding: const EdgeInsets.only(top: 8, left: 2),
                child: Text('Tasa: ${formatoMonto(_tasaBcv)} Bs/\$, la del día.', style: TextStyle(fontSize: 13, color: pal.gris)),
              )
            else
              _Campo(etiqueta: 'Tasa Bs/\$', ctrl: _tasa, teclado: decimal, alCambiar: (_) => _sincronizarMonto()),
          ],
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: pal.claro(Color(0xFFF0FDF4)),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: pal.claro(Color(0xFFBBF7D0))),
            ),
            child: Text(
              'Total USD del ingreso: ${usd(total)}',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.oscuro(Color(0xFF166534)), fontFeatures: [FontFeature.tabularFigures()]),
            ),
          ),
        ],
      ),
      _Seccion(
        titulo: 'Soportes *',
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _soportes.isEmpty
                  ? 'De 1 a $maxSoportesIngreso: fotos o PDF, hasta 10 MB cada uno.'
                  : '${_soportes.length} de $maxSoportesIngreso soportes.',
              style: TextStyle(fontSize: 12.5, color: pal.gris),
            ),
          ),
          if (_soportes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (var i = 0; i < _soportes.length; i++) _miniaturaSoporte(i)],
              ),
            ),
          if (_soportes.length < maxSoportesIngreso)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                children: [
                  Expanded(child: _BotonChico(icono: Icons.photo_camera_rounded, texto: 'Cámara', alTocar: () => _agregarSoportes('camara'))),
                  const SizedBox(width: 8),
                  Expanded(child: _BotonChico(icono: Icons.photo_library_rounded, texto: 'Galería', alTocar: () => _agregarSoportes('galeria'))),
                  const SizedBox(width: 8),
                  Expanded(child: _BotonChico(icono: Icons.picture_as_pdf_rounded, texto: 'PDF o foto', alTocar: () => _agregarSoportes('archivo'))),
                ],
              ),
            ),
        ],
      ),
      _Seccion(
        titulo: 'Observación adicional',
        children: [_Campo(etiqueta: 'Opcional', ctrl: _obsEgreso, lineas: 2)],
      ),
    ];
  }

  Widget _miniaturaSoporte(int i) {
    final s = _soportes[i];
    return SizedBox(
      width: 78,
      height: 78,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: s.pdf
                  ? Container(
                      color: pal.claro(Color(0xFFF1F5F9)),
                      alignment: Alignment.center,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.picture_as_pdf_rounded, color: pal.oscuro(Color(0xFF475569)), size: 28),
                          Text('PDF', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(Color(0xFF1D4ED8)))),
                        ],
                      ),
                    )
                  : Image.file(s.archivo, fit: BoxFit.cover, cacheWidth: 200),
            ),
          ),
          Positioned(
            top: 2,
            right: 2,
            child: Material(
              color: const Color(0xCC0F172A),
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => setState(() => _soportes.removeAt(i)),
                child: const Padding(padding: EdgeInsets.all(3), child: Icon(Icons.close_rounded, size: 16, color: Colors.white)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

InputDecoration _decoracion(String etiqueta) => InputDecoration(
      labelText: etiqueta,
      isDense: true,
      filled: true,
      fillColor: pal.tarjeta,
      counterText: '',
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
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
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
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
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde), boxShadow: sombraSuave),
      child: Column(
        children: [
          for (var i = 0; i < opciones.length; i++) ...[
            if (i > 0) Divider(height: 1, color: pal.borde),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: opciones[i].$3,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    children: [
                      Icon(Icons.north_west_rounded, size: 16, color: pal.gris2),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(opciones[i].$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: pal.tinta)),
                            if (opciones[i].$2.isNotEmpty)
                              Text(opciones[i].$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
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
        color: activa ? pal.claro(Color(0xFFE9EFF9)) : pal.tarjeta,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: activa ? azulGhm : pal.borde, width: activa ? 2 : 1.5)),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: alTocar,
          child: Container(
            height: 46,
            alignment: Alignment.center,
            child: Text(texto, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.oscuro(activa ? azulGhm : pal.tinta2))),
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
        decoration: BoxDecoration(color: activa ? azulGhm : pal.tarjeta, borderRadius: BorderRadius.circular(20), border: Border.all(color: activa ? azulGhm : pal.borde)),
        child: Text(texto, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: activa ? Colors.white : pal.gris)),
      ),
    );
  }
}

class _BotonChico extends StatelessWidget {
  const _BotonChico({super.key, required this.icono, required this.texto, required this.alTocar});

  final IconData icono;
  final String texto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: alTocar,
      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52), foregroundColor: pal.oscuro(azulGhm), side: BorderSide(color: pal.borde, width: 1.5), padding: EdgeInsets.zero),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(icono, size: 20), const SizedBox(height: 2), Text(texto, style: const TextStyle(fontSize: 12.5))],
      ),
    );
  }
}
