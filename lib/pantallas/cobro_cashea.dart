import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../api/api.dart';
import '../estado/cashea_estado.dart' show czBs, czNumero, czPlural, czTasa, czUsd;
import '../estado/cobro_cashea_estado.dart';
import '../modelos/montos.dart';
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart';
import 'cashea.dart'
    show
        CieloCz,
        LogoCashea,
        MontoCz,
        czAmTexto,
        czAmVelo,
        czAmarillo,
        czFondo,
        czGris,
        czLinea,
        czNegro,
        czRojo,
        czRojoVelo,
        czSuelo,
        czTarjeta,
        czTinta,
        czTinta2,
        czTintaFija;
import 'cobro_cashea_editar_cobranza.dart';
import 'cobro_mis.dart' show verFacturaCashea;
import 'visor_imagenes.dart';

// «Cobro por Cashea» de facturas vencidas (app 0.9.40, 17 nov 2026): los pasos de la web (`public/chat-cobro-cashea.js`,
// `cz:inicio` … `cz:fin`) en nativo, con la estética del módulo Cashea de la app (`cashea.dart`): la barra amarilla con
// la C, el cielo amarillo que se va a blanco, la tarjeta negra con la barra del 40/60 y los montos con los céntimos
// arriba. El «atrás» del teléfono recorre los pasos, como la pila de la web.
//
// Movimiento (skill de diseño): cada paso entra con un desvanecido corto y 6 px de subida (220 ms, curva de salida
// fuerte), como `czcEntra`; los botones se achican a 0,97 al apretarlos; la barra del 40/60 se dibuja de izquierda a
// derecha solo la primera vez que se abre el cliente. Lo que cambia mientras se teclea (el 40/60 del abono) NO se anima.
// Con «quitar animaciones» del teléfono no se mueve nada.

const _curva = Cubic(0.23, 1, 0.32, 1);
const _tabular = [FontFeature.tabularFigures()];
const _meses = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];

// La tarjeta negra (también de noche) y lo de encima.
const _sobreNegro = Color(0xFFF3F2EB);
const _sobreNegroSuave = Color(0xFFD8D7CE);
const _sobreNegroGris = Color(0xFFAEADA3);

/// «3 sep 2026» de una fecha `YYYY-MM-DD…`.
String fechaCz(String iso) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(iso);
  if (m == null) return iso;
  return '${int.parse(m.group(3)!)} ${_meses[int.parse(m.group(2)!) - 1]} ${m.group(1)}';
}

/// «3:05 p. m.» de un `YYYY-MM-DD HH:MM…`, o ''.
String horaCz(String fechaHora) {
  final m = RegExp(r'(\d{2}):(\d{2})').firstMatch(fechaHora.length > 10 ? fechaHora.substring(10) : '');
  if (m == null) return '';
  final h = int.parse(m.group(1)!);
  return '${h % 12 == 0 ? 12 : h % 12}:${m.group(2)} ${h < 12 ? 'a. m.' : 'p. m.'}';
}

String _dias(int n) => n == 1 ? '1 día' : '${czNumero(n, 0)} días';

String _iniciales(String nombre) {
  final p = nombre.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
  if (p.isEmpty) return '?';
  return (p[0][0] + (p.length > 1 ? p[1][0] : '')).toUpperCase();
}

/// Abre el cobro por Cashea. [inicio] es lo que ya pidió «Registrar un cobro» para enseñar el botón (no se pide dos
/// veces); [alVerCobro] abre el cobro ya registrado en CxC2 («Ver el cobro» del final); [corregirCobro] entra directo a
/// corregir un cobro por Cashea devuelto por Cobranza y devuelve la ficha actualizada al cerrar.
Future<Map<String, dynamic>?> abrirCobroCashea(
  BuildContext context, {
  required Api api,
  int conv = 0,
  InicioCashea? inicio,
  CobroCashea? corregirCobro,
  void Function(int registro)? alVerCobro,
}) {
  return Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute<Map<String, dynamic>>(
    builder: (_) => CobroCasheaPantalla(
      api: api,
      conv: conv,
      inicio: inicio,
      corregirCobro: corregirCobro,
      alVerCobro: alVerCobro,
    ),
  ));
}

enum PasoCz { inicio, cliente, curso, qr, no, anular, registrar, corregir, listo, fin }

class CobroCasheaPantalla extends StatefulWidget {
  const CobroCasheaPantalla({
    super.key,
    required this.api,
    this.conv = 0,
    this.inicio,
    this.corregirCobro,
    this.alVerCobro,
    this.estado,
  });

  final Api api;
  final int conv;
  final InicioCashea? inicio;
  final CobroCashea? corregirCobro;
  final void Function(int registro)? alVerCobro;

  /// Para las pruebas: el estado ya armado.
  final CobroCasheaEstado? estado;

  @override
  State<CobroCasheaPantalla> createState() => _CobroCasheaPantallaState();
}

class _CobroCasheaPantallaState extends State<CobroCasheaPantalla> {
  late final CobroCasheaEstado _e = widget.estado ?? CobroCasheaEstado(api: widget.api, conv: widget.conv, inicio: widget.inicio);
  PasoCz _paso = PasoCz.inicio;
  final _pila = <PasoCz>[];
  final _buscar = TextEditingController();
  final _abono = TextEditingController();
  final _montosCtl = <String, TextEditingController>{};
  final _orden = TextEditingController();
  final _motivo = TextEditingController();
  final _ref = TextEditingController();
  final _nota = TextEditingController();
  final _picker = ImagePicker();

