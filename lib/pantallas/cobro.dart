import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/pdf_comprobante_offline.dart';
import '../estado/chats_estado.dart';
import '../estado/cobro_cashea_estado.dart';
import '../estado/cobro_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart';
import 'cobro_cashea.dart';
import 'cobro_mis.dart';
import 'visor_imagenes.dart';
import '../ui/apariencia.dart';

// Los colores de la herramienta en la web (`.cob` de `chat-cobro.js`): el azul de la marca, la tinta, el gris suave
// de las líneas, el fondo gris azulado y los tres tonos de aviso.
const cobAzul = Color(0xFF00286A);
const cobAzulT = Color(0xFFE9EFF9);
const cobTinta = Color(0xFF0F172A);
const cobTexto = Color(0xFF334155);
const cobSuave = Color(0xFF556274);
const cobLinea = Color(0xFFE2E7EF);
const cobLineaF = Color(0xFFCFD7E3);
const cobFondo = Color(0xFFF4F6FA);
const cobVerde = Color(0xFF13753C);
const cobVerdeT = Color(0xFFE7F6ED);
const cobAmbar = Color(0xFF93540A);
const cobAmbarT = Color(0xFFFFF4E2);
const cobRojo = Color(0xFFB42318);
const cobRojoT = Color(0xFFFDEEED);

// La negociación de la venta (27 oct 2026) es una CATEGORÍA, no un estado: violeta la divisa y petróleo el BCV, dos
// tonos que nadie más usa aquí (el verde es «marcada», el azul marino «acción»), los mismos en la etiqueta de la
// factura y en el aviso del método, como `.cob-chip-divisa` / `.cob-chip-bcv` de la web.
const cobDivisa = Color(0xFF5B21B6);
const cobDivisaT = Color(0xFFF1EBFE);
const cobBcv = Color(0xFF0B5D6E);
const cobBcvT = Color(0xFFE3F2F5);

/// «$1.234,56».
String cobUsd(num n) => '\$${formatoMonto(n)}';

/// «dd/mm» de una fecha `YYYY-MM-DD…`.
String cobDiaMes(String iso) {
  final p = iso.length >= 10 ? iso.substring(0, 10).split('-') : const <String>[];
  return p.length == 3 ? '${p[2]}/${p[1]}' : iso;
}

/// Abre «Registrar un cobro» desde un chat ([conv]: el grupo donde queda la ficha; 0, en «Tú»). Con [editarId],
/// abre el cobro devuelto por CxC para corregirlo sobre el mismo registro y devuelve su snapshot actualizado al cerrar.
Future<Map<String, dynamic>?> abrirCobro(
  BuildContext context, {
  required Api api,
  required AlmacenLocal local,
  required int miId,
  int conv = 0,
  ChatsEstado? chats,
  int? editarId,
  ClienteCobro? clienteInicial,
}) {
  return Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute<Map<String, dynamic>>(
    builder: (_) => CobroPantalla(
      api: api,
      local: local,
      miId: miId,
      conv: conv,
      chats: chats,
      editarId: editarId,
      clienteInicial: clienteInicial,
    ),
  ));
}

/// «Registrar un cobro» (`chat-cobro.js`): el cliente, qué facturas paga, cómo y cuánto pagó, la foto del comprobante,
/// la cuenta y la referencia (o los billetes), cómo se reparte entre las facturas, y revisar y enviar a cobranza. Desde
/// el 27 oct 2026 las facturas van antes que el método, porque el método lo manda su negociación (divisa o BCV); desde
/// el 11 nov 2026 se empieza por el cliente y la foto va después del método (Marcos: «la foto y la referencia se piden
/// DESPUÉS de la factura y el método»), y quien tiene remanente puede pagar con él, sin foto ni referencia. El servidor
/// valida todo otra vez al guardar.
class CobroPantalla extends StatefulWidget {
  const CobroPantalla({
    super.key,
    required this.api,
    required this.local,
    required this.miId,
    this.conv = 0,
    this.chats,
    this.editarId,
    this.clienteInicial,
  });

  final Api api;
  final AlmacenLocal local;
  final int miId;
  final int conv;
  final ChatsEstado? chats;
  final int? editarId;
  final ClienteCobro? clienteInicial;

  @override
  State<CobroPantalla> createState() => _CobroPantallaState();
}

class _CobroPantallaState extends State<CobroPantalla> {
  late final CobroEstado _e = CobroEstado(api: widget.api, local: widget.local, miId: widget.miId, conv: widget.conv);
  int _paso = 1;
  final _pila = <int>[];
  final _buscar = TextEditingController();
  final _monto = TextEditingController();
  final _otraTasa = TextEditingController();
  final _ref = TextEditingController();
  final _iva = TextEditingController();
  final _nota = TextEditingController();
  final _montoFactura = TextEditingController();
  final _ctrlDesglose = <String, TextEditingController>{};
  final _focoDesglose = <String, FocusNode>{};
  final _picker = ImagePicker();
  Timer? _esperaBuscar;
  String? _editando;
  bool _editandoIva = false;
  bool _abriendo = true;

  /// Mientras sale «Tienes un cobro a medias», detrás no gira nada.
  bool _preguntando = false;