  bool _cargando = true;
  String? _errorInicio;
  int? _abriendo;
  bool _todas = false;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    if (widget.corregirCobro != null) {
      _prepararCorreccionEnVista(widget.corregirCobro!);
      _paso = PasoCz.corregir;
      _cargando = false;
      unawaited(_e.preparar());
    } else {
      _cargarInicio();
    }
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    if (widget.estado == null) _e.dispose();
    for (final c in [_buscar, _abono, _orden, _motivo, _ref, _nota, ..._montosCtl.values]) {
      c.dispose();
    }
    super.dispose();
  }

  void _alCambiar() {
    // Los campos del abono reflejan lo guardado por factura: el grande, el de la única elegida; los de cada factura, el
    // suyo. Lo que se teclea ya es igual (no se toca, y el cursor queda donde está); lo que cambió por otro lado (otra
    // factura elegida, «Todo», el formato al salir) se pone.
    final u = _e.unica?.numero;
    final grande = u == null ? '' : (_e.montos[u] ?? '');
    if (_abono.text != grande) _abono.text = grande;
    for (final x in _montosCtl.entries) {
      final t = _e.montos[x.key] ?? '';
      if (x.value.text != t) x.value.text = t;
    }
    if (mounted) setState(() {});
  }

  /// El campo de lo que abona a una factura (abono con varias elegidas).
  TextEditingController _ctlDe(FacturaCashea f) => _montosCtl.putIfAbsent(f.numero, () => TextEditingController(text: _e.montos[f.numero] ?? ''));

  /// Al salir de un campo de monto, lo escrito queda con su formato («110» → «110,00»).
  void _formatear(String numero, String texto) {
    final m = leerMonto(texto);
    if (m > 0 && czNumero(m) != texto) _e.ponerMontoDe(numero, czNumero(m));
  }

  void _aviso(String t, {bool mal = true}) => avisoCorto(context, t, mal: mal);

  Future<void> _cargarInicio({bool forzar = false}) async {
    setState(() {
      _cargando = _e.clientes == null || forzar;
      _errorInicio = null;
    });
    final r = await Future.wait([_e.preparar(forzar: forzar), _e.cargarClientes(forzar: forzar)]);
    if (!mounted) return;
    setState(() {
      _cargando = false;
      _errorInicio = r.whereType<String>().firstOrNull;
    });
  }

  // ── La pila de pasos ──

  void _ir(PasoCz p) {
    FocusScope.of(context).unfocus();
    setState(() {
      _pila.add(_paso);
      _paso = p;
    });
    _alEntrar(p);
  }

  /// Desde la lista de clientes a [p], sin los pasos de en medio en el «atrás» (`api.rama('cz:inicio', …)` de la web).
  void _rama(PasoCz p) {
    FocusScope.of(context).unfocus();
    setState(() {
      _pila
        ..clear()
        ..add(PasoCz.inicio);
      _paso = p;
    });
    _alEntrar(p);
  }

  void _alInicio() {
    FocusScope.of(context).unfocus();
    setState(() {
      _pila.clear();
      _paso = PasoCz.inicio;
    });
    _alEntrar(PasoCz.inicio);
  }

  /// true si hay que cerrar la pantalla.
  bool _atras() {
    if (_e.enviando) return false;
    if (_pila.isEmpty) return true;
    final p = _pila.removeLast();
    setState(() {
      _paso = p;
      if (p == PasoCz.cliente) _e.pedirConfirmacion(false);
    });
    _alEntrar(p);
    return false;
  }

  void _alEntrar(PasoCz p) {
    switch (p) {
      case PasoCz.inicio:
        _cargarInicio();
      case PasoCz.curso:
        _vigilarCurso();
      case PasoCz.registrar || PasoCz.corregir:
        _e.preparar();
      default:
        break;
    }
  }

  /// En curso: por si cobranza lo cambió mientras tanto (lo anuló, o ya salió).
  Future<void> _vigilarCurso() async {
    final k = _e.cobro;
    if (k == null) return;
    final error = await _e.verCobro(k.id);
    if (!mounted || error != null || _paso != PasoCz.curso) return;
    final ahora = _e.cobro!;
    if (ahora.estado == 'exitoso' && ahora.registro == null) {
      _rama(PasoCz.registrar);
    } else if (ahora.estado != 'iniciado') {
      _rama(PasoCz.fin);
    }
  }

  // ── Acciones ──

  Future<void> _abrirCliente(ClienteCashea c) async {
    if (_abriendo != null) return;
    setState(() => _abriendo = c.id);
    final r = await _e.abrirCliente(c.id);
    if (!mounted) return;
    setState(() => _abriendo = null);
    if (r.error != null) {
      _aviso(r.error!);
      return;
    }
    if (r.abrioCobro) {
      _irAlCobro();
      return;
    }
    _abono.clear();
    for (final c in _montosCtl.values) {
      c.dispose();
    }
    _montosCtl.clear();
    _todas = false;
    _ir(PasoCz.cliente);
  }

  Future<void> _abrirAbierto(ResumenCobroCashea k) async {
    if (_abriendo != null) return;
    setState(() => _abriendo = -k.id);
    final error = await _e.verCobro(k.id);
    if (!mounted) return;
    setState(() => _abriendo = null);
    if (error != null) {
      _aviso(error);
      return;
    }
    _irAlCobro();
  }

  void _prepararCorreccionEnVista(CobroCashea k) {
    _e.prepararCorreccion(k);
    _orden.text = _e.orden;
    _ref.text = _e.ref;
    _nota.text = _e.nota;
  }

  /// Un proceso abierto, al paso donde va.
  void _irAlCobro() {
    final k = _e.cobro;
    if (k == null) return;
    if (k.estado == 'iniciado') {
      _ir(PasoCz.curso);
    } else if (k.estado == 'exitoso' && k.registro == null) {
      _limpiarPago();
      _ir(PasoCz.registrar);
    } else if (k.estado == 'registrado' && k.puedeCorregirDevuelto) {
      _prepararCorreccionEnVista(k);
      _ir(PasoCz.corregir);
    } else if (k.estado == 'registrado' && k.registro != null) {
      _e.registro = k.registro;
      _e.corregido = false;
      _ir(PasoCz.listo);
    } else {
      _aviso('Ese cobro por Cashea está «${k.estadoNombre.isEmpty ? k.estado : k.estadoNombre}».', mal: false);
    }
  }

  Future<void> _iniciar() async {
    final r = await _e.iniciar();
    if (!mounted) return;
    if (r.error == null) {
      _rama(PasoCz.curso);
      return;
    }
    _aviso(r.error!);
    if (r.abrioOtro) _irAlCobro();
  }

  Future<void> _cerrar(bool anular) async {
    final error = await _e.cerrar(anular: anular, motivo: _motivo.text);
    if (!mounted) return;
    if (error != null) {
      _aviso(error);
      return;
    }
    _rama(PasoCz.fin);
  }

  void _limpiarPago() {
    _e.reiniciarPago();
    _orden.clear();
    _ref.clear();
    _nota.clear();
  }

  Future<void> _registrar() async {
    final error = await _e.registrar();
    if (!mounted) return;
    if (error != null) {
      _aviso(error);
      return;
    }
    _rama(PasoCz.listo);
  }

  Future<void> _corregir() async {
    final error = await _e.corregir();
    if (!mounted) return;
    if (error != null) {
      _aviso(error);
      return;
    }
    if (widget.corregirCobro != null) {
      if (_e.mensajeExito.isNotEmpty) _aviso(_e.mensajeExito, mal: false);
      Navigator.of(context).pop(_e.fichaActualizada);
      return;
    }
    _rama(PasoCz.listo);
  }

  Future<void> _elegirFechaCorreccion() async {
    final hoy = DateTime.now();
    final actual = DateTime.tryParse(_e.fechaPago) ?? hoy;
    final d = await showDatePicker(
      context: context,
      initialDate: actual.isAfter(hoy) ? hoy : actual,
      firstDate: DateTime(hoy.year - 2),
      lastDate: hoy,
    );
    if (d == null || !mounted) return;
    _e.fechaPago = '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
    _e.cambio();
  }

  // ── Las fotos ──

  Future<void> _agregarFoto() async {
    final libres = _e.maxFotos - _e.fotos.length;
    if (libres <= 0) {
      _aviso('Como máximo ${_e.maxFotos} fotos.', mal: false);
      return;
    }
    final origen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: czTarjeta,
      builder: (h) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final o in const [
              ('camara', Icons.photo_camera_rounded, 'Tomar foto'),
              ('galeria', Icons.photo_library_rounded, 'De la galería'),
              ('pdf', Icons.picture_as_pdf_rounded, 'Un PDF')
            ])
              ListTile(
                key: ValueKey('cz_foto_${o.$1}'),
                leading: Icon(o.$2, color: czTinta),
                title: Text(o.$3, style: TextStyle(fontWeight: FontWeight.w700, color: czTinta)),
                onTap: () => Navigator.of(h).pop(o.$1),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (origen == null || !mounted) return;
    try {
      final List<File> nuevas;
      switch (origen) {
        case 'camara':
          final x = await tomarFotoEnLaApp(context, lado: 1600, calidad: 60);
          nuevas = x == null ? const [] : [File(x.path)];
        case 'galeria':
          final xs = await _picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 60, limit: libres > 1 ? libres : null);
          nuevas = [for (final x in xs) File(x.path)];
        default:
          final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf'], allowMultiple: false);
          final ruta = r?.files.firstOrNull?.path;
          nuevas = ruta == null ? const [] : [File(ruta)];
      }
      if (nuevas.isEmpty || !mounted) return;
      final aviso = _e.agregarFotos(nuevas);
      if (aviso != null && mounted) _aviso(aviso);
    } on PlatformException {
      if (mounted) _aviso('No se pudo abrir ${origen == 'camara' ? 'la cámara' : (origen == 'galeria' ? 'la galería' : 'el selector de archivos')}.');
    }
  }

  void _verFoto(File f) {
    final imagenes = [for (final x in _e.fotos.where((x) => !x.path.toLowerCase().endsWith('.pdf'))) x];
    final i = imagenes.indexOf(f);
    if (i < 0) return;
    verImagenes(context, [for (final x in imagenes) FileImage(x)], inicial: i, titulo: 'Comprobante');
  }

  // ── Pintar ──

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.disableAnimationsOf(context);
    final (titulo, sub) = _titulos();
    final pie = _pie();
    return PopScope(
      canPop: _pila.isEmpty && !_e.enviando,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _atras()) Navigator.of(context).pop(_e.fichaActualizada);
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: pal.nocturno ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: Scaffold(
          backgroundColor: czFondo,
          body: Column(
            children: [
              _BarraCz(
                titulo: titulo,
                sub: sub,
                alVolver: () {
                  if (_atras()) Navigator.of(context).pop(_e.fichaActualizada);
                },
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: quieto ? Duration.zero : const Duration(milliseconds: 220),
                  switchInCurve: _curva,
                  layoutBuilder: (actual, _) => actual ?? const SizedBox.shrink(),
                  transitionBuilder: (hijo, a) => AnimatedBuilder(
                    animation: a,
                    builder: (context, c) => Opacity(opacity: 0.4 + 0.6 * a.value, child: Transform.translate(offset: Offset(0, 6 * (1 - a.value)), child: c)),
                    child: hijo,
                  ),
                  child: KeyedSubtree(key: ValueKey(_paso), child: _cuerpo()),
                ),
              ),
              if (pie != null) pie,
            ],
          ),
        ),
      ),
    );
  }

  (String, String) _titulos() {
    final k = _e.cobro;
    final cliente = k?.clienteNombre ?? '';
    return switch (_paso) {
      PasoCz.inicio => ('Cobro por Cashea', 'Facturas vencidas · inicial desde el ${_e.paga} %'),
      PasoCz.cliente => ('Cobro por Cashea', _e.cliente?.nombre ?? ''),
      PasoCz.qr => ('Escanea y paga', k == null ? '' : 'Compra por ${czUsd(k.monto)}'),
      PasoCz.no => ('No se pudo en Cashea', cliente),
      PasoCz.anular => ('Anular el cobro', cliente),
      PasoCz.registrar => ('Registrar el cobro', cliente),
      PasoCz.corregir => ('Corregir cobro #${k?.registro ?? ''}', cliente),
      _ => ('Cobro por Cashea', cliente),
    };
  }

  Widget _cuerpo() {
    // Un paso que necesita el proceso o el cliente y no lo tiene (no debería pasar): de vuelta a los clientes.
    final falta = switch (_paso) {
      PasoCz.inicio => false,
      PasoCz.cliente => _e.cliente == null,
      PasoCz.listo => _e.cobro == null || _e.registro == null,
      _ => _e.cobro == null,
    };
    if (falta) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _alInicio();
      });
      return const SizedBox.shrink();
    }
    return switch (_paso) {
      PasoCz.inicio => _pasoInicio(),
      PasoCz.cliente => _pasoCliente(),
      PasoCz.curso => _pasoCurso(),
      PasoCz.qr => _pasoQr(),
      PasoCz.no => _pasoMotivo(anular: false),
      PasoCz.anular => _pasoMotivo(anular: true),
      PasoCz.registrar => _pasoRegistrar(),
      PasoCz.corregir => _pasoCorregir(),
      PasoCz.listo => _pasoListo(),
      PasoCz.fin => _pasoFin(),
    };
  }

  Widget? _pie() {
    final Widget? contenido = switch (_paso) {
      PasoCz.inicio || PasoCz.qr => null,
      PasoCz.cliente => _e.cliente == null ? null : _pieCliente(),
      PasoCz.curso => Row(
          children: [
            _BotonCz(
                key: const ValueKey('cz_no_se_pudo'),
                texto: 'No se pudo',
                tipo: _TipoBoton.claro,
                alTocar: () {
                  _motivo.clear();
                  _ir(PasoCz.no);
                }),
            const SizedBox(width: 10),
            Expanded(
              // 17 nov 2026: «Salió en Cashea» abre un solo formulario, la orden y la inicial; el cobro sigue el proceso normal.
              child: _BotonCz(
                key: const ValueKey('cz_salio'),
                texto: 'Salió en Cashea',
                icono: Icons.check_rounded,
                alTocar: () {
                  _limpiarPago();
                  _ir(PasoCz.registrar);
                },
              ),
            ),
          ],
        ),
      PasoCz.no || PasoCz.anular => _BotonCz(
          key: const ValueKey('cz_guardar_motivo'),
          texto: _e.enviando ? 'Guardando…' : (_paso == PasoCz.anular ? 'Anular el cobro' : 'Guardar: no se pudo'),
          tipo: _paso == PasoCz.anular ? _TipoBoton.rojo : _TipoBoton.negro,
          ancho: true,
          cargando: _e.enviando,
          alTocar: _motivo.text.trim().isEmpty ? null : () => _cerrar(_paso == PasoCz.anular),
        ),
      PasoCz.registrar => _pieRegistrar(),
      PasoCz.corregir => _pieCorregir(),
      PasoCz.listo => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_e.cobro?.puedeCorregirDevuelto == true) ...[
              _BotonCz(
                key: const ValueKey('cz_ir_corregir'),
                texto: 'Corregir cobro devuelto',
                icono: Icons.edit_rounded,
                ancho: true,
                alTocar: () {
                  _prepararCorreccionEnVista(_e.cobro!);
                  _ir(PasoCz.corregir);
                },
              ),
              const SizedBox(height: 10),
            ],
            if (_e.cobro?.puedeEditarCobranza == true && _e.registro != null) ...[
              _BotonCz(
                key: const ValueKey('cz_editar_cobranza'),
                texto: 'Editar monto (Cobranza)',
                icono: Icons.tune_rounded,
                tipo: _TipoBoton.claro,
                ancho: true,
                alTocar: () async {
                  final f = await abrirEditarCasheaCobranza(context, api: widget.api, registroId: _e.registro!);
                  if (!mounted || f == null) return;
                  _e.fichaActualizada = f;
                  if (_e.cobro != null) await _e.verCobro(_e.cobro!.id, reiniciar: false);
                },
              ),
              const SizedBox(height: 10),
            ],
            _BotonCz(key: const ValueKey('cz_otro'), texto: 'Otro cobro por Cashea', conC: true, ancho: true, alTocar: _alInicio),
            if (widget.alVerCobro != null) ...[
              const SizedBox(height: 10),
              _BotonCz(
                key: const ValueKey('cz_ver_cobro'),
                texto: 'Ver el cobro',
                tipo: _TipoBoton.claro,
                ancho: true,
                alTocar: () => widget.alVerCobro!(_e.registro!),
              ),
            ],
          ],
        ),
      PasoCz.fin => _BotonCz(key: const ValueKey('cz_volver'), texto: 'Volver a los clientes', tipo: _TipoBoton.negro, ancho: true, alTocar: _alInicio),
    };
    if (contenido == null) return null;
    return Container(
      decoration: BoxDecoration(color: czTarjeta, border: Border(top: BorderSide(color: czLinea))),
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), child: contenido),
          ),
        ),
      ),
    );
  }

  // ── 1. Los clientes ──

  Widget _pasoInicio() {
    final i = _e.inicio;
    final abiertos = i?.abiertos ?? const <ResumenCobroCashea>[];
    final vistos = _e.vistos;
    final q = _e.q.trim();
    final total = r2(vistos.fold<double>(0, (a, c) => a + c.deuda));
    final todos = _e.clientes?.length ?? 0;
    return _Lienzo(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 2, 2, 14),
          child: Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'Facturas en bolívares vencidas hace más de '),
              TextSpan(text: '${_e.dias} días', style: TextStyle(fontWeight: FontWeight.w800, color: czTinta)),
              const TextSpan(text: '. El cliente paga hoy la inicial y '),
              TextSpan(text: 'Cashea financia el resto', style: TextStyle(fontWeight: FontWeight.w800, color: czTinta)),
              const TextSpan(text: '.'),
            ]),
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: czTinta2, height: 1.45),
          ),
        ),
        if (abiertos.isNotEmpty) ...[
          _Titulo('En curso', lado: '${abiertos.length}'),
          for (final k in abiertos)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _FilaCliente(
                key: ValueKey('cz_abierto_${k.id}'),
                curso: true,
                cargando: _abriendo == -k.id,
                avatar: Icon(k.estado == 'exitoso' ? Icons.receipt_long_rounded : Icons.schedule_rounded, size: 19, color: czTintaFija),
                titulo: k.cliente,
                sub: '${k.estado == 'exitoso' ? 'Salió en Cashea · falta registrar el cobro' : 'Esperando la compra en Cashea'}'
                    '${(i?.esCobranza ?? false) && k.vendedor.isNotEmpty ? ' · ${k.vendedor}' : ''}',
                monto: k.monto,
                alTocar: () => _abrirAbierto(k),
              ),
            ),
          const SizedBox(height: 6),
        ],
        _CampoCz(
          key: const ValueKey('cz_buscar'),
          controlador: _buscar,
          pista: 'Nombre, RIF o teléfono',
          icono: Icons.search_rounded,
          accion: TextInputAction.search,
          alCambiar: (t) {
            _e.q = t;
            _e.cambio();
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 16, 2, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  _cargando && _e.clientes == null ? 'Clientes' : czPlural(q.isEmpty ? todos : vistos.length, 'cliente', 'clientes'),
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: czTinta),
                ),
              ),
              if (vistos.isNotEmpty)
                Text('${czUsd(total)} vencido', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: czGris, fontFeatures: _tabular)),
            ],
          ),
        ),
        if (_errorInicio != null)
          _CajaError(
              texto: _errorInicio!,
              alReintentar: () {
                _e.olvidarListas();
                _cargarInicio(forzar: true);
              })
        else if (_cargando && _e.clientes == null)
          for (var n = 0; n < 4; n++) const Padding(padding: EdgeInsets.only(bottom: 10), child: _FilaEsqueleto())
        else if (vistos.isEmpty)
          _Vacio(
            titulo: q.isEmpty ? 'Nadie para cobrar con Cashea' : 'Nadie coincide con «$q»',
            texto: q.isEmpty
                ? 'Ningún cliente de tu cartera tiene facturas en bolívares vencidas hace más de ${_e.dias} días.'
                : 'Prueba con otro dato: nombre, RIF o teléfono.',
          )
        else
          for (final c in vistos)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _FilaCliente(
                key: ValueKey('cz_cliente_${c.id}'),
                cargando: _abriendo == c.id,
                avatar: Text(_iniciales(c.nombre), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: czTinta2)),
                titulo: c.nombre,
                sub: '${czPlural(c.facturas, 'factura', 'facturas')} · vencida hace ${_dias(c.dias)}',
                enCurso: c.abierto != null,
                monto: c.deuda,
                alTocar: () => _abrirCliente(c),
              ),
            ),
      ],
    );
  }

  // ── 2. El cliente: qué facturas, y pago completo o abono ──
  // 17 nov 2026 (Jesús): ninguna viene marcada; un toque elige SOLO esa, mantenerla presionada entra al modo de varias.

  Widget _pasoCliente() {
    final c = _e.cliente!;
    final n = c.facturas.length;
    final marcadas = _e.marcadas;
    final k = marcadas.length;
    final suma = _e.sumaMarcadas;
    final p = _e.partes;
    final vieja = marcadas.fold<int>(0, (a, f) => math.max(a, f.dias));
    final ultimaMarcada = c.facturas.lastIndexWhere((f) => _e.elegidas.contains(f.numero)) + 1;
    final tope = _todas ? n : math.min(n, math.max(8, ultimaMarcada));
    final error = _e.errorMonto;
    final tasaOk = _e.tasaOk;
    return _Lienzo(
      children: [
        _TarjetaNegra(
          children: [
            Text(
              k == 0 ? 'Elige las facturas que paga' : (k == n ? 'Lo que puede pagar con Cashea' : 'Las facturas elegidas suman'),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _sobreNegroSuave),
            ),
            const SizedBox(height: 2),
            MontoCz(suma, tamano: 44, color: Colors.white),
            const SizedBox(height: 4),
            Text(
              k == 0
                  ? '${czPlural(n, 'factura', 'facturas')} en bolívares · debe ${czUsd(c.deuda)} en total'
                  : '${k == n ? '${czPlural(n, 'factura', 'facturas')} en bolívares' : '$k de ${czPlural(n, 'factura', 'facturas')} · debe ${czUsd(c.deuda)} en total'}'
                      ' · la más vieja, vencida hace ${_dias(vieja)}',
              style: const TextStyle(fontSize: 13, color: _sobreNegroGris, height: 1.35),
            ),
            const SizedBox(height: 14),
            _Segmento(
              actual: _e.modo,
              opciones: const [('completo', 'Pago completo'), ('abono', 'Abono')],
              alElegir: (m) {
                _e.ponerModo(m);
              },
            ),
            // El abono (17 nov 2026, Jesús): con UNA factura elegida, el campo grande es lo de esa; con varias, cada una lleva
            // su campo en la lista y aquí va el total.
            if (_e.modo == 'abono') ...[
              const SizedBox(height: 14),
              if (_e.unica != null) ...[
                const Padding(
                  padding: EdgeInsets.fromLTRB(2, 0, 2, 6),
                  child: Text('¿Cuánto abona?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _sobreNegroSuave)),
                ),
                _CampoAbono(
                  controlador: _abono,
                  alCambiar: (t) => _e.ponerMontoDe(_e.unica!.numero, t),
                  alSalir: () {
                    final u = _e.unica;
                    if (u != null) _formatear(u.numero, _abono.text);
                  },
                ),
                if (_e.algoEscrito && error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 6, 2, 0),
                    child: Text(error, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFFFB4A4))),
                  ),
              ] else
                Padding(
                  key: const ValueKey('cz_abono_por_factura'),
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: k == 0
                      ? const Text('Elige primero las facturas que abona.',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.45, color: _sobreNegroSuave))
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Escribe en cada factura cuánto abona.',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.45, color: _sobreNegroSuave)),
                            const SizedBox(height: 4),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                const Text('En total ', style: TextStyle(fontSize: 13, color: _sobreNegroGris)),
                                Text(czUsd(_e.montoElegido),
                                    key: const ValueKey('cz_abono_total'),
                                    style: const TextStyle(
                                        fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: Colors.white, fontFeatures: _tabular)),
                              ],
                            ),
                          ],
                        ),
                ),
            ],
            const SizedBox(height: 16),
            SelectorInicialCashea(
              clavePrefijo: 'cz_cli_ini',
              estado: _e.iniCliente,
              monto: error.isEmpty || (_e.iniCliente.modo == 'otro' && _e.marcadas.isNotEmpty) ? _e.montoElegido : 0,
              tasa: _e.tasa,
              minPct: _e.inicialMinPct,
              maxPct: _e.inicialMaxPct,
              sobreNegro: true,
              mostrarResumen: false,
              titulo: '¿Qué porcentaje de inicial va a pagar?',
              alCambiar: () {
                _e.pedirConfirmacion(false);
                _e.cambio();
              },
            ),
            const SizedBox(height: 14),
            _BarraReparto(paga: _e.calculoCliente.pagaPct, financia: _e.calculoCliente.financiaPct),
            const SizedBox(height: 14),
            _Leyenda(
              color: Colors.white,
              titulo: 'El cliente paga hoy · ${fmtPctCashea(_e.calculoCliente.pagaPct)} %',
              valor: czUsd(p.inicial),
              detalle: tasaOk
                  ? '${czBs(p.monto > 0 ? _e.calculoCliente.bs : 0)} a tasa BCV ${czTasa(_e.tasa)}'
                  : (_e.inicio?.sinTasa ?? 'Sin tasa BCV de hoy.'),
              claveTexto: 'cz_inicial',
            ),
            const SizedBox(height: 11),
            _Leyenda(
              color: czAmarillo,
              titulo: 'Cashea financia · ${fmtPctCashea(_e.calculoCliente.financiaPct)} %',
              valor: czUsd(p.financiado),
              detalle: 'Cashea se lo paga a la empresa en su semana.',
              claveTexto: 'cz_financiado',
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 24, 2, 10),
          child: Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    const TextSpan(text: '¿Qué facturas paga?'),
                    TextSpan(text: '  $k de $n', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: czGris)),
                  ]),
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: czTinta),
                ),
              ),
              if (n > 1)
                TextButton(
                  key: const ValueKey('cz_varias'),
                  onPressed: _e.cambiarVarias,
                  style: TextButton.styleFrom(foregroundColor: czTinta, minimumSize: const Size(0, 44)),
                  child: Text(_e.varias ? 'Listo' : 'Elegir varias',
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, decoration: TextDecoration.underline, decorationThickness: 1.5)),
                ),
            ],
          ),
        ),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: czTarjeta, borderRadius: BorderRadius.circular(20), border: Border.all(color: czLinea)),
          child: Column(
            children: [
              for (var i = 0; i < tope; i++) ...[
                if (i > 0) Divider(height: 1, thickness: 1, color: czLinea),
                _FilaFactura(
                  f: c.facturas[i],
                  marcada: _e.elegidas.contains(c.facturas[i].numero),
                  campo: _e.porFactura && _e.elegidas.contains(c.facturas[i].numero)
                      ? _CampoFactura(
                          key: ValueKey('cz_campo_${c.facturas[i].numero}'),
                          f: c.facturas[i],
                          controlador: _ctlDe(c.facturas[i]),
                          mal: _e.pasaDe(c.facturas[i]),
                          alCambiar: (t) => _e.ponerMontoDe(c.facturas[i].numero, t),
                          alSalir: () => _formatear(c.facturas[i].numero, _ctlDe(c.facturas[i]).text),
                          alTodo: () => _e.abonarTodo(c.facturas[i]),
                        )
                      : null,
                  alTocar: () => _e.tocarFactura(c.facturas[i].numero),
                  alPresionar: () {
                    HapticFeedback.selectionClick();
                    _e.presionarFactura(c.facturas[i].numero);
                  },
                  alVer: () => verFacturaCashea(context, _e, c.id, c.facturas[i].numero),
                ),
              ],
              if (n > tope) ...[
                Divider(height: 1, thickness: 1, color: czLinea),
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: _BotonCz(
                    key: const ValueKey('cz_todas'),
                    texto: 'Ver las ${czNumero(n, 0)} facturas',
                    tipo: _TipoBoton.claro,
                    ancho: true,
                    alTocar: () => setState(() => _todas = true),
                  ),
                ),
              ],
            ],
          ),
        ),
        _Nota(
          '${_e.varias ? 'Eligiendo varias: toca para sumar o quitar.' : 'Toca una para elegirla. Mantenla presionada para elegir varias.'}'
          '${_e.porFactura ? ' En un abono, cada factura elegida lleva su monto.' : ''}'
          ' Una factura en divisa no entra: se cobra aparte.',
        ),
      ],
    );
  }

  Widget _pieCliente() {
    final c = _e.cliente!;
    final error = _e.errorMonto;
    final m = error.isEmpty ? _e.montoElegido : 0.0;
    if (!_e.confirmar) {
      // Con varias facturas, el error del abono va aquí, junto al botón: los campos están más arriba, en la lista.
      final falta = _e.marcadas.isEmpty
          ? 'Elige al menos una factura.'
          : (!_e.tasaOk ? (_e.inicio?.sinTasa ?? 'No hay tasa BCV de hoy.') : (_e.porFactura && _e.algoEscrito ? error : ''));
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (falta.isNotEmpty) _Falta(falta),
          _BotonCz(
            key: const ValueKey('cz_iniciar'),
            texto: 'Iniciar cobro por Cashea',
            conC: true,
            ancho: true,
            extra: m > 0 ? czUsd(m) : null,
            alTocar: error.isNotEmpty || !_e.tasaOk ? null : () => _e.pedirConfirmacion(true),
          ),
        ],
      );
    }
    final p = _e.partes;
    final k = _e.marcadas.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 2, 2, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('¿Desea iniciar el proceso de cobro de Cashea?',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: -0.2, height: 1.3, color: czTinta)),
              const SizedBox(height: 4),
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: '${c.nombre} compra en Cashea por '),
                  _negrita(czUsd(p.monto)),
                  TextSpan(text: ' (${czPlural(k, 'factura', 'facturas')}): paga hoy '),
                  _negrita(czUsd(p.inicial)),
                  const TextSpan(text: ' y Cashea financia '),
                  _negrita(czUsd(p.financiado)),
                  const TextSpan(text: '. Le avisamos a cobranza.'),
                ]),
                style: TextStyle(fontSize: 13.5, color: czTinta2, height: 1.45),
              ),
            ],
          ),
        ),
        Row(
          children: [
            Expanded(
                child: _BotonCz(key: const ValueKey('cz_todavia_no'), texto: 'Todavía no', tipo: _TipoBoton.claro, alTocar: () => _e.pedirConfirmacion(false))),
            const SizedBox(width: 10),
            Expanded(
              child: _BotonCz(
                key: const ValueKey('cz_si_iniciar'),
                texto: _e.enviando ? 'Iniciando…' : 'Sí, iniciar',
                tipo: _TipoBoton.negro,
                cargando: _e.enviando,
                alTocar: _iniciar,
              ),
            ),
          ],
        ),
      ],
    );
  }

  TextSpan _negrita(String t) => TextSpan(text: t, style: TextStyle(fontWeight: FontWeight.w800, color: czTinta, fontFeatures: _tabular));

  // ── 3. En curso: el QR para el cliente ──

  Widget _pasoCurso() {
    final k = _e.cobro!;
    final qr = _e.inicio?.qr ?? '';
    final hora = horaCz(k.creado);
    return _Lienzo(
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: _Presionable(
              // La sombra va por fuera del recorte de la tarjeta: dentro, se pinta como una franja sobre el pie negro.
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: const [
                    BoxShadow(color: Color(0x80282200), blurRadius: 40, offset: Offset(0, 22), spreadRadius: -26),
                    BoxShadow(color: Color(0x1411110A), blurRadius: 2, offset: Offset(0, 1)),
                  ],
                ),
                child: Material(
                  key: const ValueKey('cz_qr'),
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(26),
                  clipBehavior: Clip.antiAlias,
                  elevation: 0,
                  child: InkWell(
                    onTap: () => _ir(PasoCz.qr),
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                          child: AspectRatio(aspectRatio: 1, child: _ImagenQr(qr)),
                        ),
                        const SizedBox(height: 14),
                        Container(
                          color: czNegro,
                          padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text('Escanea y paga', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
                              SizedBox(width: 8),
                              Icon(Icons.qr_code_scanner_rounded, size: 22, color: Colors.white),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text('El cliente compra en Cashea por', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: czTinta2)),
        Center(child: MontoCz(k.monto, tamano: 40, color: czTinta)),
        const SizedBox(height: 18),
        _LeyendaClara(k: k, paga: k.inicialPct, financia: k.financiadoPct),
        const SizedBox(height: 18),
        _PasoNumerado(1, [_negritaN('Escanea el código'), const TextSpan(text: ' con la app de Cashea.')]),
        _PasoNumerado(2, [_negritaN('Compra por ${czUsd(k.monto)}'), TextSpan(text: ' y paga la inicial de ${czUsd(k.inicial)}.')]),
        _PasoNumerado(3, [_negritaN('Cuando Cashea la apruebe'), const TextSpan(text: ', toca «Salió en Cashea»: el número de orden y cómo pagó la inicial.')]),
        _Nota('Cobro por Cashea #${k.id} · iniciado el ${fechaCz(k.creado)}${hora.isEmpty ? '' : ' a las $hora'} · cobranza ya está avisada.'),
        if (k.puedeAnular)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('cz_anular'),
              onPressed: () {
                _motivo.clear();
                _ir(PasoCz.anular);
              },
              style: TextButton.styleFrom(foregroundColor: czRojo, minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 2)),
              child: const Text('Anular este cobro',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, decoration: TextDecoration.underline, decorationThickness: 1.5)),
            ),
          ),
      ],
    );
  }

  TextSpan _negritaN(String t) => TextSpan(text: t, style: TextStyle(fontWeight: FontWeight.w800, color: czTinta));

  Widget _pasoQr() {
    final k = _e.cobro!;
    return _Lienzo(
      cielo: false,
      children: [
        const SizedBox(height: 8),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Container(
              color: Colors.white,
              padding: const EdgeInsets.all(8),
              child: AspectRatio(aspectRatio: 1, child: _ImagenQr(_e.inicio?.qr ?? '')),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: Text.rich(
              TextSpan(
                  children: [const TextSpan(text: 'Que lo escanee con la app de Cashea y compre por '), _negrita(czUsd(k.monto)), const TextSpan(text: '.')]),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: czTinta2, height: 1.45),
            ),
          ),
        ),
      ],
    );
  }

  // ── No se pudo / Anular: con el motivo ──

  Widget _pasoMotivo({required bool anular}) {
    final k = _e.cobro!;
    return _Lienzo(
      children: [
        _TarjetaBlanca(
          children: [
            _H2(anular ? '¿Por qué se anula?' : '¿Qué pasó?'),
            _Parrafo(anular
                ? 'El cobro por Cashea #${k.id} de ${czUsd(k.monto)} se cierra sin cobrar nada. Le avisamos a cobranza.'
                : 'El cobro por Cashea #${k.id} se cierra y las facturas siguen debiendo. Le avisamos a cobranza.'),
            if (!anular) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in motivosCashea)
                    _Chip(
                      texto: m,
                      activo: _motivo.text == m,
                      alTocar: () => setState(() => _motivo.text = m),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            _Rotulo(anular ? 'Motivo' : 'Lo que pasó'),
            _CampoCz(
              key: const ValueKey('cz_motivo'),
              controlador: _motivo,
              pista: anular ? 'Ej. se inició con el monto equivocado' : 'Escríbelo con tus palabras',
              lineas: 3,
              formatos: [LengthLimitingTextInputFormatter(500)],
              alCambiar: (_) => setState(() {}),
            ),
          ],
        ),
      ],
    );
  }

  // ── 4. Registrar el cobro: la orden de Cashea y la inicial del cliente, en un paso ──
  // 17 nov 2026: la orden y la inicial van juntas (`/autorizar`), y el cobro sigue el proceso normal: queda «Registrado» en
  // CxC2, cobranza (Lismaury) lo verifica y lo procesa, y en efectivo Administración lo recibe primero (el usuario: «Lismaury
  // debe verificar y autorizar el cobro igual»). Un proceso que ya salió en Cashea solo pide la inicial (`/registrar`).

  Widget _pasoRegistrar() {
    final k = _e.cobro!;
    final i = _e.inicio;
    final tasaOk = _e.tasaOk;
    final calc = _e.calculoPago;
    final bs = _e.inicialBs;
    final bancos = i?.bancos ?? const <String>[];
    if (_e.banco != null && !bancos.contains(_e.banco)) _e.banco = null;
    final efectivo = _e.metodo == 'efectivo_bs';
    final conOrden = _e.conOrden;
    final limpia = _e.orden.replaceAll(RegExp(r'\s+'), '');
    final ordenMal = limpia.isNotEmpty && !ordenCasheaValida.hasMatch(limpia);
    return _Lienzo(
      children: [
        if (conOrden) ...[
          _TarjetaBlanca(
            children: [
              _Rotulo('N.º de orden de Cashea'),
              _CampoCz(
                key: const ValueKey('cz_orden'),
                controlador: _orden,
                pista: 'Ej. 123456789',
                grande: true,
                autofoco: true,
                teclado: TextInputType.datetime,
                formatos: [FilteringTextInputFormatter.allow(RegExp(r'[0-9/ ]')), LengthLimitingTextInputFormatter(200)],
                alCambiar: (t) {
                  _e.orden = t;
                  _e.cambio();
                },
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 8, 2, 0),
                child: Text(
                  'Sale en la app de Cashea del cliente al aprobar la compra de ${czUsd(k.monto)}. Solo números, 9 o más; si son varias, sepáralas con «/».',
                  style: TextStyle(fontSize: 12.5, height: 1.4, fontWeight: ordenMal ? FontWeight.w700 : FontWeight.w400, color: ordenMal ? czRojo : czGris),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        _TarjetaNegra(
          children: [
            Text(conOrden ? 'Compra en Cashea' : 'Salió en Cashea · orden ${k.orden}',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _sobreNegroSuave)),
            const SizedBox(height: 2),
            MontoCz(k.monto, tamano: 36, color: Colors.white),
            const SizedBox(height: 12),
            _Leyenda(
              color: Colors.white,
              titulo: 'Inicial que recibes · ${fmtPctCashea(calc.pagaPct)} %',
              valor: czUsd(calc.inicial),
              detalle: tasaOk ? '${czBs(bs)} a tasa BCV ${czTasa(_e.tasa)}' : (i?.sinTasa ?? 'Sin tasa BCV de hoy.'),
            ),
            const SizedBox(height: 11),
            _Leyenda(color: czAmarillo, titulo: 'Lo financia Cashea · ${fmtPctCashea(calc.financiaPct)} %', valor: czUsd(calc.financiado)),
          ],
        ),
        const SizedBox(height: 14),
        SelectorInicialCashea(
          clavePrefijo: 'cz_reg_ini',
          estado: _e.iniPago,
          monto: k.monto,
          tasa: _e.tasa,
          minPct: _e.inicialMinPct,
          maxPct: _e.inicialMaxPct,
          alCambiar: _e.cambio,
        ),
        if (!tasaOk && i != null) Padding(padding: const EdgeInsets.only(top: 14), child: _CajaError(texto: i.sinTasa)),
        _Titulo('¿Cómo pagó la inicial?', arriba: 24),
        _Opcion(
          key: const ValueKey('cz_metodo_transferencia'),
          icono: Icons.phone_iphone_rounded,
          titulo: 'Transferencia o pago móvil',
          sub: tasaOk ? czBs(bs) : '',
          activa: _e.metodo == 'transferencia',
          alTocar: () {
            _e.metodo = 'transferencia';
            _e.cambio();
          },
        ),
        const SizedBox(height: 10),
        _Opcion(
          key: const ValueKey('cz_metodo_efectivo'),
          icono: Icons.payments_rounded,
          titulo: 'Efectivo en bolívares',
          sub: tasaOk ? '${czBs(bs)} · lo recibe Administración' : '',
          activa: efectivo,
          alTocar: () {
            _e.metodo = 'efectivo_bs';
            _e.cambio();
          },
        ),
        if (_e.metodo == 'transferencia') ...[
          _Titulo('¿A qué cuenta entró?', arriba: 24),
          if (bancos.isEmpty)
            const _CajaError(texto: 'No tienes cuentas asignadas en CxC2 › Bancos: pídeselas a cobranza.')
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final b in bancos)
                  _Chip(
                    key: ValueKey('cz_banco_$b'),
                    texto: b,
                    activo: _e.banco == b,
                    alTocar: () {
                      _e.banco = b;
                      _e.cambio();
                    },
                  ),
              ],
            ),
          const SizedBox(height: 16),
          _Rotulo('Referencia'),
          _CampoCz(
            key: const ValueKey('cz_ref'),
            controlador: _ref,
            pista: 'De 6 a 12 dígitos',
            teclado: TextInputType.number,
            formatos: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(12)],
            alCambiar: (t) {
              _e.ref = t;
              _e.cambio();
            },
          ),
        ],
        _Titulo(efectivo ? 'Foto de los billetes o del recibo' : 'Foto del comprobante', arriba: 24),
        _Fotos(
          fotos: _e.fotos,
          max: _e.maxFotos,
          alAgregar: _agregarFoto,
          alQuitar: _e.quitarFoto,
          alVer: _verFoto,
        ),
        const SizedBox(height: 16),
        _Rotulo('Nota para cobranza', opcional: true),
        _CampoCz(
          key: const ValueKey('cz_nota'),
          controlador: _nota,
          pista: 'Algo que deba saber',
          lineas: 2,
          formatos: [LengthLimitingTextInputFormatter(300)],
          alCambiar: (t) => _e.nota = t,
        ),
        const _Nota('Se registra en CxC2 como cualquier cobro: cobranza lo verifica y lo procesa (en efectivo, Administración lo recibe '
            'primero). A cada factura le llegan dos pagos, la inicial y la parte de Cashea.'),
      ],
    );
  }

  Widget _pieRegistrar() {
    final k = _e.cobro;
    final error = _e.errorPago;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error.isNotEmpty) _Falta(error),
        _BotonCz(
          key: const ValueKey('cz_registrar'),
          texto: _e.enviando ? 'Registrando…' : 'Registrar el cobro',
          icono: Icons.receipt_long_rounded,
          ancho: true,
          cargando: _e.enviando,
          extra: k == null ? null : czUsd(k.monto),
          alTocar: error.isEmpty ? _registrar : null,
        ),
      ],
    );
  }

  // ── 5. Corregir cobro devuelto por Cobranza ──

  Widget _pasoCorregir() {
    final k = _e.cobro!;
    final i = _e.inicio;
    final dev = k.devolucion;
    final calc = _e.calculoPago;
    final tasa = _e.tasaParaPago;
    final bs = calc.bs;
    final bancos = <String>[
      for (final b in i?.bancos ?? const <String>[]) b,
      if (_e.banco != null && _e.banco!.isNotEmpty && !(i?.bancos.contains(_e.banco!) ?? false)) _e.banco!,
    ];
    final efectivo = _e.metodo == 'efectivo_bs';
    return _Lienzo(
      children: [
        if (dev != null && dev.activa)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: pal.claro(const Color(0xFFFFFBEB)),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: pal.claro(const Color(0xFFFCD34D))),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '↩ Devuelto por ${dev.por.isEmpty ? 'Cobranza' : dev.por}${dev.fecha.isEmpty ? '' : ' · ${dev.fecha}'}',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF92400E))),
                ),
                if (dev.obs.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text('«${dev.obs}»', style: TextStyle(fontSize: 13, color: pal.tinta2, height: 1.35)),
                ],
              ],
            ),
          ),
        _TarjetaNegra(
          children: [
            Text('Cobro #${k.registro ?? ''} · ${k.clienteNombre}',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _sobreNegroSuave)),
            const SizedBox(height: 2),
            MontoCz(k.monto, tamano: 36, color: Colors.white),
            const SizedBox(height: 12),
            _Leyenda(
              color: Colors.white,
              titulo: 'Inicial que recibe · ${fmtPctCashea(calc.pagaPct)} %',
              valor: czUsd(calc.inicial),
              detalle: tasa > 0 ? '${czBs(bs)} a tasa BCV ${czTasa(tasa)}' : '',
            ),
            const SizedBox(height: 11),
            _Leyenda(color: czAmarillo, titulo: 'Lo financia Cashea · ${fmtPctCashea(calc.financiaPct)} %', valor: czUsd(calc.financiado)),
          ],
        ),
        const SizedBox(height: 14),
        SelectorInicialCashea(
          clavePrefijo: 'cz_cor_ini',
          estado: _e.iniPago,
          monto: k.monto,
          tasa: tasa,
          minPct: _e.inicialMinPct,
          maxPct: _e.inicialMaxPct,
          alCambiar: _e.cambio,
        ),
        const SizedBox(height: 14),
        _TarjetaBlanca(
          children: [
            _Rotulo('N.º de orden de Cashea'),
            _CampoCz(
              key: const ValueKey('cz_cor_orden'),
              controlador: _orden,
              pista: 'Ej. 123456789',
              grande: true,
              teclado: TextInputType.datetime,
              formatos: [FilteringTextInputFormatter.allow(RegExp(r'[0-9/ ]')), LengthLimitingTextInputFormatter(200)],
              alCambiar: (t) {
                _e.orden = t;
                _e.cambio();
              },
            ),
            const SizedBox(height: 14),
            _Rotulo('Fecha del pago de la inicial'),
            OutlinedButton.icon(
              key: const ValueKey('cz_cor_fecha'),
              onPressed: _elegirFechaCorreccion,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.event_rounded),
              label: Text(_e.fechaPago.isEmpty ? 'Elegir fecha' : fechaCz(_e.fechaPago)),
            ),
          ],
        ),
        _Titulo('¿Cómo pagó la inicial?', arriba: 24),
        _Opcion(
          key: const ValueKey('cz_cor_metodo_transferencia'),
          icono: Icons.phone_iphone_rounded,
          titulo: 'Transferencia o pago móvil',
          sub: bs > 0 ? czBs(bs) : '',
          activa: _e.metodo == 'transferencia',
          alTocar: () {
            _e.metodo = 'transferencia';
            _e.cambio();
          },
        ),
        const SizedBox(height: 10),
        _Opcion(
          key: const ValueKey('cz_cor_metodo_efectivo'),
          icono: Icons.payments_rounded,
          titulo: 'Efectivo en bolívares',
          sub: bs > 0 ? '${czBs(bs)} · lo recibe Administración' : '',
          activa: efectivo,
          alTocar: () {
            _e.metodo = 'efectivo_bs';
            _e.cambio();
          },
        ),
        if (_e.metodo == 'transferencia') ...[
          _Titulo('¿A qué cuenta entró?', arriba: 24),
          if (bancos.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final b in bancos)
                  _Chip(
                    key: ValueKey('cz_cor_banco_$b'),
                    texto: b,
                    activo: _e.banco == b,
                    alTocar: () {
                      _e.banco = b;
                      _e.cambio();
                    },
                  ),
              ],
            ),
          const SizedBox(height: 16),
          _Rotulo('Referencia'),
          _CampoCz(
            key: const ValueKey('cz_cor_ref'),
            controlador: _ref,
            pista: 'De 6 a 12 dígitos',
            teclado: TextInputType.number,
            formatos: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(12)],
            alCambiar: (t) {
              _e.ref = t;
              _e.cambio();
            },
          ),
        ],
        _Titulo(
          k.fotosExistentes > 0
              ? 'Reemplazar comprobante (opcional · ya tiene ${k.fotosExistentes})'
              : (efectivo ? 'Foto de los billetes o del recibo' : 'Foto del comprobante'),
          arriba: 24,
        ),
        _Fotos(
          fotos: _e.fotos,
          max: _e.maxFotos,
          alAgregar: _agregarFoto,
          alQuitar: _e.quitarFoto,
          alVer: _verFoto,
        ),
        const SizedBox(height: 16),
        _Rotulo('Nota para cobranza', opcional: true),
        _CampoCz(
          key: const ValueKey('cz_cor_nota'),
          controlador: _nota,
          pista: 'Qué corregiste o aclaración',
          lineas: 2,
          formatos: [LengthLimitingTextInputFormatter(300)],
          alCambiar: (t) => _e.nota = t,
        ),
        if (k.historial.isNotEmpty) ...[
          const SizedBox(height: 18),
          ListaHistorialCashea(cambios: k.historial),
        ],
      ],
    );
  }

  Widget _pieCorregir() {
    final k = _e.cobro;
    final error = _e.errorCorregir;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error.isNotEmpty) _Falta(error),
        _BotonCz(
          key: const ValueKey('cz_corregir_guardar'),
          texto: _e.enviando ? 'Guardando…' : 'Guardar corrección',
          icono: Icons.save_rounded,
          ancho: true,
          cargando: _e.enviando,
          extra: k == null ? null : czUsd(k.monto),
          alTocar: error.isEmpty ? _corregir : null,
        ),
      ],
    );
  }

  // ── 6. Listo / cerrado ──

  Widget _pasoListo() {
    final k = _e.cobro!;
    final pg = k.pago;
    final efectivo = pg?.esEfectivo ?? _e.metodo == 'efectivo_bs';
    final bs = pg != null && pg.bs > 0 ? pg.bs : (k.inicialBs ?? 0);
    final tasa = pg != null && pg.tasa > 0 ? pg.tasa : (k.tasaBcv ?? 0);
    final metodoNombre = pg?.metodoNombre.isNotEmpty == true ? pg!.metodoNombre : (efectivo ? 'Efectivo en bolívares' : 'Transferencia o pago móvil');
    final banco = pg?.banco ?? '';
    final ref = pg?.ref ?? '';
    // El cobro sigue el proceso normal: cobranza lo verifica y lo procesa. Si el servidor dijera que ya se procesó, se dice.
    final procesado = _e.procesado || k.registroEstado == 'procesado';
    final corregido = _e.corregido;
    return _Lienzo(
      children: [
        const SizedBox(height: 10),
        const Center(child: _ListoOk()),
        const SizedBox(height: 14),
        _H2(
          corregido
              ? 'Cobro #${_e.registro} corregido'
              : 'Cobro #${_e.registro} ${procesado ? 'procesado' : 'registrado'}',
          centro: true,
        ),
        _Parrafo(
          corregido
              ? 'Las correcciones ya se enviaron a Cobranza para su revisión.'
              : (procesado
                  ? 'Las facturas ya quedaron pagadas.'
                  : (efectivo
                      ? 'Administración recibe el efectivo; después cobranza lo verifica y lo procesa.'
                      : 'Cobranza lo verifica y lo procesa.')),
          centro: true,
        ),
        const SizedBox(height: 18),
        Container(
          key: const ValueKey('cz_resumen'),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          decoration: BoxDecoration(color: czTarjeta, borderRadius: BorderRadius.circular(22), border: Border.all(color: czLinea)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    padding: const EdgeInsets.all(5),
                    decoration: const BoxDecoration(color: czAmarillo, shape: BoxShape.circle),
                    child: const LogoCashea(tamano: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Resumen del cobro', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: czTinta)),
                        Text('Cobro por Cashea #${k.id}${k.orden.isEmpty ? '' : ' · orden ${k.orden}'}',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: czGris)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _LineaPunteada(color: czLinea),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('Total cobrado', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: czTinta2)),
                  const SizedBox(width: 12),
                  Expanded(child: Align(alignment: Alignment.centerRight, child: MontoCz(k.monto, tamano: 30, color: czTinta))),
                ],
              ),
              const SizedBox(height: 4),
              _FilaRecibo('Cliente', k.clienteNombre, k.clienteRif),
              _FilaRecibo('Tipo de pago', k.esAbono ? 'Abono' : 'Pago completo', ''),
              _FilaRecibo(
                'Inicial del cliente · ${fmtPctCashea(k.inicialPct)} %',
                czUsd(k.inicial),
                bs > 0 ? '${czBs(bs)}${tasa > 0 ? ' a tasa BCV ${czTasa(tasa)}' : ''}' : '',
              ),
              _FilaRecibo('Cómo la pagó', metodoNombre, banco.isEmpty ? '' : '$banco${ref.isEmpty ? '' : ' · ref. $ref'}'),
              _FilaRecibo('Financia Cashea · ${fmtPctCashea(k.financiadoPct)} %', czUsd(k.financiado), k.orden.isEmpty ? '' : 'Orden ${k.orden}'),
              if (k.vendedor.isNotEmpty) _FilaRecibo('Vendedor', k.vendedor, ''),
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.only(top: 10, bottom: 4),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: czLinea))),
                child: Row(
                  children: [
                    Text(k.facturas.length == 1 ? 'Factura' : 'Facturas', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: czTinta)),
                    const SizedBox(width: 6),
                    Text('${k.facturas.length}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: czGris)),
                  ],
                ),
              ),
              for (final f in k.facturas)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(child: Text(f.numero, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: czTinta2))),
                      Text(czUsd(f.monto), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: czTinta, fontFeatures: _tabular)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (k.historial.isNotEmpty) ...[
          const SizedBox(height: 16),
          ListaHistorialCashea(cambios: k.historial),
        ],
      ],
    );
  }

  Widget _pasoFin() {
    final k = _e.cobro!;
    final anulado = k.estado == 'anulado';
    final registrado = k.estado == 'registrado';
    return _Lienzo(
      children: [
        const SizedBox(height: 14),
        Center(
          child: Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(color: czSuelo, shape: BoxShape.circle),
            child: Icon(registrado ? Icons.receipt_long_rounded : Icons.block_rounded, size: 34, color: czTinta2),
          ),
        ),
        const SizedBox(height: 12),
        _H2(registrado ? 'Ya está registrado' : (anulado ? 'Cobro anulado' : 'No se pudo en Cashea'), centro: true),
        _Parrafo(
          registrado
              ? 'El cobro #${k.registro ?? ''} ya está en CxC2.'
              : 'Cobro por Cashea #${k.id} cerrado${k.motivo.isEmpty ? '' : ': «${k.motivo}»'}. Las facturas siguen debiendo; cobranza ya está avisada.',
          centro: true,
        ),
      ],
    );
  }
}