  /// Lo que respondió `cobro-cashea/datos?accion=inicio` (17 nov 2026): con él sale el botón amarillo «Cobro por
  /// Cashea». Un servidor de antes da 404 y quien no puede cobrar en CxC2, 403: en los dos se queda en null y no sale.
  InicioCashea? _cashea;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _abrir();
    if (widget.editarId == null) _consultarCashea();
  }

  Future<void> _consultarCashea() async {
    final i = await CobroCasheaEstado.consultar(widget.api);
    if (mounted && i != null) setState(() => _cashea = i);
  }

  Future<void> _abrirCashea() async {
    await abrirCobroCashea(
      context,
      api: widget.api,
      conv: widget.conv,
      inicio: _cashea,
      alVerCobro: (id) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DetalleCobroPantalla(estado: _e, id: id, chats: widget.chats))),
    );
    // Lo de arriba (sus procesos abiertos, la tasa) pudo cambiar: la próxima vez se pide otra vez.
    if (mounted) _consultarCashea();
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    _e.dispose();
    _esperaBuscar?.cancel();
    for (final c in [_buscar, _monto, _otraTasa, _ref, _iva, _nota, _montoFactura, ..._ctrlDesglose.values]) {
      c.dispose();
    }
    for (final f in _focoDesglose.values) {
      f.dispose();
    }
    super.dispose();
  }

  /// Sincroniza los controladores por línea del desglose sin robar foco ni cursor del campo activo,
  /// dejando `text = ''` cuando el monto de la línea es `0` (nunca `'0,00'`).
  void _sincronizarCamposDesglose({String? exceptoClave, bool forzarTodos = false}) {
    if (!_e.esDesglose) return;
    final lns = _e.lineasDelDesglose();
    for (final l in lns) {
      final ctrl = _ctrlDesglose.putIfAbsent(
        l.clave,
        () => TextEditingController(text: leerMonto(l.bsTxt) > 0.004 ? l.bsTxt : ''),
      );
      final foco = _focoDesglose.putIfAbsent(l.clave, FocusNode.new);
      if (!forzarTodos && (l.clave == exceptoClave || foco.hasFocus)) continue;
      final esperado = leerMonto(l.bsTxt) > 0.004 ? l.bsTxt : '';
      if (ctrl.text != esperado) {
        ctrl.value = TextEditingValue(
          text: esperado,
          selection: TextSelection.collapsed(offset: esperado.length),
        );
      }
    }
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  Future<void> _abrir() async {
    if (widget.editarId != null) {
      final ok = await _e.cargarParaEditar(widget.editarId!);
      if (!mounted) return;
      if (ok && _e.casheaCobroId != null && _e.casheaDetalle != null) {
        final ficha = await abrirCobroCashea(
          context,
          api: widget.api,
          conv: widget.conv,
          corregirCobro: CobroCashea.deServidor(_e.casheaDetalle!),
        );
        if (mounted) Navigator.of(context).pop(ficha);
        return;
      }
      _monto.text = _e.monto;
      _ref.text = _e.ref;
      _iva.text = _e.iva;
      _nota.text = _e.nota;
      if (_e.tasaTipo == 'otra' && _e.tasa > 0) {
        _otraTasa.text = _e.tasa.toStringAsFixed(4).replaceFirst('.', ',');
      }
      _sincronizarCamposDesglose(forzarTodos: true);
      setState(() => _abriendo = false);
      if (ok) _ir(2);
      return;
    }
    final hayBorrador = await _e.iniciar();
    if (!mounted) return;
    var conCliente = false;
    if (widget.clienteInicial != null && !hayBorrador) {
      final errCli = await _e.elegirCliente(widget.clienteInicial!);
      if (!mounted) return;
      conCliente = errCli == null;
    } else if (hayBorrador) {
      setState(() => _preguntando = true);
      final seguir = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (d) => AlertDialog(
          title: const Text('Tienes un cobro a medias'),
          content: const Text('Lo dejaste sin enviar. ¿Lo sigues o empiezas otro?'),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Empezar otro')),
            FilledButton(onPressed: () => Navigator.of(d).pop(true), style: FilledButton.styleFrom(backgroundColor: cobAzul), child: const Text('Seguir')),
          ],
        ),
      );
      // El «atrás» del teléfono cierra el diálogo sin respuesta: cuenta como seguir. Solo «Empezar otro» lo borra.
      if (seguir != false) {
        conCliente = await _e.seguirBorrador();
      } else {
        await _e.descartarBorrador();
      }
    }
    _monto.text = _e.monto;
    _ref.text = _e.ref;
    _iva.text = _e.iva;
    _nota.text = _e.nota;
    _sincronizarCamposDesglose(forzarTodos: true);
    if (mounted) {
      setState(() {
        _abriendo = false;
        _preguntando = false;
      });
      // Un borrador con su cliente sigue en las facturas (el cliente queda atrás, en el «atrás»), como la web.
      if (conCliente) _ir(2);
    }
  }

  void _ir(int paso) {
    FocusScope.of(context).unfocus();
    setState(() {
      _pila.add(_paso);
      _paso = paso;
    });
    if (paso == 3) {
      _e.ajustarALaNegociacion();
      _sincronizarCamposDesglose(forzarTodos: true);
    }
    if (paso == 5) _e.bancoPorDefecto();
    if (paso == 7) _e.revisar();
  }

  void _siguiente() {
    final pasos = _e.pasos;
    final i = pasos.indexOf(_paso);
    if (i >= 0 && i < pasos.length - 1) _ir(pasos[i + 1]);
  }

  /// «Corregir» o «Elegir»: vuelve a ese paso, quitando de la pila lo que viene después. Un paso que este cobro no tiene
  /// (la foto, con remanente) cae en el anterior que sí.
  Future<void> _saltarA(int paso) async {
    final pasos = _e.pasos;
    final destino = pasos.contains(paso) ? paso : pasos.lastWhere((p) => p < paso, orElse: () => 1);
    // Con remanente, lo que dice el servidor («ya va en otro cobro», «cubre $X de la factura») viene de un saldo que
    // cambió: se vuelve a pedir el del cliente, para que «Cómo pagó» y el reparto enseñen lo que hay de verdad.
    if (_e.esRemanente && _e.errores.isNotEmpty && (destino == 3 || destino == 6)) await _e.refrescarCliente();
    if (!mounted) return;
    setState(() {
      while (_pila.isNotEmpty && _pila.last >= destino) {
        _pila.removeLast();
      }
      _paso = destino;
    });
    // El servidor dijo que el método no vale para esas facturas: en «Cómo pagó» ya no sale, y hay que elegir otro.
    if (destino == 3) {
      _e.ajustarALaNegociacion();
      _sincronizarCamposDesglose(forzarTodos: true);
    }
  }

  bool _atras() {
    if (_e.enviado != null || _pila.isEmpty) return true;
    setState(() => _paso = _pila.removeLast());
    return false;
  }

  void _aviso(String t, {bool mal = false}) => avisoCorto(context, t, mal: mal);

  // ── Las fotos ──

  Future<void> _camara() async {
    try {
      final x = await tomarFotoEnLaApp(context, lado: 1600, calidad: 60);
      if (x == null || !mounted) return;
      final aviso = _e.agregarFotos([File(x.path)]);
      if (aviso != null && mounted) _aviso(aviso, mal: true);
    } on PlatformException {
      if (mounted) _aviso('No se pudo abrir la cámara.', mal: true);
    }
  }

  Future<void> _galeria() async {
    try {
      final libres = _e.maxFotos - _e.fotos.length;
      if (libres <= 0) {
        _aviso('Como máximo ${_e.maxFotos} fotos.');
        return;
      }
      final xs = await _picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 60, limit: libres > 1 ? libres : null);
      if (xs.isEmpty || !mounted) return;
      final aviso = _e.agregarFotos(xs.map((x) => File(x.path)).toList());
      if (aviso != null) _aviso(aviso, mal: true);
    } on PlatformException {
      if (mounted) _aviso('No se pudo abrir la galería.', mal: true);
    }
  }

  Future<void> _pdf() async {
    try {
      final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf'], allowMultiple: false);
      final ruta = r?.files.firstOrNull?.path;
      if (ruta == null || !mounted) return;
      final aviso = _e.agregarFotos([File(ruta)]);
      if (aviso != null) _aviso(aviso, mal: true);
    } on PlatformException {
      if (mounted) _aviso('No se pudo abrir el selector de archivos.', mal: true);
    }
  }

  void _verFotos(int i) {
    final imagenes = [for (final f in _e.fotos.where((f) => !f.path.toLowerCase().endsWith('.pdf'))) FileImage(f)];
    if (imagenes.isEmpty) return;
    verImagenes(context, imagenes, inicial: i, titulo: 'Comprobante');
  }

  // ── Pintar ──

  @override
  Widget build(BuildContext context) {
    final enviado = _e.enviado;
    final esEditadoEnviado = enviado != null && aBool(enviado['editado']);
    final devObs = aTexto(_e.devolucionInfo?['obs']);
    final devPor = aTexto(_e.devolucionInfo?['por']).isEmpty ? 'CxC' : aTexto(_e.devolucionInfo?['por']);
    return PopScope<Map<String, dynamic>>(
      canPop: !esEditadoEnviado && (enviado != null || _pila.isEmpty),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (esEditadoEnviado) {
          Navigator.of(context).pop(enviado['cobro'] is Map ? aMapa(enviado['cobro']) : null);
          return;
        }
        _atras();
      },
      child: Scaffold(
        backgroundColor: cobFondo,
        body: SafeArea(
          child: _e.error != null
              ? Column(
                  children: [
                    Align(alignment: Alignment.centerLeft, child: IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.close_rounded))),
                    Expanded(child: CargandoFicha(error: _e.error, alReintentar: _abrir)),
                  ],
                )
              : _abriendo || _e.cargando
                  ? (_preguntando ? const SizedBox.shrink() : const CargandoFicha())
                  : enviado != null
                  ? _Enviado(e: _e, r: enviado, alOtro: _otroDelCliente, alNuevo: _nuevo, alMisCobros: _misCobros)
                  : Column(
                      children: [
                        _cabecera(),
                        if (_e.editarId != null && devObs.isNotEmpty)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: cobAmbarT,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFFCD34D)),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(Icons.reply_rounded, size: 18, color: pal.oscuro(cobAmbar)),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Devuelto por $devPor: «$devObs»',
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.oscuro(cobAmbar), height: 1.35),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (_e.modoOffline)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                            color: pal.claro(cobAmbarT),
                            child: Row(
                              children: [
                                Icon(Icons.wifi_off_rounded, size: 16, color: pal.oscuro(cobAmbar)),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Modo sin conexión · Los cobros que envíes se subirán solos al volver internet.',
                                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.oscuro(cobAmbar)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        Expanded(child: _cuerpo()),
                        _pie(),
                      ],
                    ),
        ),
      ),
    );
  }

  /// «Otro de este cliente»: de cero con el mismo cliente, con sus facturas y su remanente pedidos otra vez (lo de
  /// antes ya no dice lo que queda), y directo a las facturas, como la web.
  Future<void> _otroDelCliente() async {
    final c = _e.cliente;
    final esMulti = _e.esMultiCliente;
    final lista = List<ClienteCobro>.from(_e.clientes);
    _e.nuevo(mismoCliente: true);
    _limpiarCampos();
    setState(() {
      _pila.clear();
      _paso = 1;
    });
    if (esMulti && lista.length > 1) {
      await _elegirMultiples(lista);
    } else if (c != null) {
      await _elegir(c);
    }
  }

  void _nuevo() {
    _e.nuevo();
    _limpiarCampos();
    setState(() {
      _pila.clear();
      _paso = 1;
    });
  }

  void _limpiarCampos() {
    _monto.clear();
    _ref.clear();
    _iva.clear();
    _editandoIva = false;
    _nota.clear();
    _buscar.clear();
    _otraTasa.clear();
    for (final c in _ctrlDesglose.values) {
      c.clear();
    }
  }

  Future<void> _misCobros() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MisCobrosPantalla(estado: _e, chats: widget.chats)));

  Widget _cabecera() {
    final pasos = _e.pasos;
    final i = pasos.indexOf(_paso);
    final titulo = switch (_paso) {
      4 => _e.esEfectivo ? 'Foto de los billetes' : (titulosCobro[4] ?? ''),
      5 => _e.metodo == 'transferencia' ? '¿A qué cuenta entró?' : (_e.esBinance ? 'La referencia de Binance' : 'Los billetes'),
      7 => _e.editarId != null ? 'Revisar corrección' : (titulosCobro[7] ?? ''),
      _ => titulosCobro[_paso] ?? '',
    };
    final cliSub = _e.etiquetaClientes;
    final sub = _e.editarId != null
        ? 'Editando cobro #${_e.editarId}${cliSub.isNotEmpty ? ' · $cliSub' : ''}'
        : (_paso <= 1 || _e.cliente == null ? 'Paso ${i + 1} de ${pasos.length}' : cliSub);
    // La foto ya tomada, en la cabecera de los pasos que vienen después de ella (para copiar la referencia), como la web.
    final primera = _paso > 4 && !_e.esRemanente ? _e.fotos.where((f) => !f.path.toLowerCase().endsWith('.pdf')).firstOrNull : null;
    return Container(
      color: pal.tarjeta,
      padding: const EdgeInsets.fromLTRB(4, 4, 14, 12),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () {
                  if (_atras()) Navigator.of(context).maybePop();
                },
                icon: Icon(_pila.isEmpty ? Icons.close_rounded : Icons.arrow_back_rounded, color: pal.oscuro(cobTinta)),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta))),
                    Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave))),
                  ],
                ),
              ),
              // «Mis cobros» vive en la cabecera del primer paso (11 nov 2026): siempre a la vista, sin empujar la lista.
              if (_paso == 1 && _e.editarId == null) _BotonMisCobros(alTocar: _misCobros),
              if (primera != null)
                GestureDetector(
                  key: const ValueKey('cobro_foto_cabecera'),
                  onTap: () => _verFotos(0),
                  child: ClipRRect(borderRadius: BorderRadius.circular(9), child: Image.file(primera, width: 40, height: 40, fit: BoxFit.cover)),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 12, top: 4),
            child: Row(
              children: [
                for (var n = 0; n < pasos.length; n++) ...[
                  if (n > 0) const SizedBox(width: 4),
                  Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      height: 4,
                      decoration: BoxDecoration(color: n <= i ? cobAzul : cobLinea, borderRadius: BorderRadius.circular(4)),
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

  Widget _cuerpo() {
    return switch (_paso) {
      1 => _pasoCliente(),
      2 => _pasoElegir(),
      3 => _pasoMonto(),
      4 => _pasoFoto(),
      5 => _pasoDatos(),
      6 => _pasoReparto(),
      _ => _pasoRevisar(),
    };
  }

  Widget _pie() {
    final Widget contenido;
    switch (_paso) {
      case 1:
        if (!_e.multiCliente) return const SizedBox.shrink();
        final nCli = _e.clientes.length;
        final deudaCli = r2(_e.clientes.fold<double>(0, (a, x) => a + x.deuda));
        contenido = _BotonCob(
          texto: 'Siguiente',
          extra: nCli == 0
              ? null
              : '${nCli == 1 ? '1 cliente' : '$nCli clientes'}${deudaCli > 0.005 ? ' · ${cobUsd(deudaCli)}' : ''}',
          alTocar: nCli >= 2 ? _elegirMultiples : null,
        );
      case 2:
        if (_e.facturas.isEmpty) return const SizedBox.shrink();
        final n = _e.elegidas.length;
        contenido = _BotonCob(
          texto: 'Siguiente',
          extra: n == 0 ? null : '${n == 1 ? '1 factura' : '$n facturas'} · ${cobUsd(_e.sumaElegidas)}',
          alTocar: _e.puedeSeguirDeFacturas ? _siguiente : null,
        );
      case 3:
        // Con remanente, el dato es lo que se usa de él; si no, lo que pagó en dólares.
        contenido = _BotonCob(
          texto: 'Siguiente',
          extra: _e.puedeSeguirDelMonto ? cobUsd(_e.pagado) : null,
          alTocar: _e.puedeSeguirDelMonto ? _siguiente : null,
        );
      case 4:
        // El efectivo también lleva comprobante (20 oct 2026, «deben subir el comprobante a juro»): al editar, se conservan los existentes si no se suben nuevos.
        final puedeFoto = _e.fotos.isNotEmpty || (_e.editarId != null && _e.fotosExistentes > 0);
        contenido = _BotonCob(texto: 'Siguiente', alTocar: puedeFoto ? _siguiente : null);
      case 5:
        contenido = _BotonCob(texto: 'Siguiente', alTocar: _e.puedeSeguirDeDatos ? _siguiente : null);
      case 6:
        final r = _e.reparto;
        if (_e.preguntarSobrante) {
          contenido = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('Sobran ${cobUsd(r.sobra)}. ¿Quedan a favor del cliente?',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta))),
              ),
              Row(
                children: [
                  Expanded(
                    child: _BotonCob(
                      texto: 'No, sin asignar',
                      secundario: true,
                      alTocar: () {
                        _e.sobrante = '0';
                        _e.cambio();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _BotonCob(
                      texto: 'Sí, a favor',
                      alTocar: () {
                        _e.sobrante = '1';
                        _e.cambio();
                      },
                    ),
                  ),
                ],
              ),
            ],
          );
        } else {
          contenido = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (r.sobra >= 0.005 && _e.sobrante != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text('Sobran ${cobUsd(r.sobra)} · ${_e.sobrante == '1' ? 'a favor del cliente' : 'sin asignar'} · ',
                            style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave))),
                      ),
                      GestureDetector(
                        onTap: () {
                          _e.sobrante = null;
                          _e.cambio();
                        },
                        child: Text('Cambiar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(cobAzul))),
                      ),
                    ],
                  ),
                ),
              _BotonCob(texto: 'Revisar y enviar', alTocar: r.rep.isEmpty || _e.ivaDemasiado ? null : _siguiente),
            ],
          );
        }
      default:
        final rev = _e.revision;
        final bloqueado = rev == null || _e.errores.isNotEmpty || (rev['bloqueos'] is List && (rev['bloqueos'] as List).isNotEmpty);
        contenido = _BotonCob(
          texto: _e.enviando
              ? (_e.editarId != null ? 'Guardando…' : 'Enviando…')
              : (_e.editarId != null ? 'Guardar corrección' : 'Enviar a cobranza'),
          alTocar: bloqueado || _e.enviando || _e.revisando ? null : _enviar,
        );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: cobLinea))),
      child: contenido,
    );
  }

  Future<void> _enviar() async {
    _e.nota = _nota.text;
    final error = await _e.enviar();
    if (error == null || !mounted) return;
    _aviso(error, mal: true);
    // Lo que el servidor rechazó por paso ya está en la lista, con su «Corregir» (como la web); si no dijo el paso, se
    // revisa otra vez para que salga.
    if (_e.errores.isEmpty && !error.startsWith('Sin conexión')) _e.revisar();
  }

  // ── Paso 4: la foto ──
  // 11 nov 2026: después de la factura y el método, así que ya se sabe qué foto es: la del pago o la de los billetes.
  // El atajo «Efectivo en Bs» se quitó (el método se elige en su paso) y «Mis cobros» vive en la cabecera del paso 1.

  Widget _pasoFoto() {
    final fotos = _e.fotos;
    if (fotos.isEmpty) {
      if (_e.editarId != null && _e.fotosExistentes > 0) {
        final n = _e.fotosExistentes;
        return ListView(
          padding: const EdgeInsets.fromLTRB(18, 24, 18, 24),
          children: [
            Center(
              child: Container(
                width: 76,
                height: 76,
                decoration: const BoxDecoration(color: cobAzulT, shape: BoxShape.circle),
                child: Icon(Icons.attach_file_rounded, size: 36, color: pal.oscuro(cobAzul)),
              ),
            ),
            const SizedBox(height: 14),
            Text('Ya tiene $n comprobante${n == 1 ? '' : 's'}',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta))),
            const SizedBox(height: 6),
            Text(
              'Toca «Siguiente» para mantenerlos, o sube foto(s) nueva(s) para reemplazarlos.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14.5, color: pal.oscuro(cobSuave), height: 1.4),
            ),
            const SizedBox(height: 22),
            _BotonCob(texto: 'Tomar nueva foto', icono: Icons.photo_camera_rounded, secundario: true, alTocar: _camara),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _BotonCob(texto: 'Galería', icono: Icons.photo_library_rounded, secundario: true, alTocar: _galeria)),
                const SizedBox(width: 10),
                Expanded(child: _BotonCob(texto: 'PDF', icono: Icons.picture_as_pdf_rounded, secundario: true, alTocar: _pdf)),
              ],
            ),
          ],
        );
      }
      final efectivo = _e.esEfectivo;
      return ListView(
        padding: const EdgeInsets.fromLTRB(18, 24, 18, 24),
        children: [
          Center(
            child: Container(
              width: 76,
              height: 76,
              decoration: const BoxDecoration(color: cobAzulT, shape: BoxShape.circle),
              child: Icon(efectivo ? Icons.payments_rounded : Icons.receipt_long_rounded, size: 36, color: pal.oscuro(cobAzul)),
            ),
          ),
          const SizedBox(height: 14),
          Text(efectivo ? 'Toma la foto de los billetes' : 'Toma la foto del pago',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta))),
          const SizedBox(height: 6),
          Text(
            _e.metodo == 'efectivo_bs'
                ? 'Los billetes que recibiste, o el recibo que le diste al cliente.'
                : (efectivo ? 'Los dólares que recibiste, todos en una foto.' : 'La pantalla del pago que te enseñó el cliente, o la captura que te mandó por WhatsApp.'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14.5, color: pal.oscuro(cobSuave), height: 1.4),
          ),
          const SizedBox(height: 22),
          _BotonCob(texto: 'Tomar foto', icono: Icons.photo_camera_rounded, alTocar: _camara),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _BotonCob(texto: 'Galería', icono: Icons.photo_library_rounded, secundario: true, alTocar: _galeria)),
              const SizedBox(width: 10),
              Expanded(child: _BotonCob(texto: 'PDF', icono: Icons.picture_as_pdf_rounded, secundario: true, alTocar: _pdf)),
            ],
          ),
        ],
      );
    }
    final pesa = fotos.fold<int>(0, (a, f) => a + (f.existsSync() ? f.lengthSync() : 0));
    final primera = fotos.first;
    final esPdf = primera.path.toLowerCase().endsWith('.pdf');
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        GestureDetector(
          onTap: esPdf ? null : () => _verFotos(0),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Container(
              height: 300,
              color: Colors.black,
              child: esPdf
                  ? const Center(child: Icon(Icons.picture_as_pdf_rounded, size: 72, color: Colors.white))
                  : Image.file(primera, fit: BoxFit.contain, width: double.infinity),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 70,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (var i = 0; i < fotos.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: fotos[i].path.toLowerCase().endsWith('.pdf')
                            ? Container(width: 64, height: 64, color: cobAzulT, child: Icon(Icons.picture_as_pdf_rounded, color: pal.oscuro(cobAzul)))
                            : Image.file(fotos[i], width: 64, height: 64, fit: BoxFit.cover),
                      ),
                      Positioned(
                        right: 2,
                        top: 2,
                        child: GestureDetector(
                          onTap: () => _e.quitarFoto(i),
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: const BoxDecoration(color: Color(0xB30F172A), shape: BoxShape.circle),
                            child: const Icon(Icons.close_rounded, size: 15, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Text('${fotos.length} de ${_e.maxFotos} · ${_peso(pesa)}', style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave))),
        if (fotos.length < _e.maxFotos) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _BotonCob(texto: 'Cámara', icono: Icons.photo_camera_rounded, secundario: true, alTocar: () => _camara())),
              const SizedBox(width: 8),
              Expanded(child: _BotonCob(texto: 'Galería', icono: Icons.photo_library_rounded, secundario: true, alTocar: _galeria)),
              const SizedBox(width: 8),
              Expanded(child: _BotonCob(texto: 'PDF', icono: Icons.picture_as_pdf_rounded, secundario: true, alTocar: _pdf)),
            ],
          ),
        ],
      ],
    );
  }

  static String _peso(int b) => b >= 1048576 ? '${formatoMonto(b / 1048576).replaceFirst(RegExp(r'0$'), '')} MB' : '${(b / 1024).round()} KB';

  // ── Paso 1: el cliente ──
  // 11 nov 2026: al principio solo se elige el cliente (Marcos). Elegirlo ya es avanzar: aquí no hay botón.

  Widget _pasoCliente() {
    final q = _buscar.text.trim();
    final buscando = q.length >= 2;
    final lista = buscando ? _e.resultados : _e.recientes;
    final conDeuda = lista.where((c) => c.deuda > 0.01).toList();
    final alDia = lista.where((c) => c.deuda <= 0.01).toList();
    final c = _e.cliente;
    final cashea = _cashea;
    return Column(
      children: [
        // «Cobro por Cashea» (17 nov 2026): arriba de todo, como la web. Solo si el servidor lo ofrece.
        if (cashea != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            child: BotonCobroCashea(dias: cashea.dias, alTocar: _abrirCashea),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
          child: TextField(
            controller: _buscar,
            autofocus: c == null,
            textInputAction: TextInputAction.search,
            onChanged: (t) {
              _esperaBuscar?.cancel();
              setState(() {});
              _esperaBuscar = Timer(const Duration(milliseconds: 350), () => _e.buscar(t));
            },
            style: const TextStyle(fontSize: 16),
            decoration: InputDecoration(
              hintText: 'Nombre, RIF, código o teléfono',
              prefixIcon: const Icon(Icons.search_rounded),
              filled: true,
              fillColor: pal.tarjeta,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
        ),
        if (_e.puedeMultiCliente)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
            child: Material(
              key: const ValueKey('cobro_multi_toggle'),
              color: _e.multiCliente ? pal.claro(cobAzulT) : pal.tarjeta,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _e.alternarModoMultiCliente(!_e.multiCliente),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _e.multiCliente ? cobAzul : cobLinea, width: _e.multiCliente ? 1.5 : 1),
                  ),
                  child: Row(
                    children: [
                      Icon(_e.multiCliente ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                          color: pal.oscuro(_e.multiCliente ? cobAzul : cobLineaF)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Varios clientes', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta))),
                            Text('Pagar facturas de varios negocios con un solo pago',
                                style: TextStyle(fontSize: 12.5, color: pal.oscuro(cobSuave))),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (_e.multiCliente)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
            child: _e.clientes.isEmpty
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Elige 2 o más clientes de la lista o búscalos arriba.',
                        style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave))),
                  )
                : Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final sel in _e.clientes)
                          InputChip(
                            label: Text(sel.nombre,
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(cobAzul))),
                            backgroundColor: pal.claro(cobAzulT),
                            deleteIconColor: pal.oscuro(cobAzul),
                            side: BorderSide(color: pal.claro(cobLinea)),
                            onDeleted: () => _e.quitarClienteMulti(sel.id),
                          ),
                      ],
                    ),
                  ),
          )
        else if (c != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
            child: Material(
              color: cobAzulT,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                // Seguir con el mismo cliente vuelve a pedir sus facturas: un borrador sin red las dejó sin cargar.
                onTap: () => _elegir(c),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle_rounded, color: pal.oscuro(cobAzul)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Cliente elegido', style: TextStyle(fontSize: 12, color: pal.oscuro(cobSuave))),
                            Text(c.nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta))),
                          ],
                        ),
                      ),
                      Text('Seguir ›', style: TextStyle(fontWeight: FontWeight.w700, color: pal.oscuro(cobAzul))),
                    ],
                  ),
                ),
              ),
            ),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
            children: [
              if (buscando) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
                  child: Text(_e.buscando ? 'Buscando…' : (lista.length == 1 ? '1 cliente' : '${lista.length} clientes'),
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.oscuro(cobSuave))),
                ),
                if (!_e.buscando && lista.isEmpty)
                  const _VacioCob(texto: 'Ningún cliente de tu cartera se llama así.')
                else
                  _ListaCob(children: [
                    for (final x in lista)
                      _FilaCliente(
                        c: x,
                        marcado: _e.multiCliente && _e.clientes.any((k) => k.id == x.id),
                        alTocar: _e.multiCliente ? () => _e.alternarClienteMulti(x) : () => _elegir(x),
                      ),
                  ]),
              ] else ...[
                if (conDeuda.isEmpty) const _VacioCob(texto: 'Nadie de tu cartera debe ahora. Escribe el nombre del cliente.'),
                if (conDeuda.isNotEmpty) ...[
                  _TituloCob('Con deuda: ${conDeuda.length}'),
                  _ListaCob(children: [
                    for (final x in conDeuda)
                      _FilaCliente(
                        c: x,
                        marcado: _e.multiCliente && _e.clientes.any((k) => k.id == x.id),
                        alTocar: _e.multiCliente ? () => _e.alternarClienteMulti(x) : () => _elegir(x),
                      ),
                  ]),
                ],
                if (alDia.isNotEmpty) ...[
                  const _TituloCob('Cobrados hace poco · al día'),
                  _ListaCob(children: [
                    for (final x in alDia)
                      _FilaCliente(
                        c: x,
                        marcado: _e.multiCliente && _e.clientes.any((k) => k.id == x.id),
                        alTocar: _e.multiCliente ? () => _e.alternarClienteMulti(x) : () => _elegir(x),
                      ),
                  ]),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _elegir(ClienteCobro c) async {
    FocusScope.of(context).unfocus();
    final error = await _e.elegirCliente(c);
    if (!mounted) return;
    if (error != null) {
      _aviso(error, mal: true);
      return;
    }
    // Solo desde el paso del cliente: si mientras cargaba ya se siguió por otro lado, no se salta dos veces.
    if (_paso == 1) _ir(2);
  }

  Future<void> _elegirMultiples([List<ClienteCobro>? lista]) async {
    FocusScope.of(context).unfocus();
    final error = await _e.elegirClientesMultiples(lista);
    if (!mounted) return;
    if (error != null) {
      _aviso(error, mal: true);
      return;
    }
    if (_paso == 1) _ir(2);
  }

  // ── Paso 2: las facturas que paga ──
  // 27 oct 2026 (Marcos): primero la factura y después cómo pagó. Se eligen sin monto (el pago se reparte en el paso 6,
  // en el orden en que se tocaron), y las de la OTRA negociación que la ya elegida no se pueden marcar: se cobran aparte.

  Widget _pasoElegir() {
    final e = _e;
    if (e.facturas.isEmpty) {
      return const _VacioCob(texto: 'Sin facturas pendientes. Un cobro sin factura se registra en CxC2.', grande: true);
    }
    final resNeg = e.resumenNegociacion;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Text(
            'Toca las facturas que paga. Si combinas facturas en Divisa y a BCV en un mismo pago en bolívares, en el siguiente paso harás el Desglose de pago.',
            style: TextStyle(fontSize: 13.5, color: pal.oscuro(cobSuave), height: 1.4),
          ),
        ),
        if (resNeg.mezcla)
          Container(
            key: const ValueKey('cobro_banner_mezcla'),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: pal.claro(cobAzulT),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: pal.claro(cobAzul).withValues(alpha: 0.25)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded, size: 18, color: pal.oscuro(cobAzul)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Seleccionaste facturas con distintas negociaciones (Divisa ${cobUsd(resNeg.deudaDivisa)} · BCV ${cobUsd(resNeg.deudaBcv)}). Se cobrarán en bolívares con Desglose de pago (BCV + USDT).',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.oscuro(cobAzul), height: 1.38),
                  ),
                ),
              ],
            ),
          ),
        for (final f in e.facturas) _facturaParaElegir(f),
      ],
    );
  }

  Widget _facturaParaElegir(FacturaCobro f) {
    final e = _e;
    final orden = e.elegidas.indexOf(f.numero);
    final marcada = orden >= 0;
    final puede = e.sePuedeTocar(f);
    final vence = f.diasVencida > 0 ? 'vencida ${f.diasVencida} d' : (f.vence.isEmpty ? '' : 'vence ${cobDiaMes(f.vence)}');
    final chipNeg = _chipNegociacion(f);
    final chips = <Widget>[
      if (e.esMultiCliente && f.clienteNombre.isNotEmpty) Pastilla(f.clienteNombre, fondo: cobAzulT, letra: cobAzul),
      if (chipNeg != null) chipNeg,
      ..._chipsDeLaFactura(f),
      if (f.ambigua) const Pastilla('Número repetido: regístrala en CxC2', fondo: cobRojoT, letra: cobRojo),
    ];
    return Opacity(
      opacity: puede ? 1 : 0.5,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: marcada ? pal.claro(cobAzulT) : pal.tarjeta,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: marcada ? cobAzul : cobLinea, width: marcada ? 2 : 1.5),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: puede ? () => e.marcar(f.numero) : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Con varias elegidas, el número de orden: es el orden en que el pago las llena.
                    if (marcada && e.elegidas.length > 1)
                      Container(
                        width: 20,
                        height: 20,
                        margin: const EdgeInsets.all(2),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: cobAzul, borderRadius: BorderRadius.circular(5)),
                        child: Text('${orden + 1}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white, height: 1)),
                      )
                    else
                      Icon(marcada ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, color: pal.oscuro(marcada ? cobAzul : cobLineaF)),
                    const SizedBox(width: 10),
                    Expanded(child: _numeroYFecha(f, vence)),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(cobUsd(f.saldo), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.oscuro(cobTinta))),
                        Text(!f.ambigua && f.disponible <= 0.004 ? 'ya cubierta' : 'saldo', style: TextStyle(fontSize: 12, color: pal.oscuro(cobSuave))),
                      ],
                    ),
                  ],
                ),
                if (chips.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 34),
                    child: Wrap(spacing: 6, runSpacing: 4, children: chips),
                  ),
                // Con el número repetido no se sabe cuál de las dos es: mejor sin botón que con la otra.
                if (!f.ambigua)
                  Padding(
                    padding: const EdgeInsets.only(left: 26),
                    child: TextButton(onPressed: () => verFacturaCobro(context, e, f.numero, contacto: f.contactId), child: const Text('Ver qué compró')),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// El número de la factura y, debajo, su fecha y cuándo vence (en rojo si ya venció).
  Widget _numeroYFecha(FacturaCobro f, String vence) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(f.numero, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta))),
        Text.rich(TextSpan(
          style: TextStyle(fontSize: 12.5, color: pal.oscuro(cobSuave)),
          children: [
            TextSpan(text: f.fecha),
            if (vence.isNotEmpty)
              TextSpan(text: ' · $vence', style: TextStyle(color: pal.oscuro(f.diasVencida > 0 ? cobRojo : cobSuave), fontWeight: f.diasVencida > 0 ? FontWeight.w700 : null)),
          ],
        )),
      ],
    );
  }

  /// La etiqueta de la negociación de la venta, o null si no trae (o el servidor no manda la tabla).
  Widget? _chipNegociacion(FacturaCobro f) {
    final moneda = f.moneda;
    if (_e.negociacion.isEmpty || moneda == null) return null;
    if (moneda != 'mixta' && !_e.negociacion.containsKey(moneda)) return null;
    if (moneda == 'mixta') {
      final det = f.cupoBcv != null && f.cupoDivisa != null
          ? ' · BCV ${cobUsd(f.cupoBcv!)} / Div ${cobUsd(f.cupoDivisa!)}'
          : '';
      return Pastilla('Pago múltiple$det', fondo: cobDivisaT, letra: cobDivisa);
    }
    return switch (moneda) {
      'divisa' => const Pastilla('Divisa', fondo: cobDivisaT, letra: cobDivisa),
      'bcv' => const Pastilla('BCV', fondo: cobBcvT, letra: cobBcv),
      _ => null,
    };
  }

  /// Lo ya reportado por otros cobros y el Desc.2, en los pasos 3 y 6.
  List<Widget> _chipsDeLaFactura(FacturaCobro f) => [
        if (f.yaReportado > 0.004) Pastilla('${cobUsd(f.yaReportado)} ya reportado', fondo: cobAmbarT, letra: cobAmbar),
        if (f.desc2 > 0.004)
          f.reservaDesc2
              ? Pastilla('Desc.2 ${cobUsd(f.desc2)} · se descuenta al procesar', fondo: cobVerdeT, letra: cobVerde)
              : Pastilla('Desc.2 ${cobUsd(f.desc2)} · no aplica, hay vencidas', fondo: const Color(0xFFEEF1F5), letra: cobSuave),
      ];

  // ── Paso 3: cómo pagó, cuánto, la tasa y la fecha ──

  Widget _pasoMonto() {
    final e = _e;
    // El remanente no trae dinero nuevo: no se mira la negociación ni sale su aviso.
    final neg = e.esRemanente ? null : e.monedaElegida;
    final rem = e.remanenteDisponible;
    final metodos = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _TituloCob('Cómo pagó'),
        // El método lo manda la negociación de las facturas elegidas: solo salen los que deja.
        if (neg == 'divisa' || neg == 'bcv' || neg == 'mixta' || neg == 'mezcla') _AvisoNegociacion(moneda: neg!),
        // «Usar remanente» (11 nov 2026): solo a quien lo tiene, de primero y a lo ancho, con cuánto hay.
        if (rem != null) ...[
          _TileRemanente(disponible: rem.disponible, activa: e.esRemanente, alTocar: _usarRemanente),
          const SizedBox(height: 8),
        ],
        LayoutBuilder(builder: (context, caja) {
          final ancho = (caja.maxWidth - 8) / 2;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in e.metodosPermitidos)
                SizedBox(
                  width: ancho,
                  child: _Tile(
                    texto: m.texto,
                    icono: _iconoMetodo(m.metodo, m.divisa),
                    activa: e.metodo == m.metodo && e.divisa == m.divisa,
                    alTocar: () async {
                      await e.elegirMetodo(m.metodo, m.divisa);
                      if (mounted) _sincronizarCamposDesglose(forzarTodos: true);
                    },
                  ),
                ),
            ],
          );
        }),
      ],
    );
    if (e.esRemanente && rem != null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [metodos, _detalleRemanente(rem)],
      );
    }
    if (e.esDesglose) {
      _sincronizarCamposDesglose();
    }
    final dg = e.esDesglose ? e.datosDesglose : null;
    final tiposTasa = [if (!e.soloUsdt) 'bcv', 'usdt', if (e.esCobranza) 'otra'];
    final hoy = e.hoy;
    final ayer = e.ayer;
    final fechaFija = e.esEfectivo && !e.esCobranza;
    final eq = e.esDesglose
        ? (e.montoNumero > 0
            ? '${bolivares(e.montoNumero)} = ${cobUsd(dg!.totalUsd)}'
            : 'Escribe primero el monto total del pago en bolívares.')
        : (e.esBs
            ? (e.montoNumero > 0
                ? (e.tasa > 0 ? '${bolivares(e.montoNumero)} = ${cobUsd(e.totalUsd)}' : 'elige la tasa')
                : 'Se puede pegar desde el mensaje del banco.')
            : (e.montoNumero > 0 ? cobUsd(e.montoNumero) : 'Se puede pegar desde el mensaje del banco.'));
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        metodos,
        const SizedBox(height: 16),
        const _TituloCob('Cuánto pagó'),
        Container(
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: cobLinea, width: 1.5)),
          child: Row(
            children: [
              Text(e.esBs || e.metodo == null ? 'Bs' : '\$', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: pal.oscuro(cobSuave))),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: const ValueKey('cobro_monto_input'),
                  controller: _monto,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta), fontFeatures: const [FontFeature.tabularFigures()]),
                  decoration: const InputDecoration(border: InputBorder.none, hintText: '0,00'),
                  onChanged: (t) {
                    e.actualizarMontoPrincipal(t);
                    _sincronizarCamposDesglose();
                  },
                ),
              ),
            ],
          ),
        ),
        Padding(padding: const EdgeInsets.only(top: 6, left: 4), child: Text(eq, style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave)))),
        if (e.esBs) ...[
          const SizedBox(height: 16),
          const _TituloCob('Tasa'),
          if (!e.obligaDesglose)
            Row(
              children: [
                for (final t in tiposTasa) ...[
                  if (t != tiposTasa.first) const SizedBox(width: 8),
                  Expanded(child: _tileTasa(t)),
                ],
              ],
            ),
          if (e.puedeDesglosar) ...[
            if (!e.obligaDesglose) const SizedBox(height: 10),
            _botonDesglose(),
          ],
          if (e.esDesglose && dg != null) ...[
            const SizedBox(height: 10),
            _tarjetaDesglose(dg),
          ],
          for (final t in [if (!e.soloUsdt || e.obligaDesglose || e.esDesglose) 'bcv', 'usdt'])
            if (e.tasas[t] != null && !e.tasas[t]!.ok && e.tasas[t]!.motivo.isNotEmpty)
              _AlertaCob(texto: e.tasas[t]!.motivo, tono: 'ambar'),
          if (!e.obligaDesglose && e.tasaTipo == 'otra')
            Container(
              height: 52,
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: cobLinea, width: 1.5)),
              child: TextField(
                controller: _otraTasa,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta)),
                decoration: const InputDecoration(border: InputBorder.none, hintText: 'Bs por \$'),
                onChanged: e.ponerOtraTasa,
              ),
            ),
          // Una tasa a mano menor que la USDT no deja seguir (el servidor lo frena igual, en `errores.tasa`).
          if (e.tasaBajoUsdt)
            _AlertaCob(texto: 'Se vendió en divisa: la tasa no puede ser menor que la USDT del día (${formatoMonto(e.usdtDelDia)}).', tono: 'rojo'),
        ],
        const SizedBox(height: 16),
        const _TituloCob('Fecha del pago'),
        _Segmento(
          opciones: [
            ('hoy', 'Hoy', cobDiaMes(hoy), true),
            ('ayer', 'Ayer', cobDiaMes(ayer), !fechaFija),
            ('otra', 'Otra', e.otraFecha && e.fecha != hoy && e.fecha != ayer ? cobDiaMes(e.fecha) : '', !fechaFija),
          ],
          actual: e.otraFecha ? 'otra' : (e.fecha == ayer ? 'ayer' : 'hoy'),
          alElegir: (v) async {
            if (v == 'hoy') {
              e.otraFecha = false;
              await e.ponerFecha(hoy);
              if (mounted) _sincronizarCamposDesglose(forzarTodos: true);
            } else if (v == 'ayer') {
              e.otraFecha = false;
              await e.ponerFecha(ayer);
              if (mounted) _sincronizarCamposDesglose(forzarTodos: true);
            } else {
              final ini = DateTime.tryParse(e.minima) ?? DateTime.now().subtract(const Duration(days: 7));
              final fin = DateTime.tryParse(hoy) ?? DateTime.now();
              final actual = DateTime.tryParse(e.fecha) ?? fin;
              final d = await showDatePicker(
                context: context,
                firstDate: ini,
                lastDate: fin,
                initialDate: actual.isBefore(ini) ? ini : (actual.isAfter(fin) ? fin : actual),
              );
              if (d == null) return;
              e.otraFecha = true;
              await e.ponerFecha('${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}');
              if (mounted) _sincronizarCamposDesglose(forzarTodos: true);
            }
          },
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6, left: 4),
          child: Text(fechaFija ? 'El efectivo va con la fecha de hoy.' : 'Hasta el ${cobDiaMes(e.minima)}. Más viejo, por CxC2.',
              style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave))),
        ),
      ],
    );
  }

  /// «Usar remanente»: el estado quita el IVA, el sobrante y la fecha que no sea hoy; aquí, sus campos.
  void _usarRemanente() {
    FocusScope.of(context).unfocus();
    _iva.clear();
    _editandoIva = false;
    _e.elegirMetodo(metodoRemanente, null);
  }

  /// Con remanente no hay monto, tasa ni fecha que poner: cuánto tiene el cliente a favor, de dónde viene y cuánto se
  /// usa en las facturas elegidas (`detalleRemanente` de la web). Cuánto va a cada una se cambia en el reparto.
  Widget _detalleRemanente(RemanenteCobro rem) {
    final e = _e;
    final r = e.reparto;
    final total = e.totalRemanente;
    final falta = e.faltaRemanente;
    final en = r.rep.length == 1 ? 'la factura ${r.rep.single.numero}' : '${r.rep.length} facturas';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const ValueKey('cobro_remanente_detalle'),
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), boxShadow: _sombra),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: Text('Remanente del cliente', style: TextStyle(fontSize: 14, color: pal.oscuro(cobSuave)))),
                  Text(cobUsd(rem.disponible),
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta), fontFeatures: const [FontFeature.tabularFigures()])),
                ],
              ),
              if (rem.pendiente > 0.004)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('Tiene ${cobUsd(rem.saldo)} a favor, pero ${cobUsd(rem.pendiente)} ya van en otro cobro sin procesar.',
                      style: TextStyle(fontSize: 13, height: 1.4, color: pal.oscuro(cobAmbar))),
                ),
              if (rem.origen.isNotEmpty) ...[
                const Padding(padding: EdgeInsets.only(top: 12, bottom: 10), child: Divider(height: 1, color: cobLinea)),
                Text('De dónde viene', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.oscuro(cobSuave))),
                for (var i = 0; i < rem.origen.length; i++) ...[
                  if (i > 0) const Divider(height: 1, color: cobLinea),
                  _filaOrigen(rem.origen[i]),
                ],
              ],
            ],
          ),
        ),
        if (total > 0.004)
          _AlertaCob(
            texto: 'Se usan ${cobUsd(total)} del remanente en $en. No lleva foto ni referencia: cobranza lo verifica y lo procesa como siempre.',
            tono: 'verde',
          )
        else
          const _AlertaCob(texto: 'El remanente no cubre nada de las facturas elegidas. Elige otra forma de pago.', tono: 'rojo'),
        if (total > 0.004 && falta > 0.004)
          _AlertaCob(texto: 'No alcanza para todo: quedan ${cobUsd(falta)} por pagar. Eso se registra después como otro cobro.', tono: 'ambar'),
      ],
    );
  }

  /// Un movimiento de «De dónde viene»: qué fue, su fecha (el saldo «de antes» no la tiene) y cuánto.
  Widget _filaOrigen(OrigenRemanente o) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(o.texto, style: TextStyle(fontSize: 14, height: 1.3, color: pal.oscuro(cobTexto))),
                if (o.fecha.isNotEmpty) Text(fechaErp(o.fecha), style: TextStyle(fontSize: 12.5, color: pal.oscuro(cobSuave))),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(cobUsd(o.monto),
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.oscuro(cobTinta), fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
  }

  /// Botón destacado para activar o desactivar el Desglose de pago (`BCV + USDT`).
  Widget _botonDesglose() {
    final e = _e;
    final activa = e.esDesglose;
    final fijo = e.obligaDesglose;
    final habilitado = e.ambasTasasOk;
    return Opacity(
      opacity: habilitado ? 1 : 0.45,
      child: Material(
        key: const ValueKey('cobro_btn_desglose'),
        color: activa ? pal.claro(cobAzulT) : pal.tarjeta,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: activa ? cobAzul : cobLinea, width: activa ? 2 : 1.5),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: !fijo && habilitado
              ? () {
                  e.alternarDesglose();
                  _sincronizarCamposDesglose(forzarTodos: true);
                }
              : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 58),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: activa ? cobAzul : pal.claro(cobFondo),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.call_split_rounded,
                      size: 19,
                      color: activa ? Colors.white : pal.oscuro(cobTexto),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Desglose de pago · BCV + USDT',
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.oscuro(cobTinta)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          fijo
                              ? 'Divide cuántos Bs van a cada factura según su negociación'
                              : 'Dividir un único pago en Bs entre las facturas elegidas',
                          style: TextStyle(fontSize: 12, color: pal.oscuro(cobSuave), height: 1.25),
                        ),
                      ],
                    ),
                  ),
                  if (!fijo) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: activa ? cobAzul : pal.claro(cobAzulT),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        activa ? 'Quitar' : 'Usar',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: activa ? Colors.white : pal.oscuro(cobAzul),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Tarjeta «Divide los Bs entre las facturas» cuando `tasaTipo == 'desglose'`.
  Widget _tarjetaDesglose(DatosDesgloseCobro dg) {
    final e = _e;
    final m = e.montoNumero;
    return Container(
      key: const ValueKey('cobro_tarjeta_desglose'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cobLinea, width: 1.5),
        boxShadow: _sombra,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Text(
                'Divide los Bs entre las facturas',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.oscuro(cobTinta)),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _miniBotonAccion(
                    key: const ValueKey('cobro_desg_auto'),
                    texto: 'Automático',
                    alTocar: m > 0
                        ? () {
                            e.repartirDesgloseAutomatico();
                            _sincronizarCamposDesglose(forzarTodos: true);
                          }
                        : null,
                  ),
                  _miniBotonAccion(
                    key: const ValueKey('cobro_desg_partes'),
                    texto: 'Partes iguales',
                    alTocar: m > 0
                        ? () {
                            e.repartirDesglosePartesIguales();
                            _sincronizarCamposDesglose(forzarTodos: true);
                          }
                        : null,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Pastilla(
                'BCV ${dg.bcvOk ? formatoMonto(dg.tasaBcv) : '—'}',
                fondo: cobBcvT,
                letra: cobBcv,
              ),
              Pastilla(
                'USDT ${dg.usdtOk ? formatoMonto(dg.tasaUsdt) : '—'}',
                fondo: cobDivisaT,
                letra: cobDivisa,
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < dg.lineas.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _filaLineaDesglose(dg, dg.lineas[i]),
          ],
          const SizedBox(height: 10),
          _pieEstadoDesglose(dg),
        ],
      ),
    );
  }

  Widget _filaLineaDesglose(DatosDesgloseCobro dg, LineaDesgloseCobro l) {
    final e = _e;
    final m = e.montoNumero;
    final esUsdt = l.tasa == 'usdt';
    final tVal = esUsdt ? dg.tasaUsdt : dg.tasaBcv;
    final reqBs = (l.topeUsd > 0 && tVal > 0) ? r2(l.topeUsd * tVal) : 0.0;
    final otrosBs = r2(dg.sumaBs - l.bs);
    final faltaParaEsta = m > 0 ? r2(m - otrosBs) : 0.0;
    final mostrarResto = m > 0 && dg.diffBs.abs() > 0.05 && faltaParaEsta > 0.005 && (faltaParaEsta - l.bs).abs() > 0.05;
    final ctrl = _ctrlDesglose.putIfAbsent(
      l.clave,
      () => TextEditingController(text: leerMonto(l.bsTxt) > 0.004 ? l.bsTxt : ''),
    );
    final foco = _focoDesglose.putIfAbsent(l.clave, FocusNode.new);
    final chipNeg = switch (l.moneda) {
      'divisa' => const Pastilla('Divisa', fondo: cobDivisaT, letra: cobDivisa),
      'bcv' => const Pastilla('BCV', fondo: cobBcvT, letra: cobBcv),
      _ => const Pastilla('Sin neg.', fondo: Color(0xFFEEF1F5), letra: cobSuave),
    };

    return Container(
      key: ValueKey('desg_fila_${l.clave}'),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: pal.claro(esUsdt ? const Color(0xFFFAF8FF) : const Color(0xFFF6FBFD)),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: pal.claro(esUsdt ? cobDivisa : cobBcv).withValues(alpha: 0.26)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 4,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Factura ${l.etiqueta}',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.oscuro(cobTinta)),
                  ),
                  chipNeg,
                  if (e.esMultiCliente && l.factura.clienteNombre.isNotEmpty)
                    Pastilla(l.factura.clienteNombre, fondo: cobAzulT, letra: cobAzul),
                ],
              ),
              Text(
                'Saldo: ${cobUsd(l.topeUsd)}${reqBs > 0 ? ' ≈ ${bolivares(reqBs)}' : ''}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: pal.oscuro(cobSuave),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              if (l.fijaTasa)
                Text(
                  esUsdt
                      ? 'Tasa USDT (${dg.usdtOk ? formatoMonto(dg.tasaUsdt) : '—'}) · fija en Divisa'
                      : 'Tasa BCV (${dg.bcvOk ? formatoMonto(dg.tasaBcv) : '—'}) · fija en BCV',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: pal.oscuro(esUsdt ? cobDivisa : cobBcv),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: pal.claro(const Color(0xFFE7EBF2)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _chipSelectorTasaLinea(
                          key: ValueKey('desg_tasa_${l.clave}_bcv'),
                          etiqueta: 'BCV ${dg.bcvOk ? formatoMonto(dg.tasaBcv) : '—'}',
                          activa: !esUsdt,
                          colorActivo: cobBcv,
                          alTocar: () {
                            e.cambiarTasaLineaDesglose(l.clave, 'bcv');
                            _sincronizarCamposDesglose(forzarTodos: true);
                          },
                        ),
                        const SizedBox(width: 2),
                        _chipSelectorTasaLinea(
                          key: ValueKey('desg_tasa_${l.clave}_usdt'),
                          etiqueta: 'USDT ${dg.usdtOk ? formatoMonto(dg.tasaUsdt) : '—'}',
                          activa: esUsdt,
                          colorActivo: cobDivisa,
                          alTocar: () {
                            e.cambiarTasaLineaDesglose(l.clave, 'usdt');
                            _sincronizarCamposDesglose(forzarTodos: true);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (reqBs > 0)
                    _miniBotonAccion(
                      key: ValueKey('desg_cubrir_${l.clave}'),
                      texto: 'Cubrir',
                      alTocar: m > 0
                          ? () {
                              e.cubrirLineaDesglose(l.clave);
                              _sincronizarCamposDesglose(forzarTodos: true);
                            }
                          : null,
                    ),
                  if (mostrarResto)
                    _miniBotonAccion(
                      key: ValueKey('desg_resto_${l.clave}'),
                      texto: 'Poner resto (${bolivares(faltaParaEsta)})',
                      alTocar: () {
                        e.ponerRestoLineaDesglose(l.clave);
                        _sincronizarCamposDesglose(forzarTodos: true);
                      },
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: pal.tarjeta,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: cobLinea, width: 1.4),
                  ),
                  child: Row(
                    children: [
                      Text('Bs', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.oscuro(cobSuave))),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          key: ValueKey('desg_campo_${l.clave}'),
                          controller: ctrl,
                          focusNode: foco,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: pal.oscuro(cobTinta),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                          decoration: const InputDecoration(
                            border: InputBorder.none,
                            hintText: '0,00',
                            isDense: true,
                          ),
                          onChanged: (t) {
                            e.editarLineaDesglose(l.clave, t);
                            _sincronizarCamposDesglose(exceptoClave: l.clave);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '= ${cobUsd(l.usd)}',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: pal.oscuro(esUsdt ? cobDivisa : cobBcv),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chipSelectorTasaLinea({
    required Key key,
    required String etiqueta,
    required bool activa,
    required Color colorActivo,
    required VoidCallback alTocar,
  }) {
    return Material(
      key: key,
      color: activa ? pal.tarjeta : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          child: Text(
            etiqueta,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: activa ? FontWeight.w800 : FontWeight.w600,
              color: pal.oscuro(activa ? colorActivo : cobSuave),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }

  Widget _miniBotonAccion({required Key key, required String texto, required VoidCallback? alTocar}) {
    final apagado = alTocar == null;
    return Opacity(
      opacity: apagado ? 0.45 : 1,
      child: Material(
        key: key,
        color: pal.claro(cobAzulT),
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Text(
              texto,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: pal.oscuro(cobAzul),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pieEstadoDesglose(DatosDesgloseCobro dg) {
    final m = _e.montoNumero;
    if (m <= 0) {
      return Text(
        'Escribe primero cuánto pagó en total (arriba) para dividirlo entre las facturas.',
        style: TextStyle(fontSize: 12.5, color: pal.oscuro(cobSuave)),
      );
    }
    if (!dg.cuadraBs) {
      final faltaTxt = dg.diffBs > 0
          ? 'faltan ${bolivares(dg.diffBs)}'
          : 'te pasaste por ${bolivares(dg.diffBs.abs())}';
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: pal.claro(cobRojoT), borderRadius: BorderRadius.circular(10)),
        child: Row(
          children: [
            Icon(Icons.warning_amber_rounded, size: 17, color: pal.oscuro(cobRojo)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Asignaste ${bolivares(dg.sumaBs)} de ${bolivares(m)} ($faltaTxt).',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: pal.oscuro(cobRojo),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      );
    }
    final partes = <String>[
      if (dg.bcvBs > 0.005) '${cobUsd(dg.bcvUsd)} BCV',
      if (dg.usdtBs > 0.005) '${cobUsd(dg.usdtUsd)} USDT',
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: pal.claro(cobVerdeT), borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          Icon(Icons.check_circle_rounded, size: 17, color: pal.oscuro(cobVerde)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Total aplicado: ${cobUsd(dg.totalUsd)}${partes.isNotEmpty ? ' (${partes.join(' + ')})' : ''}',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: pal.oscuro(cobVerde),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tileTasa(String t) {
    final e = _e;
    final tasa = e.tasas[t];
    final activa = e.tasaTipo == t;
    final valor = t == 'otra' ? 'la que digas' : (tasa == null ? '—' : formatoMonto(tasa.valor));
    final habilitada = t == 'otra' || (tasa != null && tasa.ok);
    return Opacity(
      opacity: habilitada ? 1 : 0.42,
      child: Material(
        color: activa ? cobAzulT : pal.tarjeta,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: activa ? cobAzul : cobLinea, width: activa ? 2 : 1.5)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: habilitada ? () => e.elegirTasa(t) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            child: Column(
              children: [
                Text(t.toUpperCase(), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.oscuro(activa ? cobAzul : cobTexto))),
                Text(valor, style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave), fontFeatures: [FontFeature.tabularFigures()])),
                if (e.tasaHabitual == t) Text('habitual', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.oscuro(cobVerde))),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static IconData _iconoMetodo(String m, String? d) => switch ((m, d)) {
        ('transferencia', _) => Icons.phone_android_rounded,
        ('efectivo_bs', _) => Icons.payments_rounded,
        (_, 'dolares') => Icons.attach_money_rounded,
        (_, 'binance') => Icons.toll_rounded,
        (_, 'zelle') => Icons.send_rounded,
        _ => Icons.account_balance_rounded,
      };

  // ── Paso 5: la cuenta y la referencia, o los billetes ──

  Widget _pasoDatos() {
    final e = _e;
    if (e.metodo == 'transferencia') {
      final bancos = e.bancos;
      final faltan = e.ref.length < 6;
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [
          const _TituloCob('La cuenta donde entró'),
          if (bancos.isEmpty)
            const _AlertaCob(texto: 'No tienes cuentas asignadas en CxC2 › Bancos. Pídeselas a cobranza.', tono: 'rojo')
          else
            _ListaCob(children: [
              for (final b in bancos)
                InkWell(
                  onTap: () {
                    e.banco = b;
                    e.cambio();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(
                      children: [
                        Icon(e.banco == b ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: pal.oscuro(e.banco == b ? cobAzul : cobLineaF)),
                        const SizedBox(width: 12),
                        Expanded(child: Text(b, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: pal.oscuro(cobTinta)))),
                      ],
                    ),
                  ),
                ),
            ]),
          const SizedBox(height: 16),
          const _TituloCob('Referencia'),
          Container(
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: cobLinea, width: 1.5)),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ref,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(12)],
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: 1, color: pal.oscuro(cobTinta), fontFeatures: [FontFeature.tabularFigures()]),
                    decoration: const InputDecoration(border: InputBorder.none, hintText: '000000'),
                    onChanged: (t) {
                      e.ref = t;
                      e.cambio();
                    },
                  ),
                ),
                Text('${e.ref.length}/12', style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave))),
              ],
            ),
          ),
          if (e.ref.isNotEmpty && faltan)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text('Faltan dígitos: son de 6 a 12 (van ${e.ref.length}).', style: TextStyle(fontSize: 13, color: pal.oscuro(cobRojo))),
            ),
        ],
      );
    }
    // Binance (30 oct 2026): solo su referencia, obligatoria, mínimo 6 dígitos. Sin cuenta: Binance no tiene banco.
    if (e.esBinance) {
      final faltan = e.ref.length < 6;
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [
          Text('Escribe el número de la orden o del pago en Binance. Está en el comprobante.',
              style: TextStyle(fontSize: 15, height: 1.4, color: pal.oscuro(cobTexto))),
          const SizedBox(height: 12),
          Container(
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: cobLinea, width: 1.5)),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ref,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(24)],
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: 1, color: pal.oscuro(cobTinta), fontFeatures: [FontFeature.tabularFigures()]),
                    decoration: const InputDecoration(border: InputBorder.none, hintText: '000000'),
                    onChanged: (t) {
                      e.ref = t;
                      e.cambio();
                    },
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text(
              e.ref.isNotEmpty && faltan ? 'Faltan dígitos: son mínimo 6 (van ${e.ref.length}).' : 'Mínimo 6 dígitos. Cópiala del comprobante o pégala.',
              style: TextStyle(fontSize: 13, color: pal.oscuro(e.ref.isNotEmpty && faltan ? cobRojo : cobSuave)),
            ),
          ),
        ],
      );
    }
    // Dólares en efectivo: los billetes, que tienen que sumar el pago.
    final suma = e.sumaBilletes;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        _ListaCob(children: [
          for (final b in e.valoresBilletes)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Container(
                    width: 64,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(color: cobVerdeT, borderRadius: BorderRadius.circular(8)),
                    child: Text('\$$b', textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.oscuro(cobVerde))),
                  ),
                  const Spacer(),
                  IconButton.outlined(
                    onPressed: (e.billetes[b] ?? 0) > 0
                        ? () {
                            e.billetes[b] = (e.billetes[b] ?? 0) - 1;
                            e.cambio();
                          }
                        : null,
                    icon: const Icon(Icons.remove_rounded),
                  ),
                  SizedBox(
                    width: 44,
                    child: Text('${e.billetes[b] ?? 0}', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta))),
                  ),
                  IconButton.filled(
                    style: IconButton.styleFrom(backgroundColor: cobAzul),
                    onPressed: () {
                      e.billetes[b] = (e.billetes[b] ?? 0) + 1;
                      e.cambio();
                    },
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
            ),
        ]),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text('Suman ${cobUsd(suma)} de ${cobUsd(e.montoNumero)}',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.oscuro((suma - e.montoNumero).abs() < 0.005 && suma > 0 ? cobVerde : cobTexto))),
        ),
      ],
    );
  }

  // ── Paso 6: cómo se reparte el pago entre las facturas elegidas ──
  // 27 oct 2026: solo las elegidas en el paso 2, en el orden en que se tocaron (el del reparto). A la que el pago no
  // le alcanza se queda elegida: si se sube el monto atrás, vuelve a recibir. Con remanente (11 nov 2026) cada una
  // recibe lo que el remanente le cubre, no sobra nada y no hay IVA ni «pagó con descuento»: no entra dinero.

  Widget _pasoReparto() {
    final e = _e;
    final conRem = e.esRemanente;
    final elegidas = [for (final n in e.elegidas) ...e.facturas.where((f) => f.numero == n)];
    final rt = e.repartoConTramos;
    final dg = e.esDesglose ? e.datosDesglose : null;
    final repartido = rt.rep.fold<double>(0, (a, x) => a + x.monto);
    final total = e.paraFacturas;
    final porNumero = {for (final x in rt.rep) x.numero: x.monto};
    final itemPorNumero = {for (final x in rt.rep) x.numero: x};
    final rem = e.remanenteDisponible;
    final leQuedan = rem == null ? 0.0 : r2(rem.disponible - e.totalRemanente);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Container(
          key: conRem ? const ValueKey('cobro_reparto_remanente') : null,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), boxShadow: _sombra),
          child: conRem
              // «Del remanente $T · El cliente tiene $X a favor · le quedan $Y», como la web (sin la barra: no sobra nada).
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Del remanente ${cobUsd(e.totalRemanente)}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.oscuro(cobTinta))),
                    const SizedBox(height: 4),
                    Text(
                      'El cliente tiene ${cobUsd(rem?.disponible ?? 0)} a favor${leQuedan > 0.004 ? ' · le quedan ${cobUsd(leQuedan)}' : ''}',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.oscuro(cobTexto)),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Pagó ${cobUsd(e.totalUsd)}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.oscuro(cobTinta))),
                    if (e.esDesglose && dg != null) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          Pastilla(
                            'USDT ${cobUsd(rt.bolsaUsdt)} (${bolivares(dg.usdtBs)})',
                            fondo: cobDivisaT,
                            letra: cobDivisa,
                          ),
                          Pastilla(
                            'BCV ${cobUsd(rt.bolsaBcv)} (${bolivares(dg.bcvBs)})',
                            fondo: cobBcvT,
                            letra: cobBcv,
                          ),
                        ],
                      ),
                    ],
                    if (e.conIva && e.ivaUsd > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('IVA ${cobUsd(e.ivaUsd)} · para facturas ${cobUsd(total)}', style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave))),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(value: total > 0 ? (repartido / total).clamp(0.0, 1.0) : 0, minHeight: 6, color: cobVerde, backgroundColor: cobLinea),
                      ),
                    ),
                    Text(
                      rt.rep.isEmpty ? 'Todavía no elegiste ninguna factura' : (rt.sobra < 0.005 ? 'Repartido completo' : 'Repartido ${cobUsd(repartido)} · quedan ${cobUsd(rt.sobra)}'),
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.oscuro(rt.rep.isNotEmpty && rt.sobra < 0.005 ? cobVerde : cobTexto)),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 12),
        if (elegidas.isEmpty)
          _AlertaCob(texto: 'No queda ninguna factura elegida.', tono: 'ambar', accion: ('Elegir', () => _saltarA(2)))
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Text(
              conRem
                  ? (elegidas.length > 1
                      ? 'El remanente llena primero la primera factura que elegiste y lo que queda pasa a la siguiente. Puedes cambiar cuánto va a cada una.'
                      : 'Puedes usar menos: cambia cuánto va a la factura.')
                  : (e.esDesglose
                      ? 'Cada factura recibe los bolívares y la tasa que asignaste en el desglose.'
                      : (elegidas.length > 1
                          ? 'El pago llena primero la primera factura que elegiste y lo que sobra pasa a la siguiente. Puedes cambiar cuánto va a cada una.'
                          : 'Puedes cambiar cuánto va a la factura.')),
              style: TextStyle(fontSize: 13.5, color: pal.oscuro(cobSuave), height: 1.4),
            ),
          ),
        for (final f in elegidas)
          _facturaDelReparto(
            f,
            porNumero[f.numero] ?? 0,
            tramo: itemPorNumero[f.numero],
            dg: dg,
          ),
        if (!conRem) ..._casillasDelPago(),
      ],
    );
  }

  void _cambiarMonedaIva(String moneda) {
    if (_e.ivaMoneda == moneda) return;
    final actual = leerMonto(_e.iva);
    if (actual > 0 && _e.tasa > 0) {
      final conv = moneda == 'bs' ? r2(actual * _e.tasa) : r2(actual / _e.tasa);
      final t = formatoMonto(conv);
      _iva.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
      _e.iva = t;
    }
    _e.ivaMoneda = moneda;
    _e.sobrante = null;
    _e.cambio();
  }

  /// El IVA y «pagó con descuento», al pie del reparto: solo cuando entra dinero (con remanente no salen).
  List<Widget> _casillasDelPago() {
    final e = _e;
    if (!e.esBs && e.ivaMoneda == 'bs') e.ivaMoneda = 'usd';
    final repInicial = e.reparto;
    final subtituloIva = !e.conIva && repInicial.sobra >= 0.005
        ? 'Sobran ${cobUsd(repInicial.sobra)} sobre la factura · márcalo si corresponden al IVA.'
        : 'Esa parte se descuenta del pago y no se abona a la factura.';
    final pagado = e.pagado;
    final tope = e.topeElegidas;
    final excedente = r2(pagado - tope);
    final iva16 = r2(pagado * 16 / 116);
    final chipsSug = <(String, double)>[
      if (excedente > 0.005 && excedente < pagado - 0.005) ('Diferencia', excedente),
      if (iva16 > 0.005 && iva16 < pagado - 0.005 && (iva16 - excedente).abs() >= 0.01) ('16 % incluido', iva16),
    ];
    final enBsIva = e.ivaMoneda == 'bs' && e.esBs;
    double enMonedaIva(double usd) => (enBsIva && e.tasa > 0) ? r2(usd * e.tasa) : usd;
    String fmtChipIva(double usd) => (enBsIva && e.tasa > 0) ? bolivares(enMonedaIva(usd)) : cobUsd(usd);
    final notaIva = e.ivaUsd > 0
        ? (enBsIva
            ? 'Equivale a ${cobUsd(e.ivaUsd)} · quedan ${cobUsd(e.paraFacturas)} para facturas.'
            : 'Se descuentan ${cobUsd(e.ivaUsd)} del pago · quedan ${cobUsd(e.paraFacturas)} para facturas.')
        : (enBsIva ? 'Escribe el IVA en bolívares (o cambia a \$).' : 'Escribe el IVA en dólares${e.esBs ? ' (o cambia a Bs)' : ''}.');

    return [
      const SizedBox(height: 6),
      _Casilla(
        valor: e.conIva,
        titulo: 'El pago incluye IVA',
        sub: subtituloIva,
        alCambiar: (v) {
          e.conIva = v;
          if (!v) {
            e.iva = '';
            _iva.clear();
          }
          _editandoIva = v;
          e.sobrante = null;
          e.cambio();
        },
      ),
      if (e.conIva)
        _editandoIva || e.ivaUsd <= 0
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 52,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: cobLinea, width: 1.5)),
                          child: Row(
                            children: [
                              Text(enBsIva ? 'Bs' : r'$', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: pal.oscuro(cobSuave))),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  key: const ValueKey('cobro_iva_input'),
                                  controller: _iva,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                                  decoration: const InputDecoration(border: InputBorder.none, hintText: '0,00'),
                                  onChanged: (t) {
                                    e.iva = t;
                                    e.sobrante = null;
                                    e.cambio();
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (e.esBs) ...[
                        const SizedBox(width: 6),
                        ToggleButtons(
                          isSelected: [!enBsIva, enBsIva],
                          onPressed: (i) => _cambiarMonedaIva(i == 1 ? 'bs' : 'usd'),
                          borderRadius: BorderRadius.circular(12),
                          constraints: const BoxConstraints(minWidth: 40, minHeight: 50),
                          selectedColor: Colors.white,
                          fillColor: cobAzul,
                          color: pal.oscuro(cobTinta),
                          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                          children: const [Text(r'$'), Text('Bs')],
                        ),
                      ],
                      const SizedBox(width: 6),
                      FilledButton(
                        onPressed: () {
                          setState(() => _editandoIva = false);
                          e.sobrante = null;
                          e.cambio();
                        },
                        style: FilledButton.styleFrom(backgroundColor: cobAzul, minimumSize: const Size(0, 50)),
                        child: const Text('Listo'),
                      ),
                    ],
                  ),
                  if (chipsSug.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final (et, usd) in chipsSug)
                            ActionChip(
                              label: Text('$et · ${fmtChipIva(usd)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(cobAzul))),
                              backgroundColor: pal.claro(cobAzulT),
                              side: BorderSide(color: pal.claro(cobLinea)),
                              onPressed: () {
                                final t = formatoMonto(enMonedaIva(usd));
                                _iva.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
                                e.iva = t;
                                e.sobrante = null;
                                e.cambio();
                              },
                            ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4, left: 4, bottom: 4),
                    child: Text(notaIva, style: TextStyle(fontSize: 12.5, color: pal.oscuro(cobSuave))),
                  ),
                ],
              )
            : Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 6),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        'IVA incluido ${cobUsd(e.ivaUsd)}${enBsIva ? ' (${bolivares(leerMonto(e.iva))})' : ''} · ',
                        style: TextStyle(fontSize: 14, color: pal.oscuro(cobTexto)),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => setState(() => _editandoIva = true),
                      child: Text('Cambiar', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.oscuro(cobAzul))),
                    ),
                  ],
                ),
              ),
      if (e.ivaDemasiado) const _AlertaCob(texto: 'El IVA no puede ser todo el pago: a las facturas no les llegaría nada.', tono: 'rojo'),
      _Casilla(
        valor: e.pagoConDescuento,
        titulo: 'El cliente pagó con descuento: avisar a cobranza',
        alCambiar: (v) {
          e.pagoConDescuento = v;
          e.cambio();
        },
      ),
    ];
  }

  /// Una factura del reparto: cuánto recibe y lo que le queda. No se toca entera (ya no se marca aquí), solo sus
  /// enlaces: cambiar el monto (o editar desglose en Bs), quitarla del cobro o ver qué compró.
  Widget _facturaDelReparto(
    FacturaCobro f,
    double monto, {
    ({String numero, double monto, double bcv, double usdt})? tramo,
    DatosDesgloseCobro? dg,
  }) {
    final recibe = monto > 0;
    final queda = r2(f.disponible - monto);
    final editando = !_e.esDesglose && _editando == f.numero;
    final vence = f.diasVencida > 0 ? 'vencida ${f.diasVencida} d' : (f.vence.isEmpty ? '' : 'vence ${cobDiaMes(f.vence)}');
    final chipNeg = _chipNegociacion(f);
    final lnsDesg = dg == null
        ? const <LineaDesgloseCobro>[]
        : [for (final l in dg.lineas) if (l.numero == f.numero && l.bs > 0.004) l];
    final chips = <Widget>[
      if (_e.esMultiCliente && f.clienteNombre.isNotEmpty) Pastilla(f.clienteNombre, fondo: cobAzulT, letra: cobAzul),
      if (chipNeg != null) chipNeg,
      if (_e.esDesglose) ...[
        if (lnsDesg.isNotEmpty)
          for (final l in lnsDesg)
            Pastilla(
              '${bolivares(l.bs)} · ${l.tasa == 'usdt' ? 'USDT' : 'BCV'}',
              fondo: const Color(0xFFEEF1F5),
              letra: cobTexto,
            )
        else if (tramo != null) ...[
          if (tramo.bcv > 0.004 && tramo.usdt > 0.004)
            Pastilla(
              'BCV ${cobUsd(tramo.bcv)} + USDT ${cobUsd(tramo.usdt)}',
              fondo: const Color(0xFFEEF1F5),
              letra: cobTexto,
            )
          else if (tramo.usdt > 0.004)
            const Pastilla('Tasa USDT', fondo: Color(0xFFEEF1F5), letra: cobTexto)
          else if (tramo.bcv > 0.004)
            const Pastilla('Tasa BCV', fondo: Color(0xFFEEF1F5), letra: cobTexto),
        ],
      ],
      ..._chipsDeLaFactura(f),
    ];
    final tonoMonto = recibe ? cobTinta : cobAmbar;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: recibe ? pal.claro(cobAzulT) : pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: recibe ? cobAzul : cobLinea, width: recibe ? 2 : 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(recibe ? Icons.check_box_rounded : Icons.disabled_by_default_rounded, color: pal.oscuro(recibe ? cobAzul : cobAmbar)),
              const SizedBox(width: 10),
              Expanded(child: _numeroYFecha(f, vence)),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(cobUsd(monto), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.oscuro(tonoMonto))),
                  Text(
                    recibe ? (queda > 0.004 ? 'queda ${cobUsd(queda)}' : 'completa') : (_e.esRemanente ? 'el remanente no alcanza' : 'el pago no alcanza'),
                    style: TextStyle(fontSize: 12, color: pal.oscuro(recibe ? cobSuave : cobAmbar)),
                  ),
                ],
              ),
            ],
          ),
          if (chips.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 34),
              child: Wrap(spacing: 6, runSpacing: 4, children: chips),
            ),
          if (editando)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 34),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _montoFactura,
                          autofocus: true,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(prefixText: '\$ ', isDense: true, border: OutlineInputBorder()),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: cobAzul),
                        onPressed: () {
                          _e.ponerMonto(f.numero, _montoFactura.text);
                          setState(() => _editando = null);
                        },
                        child: const Text('Listo'),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Le quedan ${cobUsd(f.disponible)} por cubrir.', style: TextStyle(fontSize: 12.5, color: pal.oscuro(cobSuave))),
                  ),
                ],
              ),
            )
          else
            // En Wrap y no en Row: con la letra grande del teléfono los tres enlaces no caben en una línea.
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: Wrap(
                children: [
                  if (_e.esDesglose)
                    TextButton(
                      onPressed: () => _saltarA(3),
                      child: const Text('Editar desglose en Bs'),
                    )
                  else
                    TextButton(
                      onPressed: () => setState(() {
                        _editando = f.numero;
                        _montoFactura.text = formatoMonto(monto);
                      }),
                      child: const Text('Cambiar monto'),
                    ),
                  TextButton(
                    onPressed: () {
                      _e.quitar(f.numero);
                      _sincronizarCamposDesglose(forzarTodos: true);
                    },
                    child: const Text('Quitar'),
                  ),
                  TextButton(onPressed: () => verFacturaCobro(context, _e, f.numero, contacto: f.contactId), child: const Text('Ver qué compró')),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ── Paso 7: revisar y enviar ──

  Widget _pasoRevisar() {
    final e = _e;
    final rt = e.repartoConTramos;
    final dg = e.esDesglose ? e.datosDesglose : null;
    final rev = e.revision;
    final conRem = e.esRemanente;
    final metodo = metodosCobro.where((m) => m.metodo == e.metodo && m.divisa == e.divisa).firstOrNull;
    final como = conRem ? 'Remanente del cliente' : (e.metodo == 'transferencia' ? 'Transferencia a ${e.banco ?? ''}' : (metodo?.texto ?? ''));
    // Con remanente: de dónde viene (los dos primeros, como la web), sin fecha (la pone el servidor) ni comprobante.
    final vieneDe = conRem ? (e.remanenteDisponible?.origen ?? const <OrigenRemanente>[]).take(2).map((o) => o.texto).where((t) => t.isNotEmpty).join('\n') : '';
    final filas = <(String, String)>[
      ('Cómo pagó', como),
      if (dg != null && dg.usdtBs > 0.005)
        ('Tramo Divisa', '${bolivares(dg.usdtBs)} a USDT ${formatoMonto(dg.tasaUsdt)} (${cobUsd(dg.usdtUsd)})'),
      if (dg != null && dg.bcvBs > 0.005)
        ('Tramo BCV', '${bolivares(dg.bcvBs)} a BCV ${formatoMonto(dg.tasaBcv)} (${cobUsd(dg.bcvUsd)})'),
      if (e.ivaUsd > 0) ('IVA incluido', '${cobUsd(e.ivaUsd)} · no se abona a la factura'),
      if (e.metodo == 'transferencia' || e.esBinance) ('Referencia', e.ref),
      if (!conRem) ('Fecha del pago', cobDiaMes(e.fecha)),
      if (rt.sobra >= 0.005) ('Sobran', '${cobUsd(rt.sobra)} · ${e.sobrante == '1' ? 'a favor del cliente' : 'sin asignar'}'),
      if (vieneDe.isNotEmpty) ('Viene de', vieneDe),
      (
        'Comprobante',
        conRem
            ? 'No lleva: es saldo a favor'
            : (e.fotos.isEmpty && e.editarId != null && e.fotosExistentes > 0
                ? '${e.fotosExistentes} comprobante${e.fotosExistentes == 1 ? '' : 's'} actual${e.fotosExistentes == 1 ? '' : 'es'}'
                : '${e.fotos.length} foto${e.fotos.length == 1 ? '' : 's'}'),
      ),
      if (e.pagoConDescuento && !conRem) ('Aviso', 'Pagó con descuento'),
      if (rev != null && aTexto(rev['vendedor']).isNotEmpty) ('Comisiona', aTexto(rev['vendedor'])),
    ];
    final facPorNum = {for (final f in e.facturas) f.numero: f};
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), boxShadow: _sombra),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                e.esMultiCliente ? '${e.clientes.length} clientes' : (e.cliente?.nombre ?? ''),
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta)),
              ),
              if (e.esMultiCliente) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final cli in e.clientes)
                      Pastilla(cli.nombre, fondo: cobFondo, letra: cobTexto),
                  ],
                ),
              ],
              const SizedBox(height: 2),
              Text(cobUsd(e.pagado), style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: pal.oscuro(cobTinta), fontFeatures: const [FontFeature.tabularFigures()])),
              if (e.esBs)
                Text(
                  dg != null
                      ? '${bolivares(e.montoNumero)} · Desglose BCV + USDT'
                      : '${bolivares(e.montoNumero)} · ${(e.tasaTipo ?? '').toUpperCase()} ${formatoMonto(e.tasa)}',
                  style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave)),
                ),
              const Divider(height: 22),
              for (final f in filas)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 118, child: Text(f.$1, style: TextStyle(fontSize: 13.5, color: pal.oscuro(cobSuave)))),
                      Expanded(child: Text(f.$2, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.oscuro(f.$1 == 'Aviso' ? cobAmbar : cobTinta)))),
                    ],
                  ),
                ),
              const Divider(height: 22),
              for (final x in rt.rep)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Factura ${x.numero}', style: TextStyle(fontSize: 14, color: pal.oscuro(cobTexto))),
                            if (dg != null && (x.bcv > 0.004 || x.usdt > 0.004))
                              Text(
                                x.bcv > 0.004 && x.usdt > 0.004
                                    ? 'BCV ${cobUsd(x.bcv)} · USDT ${cobUsd(x.usdt)}'
                                    : (x.usdt > 0.004 ? 'Tasa USDT' : 'Tasa BCV'),
                                style: TextStyle(fontSize: 12, color: pal.oscuro(cobSuave)),
                              ),
                            if (e.esMultiCliente && (facPorNum[x.numero]?.clienteNombre.isNotEmpty ?? false))
                              Text(facPorNum[x.numero]!.clienteNombre, style: TextStyle(fontSize: 12, color: pal.oscuro(cobSuave))),
                          ],
                        ),
                      ),
                      Text(cobUsd(x.monto), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta))),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _nota,
          minLines: 2,
          maxLines: 4,
          maxLength: 500,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (t) => e.nota = t,
          decoration: InputDecoration(
            labelText: 'Nota para cobranza (opcional)',
            filled: true,
            fillColor: pal.tarjeta,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        if (e.revisando) const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))
        else ...[
          for (final err in e.errores.entries)
            _AlertaCob(
              texto: err.value,
              tono: 'rojo',
              accion: (pasoDelError[err.key] ?? 7) < 7 ? ('Corregir', () => _saltarA(pasoDelError[err.key]!)) : null,
            ),
          if (rev != null && e.errores.isEmpty) ...[
            for (final b in (rev['bloqueos'] is List ? rev['bloqueos'] as List : const [])) _AlertaCob(texto: aTexto(b), tono: 'rojo'),
            for (final a in (rev['avisos'] is List ? rev['avisos'] as List : const [])) _AlertaCob(texto: aTexto(a), tono: 'ambar'),
            if ((rev['bloqueos'] is! List || (rev['bloqueos'] as List).isEmpty) && (rev['avisos'] is! List || (rev['avisos'] as List).isEmpty) && rev['sin_red'] != true)
              const _AlertaCob(texto: 'Todo en orden. Cobranza lo verá así.', tono: 'verde'),
          ],
          if (e.errores.isNotEmpty)
            Align(alignment: Alignment.centerRight, child: TextButton(onPressed: e.revisar, child: const Text('Revisar otra vez'))),
        ],
      ],
    );
  }
}