// ── Piezas ──

/// La barra amarilla de arriba: volver, la C y el nombre del paso.
class _BarraCz extends StatelessWidget {
  const _BarraCz({required this.titulo, required this.sub, required this.alVolver});

  final String titulo;
  final String sub;
  final VoidCallback alVolver;

  @override
  Widget build(BuildContext context) {
    final noche = pal.nocturno;
    final tinta = noche ? pal.tinta : czTintaFija;
    return Container(
      color: noche ? Color.lerp(const Color(0xFF3D3700), pal.fondo, 0.25) : czAmarillo,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Row(
            children: [
              IconButton.filled(
                key: const ValueKey('cz_atras'),
                tooltip: 'Atrás',
                onPressed: alVolver,
                style: IconButton.styleFrom(
                  backgroundColor: noche ? const Color(0x1FFFFFFF) : const Color(0xC7FFFFFF),
                  foregroundColor: tinta,
                  minimumSize: const Size(42, 42),
                ),
                icon: const Icon(Icons.chevron_left_rounded, size: 26),
              ),
              const SizedBox(width: 10),
              LogoCashea(tamano: 30, color: noche ? czAmarillo : czTintaFija),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.45, height: 1.2, color: tinta)),
                    if (sub.isNotEmpty)
                      Text(sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: noche ? pal.tinta2 : const Color(0xFF3B3A35))),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lo que se desplaza: el cielo amarillo arriba, que se va con lo de arriba, y el contenido a lo sumo de 560 de ancho.
class _Lienzo extends StatefulWidget {
  const _Lienzo({required this.children, this.cielo = true});

  final List<Widget> children;
  final bool cielo;

  @override
  State<_Lienzo> createState() => _LienzoState();
}

class _LienzoState extends State<_Lienzo> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width;
    final h = math.max(16.0, (ancho - 560) / 2 + 16);
    return Stack(
      children: [
        if (widget.cielo)
          AnimatedBuilder(
            animation: _scroll,
            builder: (context, _) {
              final y = _scroll.hasClients ? math.min(320.0, math.max(0.0, _scroll.offset)) : 0.0;
              return Positioned(top: -y, left: 0, right: 0, height: 300, child: const CieloCz());
            },
          ),
        // Cada paso es corto (la lista más larga es la de clientes con facturas vencidas de una cartera): se construye
        // entero, sin la carga perezosa de un ListView.
        SingleChildScrollView(
          controller: _scroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(h, 6, h, 28),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: widget.children),
        ),
      ],
    );
  }
}

/// Se achica a 0,97 mientras se aprieta (sin animación si el teléfono las quita).
class _Presionable extends StatefulWidget {
  const _Presionable({required this.child, this.activo = true});

  final Widget child;
  final bool activo;

  @override
  State<_Presionable> createState() => _PresionableState();
}

class _PresionableState extends State<_Presionable> {
  bool _abajo = false;

  void _poner(bool v) {
    if (_abajo != v && mounted) setState(() => _abajo = v);
  }

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerDown: widget.activo ? (_) => _poner(true) : null,
      onPointerUp: (_) => _poner(false),
      onPointerCancel: (_) => _poner(false),
      child: AnimatedScale(
        scale: _abajo && !quieto ? 0.97 : 1,
        duration: Duration(milliseconds: _abajo ? 100 : 160),
        curve: _curva,
        child: widget.child,
      ),
    );
  }
}

enum _TipoBoton { am, negro, claro, rojo }

class _BotonCz extends StatelessWidget {
  const _BotonCz({
    super.key,
    required this.texto,
    required this.alTocar,
    this.tipo = _TipoBoton.am,
    this.icono,
    this.conC = false,
    this.extra,
    this.ancho = false,
    this.cargando = false,
  });

  final String texto;
  final VoidCallback? alTocar;
  final _TipoBoton tipo;
  final IconData? icono;