const _sombra = [BoxShadow(color: Color(0x0D0F172A), blurRadius: 2, offset: Offset(0, 1)), BoxShadow(color: Color(0x0F0F172A), blurRadius: 14, offset: Offset(0, 4))];

/// La pantalla de «enviado»: el número del cobro, a quién se avisó y dónde quedó la ficha.
class _Enviado extends StatelessWidget {
  const _Enviado({required this.e, required this.r, required this.alOtro, required this.alNuevo, required this.alMisCobros});

  final CobroEstado e;
  final Map<String, dynamic> r;
  final VoidCallback alOtro;
  final VoidCallback alNuevo;
  final VoidCallback alMisCobros;

  @override
  Widget build(BuildContext context) {
    final ficha = aMapa(r['ficha']);
    final en = aMapa(r['ficha_en']);
    final editado = aBool(r['editado']);
    final encolado = aBool(r['_encolado_offline']);
    final avisados = aInt(r['avisados']);
    final linea = encolado
        ? 'Quedó guardado en tu teléfono sin conexión.'
        : (editado
            ? (aTexto(r['msg']).isEmpty ? 'Se guardó la corrección y se avisó a cobranza.' : aTexto(r['msg']))
            : (avisados > 0
                ? 'Se avisó a cobranza ($avisados ${avisados == 1 ? 'persona' : 'personas'}).'
                : (aBool(r['ya_estaba'])
                    ? 'Ya estaba registrado: no se duplicó.'
                    : (aBool(en['grupo']) ? 'Ya lo ven los del grupo.' : 'Ninguna regla avisa a cobranza todavía: avísale tú.'))));
    final donde = encolado
        ? 'Apenas regrese el internet, la app lo subirá automáticamente con sus comprobantes y publicará su ficha.'
        : (editado
            ? 'Volvió a estado Registrado para que cobranza lo verifique de nuevo.'
            : (aBool(en['grupo'])
                ? 'La ficha quedó en el grupo «${aTexto(en['nombre'])}»: ahí todos ven cuándo lo verifican y lo procesan, y pueden comentarlo.'
                : 'La ficha quedó en tu chat «Tú»: ahí ves cuándo lo verifican y lo procesan.'));
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 40, 20, 20),
            children: [
              Center(
                child: Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(color: encolado ? cobAmbarT : cobVerdeT, shape: BoxShape.circle),
                  child: Icon(
                    encolado ? Icons.schedule_send_rounded : Icons.check_rounded,
                    size: 50,
                    color: pal.oscuro(encolado ? cobAmbar : cobVerde),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                encolado
                    ? 'Cobro guardado sin conexión'
                    : (editado ? 'Cobro #${aInt(r['id'])} corregido' : 'Cobro #${aInt(r['id'])} enviado'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: pal.oscuro(cobTinta)),
              ),
              const SizedBox(height: 6),
              Text(linea, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: pal.oscuro(cobTexto))),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), boxShadow: _sombra),
                child: Column(
                  children: [
                    Text(cobUsd(aNum(ficha['total_usd'])), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: pal.oscuro(cobTinta))),
                    Text(
                      etiquetaClientesCobro(
                        leerClientesCobro(ficha['clientes']).isNotEmpty
                            ? leerClientesCobro(ficha['clientes'])
                            : [for (final c in e.clientes) (id: c.id, nombre: c.nombre)],
                        aTexto(aMapa(ficha['cliente'])['nombre']),
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, color: pal.oscuro(cobSuave)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(donde, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: pal.oscuro(cobSuave), height: 1.4)),
              if (!editado) ...[
                const SizedBox(height: 18),
                _ListaCob(children: [
                  if (encolado && e.ultimoCobroOffline != null)
                    _FilaCob(
                      icono: Icons.picture_as_pdf_rounded,
                      titulo: 'Compartir recibo PDF provisional',
                      sub: 'Enviar comprobante al cliente sin conexión',
                      alTocar: () async {
                        final err = await PdfComprobanteOffline.compartirCobro(e.ultimoCobroOffline!);
                        if (err != null && context.mounted) {
                          avisoCorto(context, err, mal: true);
                        }
                      },
                    ),
                  if (e.cliente != null)
                    _FilaCob(
                      icono: Icons.replay_rounded,
                      titulo: e.esMultiCliente ? 'Otro de estos clientes' : 'Otro de este cliente',
                      sub: e.etiquetaClientes,
                      alTocar: alOtro,
                    ),
                  _FilaCob(icono: Icons.history_rounded, titulo: 'Mis cobros', sub: 'Lo que has registrado y en qué va', alTocar: alMisCobros),
                ]),
              ],
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: cobLinea))),
          child: Row(
            children: [
              Expanded(
                child: _BotonCob(
                  texto: 'Listo',
                  secundario: !editado,
                  alTocar: () => Navigator.of(context).pop(editado && r['cobro'] is Map ? aMapa(r['cobro']) : null),
                ),
              ),
              if (!editado) ...[
                const SizedBox(width: 8),
                Expanded(child: _BotonCob(texto: 'Nuevo cobro', alTocar: alNuevo)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// ── Piezas ──

class _BotonCob extends StatelessWidget {
  const _BotonCob({required this.texto, required this.alTocar, this.secundario = false, this.icono, this.extra});

  final String texto;
  final VoidCallback? alTocar;
  final bool secundario;
  final IconData? icono;
  final String? extra;

  @override
  Widget build(BuildContext context) {
    final apagado = alTocar == null;
    final fondo = apagado ? const Color(0xFFD9DFE8) : (secundario ? Colors.white : cobAzul);
    final letra = apagado ? const Color(0xFF76839A) : (secundario ? cobAzul : Colors.white);
    final rotulo = Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: pal.oscuro(letra)));
    return Material(
      color: pal.claro(fondo),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: secundario && !apagado ? const BorderSide(color: cobLineaF, width: 1.5) : BorderSide.none),
      elevation: !apagado && !secundario ? 2 : 0,
      shadowColor: const Color(0x4D00286A),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: alTocar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 50),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icono != null) ...[Icon(icono, color: pal.oscuro(letra), size: 20), const SizedBox(width: 8)],
                // Con dato, el que cede es el dato: el texto es «Siguiente» y tiene que leerse entero.
                if (extra == null) Flexible(child: rotulo) else rotulo,
                if (extra != null) ...[
                  const SizedBox(width: 12),
                  Container(width: 1, height: 22, color: pal.claro(Color(0x47FFFFFF))),
                  const SizedBox(width: 12),
                  // «2 facturas · $1.250,00» (27 oct 2026) puede no caber junto a «Siguiente»: se corta con «…».
                  Flexible(
                    child: Text(extra!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: pal.oscuro(letra), fontFeatures: const [FontFeature.tabularFigures()])),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ListaCob extends StatelessWidget {
  const _ListaCob({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), boxShadow: _sombra),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: cobLinea),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _FilaCob extends StatelessWidget {
  const _FilaCob({required this.icono, required this.titulo, required this.sub, required this.alTocar});

  final IconData icono;
  final String titulo;
  final String sub;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: cobAzulT, borderRadius: BorderRadius.circular(11)),
                child: Icon(icono, color: pal.oscuro(cobAzul), size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: pal.oscuro(cobTinta))),
                    Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave))),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Color(0xFF9AA6B8)),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilaCliente extends StatelessWidget {
  const _FilaCliente({required this.c, required this.alTocar, this.marcado = false});

  final ClienteCobro c;
  final VoidCallback alTocar;
  final bool marcado;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: marcado ? pal.claro(cobAzulT) : Colors.transparent,
      child: InkWell(
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: marcado ? cobAzul : cobAzulT, shape: BoxShape.circle),
                child: marcado
                    ? const Icon(Icons.check_rounded, size: 20, color: Colors.white)
                    : Text(inicialesDe(c.nombre), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.oscuro(cobAzul))),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: pal.oscuro(cobTinta))),
                    if (c.sub.isNotEmpty) Text(c.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave))),
                    if (c.enRevision > 0)
                      Text('${cobUsd(c.enRevision)} en revisión', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.oscuro(cobAmbar))),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: c.deuda > 0.01
                    ? [
                        Text(cobUsd(c.deuda), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta), fontFeatures: [FontFeature.tabularFigures()])),
                        Text('debe', style: TextStyle(fontSize: 12, color: pal.oscuro(cobSuave))),
                      ]
                    : [Text('Al día', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.oscuro(cobVerde)))],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.texto, required this.icono, required this.activa, required this.alTocar});

  final String texto;
  final IconData icono;
  final bool activa;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: activa ? cobAzulT : pal.tarjeta,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: activa ? cobAzul : cobLinea, width: activa ? 2 : 1.5)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: alTocar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: activa ? cobAzul : cobFondo, borderRadius: BorderRadius.circular(10)),
                  child: Icon(icono, size: 19, color: pal.oscuro(activa ? Colors.white : cobTexto)),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(texto, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.oscuro(cobTinta), height: 1.25))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// «Usar remanente» (11 nov 2026, `.cob-tile-rem` de la web): de primero entre los métodos y a lo ancho, con lo que
/// el cliente tiene disponible a la derecha. Solo sale a quien tiene remanente.
class _TileRemanente extends StatelessWidget {
  const _TileRemanente({required this.disponible, required this.activa, required this.alTocar});

  final double disponible;
  final bool activa;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const ValueKey('cobro_usar_remanente'),
      color: activa ? cobAzulT : pal.tarjeta,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: activa ? cobAzul : cobLinea, width: activa ? 2 : 1.5)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: alTocar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: activa ? cobAzul : cobFondo, borderRadius: BorderRadius.circular(10)),
                  child: Icon(Icons.account_balance_wallet_rounded, size: 19, color: pal.oscuro(activa ? Colors.white : cobTexto)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Usar remanente', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.oscuro(cobTinta), height: 1.25)),
                      Text('Saldo a favor del cliente', style: TextStyle(fontSize: 12.5, color: pal.oscuro(cobSuave), height: 1.25)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(cobUsd(disponible),
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: pal.oscuro(cobVerde), fontFeatures: const [FontFeature.tabularFigures()])),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// «Mis cobros» en la cabecera del primer paso (11 nov 2026, `.cob-head-mis`): siempre a la vista, sin empujar la lista
/// de clientes.
class _BotonMisCobros extends StatelessWidget {
  const _BotonMisCobros({required this.alTocar});

  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const ValueKey('cobro_mis_cobros'),
      color: pal.claro(cobAzulT),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: alTocar,
        child: SizedBox(
          height: 40,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.history_rounded, size: 18, color: pal.oscuro(cobAzul)),
                const SizedBox(width: 6),
                Text('Mis cobros', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.oscuro(cobAzul))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Segmento extends StatelessWidget {
  const _Segmento({required this.opciones, required this.actual, required this.alElegir});

  /// clave, texto, el dato de debajo y si se puede elegir.
  final List<(String, String, String, bool)> opciones;
  final String actual;
  final ValueChanged<String> alElegir;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: pal.claro(Color(0xFFE7EBF2)), borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          for (final o in opciones)
            Expanded(
              child: Opacity(
                opacity: o.$4 ? 1 : 0.45,
                child: GestureDetector(
                  onTap: o.$4 ? () => alElegir(o.$1) : null,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    constraints: const BoxConstraints(minHeight: 46),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: o.$1 == actual ? pal.tarjeta : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: o.$1 == actual ? const [BoxShadow(color: Color(0x140F172A), blurRadius: 8, offset: Offset(0, 2))] : null,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(o.$2, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.oscuro(o.$1 == actual ? cobAzul : cobTexto))),
                        if (o.$3.isNotEmpty) Text(o.$3, style: TextStyle(fontSize: 11.5, color: pal.oscuro(cobSuave))),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Casilla extends StatelessWidget {
  const _Casilla({required this.valor, required this.titulo, required this.alCambiar, this.sub});

  final bool valor;
  final String titulo;
  final String? sub;
  final ValueChanged<bool> alCambiar;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => alCambiar(!valor),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(valor ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, color: pal.oscuro(valor ? cobAzul : cobLineaF)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titulo, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: pal.oscuro(cobTinta))),
                  if (sub != null) Text(sub!, style: TextStyle(fontSize: 12.5, color: pal.oscuro(cobSuave))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AlertaCob extends StatelessWidget {
  const _AlertaCob({required this.texto, required this.tono, this.accion});

  final String texto;

  /// `rojo`, `ambar` o `verde`.
  final String tono;
  final (String, VoidCallback)? accion;

  @override
  Widget build(BuildContext context) {
    final (fondo, letra) = switch (tono) {
      'rojo' => (cobRojoT, cobRojo),
      'verde' => (cobVerdeT, cobVerde),
      _ => (cobAmbarT, cobAmbar),
    };
    final a = accion;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Expanded(child: Text(texto, style: TextStyle(fontSize: 13.5, color: pal.oscuro(letra), fontWeight: FontWeight.w600, height: 1.35))),
          if (a != null) TextButton(onPressed: a.$2, child: Text(a.$1, style: TextStyle(color: pal.oscuro(letra), fontWeight: FontWeight.w800))),
        ],
      ),
    );
  }
}

/// «Se vendió en divisa: se cobra en divisa, o en bolívares a la tasa USDT» / «Se vendió a BCV: …» (27 oct 2026), del
/// color de la etiqueta de la factura. Los textos son los de `chat-cobro.js`.
class _AvisoNegociacion extends StatelessWidget {
  const _AvisoNegociacion({required this.moneda});

  /// `'divisa'`, `'bcv'`, `'mixta'` o `'mezcla'`.
  final String moneda;

  @override
  Widget build(BuildContext context) {
    final esMezcla = moneda == 'mezcla';
    final mixta = moneda == 'mixta';
    final divisa = moneda == 'divisa' || mixta;
    final fondo = esMezcla ? cobAzulT : (divisa ? cobDivisaT : cobBcvT);
    final letra = pal.oscuro(esMezcla ? cobAzul : (divisa ? cobDivisa : cobBcv));
    const negrita = TextStyle(fontWeight: FontWeight.w800);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 18, color: letra),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: esMezcla
                    ? const [
                        TextSpan(text: 'Seleccionaste facturas en '),
                        TextSpan(text: 'Divisa', style: negrita),
                        TextSpan(text: ' y a '),
                        TextSpan(text: 'BCV', style: negrita),
                        TextSpan(text: ': se cobra en bolívares usando '),
                        TextSpan(text: 'Desglose de pago', style: negrita),
                        TextSpan(text: ' (tramo a tasa USDT + tramo a tasa BCV).'),
                      ]
                    : (mixta
                        ? const [
                            TextSpan(text: 'Factura de '),
                            TextSpan(text: 'pago múltiple (BCV + Divisa)', style: negrita),
                            TextSpan(text: ': puedes cobrar un tramo o activar '),
                            TextSpan(text: 'Desglose de pago', style: negrita),
                            TextSpan(text: ' para cubrir ambos en un único pago en Bs.'),
                          ]
                        : (divisa
                            ? const [
                                TextSpan(text: 'Se vendió '),
                                TextSpan(text: 'en divisa', style: negrita),
                                TextSpan(text: ': se cobra en divisa, o en bolívares a la tasa USDT.'),
                              ]
                            : const [
                                TextSpan(text: 'Se vendió '),
                                TextSpan(text: 'a BCV', style: negrita),
                                TextSpan(text: ': se cobra en bolívares, por transferencia a un banco nacional o en efectivo.'),
                              ])),
              ),
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: letra, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

class _TituloCob extends StatelessWidget {
  const _TituloCob(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Text(texto, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(cobSuave), letterSpacing: 0.2)),
    );
  }
}

class _VacioCob extends StatelessWidget {
  const _VacioCob({required this.texto, this.grande = false});

  final String texto;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(24, grande ? 60 : 24, 24, 24),
      child: Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, color: pal.oscuro(cobSuave), height: 1.4)),
    );
  }
}