  /// La C de Cashea delante del texto.
  final bool conC;

  /// Un dato a la derecha, tras una raya («$1.250,00»).
  final String? extra;
  final bool ancho;
  final bool cargando;

  @override
  Widget build(BuildContext context) {
    final noche = pal.nocturno;
    final (fondo, letra) = switch (tipo) {
      _TipoBoton.am => (czAmarillo, czTintaFija),
      _TipoBoton.negro => (noche ? pal.tinta : czTintaFija, noche ? pal.fondo : Colors.white),
      _TipoBoton.claro => (czSuelo, czTinta),
      _TipoBoton.rojo => (const Color(0xFFB42318), Colors.white),
    };
    final apagado = alTocar == null || cargando;
    final rotulo = Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: letra));
    // Con un ancho acotado (a lo ancho, o dentro de un Expanded) el texto cede con «…»; suelto en una fila, va entero.
    Widget fila(bool acotado) => Row(
          mainAxisSize: ancho ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (cargando) ...[
              SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2.5, color: letra)),
              const SizedBox(width: 8),
            ] else if (conC) ...[
              LogoCashea(tamano: 22, color: letra),
              const SizedBox(width: 8),
            ] else if (icono != null) ...[
              Icon(icono, size: 20, color: letra),
              const SizedBox(width: 8),
            ],
            // Con dato, el que cede es el texto, no el dato.
            if (extra != null && acotado) Expanded(child: rotulo) else if (acotado) Flexible(child: rotulo) else rotulo,
            if (extra != null) ...[
              Container(width: 1, height: 22, margin: const EdgeInsets.symmetric(horizontal: 12), color: letra.withValues(alpha: 0.18)),
              Text(extra!, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: letra, fontFeatures: _tabular)),
            ],
          ],
        );
    return Semantics(
      button: true,
      enabled: !apagado,
      child: Opacity(
        opacity: alTocar == null && !cargando ? 0.42 : 1,
        child: _Presionable(
          activo: !apagado,
          child: Material(
            color: fondo,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(15), side: tipo == _TipoBoton.claro ? BorderSide(color: czLinea) : BorderSide.none),
            elevation: 0,
            child: InkWell(
              borderRadius: BorderRadius.circular(15),
              onTap: apagado ? null : alTocar,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 50),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: LayoutBuilder(builder: (context, k) => Center(widthFactor: 1, child: fila(k.maxWidth.isFinite))),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CampoCz extends StatelessWidget {
  const _CampoCz({
    super.key,
    required this.controlador,
    required this.pista,
    this.icono,
    this.alCambiar,
    this.accion,
    this.teclado,
    this.formatos,
    this.lineas = 1,
    this.grande = false,
    this.autofoco = false,
  });

  final TextEditingController controlador;
  final String pista;
  final IconData? icono;
  final ValueChanged<String>? alCambiar;
  final TextInputAction? accion;
  final TextInputType? teclado;
  final List<TextInputFormatter>? formatos;
  final int lineas;
  final bool grande;
  final bool autofoco;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder borde(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c, width: 1.5));
    return TextField(
      controller: controlador,
      onChanged: alCambiar,
      autofocus: autofoco,
      textInputAction: accion ?? (lineas > 1 ? TextInputAction.newline : TextInputAction.done),
      keyboardType: lineas > 1 ? TextInputType.multiline : teclado,
      inputFormatters: formatos,
      minLines: lineas,
      maxLines: lineas > 1 ? lineas + 2 : 1,
      textCapitalization: lineas > 1 ? TextCapitalization.sentences : TextCapitalization.none,
      cursorColor: czTinta,
      style: TextStyle(
        fontSize: grande ? 22 : 16,
        fontWeight: grande ? FontWeight.w800 : FontWeight.w600,
        letterSpacing: grande ? 0.4 : null,
        color: czTinta,
        fontFeatures: grande ? _tabular : null,
      ),
      decoration: InputDecoration(
        hintText: pista,
        hintStyle: TextStyle(fontSize: grande ? 20 : 16, fontWeight: FontWeight.w500, color: const Color(0xFF8A897F)),
        prefixIcon: icono == null ? null : Icon(icono, color: czGris),
        filled: true,
        fillColor: czTarjeta,
        isDense: !grande,
        contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: grande ? 16 : 14),
        enabledBorder: borde(czLinea),
        focusedBorder: borde(czTinta),
        border: borde(czLinea),
      ),
    );
  }
}

/// El campo del abono, sobre la tarjeta negra.
class _CampoAbono extends StatelessWidget {
  const _CampoAbono({required this.controlador, required this.alCambiar, required this.alSalir});

  final TextEditingController controlador;
  final ValueChanged<String> alCambiar;
  final VoidCallback alSalir;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder borde(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: c, width: 1.5));
    return Focus(
      onFocusChange: (dentro) {
        if (!dentro) alSalir();
      },
      child: TextField(
        key: const ValueKey('cz_abono'),
        controller: controlador,
        onChanged: alCambiar,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')), LengthLimitingTextInputFormatter(16)],
        cursorColor: czAmarillo,
        style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: Colors.white, fontFeatures: _tabular),
        decoration: InputDecoration(
          hintText: '0,00',
          hintStyle: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: Color(0xFF5F5E57)),
          prefixIcon: const Padding(
            padding: EdgeInsets.only(left: 16, right: 6),
            child: Text('\$', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: _sobreNegroGris)),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
          filled: true,
          fillColor: const Color(0xFF1D1D1B),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          enabledBorder: borde(const Color(0xFF3A3A36)),
          focusedBorder: borde(czAmarillo),
          border: borde(const Color(0xFF3A3A36)),
        ),
      ),
    );
  }
}

class _TarjetaNegra extends StatelessWidget {
  const _TarjetaNegra({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: czNegro,
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [BoxShadow(color: Color(0xA6282200), blurRadius: 34, offset: Offset(0, 22), spreadRadius: -22)],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }
}

class _TarjetaBlanca extends StatelessWidget {
  const _TarjetaBlanca({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      decoration: BoxDecoration(
        color: czTarjeta,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: czLinea),
        boxShadow: const [BoxShadow(color: Color(0x0A11110A), blurRadius: 2, offset: Offset(0, 1))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

/// «Pago completo / Abono» sobre la tarjeta negra: la elegida en amarillo.
class _Segmento extends StatelessWidget {
  const _Segmento({required this.actual, required this.opciones, required this.alElegir});

  final String actual;
  final List<(String, String)> opciones;
  final ValueChanged<String> alElegir;

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.disableAnimationsOf(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: const Color(0xFF262624), borderRadius: BorderRadius.circular(999)),
      child: Row(
        children: [
          for (final o in opciones) ...[
            if (o != opciones.first) const SizedBox(width: 2),
            Expanded(
              child: Semantics(
                button: true,
                selected: o.$1 == actual,
                child: GestureDetector(
                  key: ValueKey('cz_modo_${o.$1}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => alElegir(o.$1),
                  child: AnimatedContainer(
                    duration: quieto ? Duration.zero : const Duration(milliseconds: 160),
                    curve: Curves.ease,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: o.$1 == actual ? czAmarillo : Colors.transparent, borderRadius: BorderRadius.circular(999)),
                    child: Text(o.$2, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: o.$1 == actual ? czTintaFija : _sobreNegroSuave)),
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

/// La barra del 40/60. Se dibuja de izquierda a derecha al abrir el cliente (`czcRevelar` de la web, 700 ms) y no
/// vuelve a moverse mientras se elige o se teclea: la animación solo corre al montarse.
class _BarraReparto extends StatelessWidget {
  const _BarraReparto({required this.paga, required this.financia});

  final double paga;
  final double financia;

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.disableAnimationsOf(context);
    final flexPaga = (paga * 10).round().clamp(1, 999);
    final flexFin = (financia * 10).round().clamp(1, 999);
    final barra = ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Container(
        height: 10,
        color: const Color(0xFF2C2C29),
        child: Row(
          children: [
            Expanded(flex: flexPaga, child: Container(decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(3)))),
            const SizedBox(width: 3),
            Expanded(flex: flexFin, child: Container(decoration: BoxDecoration(color: czAmarillo, borderRadius: BorderRadius.circular(3)))),
          ],
        ),
      ),
    );
    if (quieto) return barra;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 700),
      curve: _curva,
      builder: (context, t, hijo) => ClipRect(clipper: _Revelar(t), child: hijo),
      child: barra,
    );
  }
}

class _Revelar extends CustomClipper<Rect> {
  const _Revelar(this.t);

  final double t;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * t, size.height);

  @override
  bool shouldReclip(_Revelar old) => old.t != t;
}

/// Una fila de la leyenda de la tarjeta negra: el cuadrito, qué es, cuánto y, debajo, el detalle.
class _Leyenda extends StatelessWidget {
  const _Leyenda({required this.color, required this.titulo, required this.valor, this.detalle, this.claveTexto});

  final Color color;
  final String titulo;
  final String valor;
  final String? detalle;
  final String? claveTexto;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
            width: 10, height: 10, margin: const EdgeInsets.only(top: 5), decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(child: Text(titulo, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _sobreNegro))),
                  Text(valor,
                      key: claveTexto == null ? null : ValueKey<String>(claveTexto!),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white, fontFeatures: _tabular)),
                ],
              ),
              if (detalle != null && detalle!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(detalle!, style: const TextStyle(fontSize: 12.5, color: _sobreNegroGris, height: 1.35, fontFeatures: _tabular)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// La leyenda en claro (el paso del QR): la inicial y lo que financia Cashea.
class _LeyendaClara extends StatelessWidget {
  const _LeyendaClara({required this.k, required this.paga, required this.financia});

  final CobroCashea k;
  final double paga;
  final double financia;

  @override
  Widget build(BuildContext context) {
    Widget fila(Color color, String titulo, String valor, String detalle, {bool borde = false}) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 10,
              height: 10,
              margin: const EdgeInsets.only(top: 5),
              decoration:
                  BoxDecoration(color: color, borderRadius: BorderRadius.circular(3), border: borde ? Border.all(color: const Color(0x40786400)) : null),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: czTinta))),
                      Text(valor, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: czTinta, fontFeatures: _tabular)),
                    ],
                  ),
                  if (detalle.isNotEmpty) Text(detalle, style: TextStyle(fontSize: 12.5, color: czGris, fontFeatures: _tabular)),
                ],
              ),
            ),
          ],
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: czSuelo, borderRadius: BorderRadius.circular(18), border: Border.all(color: czLinea)),
      child: Column(
        children: [
          fila(czTinta, 'Inicial del cliente · ${fmtPctCashea(paga)} %', czUsd(k.inicial),
              k.inicialBs != null && k.inicialBs! > 0 ? '${czBs(k.inicialBs)} a tasa BCV ${czTasa(k.tasaBcv ?? 0)}' : ''),
          const SizedBox(height: 11),
          fila(czAmarillo, 'Cashea financia · ${fmtPctCashea(financia)} %', czUsd(k.financiado), '', borde: true),
        ],
      ),
    );
  }
}

class _PasoNumerado extends StatelessWidget {
  const _PasoNumerado(this.n, this.partes);

  final int n;
  final List<TextSpan> partes;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: czAmarillo, shape: BoxShape.circle),
            child: Text('$n', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: czTintaFija)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text.rich(TextSpan(children: partes), style: TextStyle(fontSize: 14, color: czTinta2, height: 1.45)),
            ),
          ),
        ],
      ),
    );
  }
}

/// El QR de Cashea; si no baja, el hueco con un aviso (nunca la imagen rota).
class _ImagenQr extends StatelessWidget {
  const _ImagenQr(this.url);

  final String url;

  @override
  Widget build(BuildContext context) {
    final sinQr = Container(
      decoration: BoxDecoration(color: const Color(0xFFF6F5F0), borderRadius: BorderRadius.circular(6)),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(16),
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.qr_code_2_rounded, size: 56, color: Color(0xFF66655E)),
          SizedBox(height: 8),
          Text('No se pudo cargar el QR. Revisa la señal.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: Color(0xFF66655E))),
        ],
      ),
    );
    if (url.isEmpty) return sinQr;
    return Semantics(
      image: true,
      label: 'Código QR de Cashea para pagar',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Image.network(
          url,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.none,
          errorBuilder: (_, __, ___) => sinQr,
          loadingBuilder: (context, hijo, carga) => carga == null ? hijo : const Center(child: CircularProgressIndicator(strokeWidth: 2.5, color: czTintaFija)),
        ),
      ),
    );
  }
}

class _FilaCliente extends StatelessWidget {
  const _FilaCliente({
    super.key,
    required this.avatar,
    required this.titulo,
    required this.sub,
    required this.monto,
    required this.alTocar,
    this.curso = false,
    this.enCurso = false,
    this.cargando = false,
  });

  final Widget avatar;
  final String titulo;
  final String sub;
  final double monto;
  final VoidCallback alTocar;

  /// Un proceso abierto (la tarjeta amarillenta de «En curso»).
  final bool curso;

  /// El cliente ya tiene un proceso abierto.
  final bool enCurso;
  final bool cargando;

  @override
  Widget build(BuildContext context) {
    final noche = pal.nocturno;
    return Opacity(
      opacity: cargando ? 0.6 : 1,
      child: _Presionable(
        child: Material(
          color: czTarjeta,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: curso && !noche ? const Color(0xFFF1DD5C) : czLinea)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: cargando ? null : alTocar,
            child: Container(
              decoration: curso && !noche
                  ? const BoxDecoration(
                      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFFDF0), Colors.white]))
                  : null,
              constraints: const BoxConstraints(minHeight: 64),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: curso ? czAmarillo : czSuelo, shape: BoxShape.circle),
                    child: cargando ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: czTintaFija)) : avatar,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(titulo,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, height: 1.3, color: czTinta)),
                        const SizedBox(height: 3),
                        Text(sub, style: TextStyle(fontSize: 12.5, color: czGris, height: 1.35)),
                        if (enCurso)
                          Container(
                            margin: const EdgeInsets.only(top: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(color: czAmVelo, borderRadius: BorderRadius.circular(999)),
                            child: Text('Cobro por Cashea en curso', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: czAmTexto)),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(czUsd(monto), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: czTinta, fontFeatures: _tabular)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FilaEsqueleto extends StatelessWidget {
  const _FilaEsqueleto();

  @override
  Widget build(BuildContext context) {
    Widget hueso(double w, double h) => Container(width: w, height: h, decoration: BoxDecoration(color: czLinea, borderRadius: BorderRadius.circular(8)));
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(color: czTarjeta, borderRadius: BorderRadius.circular(20), border: Border.all(color: czLinea)),
      child: Row(
        children: [
          Container(width: 40, height: 40, decoration: BoxDecoration(color: czLinea, shape: BoxShape.circle)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [hueso(160, 14), const SizedBox(height: 7), hueso(100, 11)],
            ),
          ),
          hueso(70, 16),
        ],
      ),
    );
  }
}

/// Una factura para elegir: un toque la elige SOLA (o, en «varias», la suma o la quita); mantenerla presionada entra a
/// «varias». Debajo, «Ver qué compró» y, en un abono con varias elegidas, [campo]: cuánto abona a esta.
class _FilaFactura extends StatelessWidget {
  const _FilaFactura({required this.f, required this.marcada, required this.alTocar, required this.alPresionar, required this.alVer, this.campo});

  final FacturaCashea f;
  final bool marcada;
  final Widget? campo;
  final VoidCallback alTocar;
  final VoidCallback alPresionar;
  final VoidCallback alVer;

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.disableAnimationsOf(context);
    final dur = quieto ? Duration.zero : const Duration(milliseconds: 150);
    final noche = pal.nocturno;
    return AnimatedContainer(
      key: ValueKey('cz_factura_${f.numero}'),
      duration: dur,
      color: marcada ? (noche ? const Color(0x14FFE600) : const Color(0xFFFFFDF0)) : czTarjeta,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            checked: marcada,
            button: true,
            label: 'Factura ${f.numero}',
            child: InkWell(
              key: ValueKey('cz_elegir_${f.numero}'),
              onTap: alTocar,
              onLongPress: alPresionar,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 60),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Row(
                    children: [
                      AnimatedContainer(
                        duration: dur,
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: marcada ? czAmarillo : czTarjeta,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: marcada ? const Color(0x40786400) : const Color(0xFFD6D4C8), width: marcada ? 1 : 2),
                        ),
                        child: AnimatedOpacity(
                          duration: quieto ? Duration.zero : const Duration(milliseconds: 120),
                          opacity: marcada ? 1 : 0,
                          child: const Icon(Icons.check_rounded, size: 17, color: czTintaFija),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AnimatedOpacity(
                          duration: dur,
                          opacity: marcada ? 1 : 0.5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(f.numero,
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: czTinta)),
                              Text('Venció el ${fechaCz(f.vence)} · hace ${_dias(f.dias)}', style: TextStyle(fontSize: 12, color: czGris)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      AnimatedOpacity(
                        duration: dur,
                        opacity: marcada ? 1 : 0.5,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(czUsd(f.disponible), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: czTinta, fontFeatures: _tabular)),
                            if (f.reportado > 0.005) Text('${czUsd(f.reportado)} en revisión', style: TextStyle(fontSize: 11.5, color: czGris)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(50, 0, 14, 8),
            child: Material(
              color: czSuelo,
              borderRadius: BorderRadius.circular(999),
              child: InkWell(
                key: ValueKey('cz_ver_${f.numero}'),
                borderRadius: BorderRadius.circular(999),
                onTap: alVer,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.shopping_bag_outlined, size: 16, color: czTinta2),
                      const SizedBox(width: 6),
                      Text('Ver qué compró', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: czTinta2)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (campo != null) campo!,
        ],
      ),
    );
  }
}

/// Cuánto abona a una factura, en un abono con varias elegidas: «Abona a esta», el campo con «$» y «Todo», que lo llena
/// con lo que le queda. Pasarse pone el borde rojo; el mensaje va en el pie, junto a «Iniciar».
class _CampoFactura extends StatelessWidget {
  const _CampoFactura({
    super.key,
    required this.f,
    required this.controlador,
    required this.mal,
    required this.alCambiar,
    required this.alSalir,
    required this.alTodo,
  });

  final FacturaCashea f;
  final TextEditingController controlador;
  final bool mal;
  final ValueChanged<String> alCambiar;
  final VoidCallback alSalir;
  final VoidCallback alTodo;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder borde(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c, width: 1.5));
    const rojo = Color(0xFFD64528);
    return Padding(
      padding: const EdgeInsets.fromLTRB(50, 0, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Abona a esta', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: czTinta2)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Focus(
                  onFocusChange: (dentro) {
                    if (!dentro) alSalir();
                  },
                  child: TextField(
                    key: ValueKey('cz_monto_${f.numero}'),
                    controller: controlador,
                    onChanged: alCambiar,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')), LengthLimitingTextInputFormatter(16)],
                    cursorColor: czTinta,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: czTinta, fontFeatures: _tabular),
                    decoration: InputDecoration(
                      hintText: '0,00',
                      hintStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF8A897F)),
                      prefixIcon: Padding(
                        padding: const EdgeInsets.only(left: 12, right: 4),
                        child: Text('\$', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: czGris)),
                      ),
                      prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
                      filled: true,
                      fillColor: czTarjeta,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                      enabledBorder: borde(mal ? rojo : czLinea),
                      focusedBorder: borde(mal ? rojo : czTinta),
                      border: borde(czLinea),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Semantics(
                button: true,
                label: 'Abonar todo lo que queda de la factura ${f.numero}: ${czUsd(f.disponible)}',
                excludeSemantics: true,
                child: _Presionable(
                  child: Material(
                    key: ValueKey('cz_todo_${f.numero}'),
                    color: czAmarillo,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: alTodo,
                      child: const SizedBox(
                        height: 44,
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 14),
                          child: Center(widthFactor: 1, child: Text('Todo', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: czTintaFija))),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Opcion extends StatelessWidget {
  const _Opcion({super.key, required this.icono, required this.titulo, required this.sub, required this.activa, required this.alTocar});

  final IconData icono;
  final String titulo;
  final String sub;
  final bool activa;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: activa,
      inMutuallyExclusiveGroup: true,
      child: _Presionable(
        child: Material(
          color: activa ? czAmVelo : czTarjeta,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: activa ? czTinta : czLinea, width: 1.5)),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: alTocar,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Icon(icono, size: 24, color: czTinta),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: czTinta)),
                          if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: czGris, fontFeatures: _tabular)),
                        ],
                      ),
                    ),
                    if (activa) Icon(Icons.check_circle_rounded, size: 22, color: czTinta),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({super.key, required this.texto, required this.activo, required this.alTocar});

  final String texto;
  final bool activo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: activo,
      child: Material(
        color: activo ? czAmarillo : czTarjeta,
        shape: StadiumBorder(side: BorderSide(color: activo ? czTintaFija : czLinea, width: 1.5)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: alTocar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
              child: Text(texto, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: activo ? czTintaFija : czTinta)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Las fotos del comprobante, de tres en tres, con «Agregar» al final.
class _Fotos extends StatelessWidget {
  const _Fotos({required this.fotos, required this.max, required this.alAgregar, required this.alQuitar, required this.alVer});

  final List<File> fotos;
  final int max;
  final VoidCallback alAgregar;
  final ValueChanged<int> alQuitar;
  final ValueChanged<File> alVer;

  @override
  Widget build(BuildContext context) {
    final celdas = <Widget>[
      for (var i = 0; i < fotos.length; i++)
        Stack(
          fit: StackFit.expand,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: fotos[i].path.toLowerCase().endsWith('.pdf')
                  ? Container(
                      color: czSuelo,
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.picture_as_pdf_rounded, size: 30, color: czTinta2),
                          const SizedBox(height: 6),
                          Text(fotos[i].uri.pathSegments.last, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: czTinta2)),
                        ],
                      ),
                    )
                  : GestureDetector(
                      onTap: () => alVer(fotos[i]), child: Image.file(fotos[i], fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: czSuelo))),
            ),
            Positioned(
              top: 0,
              right: 0,
              child: IconButton(
                key: ValueKey('cz_quitar_foto_$i'),
                tooltip: 'Quitar la foto ${i + 1}',
                onPressed: () => alQuitar(i),
                icon: Container(
                  padding: const EdgeInsets.all(5),
                  decoration: const BoxDecoration(color: Color(0xB8111110), shape: BoxShape.circle),
                  child: const Icon(Icons.close_rounded, size: 17, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      if (fotos.length < max)
        Material(
          key: const ValueKey('cz_agregar_foto'),
          color: czTarjeta,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFFCFCDC1), width: 1.5)),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: alAgregar,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.photo_camera_rounded, size: 26, color: czTinta2),
                const SizedBox(height: 6),
                Text(fotos.isEmpty ? 'Agregar' : 'Otra', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: czTinta2)),
              ],
            ),
          ),
        ),
    ];
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      padding: EdgeInsets.zero,
      children: celdas,
    );
  }
}

/// El círculo negro con la marca amarilla del final: la marca se dibuja una vez (420 ms), como `czcTrazo`.
class _ListoOk extends StatelessWidget {
  const _ListoOk();

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.disableAnimationsOf(context);
    return Container(
      width: 88,
      height: 88,
      decoration: const BoxDecoration(
        color: czNegro,
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: Color(0xB3282200), blurRadius: 30, offset: Offset(0, 18), spreadRadius: -18)],
      ),
      child: quieto
          ? const CustomPaint(painter: _Marca(1))
          : TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 540),
              curve: const Interval(0.22, 1, curve: _curva),
              builder: (context, t, _) => CustomPaint(painter: _Marca(t)),
            ),
    );
  }
}

class _Marca extends CustomPainter {
  const _Marca(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 88;
    // La marca de la web (`M14 27.5 22.5 36 39 17` en un cuadro de 52), centrada en el círculo de 88.
    final o = Offset(18 * k, 18 * k);
    final c = 52 * k / 52;
    final camino = Path()
      ..moveTo(o.dx + 14 * c, o.dy + 27.5 * c)
      ..lineTo(o.dx + 22.5 * c, o.dy + 36 * c)
      ..lineTo(o.dx + 39 * c, o.dy + 17 * c);
    final metrica = camino.computeMetrics().first;
    canvas.drawPath(
      metrica.extractPath(0, metrica.length * t),
      Paint()
        ..color = czAmarillo
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5 * c
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_Marca old) => old.t != t;
}

class _LineaPunteada extends StatelessWidget {
  const _LineaPunteada({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, caja) {
        final n = (caja.maxWidth / 7).floor();
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [for (var i = 0; i < n; i++) Container(width: 4, height: 1, color: const Color(0xFFD6D4C8))],
        );
      },
    );
  }
}

class _FilaRecibo extends StatelessWidget {
  const _FilaRecibo(this.titulo, this.valor, this.detalle);

  final String titulo;
  final String valor;
  final String detalle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: czLinea))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Lo de la derecha, pegado a la derecha (a lo sumo el 60 % de la fila): un valor corto no queda a media fila.
          Expanded(flex: 2, child: Text(titulo, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: czGris))),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(valor, textAlign: TextAlign.right, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: czTinta, fontFeatures: _tabular)),
                if (detalle.isNotEmpty)
                  Text(detalle, textAlign: TextAlign.right, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: czGris, fontFeatures: _tabular)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto, {this.lado, this.arriba = 4});

  final String texto;
  final String? lado;
  final double arriba;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(2, arriba, 2, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Flexible(child: Text(texto, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: -0.15, color: czTinta))),
          if (lado != null) ...[
            const SizedBox(width: 8),
            Text(lado!, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: czGris)),
          ],
        ],
      ),
    );
  }
}

class _H2 extends StatelessWidget {
  const _H2(this.texto, {this.centro = false});

  final String texto;
  final bool centro;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(texto,
            textAlign: centro ? TextAlign.center : TextAlign.start,
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.5, height: 1.2, color: czTinta)),
      );
}

class _Parrafo extends StatelessWidget {
  const _Parrafo(this.texto, {this.centro = false});

  final String texto;
  final bool centro;

  @override
  Widget build(BuildContext context) =>
      Text(texto, textAlign: centro ? TextAlign.center : TextAlign.start, style: TextStyle(fontSize: 15, color: czTinta2, height: 1.45));
}

class _Rotulo extends StatelessWidget {
  const _Rotulo(this.texto, {this.opcional = false});

  final String texto;
  final bool opcional;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 0, 2, 6),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: texto),
            if (opcional) TextSpan(text: ' (opcional)', style: TextStyle(fontWeight: FontWeight.w600, color: czGris)),
          ]),
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: czTinta),
        ),
      );
}

class _Nota extends StatelessWidget {
  const _Nota(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 14, 2, 0),
        child: Text(texto, style: TextStyle(fontSize: 12.5, color: czGris, height: 1.45)),
      );
}

/// Lo que falta, encima del botón del pie.
class _Falta extends StatelessWidget {
  const _Falta(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(texto,
            key: const ValueKey('cz_falta'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: czGris)),
      );
}

class _Vacio extends StatelessWidget {
  const _Vacio({required this.titulo, required this.texto});

  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        decoration: BoxDecoration(color: czSuelo, borderRadius: BorderRadius.circular(18)),
        child: Column(
          children: [
            Text(titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: czTinta)),
            const SizedBox(height: 3),
            Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: czTinta2, height: 1.4)),
          ],
        ),
      );
}

class _CajaError extends StatelessWidget {
  const _CajaError({required this.texto, this.alReintentar});

  final String texto;
  final VoidCallback? alReintentar;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        decoration: BoxDecoration(color: czRojoVelo, borderRadius: BorderRadius.circular(16)),
        child: Row(
          children: [
            Icon(Icons.warning_amber_rounded, size: 20, color: czRojo),
            const SizedBox(width: 10),
            Expanded(child: Text(texto, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.4, color: czRojo))),
            if (alReintentar != null)
              TextButton(
                onPressed: alReintentar,
                style: TextButton.styleFrom(foregroundColor: czRojo),
                child: const Text('Reintentar', style: TextStyle(fontWeight: FontWeight.w800, decoration: TextDecoration.underline)),
              ),
          ],
        ),
      );
}

// ── El botón de entrada, en «Registrar un cobro» ──

/// El botón amarillo del primer paso de «Registrar un cobro» (`.cob-cashea` de la web): la C en un círculo negro,
/// «Cobro por Cashea» y, debajo, para qué es. Solo sale si el servidor respondió `cobro-cashea/datos?accion=inicio`.
class BotonCobroCashea extends StatelessWidget {
  const BotonCobroCashea({super.key, required this.dias, required this.alTocar});

  final int dias;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return _Presionable(
      child: Material(
        key: const ValueKey('cobro_cashea'),
        color: czAmarillo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFFF0D400))),
        elevation: 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: alTocar,
          child: Container(
            constraints: const BoxConstraints(minHeight: 62),
            padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              boxShadow: const [BoxShadow(color: Color(0x33A08000), blurRadius: 14, offset: Offset(0, 6))],
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: czTintaFija, shape: BoxShape.circle),
                  child: const LogoCashea(tamano: 26, color: czAmarillo),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Cobro por Cashea', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: -0.15, color: czTintaFija)),
                      Text('Facturas en Bs vencidas hace más de $dias días',
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF3B3A35))),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: czTintaFija),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
