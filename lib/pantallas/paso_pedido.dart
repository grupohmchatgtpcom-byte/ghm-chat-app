import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/cache_offline.dart';
import '../api/predespacho_offline.dart';
import '../modelos/fichas.dart';
import '../modelos/notificacion.dart' show AbreAviso, devolucionDelEnlace;
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import '../ui/firma.dart';
import '../ui/reportar_problema_predespacho.dart';
import '../ui/zona_fotos.dart';
import 'devolucion_factura.dart';
import 'ficha_pedido.dart';
import 'proceso_devoluciones.dart';
import 'proceso_traslado.dart' show Recuadro;
import 'visor_imagenes.dart';

/// Los pasos del pedido que se hacen con su pantalla. «Facturar» abre el POS: no está aquí. [verificarNegociacion] es la
/// «Verificación de negociación» (7 nov 2026), entre el gerente y facturación; [verificar] es la de logística.
enum PasoPedido { autorizar, verificarNegociacion, reenviarPredespacho, apartar, verificar, devolverPredespacho, ruta, entregar }

/// Un paso del pedido, como la hoja de «Proceso de facturación» de la web (`chat/proceso.blade.php`): los datos salen de
/// `mi-panel/proceso/{id}` (los únicos que traen el número de cada línea, los choferes y la carta de mora) y cada botón
/// llama al MISMO método del servidor que la web. El predespacho y la entrega van con su foto, obligatoria, por la
/// puerta de `mi-panel/proceso/{id}/apartar|entregar`.
class PasoPedidoPantalla extends StatefulWidget {
  const PasoPedidoPantalla({
    super.key,
    required this.api,
    required this.paso,
    required this.pedidoId,
    required this.folio,
    this.pedido = const {},
    this.maxPredespacho = 20,
    this.maxFactura = 3,
    this.maxProblema = maxFotosProblemaDefault,
    this.motivosProblema = motivosProblemaDefault,
    this.alAprobarSalida,
  });

  final Api api;
  final PasoPedido paso;
  final int pedidoId;
  final String folio;

  /// La ficha del chat, si se abrió desde ella: dirección y chofer de la entrega.
  final Map<String, dynamic> pedido;
  final int maxPredespacho;
  final int maxFactura;
  final int maxProblema;
  final Map<String, String> motivosProblema;

  /// Verificado y aprobado, no al devolverlo al almacén: lo que sigue. Sin esto, se avisa y se vuelve.
  final VoidCallback? alAprobarSalida;

  @override
  State<PasoPedidoPantalla> createState() => _PasoPedidoPantallaState();
}

class _PasoPedidoPantallaState extends State<PasoPedidoPantalla> {
  Map<String, dynamic>? _d;
  String? _error;
  bool _ocupado = false;
  double _progreso = 0;

  /// Lo marcado en cada línea: apartado o correcto. Y la nota de lo que no cuadra.
  final _marcas = <int, bool>{};
  final _notasLinea = <int, TextEditingController>{};
  final _notas = TextEditingController();
  final _motivoDenegar = TextEditingController();
  final _motivoCarta = TextEditingController();
  final _direccion = TextEditingController();
  final _firma = FirmaControl();
  final _fotos = <File>[];

  /// La foto de la factura del predespacho, aparte de las de los productos: va en su propio campo y es una sola.
  final _factura = <File>[];

  /// La de la factura firmada por el cliente, al entregar en Predespacho lo que se retira en oficina: una sola, aparte.
  final _firmada = <File>[];
  bool _denegando = false;

  /// La verificación de negociación rechazada: el primer toque abre el motivo, que es obligatorio.
  bool _rechazando = false;
  final _motivoRechazo = TextEditingController();
  int? _chofer;
  PredespachoPendiente? _predespachoOffline;

  int get _uidCola {
    final u = widget.api.cacheOffline?.usuarioActual ?? 0;
    return u > 0 ? u : (ColaPredespachoOffline.enModoPrueba ? 1 : 0);
  }

  AlmacenLocal? get _localCola => widget.api.cacheOffline?.almacen;

  /// Cuántas caben, como `FotosDelPedido::MAXIMOS`. La entrega en Predespacho admite las 10 del servidor.
  static const _maxEntrega = 4;
  static const _maxEntregaPredespacho = 10;

  @override
  void initState() {
    super.initState();
    _motivoCarta.addListener(() => setState(() {}));
    _cargar();
  }

  @override
  void dispose() {
    for (final c in _notasLinea.values) {
      c.dispose();
    }
    _notas.dispose();
    _motivoDenegar.dispose();
    _motivoRechazo.dispose();
    _motivoCarta.dispose();
    _direccion.dispose();
    _firma.dispose();
    super.dispose();
  }

  void _aplicarDetalle(Map<String, dynamic> r) {
    for (final l in aListaDeMapas(r['lineas'])) {
      final id = aInt(l['id']);
      _marcas[id] = widget.paso == PasoPedido.apartar ? aBool(l['apartado']) : aBool(l['ok']);
      _notasLinea[id] ??= TextEditingController(text: txt(l, 'nota'));
    }
    if (widget.paso == PasoPedido.ruta) {
      // Desde el 26 oct 2026 el servidor da la ubicación GUARDADA (`entrega`), o ninguna y entonces se pide la de
      // Google Maps: la fiscal ya no vale para salir en ruta (`App\Pedidos\Entrega::alPonerEnRuta`).
      _direccion.text = r.containsKey('entrega')
          ? txt(aMapa(r['entrega']), 'guardada')
          : (txt(r, 'direccion').isNotEmpty ? txt(r, 'direccion') : txt(widget.pedido, 'direccion'));
    }
    _d = r;
    _aplicarPredespachoOffline();
  }

  void _aplicarPredespachoOffline() {
    if (widget.paso != PasoPedido.apartar || _uidCola <= 0) return;
    final pend = ColaPredespachoOffline.instancia.buscar(
      _uidCola,
      esTraslado: false,
      entidadId: widget.pedidoId,
    );
    _predespachoOffline = pend;
    if (pend == null) return;
    for (final e in pend.marcas.entries) {
      if (_marcas.containsKey(e.key)) _marcas[e.key] = e.value;
    }
    if (pend.notas.isNotEmpty && _notas.text.trim().isEmpty) {
      _notas.text = pend.notas;
    }
    if (_factura.isEmpty && pend.fotosFactura.isNotEmpty) {
      for (final p in pend.fotosFactura) {
        final f = File(p);
        if (f.existsSync()) _factura.add(f);
      }
    }
    if (_fotos.isEmpty && pend.fotosProductos.isNotEmpty) {
      for (final p in pend.fotosProductos) {
        final f = File(p);
        if (f.existsSync()) _fotos.add(f);
      }
    }
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    if (widget.paso == PasoPedido.apartar && _uidCola > 0) {
      await ColaPredespachoOffline.instancia.cargar(_uidCola, local: _localCola);
    }
    final ruta = '/mi-panel/proceso/${widget.pedidoId}';
    if (_d == null) {
      final cache = await widget.api.leerCache(ruta);
      if (cache != null && mounted && _d == null) {
        setState(() => _aplicarDetalle(cache));
      }
    }
    try {
      final r = exigirExito(await widget.api.get(ruta));
      if (!mounted) return;
      setState(() => _aplicarDetalle(r));
    } on ApiError catch (e) {
      if (!mounted) return;
      if (_d == null) {
        setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
      } else if (!e.sinRed) {
        avisoCorto(context, e.mensaje, mal: true);
      }
    }
  }

  List<Map<String, dynamic>> get _lineas => aListaDeMapas(_d?['lineas']);

  /// Un pedido de material POP: no lo lleva un chofer, se le entrega al vendedor que lo pidió y él lo marca entregado
  /// (26 oct 2026, `App\Pedidos\Entrega`). Lo dicen el detalle (`pop_vendedor`), la lista (`tipo`) o la ficha (`pop`).
  bool get _esPop => txt(_d ?? const {}, 'pop_vendedor').isNotEmpty || txt(widget.pedido, 'tipo') == 'pop' || aBool(widget.pedido['pop']);

  /// Contado oficina (6 nov 2026): el cliente lo retira, así que no lleva ruta y aprobar la verificación lo deja entregado.
  bool get _oficina => aBool(_d?['oficina']) || aBool(widget.pedido['oficina']);

  /// El que ya estaba Verificado cuando esto salió: se entrega por su puerta. Si ya iba en una ruta, sigue con ella.
  /// Y desde el 7 nov 2026, el ya facturado: se entrega en Predespacho ([_entregaEnPredespacho]).
  bool get _entregaEnOficina => _oficina && (txt(_d ?? const {}, 'status') == 'verificado' || _entregaEnPredespacho);

  /// Lo que se retira en oficina, ya facturado (7 nov 2026, `RetiroEnOficina`): sin Verificación ni ruta, el almacén lo
  /// entrega en Predespacho con la foto de la entrega y la de la factura firmada por el cliente, y pasa a Entregadas.
  bool get _entregaEnPredespacho => _oficina && txt(_d ?? const {}, 'status') == 'processed';

  bool get _esComodato => txt(_d ?? const {}, 'tipo') == 'comodato' || txt(widget.pedido, 'tipo') == 'comodato' || aBool(_d?['comodato']) || aBool(widget.pedido['comodato']);

  bool get _conFirmada => _entregaEnPredespacho || _esComodato || aBool(_d?['con_firmada']) || aBool(widget.pedido['con_firmada']);

  /// Crédito oficina (7 nov 2026): no lo aprueba el gerente, sino Dirección. Lo dicen el detalle o la fila de la lista.
  bool get _creditoOficina => aBool(_d?['credito_oficina']) || aBool(widget.pedido['credito_oficina']);

  String get _titulo => switch (widget.paso) {
        PasoPedido.autorizar => _creditoOficina ? 'Aprobar · Dirección' : 'Aprobar',
        PasoPedido.verificarNegociacion => 'Verificación de negociación',
        PasoPedido.reenviarPredespacho => 'Problema de almacén',
        PasoPedido.apartar => 'Predespacho',
        PasoPedido.verificar => 'Verificación',
        PasoPedido.devolverPredespacho => 'Devolver a predespacho',
        PasoPedido.ruta => _esPop ? 'Entregar al vendedor' : 'Asignar chofer',
        PasoPedido.entregar => _entregaEnOficina ? 'Entrega en oficina' : 'Entrega',
      };

  /// El paso hecho: el aviso del servidor y de vuelta a la ficha, que se pone al día.
  Future<void> _hacer(Future<Map<String, dynamic>> Function() pedir, {bool cerrar = true, VoidCallback? alLograr}) async {
    if (_ocupado) return;
    setState(() {
      _ocupado = true;
      _progreso = 0;
    });
    try {
      final r = exigirExito(await pedir());
      if (!mounted) return;
      // Quien sigue en otra pantalla lo dice ahí, y el aviso le taparía lo que hay que elegir.
      if (alLograr == null) avisoCorto(context, aTexto(r['msg']).isEmpty ? 'Listo.' : aTexto(r['msg']));
      alLograr?.call();
      if (cerrar) {
        Navigator.of(context).pop(true);
        return;
      }
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? '${e.avisoCorto}: no se guardó. Inténtalo de nuevo.' : e.mensaje, mal: true);
    }
    if (mounted) setState(() => _ocupado = false);
  }

  String _lineasJson() {
    final m = <String, dynamic>{};
    for (final l in _lineas) {
      final id = aInt(l['id']);
      final on = _marcas[id] ?? false;
      m['$id'] = widget.paso == PasoPedido.apartar ? {'apartado': on ? 1 : 0} : {'ok': on ? 1 : 0, 'nota': on ? '' : (_notasLinea[id]?.text.trim() ?? '')};
    }
    return jsonEncode(m);
  }

  int get _marcadas => _lineas.where((l) => _marcas[aInt(l['id'])] ?? false).length;

  // ── Los botones de cada paso ──

  Future<void> _aprobar() async {
    final carta = aMapa(_d?['carta']);
    final campos = <String, String>{};
    if (carta.isNotEmpty) {
      final motivo = _motivoCarta.text.trim();
      if (motivo.length < aInt(carta['motivo_min'])) {
        avisoCorto(context, 'Escribe el motivo por el que autorizas este pedido: va en la carta.', mal: true);
        return;
      }
      final firma = await _firma.comoDataUrl();
      if (!mounted) return;
      if (firma == null) {
        avisoCorto(context, 'Falta tu firma en el recuadro de la carta.', mal: true);
        return;
      }
      campos['carta_motivo'] = motivo;
      campos['carta_firma'] = firma;
    }
    await _hacer(() => widget.api.post('/sales-order/${widget.pedidoId}/authorize', campos));
  }

  Future<void> _denegar() async {
    if (!_denegando) {
      setState(() => _denegando = true);
      return;
    }
    await _hacer(() => widget.api.post('/sales-order/${widget.pedidoId}/deny', {'motivo': _motivoDenegar.text.trim()}));
  }

  /// La negociación y la nota están bien: el pedido pasa a facturación (`SalesOrderController::verificarNegociacion`).
  Future<void> _aprobarNegociacion() => _hacer(() => widget.api.post('/sales-order/${widget.pedidoId}/verificar-negociacion'));

  /// Rechazada: el pedido queda denegado y el vendedor lo monta de nuevo, así que el motivo es obligatorio.
  Future<void> _rechazarNegociacion() async {
    if (!_rechazando) {
      setState(() => _rechazando = true);
      return;
    }
    final motivo = _motivoRechazo.text.trim();
    if (motivo.length < 3) {
      avisoCorto(context, 'Escribe el motivo del rechazo: el vendedor lo necesita para montarlo de nuevo.', mal: true);
      return;
    }
    await _hacer(() => widget.api.post('/sales-order/${widget.pedidoId}/rechazar-negociacion', {'motivo': motivo}));
  }

  Future<void> _reenviarPredespacho() =>
      _hacer(() => widget.api.post('/mi-panel/proceso/${widget.pedidoId}/reenviar-predespacho', {'notas': _notas.text.trim()}));

  Future<void> _guardarPredespachoLocal({required bool confirmar}) async {
    final uid = _uidCola;
    if (uid <= 0) return;
    final clave = PredespachoPendiente.armarClave(esTraslado: false, entidadId: widget.pedidoId);
    final facCopiadas = await ColaPredespachoOffline.instancia.copiarFotos(
      uid,
      clave: clave,
      prefijo: 'fac',
      archivos: _factura,
    );
    final prodCopiadas = await ColaPredespachoOffline.instancia.copiarFotos(
      uid,
      clave: clave,
      prefijo: 'prod',
      archivos: _fotos,
    );
    final ahora = DateTime.now();
    final item = await ColaPredespachoOffline.instancia.encolar(
      PredespachoPendiente(
        usuarioId: uid,
        esTraslado: false,
        entidadId: widget.pedidoId,
        folio: widget.folio,
        clienteODestino: txt(_d ?? widget.pedido, 'cliente'),
        confirmar: confirmar,
        marcas: Map<int, bool>.from(_marcas),
        lineasJson: _lineasJson(),
        notas: _notas.text.trim(),
        fotosFactura: facCopiadas,
        fotosProductos: prodCopiadas,
        timestampMs: ahora.millisecondsSinceEpoch,
        creadoEnIso: ahora.toIso8601String(),
      ),
      local: _localCola,
    );
    _predespachoOffline = item;
  }

  Future<void> _guardarAvance() async {
    if (_ocupado) return;
    setState(() {
      _ocupado = true;
      _progreso = 0;
    });
    try {
      final r = exigirExito(await widget.api.post(
        '/sales-order/${widget.pedidoId}/apartar',
        {'lineas': _lineasJson(), 'notas': _notas.text.trim(), 'confirmar': '0'},
      ));
      if (_uidCola > 0 && _factura.isEmpty && _fotos.isEmpty) {
        await ColaPredespachoOffline.instancia.eliminar(
          _uidCola,
          esTraslado: false,
          entidadId: widget.pedidoId,
          local: _localCola,
        );
        _predespachoOffline = null;
      } else if (_uidCola > 0 && (_factura.isNotEmpty || _fotos.isNotEmpty)) {
        await _guardarPredespachoLocal(confirmar: false);
      }
      if (mounted) {
        avisoCorto(context, aTexto(r['msg']).isEmpty ? 'Avance guardado.' : aTexto(r['msg']));
      }
    } on ApiError catch (e) {
      if (e.sinRed && _uidCola > 0) {
        await _guardarPredespachoLocal(confirmar: false);
        if (mounted) {
          setState(() {});
          avisoCorto(context, '💾 Avance de predespacho guardado sin conexión en el teléfono.');
        }
      } else if (mounted) {
        avisoCorto(context, e.sinRed ? '${e.avisoCorto}: no se guardó.' : e.mensaje, mal: true);
      }
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _confirmarApartado() async {
    final faltan = _lineas.length - _marcadas;
    if (faltan > 0) {
      avisoCorto(context, 'Faltan $faltan producto(s) por marcar como apartados.', mal: true);
      return;
    }
    if (_factura.isEmpty) {
      avisoCorto(context, 'Falta la foto de la factura: es obligatoria.', mal: true);
      return;
    }
    if (_fotos.isEmpty) {
      avisoCorto(context, 'Falta la foto de los productos: mínimo 1.', mal: true);
      return;
    }
    if (_ocupado) return;
    setState(() {
      _ocupado = true;
      _progreso = 0;
    });
    try {
      final r = exigirExito(await widget.api.enviarConArchivos(
        '/mi-panel/proceso/${widget.pedidoId}/apartar',
        campos: {'lineas': _lineasJson(), 'notas': _notas.text.trim(), 'confirmar': '1'},
        archivos: [
          for (var i = 0; i < _factura.length; i++)
            (
              campo: _factura.length > 1 ? 'foto_factura[]' : 'foto_factura',
              archivo: _factura[i],
              nombre: _factura.length > 1 ? 'factura${i + 1}.jpg' : 'factura.jpg',
              tipo: null,
            ),
          for (var i = 0; i < _fotos.length; i++)
            (campo: 'fotos[]', archivo: _fotos[i], nombre: 'foto${i + 1}.jpg', tipo: null),
        ],
        alProgreso: (p) => setState(() => _progreso = p),
      ));
      if (_uidCola > 0) {
        await ColaPredespachoOffline.instancia.eliminar(
          _uidCola,
          esTraslado: false,
          entidadId: widget.pedidoId,
          local: _localCola,
        );
      }
      if (!mounted) return;
      avisoCorto(context, aTexto(r['msg']).isEmpty ? 'Listo.' : aTexto(r['msg']));
      Navigator.of(context).pop(true);
      return;
    } on ApiError catch (e) {
      if (e.sinRed && _uidCola > 0) {
        await _guardarPredespachoLocal(confirmar: true);
        if (!mounted) return;
        avisoCorto(context, '📦 Predespacho guardado sin conexión. Se enviará con sus fotos al volver la señal.');
        Navigator.of(context).pop(true);
        return;
      }
      if (mounted) {
        avisoCorto(context, e.sinRed ? '${e.avisoCorto}: no se guardó. Inténtalo de nuevo.' : e.mensaje, mal: true);
      }
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _aprobarSalida() async {
    final faltan = _lineas.length - _marcadas;
    if (faltan > 0) {
      avisoCorto(context, 'Faltan $faltan producto(s) por marcar como correctos. Si no cuadran, devuélvelo al almacén.', mal: true);
      return;
    }
    if (_oficina) {
      if (_fotos.isEmpty) {
        avisoCorto(context, 'Falta la foto de la entrega: es obligatoria.', mal: true);
        return;
      }
      await _hacer(() => widget.api.enviarConFotos(
            '/mi-panel/proceso/${widget.pedidoId}/verificar-oficina',
            campos: {'lineas': _lineasJson(), 'notas': _notas.text.trim()},
            fotos: _fotos,
            alProgreso: (p) => setState(() => _progreso = p),
          ));
      return;
    }
    await _hacer(() => widget.api.post('/sales-order/${widget.pedidoId}/verificar', {'lineas': _lineasJson(), 'notas': _notas.text.trim(), 'decision': 'aprobar'}), alLograr: widget.alAprobarSalida);
  }

  Future<void> _devolver() async {
    if (_notas.text.trim().isEmpty) {
      avisoCorto(context, 'Escribe la observación para el almacén.', mal: true);
      return;
    }
    await _hacer(() => widget.api.post('/sales-order/${widget.pedidoId}/verificar', {'lineas': _lineasJson(), 'notas': _notas.text.trim(), 'decision': 'rechazar'}));
  }

  Future<void> _ponerEnRuta() async {
    // Un POP no lleva chofer: el servidor lo pone a nombre del vendedor que lo pidió.
    final pop = txt(_d ?? const {}, 'pop_vendedor').isNotEmpty;
    if (!pop && _chofer == null) {
      avisoCorto(context, 'Elige el chofer que lo lleva.', mal: true);
      return;
    }
    final direccion = _direccion.text.trim();
    if (direccion.isEmpty) {
      avisoCorto(context, 'Falta la ubicación de entrega: pega el enlace de Google Maps de donde recibe el cliente.', mal: true);
      return;
    }
    await _hacer(() => widget.api.post('/sales-order/${widget.pedidoId}/advance-status', {
          'delivery_person': pop ? '' : '$_chofer',
          'shipping_address': direccion,
        }));
  }

  /// El enlace que se copió en Google Maps (Compartir → Copiar enlace).
  Future<void> _pegarUbicacion() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = (d?.text ?? '').trim();
    if (!mounted) return;
    if (t.isEmpty) {
      avisoCorto(context, 'No hay nada copiado. En Google Maps: Compartir → Copiar enlace.');
      return;
    }
    setState(() => _direccion.text = t);
  }

  Future<void> _entregado() async {
    if (_fotos.isEmpty) {
      avisoCorto(context, 'Falta la foto de la entrega: es obligatoria.', mal: true);
      return;
    }
    if (_conFirmada) {
      if (_firmada.isEmpty) {
        avisoCorto(
          context,
          _esComodato ? 'Falta la foto del Contrato de Comodato firmado por el cliente: es obligatoria.' : 'Falta la foto de la factura firmada por el cliente: es obligatoria.',
          mal: true,
        );
        return;
      }
      await _hacer(() => widget.api.enviarConArchivos(
            '/mi-panel/proceso/${widget.pedidoId}/${_entregaEnOficina ? 'entregar-oficina' : 'entregar'}',
            campos: {'notas': _notas.text.trim()},
            archivos: [
              for (var i = 0; i < _firmada.length; i++)
                (
                  campo: _firmada.length > 1 ? 'foto_firmada[]' : 'foto_firmada',
                  archivo: _firmada[i],
                  nombre: _firmada.length > 1 ? 'firmada${i + 1}.jpg' : 'firmada.jpg',
                  tipo: null,
                ),
              for (var i = 0; i < _fotos.length; i++) (campo: 'fotos[]', archivo: _fotos[i], nombre: 'foto${i + 1}.jpg', tipo: null),
            ],
            alProgreso: (p) => setState(() => _progreso = p),
          ));
      return;
    }
    await _hacer(() => widget.api.enviarConFotos(
          '/mi-panel/proceso/${widget.pedidoId}/${_entregaEnOficina ? 'entregar-oficina' : 'entregar'}',
          campos: {'notas': _notas.text.trim()},
          fotos: _fotos,
          alProgreso: (p) => setState(() => _progreso = p),
        ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: Text('$_titulo · ${widget.folio}')),
      body: _d == null ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar) : _cuerpo(),
      bottomNavigationBar: _d == null ? null : _pie(),
    );
  }

  Widget _pie() {
    final carta = aMapa(_d?['carta']);
    final botones = switch (widget.paso) {
      PasoPedido.autorizar => [
          PasoBoton(texto: _denegando ? 'Confirmar denegar' : 'Denegar', color: const Color(0xFFDC2626), claro: !_denegando, alTocar: _denegar),
          PasoBoton(texto: carta.isEmpty ? '✓ Aprobar pedido' : '✓ Autorizar con carta', color: const Color(0xFF16A34A), alTocar: _aprobar),
        ],
      PasoPedido.verificarNegociacion => [
          PasoBoton(texto: _rechazando ? 'Confirmar rechazo' : 'Rechazar', color: const Color(0xFFDC2626), claro: !_rechazando, alTocar: _rechazarNegociacion),
          PasoBoton(texto: '✓ Negociación correcta', color: const Color(0xFF16A34A), alTocar: _aprobarNegociacion),
        ],
      PasoPedido.reenviarPredespacho => [
          PasoBoton(texto: '📦 Enviar al predespacho', color: const Color(0xFF16A34A), alTocar: _reenviarPredespacho),
        ],
      PasoPedido.apartar => [
          PasoBoton(texto: 'Guardar avance', color: pal.azulPrimario, claro: true, alTocar: _guardarAvance),
          PasoBoton(texto: '✓ Confirmar', color: const Color(0xFF16A34A), alTocar: _confirmarApartado),
        ],
      PasoPedido.verificar => [
          // Juntos no caben en un teléfono de 360.
          PasoBoton(texto: _oficina ? '↩ Devolver' : '↩ Devolver al almacén', color: const Color(0xFFDC2626), claro: true, alTocar: _devolver),
          PasoBoton(texto: _oficina ? '✓ Aprobar y entregar' : '✓ Aprobar salida', color: const Color(0xFF16A34A), alTocar: _aprobarSalida),
        ],
      PasoPedido.devolverPredespacho => [
          PasoBoton(texto: '↩ Devolver al almacén (predespacho)', color: const Color(0xFFDC2626), alTocar: _devolver),
        ],
      PasoPedido.ruta => [PasoBoton(texto: _esPop ? '🎁 Entregar al vendedor' : '🚚 Poner en ruta', color: const Color(0xFF16A34A), alTocar: _ponerEnRuta)],
      PasoPedido.entregar => [
          PasoBoton(texto: _entregaEnPredespacho ? '🏢 Entregar al cliente' : (_entregaEnOficina ? '🏢 Entregar a cliente por oficina' : '✓ Marcar entregado'), color: const Color(0xFF16A34A), alTocar: _entregado),
        ],
    };
    return Material(
      color: pal.tarjeta,
      elevation: 8,
      shadowColor: const Color(0x330F172A),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_ocupado && (_fotos.isNotEmpty || _factura.isNotEmpty || _firmada.isNotEmpty) && _progreso > 0 && _progreso < 1)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: LinearProgressIndicator(value: _progreso, color: pal.azulPrimario, backgroundColor: pal.borde),
                ),
              Row(
                children: [
                  for (var i = 0; i < botones.length; i++) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: _ocupado ? PasoBoton(texto: 'Guardando…', color: pal.gris, alTocar: null) : botones[i]),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cuerpo() {
    final d = _d!;
    final hijos = <Widget>[
      if (esRespuestaOffline(d))
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: BannerDatosOffline(guardadoEn: fechaRespuestaOffline(d), alReintentar: _cargar),
        ),
      _cabecera(),
    ];
    if (widget.paso == PasoPedido.apartar && _predespachoOffline != null) {
      final conf = _predespachoOffline!.confirmar;
      hijos.add(Recuadro(
        tono: conf ? Recuadro.verde : Recuadro.ambar,
        titulo: conf ? '⏳ Predespacho confirmado sin conexión' : '💾 Avance guardado en este teléfono',
        texto: conf
            ? 'Ya quedó listo con sus fotos y productos marcados. Se subirá automáticamente al volver internet.'
            : 'Tus productos marcados y fotos tomadas siguen guardados localmente.',
        pie: _predespachoOffline!.ultimoError ?? '',
      ));
    }
    switch (widget.paso) {
      case PasoPedido.autorizar:
        if (_creditoOficina) {
          hijos.add(PasoBloque(
            child: Text('🏛️ Crédito oficina: lo aprueba Dirección, sin pasar por el gerente ni por la verificación de negociación. Aprobado, va a facturación, y el cliente lo retira en la oficina.',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF6D28D9)), height: 1.35)),
          ));
        }
        hijos.addAll(_autorizar(d));
      case PasoPedido.verificarNegociacion:
        hijos.addAll(_verificarNegociacion(d));
      case PasoPedido.reenviarPredespacho:
        hijos.addAll(_cuerpoReenviarPredespacho(d));
      case PasoPedido.apartar:
        {
        final corregido = _recuadroCorregido(d);
        if (corregido != null) hijos.add(corregido);
        final devuelto = _devuelto(d);
        if (devuelto != null) hijos.add(PasoAviso(titulo: '↩ Lo devolvió logística${txt(devuelto, 'quien').isEmpty ? '' : ' · ${txt(devuelto, 'quien')}'}', texto: txt(devuelto, 'notas')));
        hijos
          ..add(_bloqueLineas(marcar: true))
          ..add(_zonaFotos(
            clave: 'factura',
            titulo: '🧾 Foto de la factura',
            derecha: widget.maxFactura > 1 ? 'obligatoria · de 1 a ${widget.maxFactura}' : 'obligatoria · solo una',
            lista: _factura,
            max: widget.maxFactura,
          ))
          ..add(_zonaFotos(
            clave: 'productos',
            titulo: '📷 Fotos de los productos',
            derecha: 'obligatoria · de 1 a ${widget.maxPredespacho}',
            lista: _fotos,
            max: widget.maxPredespacho,
          ))
          ..add(PasoBloque(child: _campoNotas('Nota para logística (opcional)', _notas)));
        if (txt(d, 'status') == 'processed' && aBool(d['puede_reportar_problema'])) {
          hijos.add(_bloqueReportarProblema());
        }
        hijos.add(_historial(d));
        }
      case PasoPedido.verificar || PasoPedido.devolverPredespacho:
        {
        final noEnt = aMapa(d['no_entregado']).isNotEmpty ? aMapa(d['no_entregado']) : aMapa(widget.pedido['no_entregado']);
        if (noEnt.isNotEmpty) {
          hijos.add(Recuadro(
            tono: Recuadro.ambar,
            titulo: '⚠ Devuelto por el chofer${txt(noEnt, 'quien').isEmpty ? '' : ' · ${txt(noEnt, 'quien')}'}${txt(noEnt, 'cuando').isEmpty ? '' : ' · ${txt(noEnt, 'cuando')}'}',
            texto: txt(noEnt, 'notas'),
          ));
        }
        final fotos = _fotosDe(d, 'apartado');
        final factura = _fotosDe(d, 'factura');
        if (factura.isNotEmpty) hijos.add(PasoBloque(titulo: 'Factura', child: PasoMiniaturas(urls: factura)));
        if (fotos.isNotEmpty) hijos.add(PasoBloque(titulo: 'Así lo dejó el almacén', child: PasoMiniaturas(urls: fotos)));
        hijos
          ..add(_bloqueLineas(marcar: true, conNota: true))
          ..add(PasoBloque(
              child: _campoNotas(
                  widget.paso == PasoPedido.devolverPredespacho ? 'Observación para el almacén (obligatoria)' : 'Observación (obligatoria para devolver)',
                  _notas)));
        if (_oficina && widget.paso == PasoPedido.verificar) {
          hijos
            ..add(PasoBloque(child: Text('🏢 El cliente lo retira en la oficina: al aprobar queda entregado, sin ruta.', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta))))
            ..add(_zonaFotos(
              clave: 'entrega',
              titulo: '📷 Fotos de los productos',
              derecha: 'obligatoria · de 1 a ${widget.maxPredespacho}',
              lista: _fotos,
              max: widget.maxPredespacho,
            ));
        }
        hijos.add(_historial(d));
        }
      case PasoPedido.ruta:
        {
        final choferes = aListaDeMapas(d['choferes']);
        final fotos = _fotosDe(d, 'apartado');
        final factura = _fotosDe(d, 'factura');
        final popVendedor = txt(d, 'pop_vendedor');
        final entrega = aMapa(d['entrega']);
        // Sin `entrega` (un servidor anterior al 26 oct 2026), la dirección de siempre, en texto.
        final pideMaps = d.containsKey('entrega') && txt(entrega, 'guardada').isEmpty;
        hijos.add(PasoBloque(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (popVendedor.isNotEmpty)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: pal.claro(Color(0xFFFDF4FF)),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: pal.claro(Color(0xFFF5D0FE))),
                  ),
                  child: Text.rich(
                    TextSpan(children: [
                      const TextSpan(text: '🎁 Material POP: se le entrega a '),
                      TextSpan(text: popVendedor, style: const TextStyle(fontWeight: FontWeight.w800)),
                      const TextSpan(text: ', el vendedor que lo pidió. Él lo lleva al cliente y lo marca entregado con las fotos.'),
                    ]),
                    style: TextStyle(fontSize: 13.5, color: pal.oscuro(Color(0xFF86198F)), height: 1.35),
                  ),
                )
              else
                InputDecorator(
                decoration: const InputDecoration(labelText: 'Chofer', border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 4)),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    value: _chofer,
                    isExpanded: true,
                    hint: const Text('Elige quién lo lleva'),
                    items: [
                      for (final c in choferes)
                        DropdownMenuItem(value: aInt(c['id']), child: Text('${txt(c, 'nombre')}${aBool(c['chofer']) ? ' · chofer' : ''}', overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => setState(() => _chofer = v),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (!pideMaps) ...[
                _campoNotas(d.containsKey('entrega') ? 'Ubicación de entrega · guardada del cliente' : 'Dirección de entrega', _direccion),
                if (txt(entrega, 'mapa').isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => abrirEnlace(context, txt(entrega, 'mapa')),
                    icon: const Icon(Icons.place_rounded, size: 18),
                    label: const Text('Ver en el mapa'),
                  ),
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(color: pal.claro(Color(0xFFFFF7ED)), borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.claro(Color(0xFFFED7AA)))),
                  child: Text(
                    'Este cliente no tiene guardada su ubicación de entrega. Pega el enlace de Google Maps de donde recibe.',
                    style: TextStyle(fontSize: 13.5, color: pal.oscuro(Color(0xFF9A3412)), height: 1.35),
                  ),
                ),
                TextField(
                  controller: _direccion,
                  keyboardType: TextInputType.url,
                  maxLength: 500,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: 'Enlace de Google Maps',
                    hintText: 'https://maps.app.goo.gl/…  o  latitud,longitud',
                    border: const OutlineInputBorder(),
                    filled: true,
                    fillColor: pal.tarjeta,
                    suffixIcon: IconButton(tooltip: 'Pegar', onPressed: _pegarUbicacion, icon: const Icon(Icons.content_paste_rounded)),
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => abrirEnlace(context, txt(entrega, 'buscar').isEmpty ? 'https://www.google.com/maps' : txt(entrega, 'buscar')),
                      icon: const Icon(Icons.search_rounded, size: 18),
                      label: const Text('Buscar en Google Maps'),
                    ),
                    if (txt(entrega, 'visita').isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: () => setState(() => _direccion.text = txt(entrega, 'visita')),
                        icon: const Icon(Icons.place_rounded, size: 18),
                        label: const Text('Es donde se le visita'),
                      ),
                  ],
                ),
                Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'En Google Maps: busca el sitio → Compartir → Copiar enlace, y pégalo aquí. Quedará guardado en el cliente.',
                    style: TextStyle(fontSize: 12, color: pal.gris, height: 1.35),
                  ),
                ),
              ],
            ],
          ),
        ));
        if (factura.isNotEmpty) hijos.add(PasoBloque(titulo: 'Factura', child: PasoMiniaturas(urls: factura)));
        if (fotos.isNotEmpty) hijos.add(PasoBloque(titulo: 'Predespacho', child: PasoMiniaturas(urls: fotos)));
        hijos.add(_historial(d));
        }
      case PasoPedido.entregar:
        {
        final direccion = txt(widget.pedido, 'direccion');
        final chofer = txt(widget.pedido, 'chofer');
        final enPredespacho = _entregaEnPredespacho;
        final esProcessed = txt(d, 'status') == 'processed';
        if (esProcessed) {
          final corregido = _recuadroCorregido(d);
          if (corregido != null) hijos.add(corregido);
        }
        hijos
          ..add(PasoBloque(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MiniEtiqueta(_entregaEnOficina ? 'Entrega' : 'Dirección'),
                Text(
                    _entregaEnOficina
                        ? (enPredespacho ? '🏢 El cliente lo retira en la oficina: se entrega aquí, sin Verificación ni ruta' : '🏢 El cliente lo retira en la oficina')
                        : (direccion.isEmpty ? 'Sin dirección' : direccion),
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                if (chofer.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  MiniEtiqueta(_esPop ? 'Lo entrega (vendedor)' : 'Chofer'),
                  Text(chofer, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                ],
              ],
            ),
          ))
          ..add(_bloqueLineas(marcar: false));
        final contratoUrl = txt(d, 'contrato_comodato_url').isNotEmpty ? txt(d, 'contrato_comodato_url') : txt(widget.pedido, 'contrato_comodato_url');
        if (contratoUrl.isNotEmpty) {
          hijos.add(PasoBloque(
            child: OutlinedButton(
              onPressed: () => abrirEnlace(context, contratoUrl),
              child: const Text('📄 Contrato de comodato'),
            ),
          ));
        }
        if (enPredespacho) {
          final factura = _fotosDe(d, 'factura');
          if (factura.isNotEmpty) hijos.add(PasoBloque(titulo: 'Factura', child: PasoMiniaturas(urls: factura)));
        }
        if (_conFirmada) {
          final maxFirm = _entregaEnOficina ? widget.maxFactura : 1;
          hijos.add(_zonaFotos(
            clave: 'firmada',
            titulo: _esComodato ? '📷 Foto del Contrato de Comodato firmado por el cliente' : '🧾 Foto de la factura firmada por el cliente',
            derecha: maxFirm > 1 ? 'obligatoria · de 1 a $maxFirm' : 'obligatoria · solo una',
            lista: _firmada,
            max: maxFirm,
          ));
        }
        final max = _entregaEnOficina ? widget.maxPredespacho : (enPredespacho ? _maxEntregaPredespacho : _maxEntrega);
        hijos
          ..add(_zonaFotos(
            clave: 'entrega',
            titulo: _entregaEnOficina ? '📷 Fotos de los productos' : '📷 Foto de la entrega',
            derecha: _entregaEnOficina || enPredespacho ? 'obligatoria · de 1 a $max' : 'obligatoria · hasta $max',
            lista: _fotos,
            max: max,
          ))
          ..add(PasoBloque(child: _campoNotas('Nota de la entrega (opcional)', _notas)));
        if (esProcessed && aBool(d['puede_reportar_problema'])) {
          hijos.add(_bloqueReportarProblema());
        }
        }
    }
    return ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 24), children: hijos);
  }

  Widget? _recuadroCorregido(Map<String, dynamic> d) {
    final corr = aMapa(d['corregido']);
    if (corr.isEmpty) return null;
    return Recuadro(
      tono: Recuadro.verde,
      titulo: '✓ Corregido por Facturación${txt(corr, 'quien').isEmpty ? '' : ' · ${txt(corr, 'quien')}'}',
      texto: txt(corr, 'notas'),
    );
  }

  Widget _bloqueReportarProblema() {
    return ReportarProblemaPredespacho(
      api: widget.api,
      ruta: '/mi-panel/proceso/${widget.pedidoId}/reportar-problema',
      esTraslado: false,
      lineas: _lineas,
      maxFotos: widget.maxProblema,
      motivos: widget.motivosProblema,
      ocupado: _ocupado,
      alCambiarOcupado: (v) => setState(() => _ocupado = v),
      alReportar: () {
        if (mounted) Navigator.of(context).pop(true);
      },
    );
  }

  List<Widget> _cuerpoReenviarPredespacho(Map<String, dynamic> d) {
    final prob = aMapa(d['problema']).isNotEmpty ? aMapa(d['problema']) : aMapa(widget.pedido['problema']);
    final probLineas = <Map<String, dynamic>>[];
    final rawLineas = prob['lineas'];
    if (rawLineas is Map) {
      for (final v in rawLineas.values) {
        if (v is Map) probLineas.add(Map<String, dynamic>.from(v));
      }
    } else if (rawLineas is List) {
      probLineas.addAll(aListaDeMapas(rawLineas));
    }
    final fotosProb = _fotosDe(d, 'problema_almacen');
    final editarUrl = txt(d, 'editar_factura_url');
    final facturaUrl = txt(d, 'factura_url');
    final devolucionUrl = txt(d, 'devolucion_url');
    final tituloProb = '⚠ Problema reportado en almacén${txt(prob, 'quien').isEmpty ? '' : ' · ${txt(prob, 'quien')}'}${txt(prob, 'cuando').isEmpty ? '' : ' · ${txt(prob, 'cuando')}'}';

    return [
      Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: pal.claro(const Color(0xFFFEF2F2)),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: pal.claro(const Color(0xFFFECACA))),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tituloProb, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF991B1B)))),
            if (txt(prob, 'notas').isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 3), child: Text(txt(prob, 'notas'), style: TextStyle(fontSize: 13, height: 1.4, color: pal.tinta2))),
            if (probLineas.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final item in probLineas)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text.rich(
                          TextSpan(children: [
                            const TextSpan(text: '• '),
                            TextSpan(text: txt(item, 'producto'), style: const TextStyle(fontWeight: FontWeight.w800)),
                            TextSpan(text: ': ${txt(item, 'motivo_label').isNotEmpty ? txt(item, 'motivo_label') : txt(item, 'motivo')}'),
                            if (txt(item, 'nota').isNotEmpty) TextSpan(text: ' — ${txt(item, 'nota')}'),
                          ]),
                          style: TextStyle(fontSize: 12.5, height: 1.35, color: pal.tinta2),
                        ),
                      ),
                  ],
                ),
              )
            else if (txt(prob, 'problemas').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Productos: ${txt(prob, 'problemas')}', style: TextStyle(fontSize: 12, color: pal.gris)),
              ),
          ],
        ),
      ),
      if (fotosProb.isNotEmpty) PasoBloque(titulo: 'Fotos del problema', child: PasoMiniaturas(urls: fotosProb)),
      if (editarUrl.isNotEmpty || facturaUrl.isNotEmpty || devolucionUrl.isNotEmpty)
        PasoBloque(
          titulo: '🧾 Acciones de Facturación',
          derecha: txt(d, 'factura').isEmpty ? null : txt(d, 'factura'),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (editarUrl.isNotEmpty)
                OutlinedButton(
                  onPressed: () => abrirEnlace(context, urlDelSitio(editarUrl)),
                  child: const Text('✏️ Editar factura en POS'),
                ),
              if (facturaUrl.isNotEmpty)
                OutlinedButton(
                  onPressed: () => abrirEnlace(context, urlDelSitio(facturaUrl)),
                  child: const Text('🧾 Ver factura'),
                ),
              if (devolucionUrl.isNotEmpty)
                OutlinedButton(
                  onPressed: () => _abrirDevolucionDeFactura(devolucionUrl),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: pal.oscuro(const Color(0xFFC2410C)),
                    side: BorderSide(color: pal.claro(const Color(0xFFFED7AA))),
                  ),
                  child: const Text('↩️ Solicitar devolución'),
                ),
            ],
          ),
        ),
      _bloqueLineas(marcar: false),
      PasoBloque(child: _campoNotas('¿Qué se corrigió? (lo verá almacén)', _notas)),
      _historial(d),
    ];
  }

  Future<void> _abrirDevolucionDeFactura(String devolucionUrl) async {
    final dev = devolucionDelEnlace(devolucionUrl);
    if (dev != null && dev.abre == AbreAviso.devolucion && dev.id > 0) {
      final hecho = await abrirProcesoDevolucion(context, widget.api, id: dev.id);
      if (hecho == true && mounted) await _cargar();
      return;
    }
    final msg = await abrirDevolucionFactura(
      context,
      api: widget.api,
      facturaInicialId: (dev != null && dev.id > 0) ? dev.id : null,
    );
    if (!mounted || msg == null) return;
    if (msg.isNotEmpty) avisoCorto(context, msg);
    await _cargar();
  }

  /// La última devolución de logística, si el pedido volvió al almacén por ella.
  Map<String, dynamic>? _devuelto(Map<String, dynamic> d) {
    final h = aListaDeMapas(d['historial']);
    if (h.isEmpty) return null;
    final ultimo = h.last;
    return txt(ultimo, 'etapa') == 'rechazado_logistica' ? ultimo : null;
  }

  Widget _cabecera() {
    final p = widget.pedido;
    final cliente = txt(p, 'cliente');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.folio, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: pal.oscuro(azulPedido), fontFamily: 'monospace')),
          if (cliente.isNotEmpty) Text(cliente, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
          if (txt(p, 'vendedor').isNotEmpty) Text('👤 ${txt(p, 'vendedor')}', style: TextStyle(fontSize: 12.5, color: pal.gris)),
        ],
      ),
    );
  }

  List<Widget> _autorizar(Map<String, dynamic> d) {
    final mora = aMapa(d['mora']);
    final carta = aMapa(d['carta']);
    final resumen = aMapa(d['resumen']);
    final material = materialDePedido(widget.pedido);
    return [
      if (aInt(mora['dias']) > 0)
        PasoAviso(
          titulo: 'Cliente con deuda vencida',
          texto: '${aInt(mora['dias'])} día(s) de mora en ${aInt(mora['facturas'])} factura(s), saldo ${usd(mora['saldo'])}.'
              '${aBool(mora['requiere']) ? ' Supera los ${aInt(mora['umbral'])} días permitidos: lo autoriza quien tiene la autorización especial, o el gerente firmando la carta de exposición de motivos.' : ''}',
          rojo: aBool(mora['requiere']),
        ),
      _bloqueLineas(marcar: false, conPrecio: true),
      PasoBloque(titulo: 'La cuenta', child: TotalesPedido(r: resumen, lineas: _lineas, material: material)),
      if (txt(resumen, 'nota').isNotEmpty || txt(resumen, 'nota_interna').isNotEmpty)
        PasoBloque(
          titulo: 'Observación',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (txt(resumen, 'nota').isNotEmpty) Text(txt(resumen, 'nota'), style: TextStyle(fontSize: 13, color: pal.oscuro(Color(0xFF334155)))),
              if (txt(resumen, 'nota_interna').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('Interna: ${txt(resumen, 'nota_interna')}', style: TextStyle(fontSize: 13, color: pal.oscuro(Color(0xFFB45309)))),
                ),
            ],
          ),
        ),
      if (carta.isNotEmpty) _carta(carta),
      if (_denegando) PasoBloque(child: _campoNotas('Motivo para denegar (opcional)', _motivoDenegar, enfocar: true)),
      _historial(d),
    ];
  }

  /// «Verificación de negociación» (7 nov 2026): lo que se revisa va ARRIBA, en un bloque —la negociación en grande, los
  /// días de crédito (o el aviso de que faltan), el descuento, el total y la nota—, y el motivo del rechazo justo debajo;
  /// los productos con su precio y la cuenta, después. Es la hoja de la web (`verificaNegHtml` de
  /// `chat/proceso.blade.php`).
  List<Widget> _verificarNegociacion(Map<String, dynamic> d) {
    final resumen = aMapa(d['resumen']);
    final material = materialDePedido(widget.pedido);
    final tipo = txt(widget.pedido, 'tipo');
    final esMaterial = material != null || tipo.isNotEmpty || resumen['costo_pop'] != null;
    final credito = diasDeCredito(aMapa(resumen['negociacion']));
    final neg = credito.base;
    const morado = Color(0xFFA21CAF);
    Widget fila(String a, String b, {bool ahorro = false}) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              Expanded(child: Text(a, style: TextStyle(fontSize: 13.5, color: pal.tinta2))),
              Text(b,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: ahorro ? pal.oscuro(const Color(0xFF15803D)) : pal.tinta,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  )),
            ],
          ),
        );
    return [
      Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        decoration: BoxDecoration(
          color: pal.claro(const Color(0xFFFDF4FF)),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: pal.claro(const Color(0xFFF0ABFC))),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('🤝 Lo que se verifica', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF86198F)))),
            const SizedBox(height: 8),
            if (esMaterial)
              Text('${material?.nombre ?? (tipo == 'pop' ? 'Solicitud de POP' : 'Solicitud de comodato')} · 0 al cliente',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: pal.oscuro(morado)))
            else ...[
              Text(neg.isEmpty ? '⚠ Sin negociación registrada' : neg,
                  style: TextStyle(fontSize: neg.isEmpty ? 16 : 20, fontWeight: FontWeight.w900, color: pal.oscuro(neg.isEmpty ? const Color(0xFFB91C1C) : morado))),
              if (credito.plazo.isNotEmpty) fila('Días de crédito', credito.plazo),
              if (credito.faltan)
                const Padding(
                  key: ValueKey('verificar_sin_dias'),
                  padding: EdgeInsets.only(top: 8),
                  child: PasoAviso(titulo: 'El vendedor no puso los días de crédito', texto: ''),
                ),
              if (aNum(resumen['descuento']) > 0.009)
                fila('Descuento del pedido', '${txt(resumen, 'descuento_etiqueta').isEmpty ? '' : '${txt(resumen, 'descuento_etiqueta')} · '}− ${usd(resumen['descuento'])}', ahorro: true),
              fila('Total del pedido', usd(resumen['total'])),
            ],
            const SizedBox(height: 10),
            if (txt(resumen, 'nota').isNotEmpty)
              NotaBloque(texto: txt(resumen, 'nota'))
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('Sin nota de venta', style: TextStyle(fontSize: 13, fontStyle: FontStyle.italic, color: pal.gris)),
              ),
            if (txt(resumen, 'nota_interna').isNotEmpty) NotaBloque(texto: txt(resumen, 'nota_interna'), interna: true),
          ],
        ),
      ),
      if (_rechazando) PasoBloque(child: _campoNotas('Motivo del rechazo · el vendedor lo monta de nuevo *', _motivoRechazo, enfocar: true)),
      _bloqueLineas(marcar: false, conPrecio: true),
      PasoBloque(titulo: 'La cuenta', child: TotalesPedido(r: resumen, lineas: _lineas, material: material)),
      _historial(d),
    ];
  }

  /// La carta de exposición de motivos del cliente en mora: el texto de `CartaMora::texto`, con el motivo que se va
  /// escribiendo en su sitio, y la firma.
  Widget _carta(Map<String, dynamic> carta) {
    final texto = aMapa(carta['texto']);
    final datos = aMapa(carta['datos']);
    final motivo = _motivoCarta.text.trim().toUpperCase();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: pal.claro(Color(0xFFFFFBEB)), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFFCD34D))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('📄 Carta de exposición de motivos', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.oscuro(Color(0xFF92400E)))),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(6), border: Border.all(color: pal.claro(Color(0xFFE5E7EB)))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(datos, 'fecha'), style: TextStyle(fontSize: 12, color: pal.tinta)),
                const SizedBox(height: 6),
                Center(child: Text('EXPOSICIÓN DE MOTIVOS', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.tinta))),
                const SizedBox(height: 8),
                Text(txt(texto, 'intro'), style: TextStyle(fontSize: 12, height: 1.5, color: pal.tinta)),
                for (final p in aListaDeMapas(texto['puntos']))
                  Padding(
                    padding: const EdgeInsets.only(top: 4, left: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('-  ', style: TextStyle(fontSize: 12, color: pal.tinta)),
                        Expanded(
                          child: aBool(p['motivo'])
                              ? Text(motivo.isEmpty ? '(aquí va el motivo que escribas abajo)' : motivo,
                                  style: TextStyle(fontSize: 12, height: 1.5, color: motivo.isEmpty ? pal.gris2 : pal.tinta, fontStyle: motivo.isEmpty ? FontStyle.italic : null))
                              : Text(txt(p, 'texto'), style: TextStyle(fontSize: 12, height: 1.5, color: pal.tinta)),
                        ),
                      ],
                    ),
                  ),
                if (txt(texto, 'cierre').isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 6), child: Text(txt(texto, 'cierre'), style: TextStyle(fontSize: 12, height: 1.5, color: pal.tinta))),
              ],
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _motivoCarta,
            minLines: 2,
            maxLines: 5,
            maxLength: aInt(carta['motivo_max']) > 0 ? aInt(carta['motivo_max']) : 600,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: 'Motivo por el que lo autorizas *', border: OutlineInputBorder(), filled: true, fillColor: pal.tarjeta),
          ),
          const SizedBox(height: 4),
          Text('Tu firma', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta)),
          const SizedBox(height: 6),
          RecuadroFirma(control: _firma),
        ],
      ),
    );
  }

  Widget _bloqueLineas({required bool marcar, bool conNota = false, bool conPrecio = false}) {
    final total = _lineas.length;
    final hechas = _marcadas;
    final material = materialDePedido(widget.pedido);
    return PasoBloque(
      titulo: 'Productos',
      derecha: marcar ? '$hechas de $total' : '$total línea${total == 1 ? '' : 's'}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (marcar)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => setState(() {
                  final todo = hechas != total;
                  for (final l in _lineas) {
                    _marcas[aInt(l['id'])] = todo;
                  }
                }),
                child: Text(hechas == total ? 'Desmarcar todo' : 'Marcar todo'),
              ),
            ),
          for (var i = 0; i < _lineas.length; i++)
            FilaProducto(
              l: _lineas[i],
              primera: i == 0,
              material: material,
              conPrecio: conPrecio,
              izquierda: marcar ? PasoMarca(on: _marcas[aInt(_lineas[i]['id'])] ?? false, alTocar: () => setState(() => _marcas[aInt(_lineas[i]['id'])] = !(_marcas[aInt(_lineas[i]['id'])] ?? false))) : null,
              debajo: conNota && !(_marcas[aInt(_lineas[i]['id'])] ?? false)
                  ? TextField(
                      controller: _notasLinea[aInt(_lineas[i]['id'])],
                      decoration: const InputDecoration(hintText: 'Si no cuadra, qué falta o sobra', isDense: true, border: OutlineInputBorder()),
                    )
                  : null,
            ),
        ],
      ),
    );
  }

  /// Las fotos de una etapa, como las da el detalle (`fotos.apartado`, `fotos.factura`).
  List<String> _fotosDe(Map<String, dynamic> d, String cual) {
    final l = aMapa(d['fotos'])[cual];
    return l is List ? l.map(aTexto).toList() : const [];
  }

  Widget _zonaFotos({required String clave, required String titulo, required String derecha, required List<File> lista, required int max}) {
    return PasoBloque(
      titulo: titulo,
      derecha: derecha,
      child: ZonaFotos(clave: clave, titulo: titulo, lista: lista, max: max, ocupado: _ocupado, alCambiar: () => setState(() {})),
    );
  }

  Widget _campoNotas(String etiqueta, TextEditingController c, {bool enfocar = false}) {
    return TextField(
      controller: c,
      autofocus: enfocar,
      minLines: 2,
      maxLines: 5,
      maxLength: 500,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(labelText: etiqueta, border: const OutlineInputBorder(), filled: true, fillColor: pal.tarjeta),
    );
  }

  /// Del primer paso al último, en el orden en que llega (por id), como la web (20 nov 2026).
  Widget _historial(Map<String, dynamic> d) {
    final h = aListaDeMapas(d['historial']);
    if (h.isEmpty) return const SizedBox.shrink();
    return PasoBloque(
      titulo: 'Historial',
      child: Column(
        children: [
          for (final e in h)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: pal.borde))),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 82, child: Text(txt(e, 'cuando'), style: TextStyle(fontSize: 11.5, color: pal.gris2))),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(TextSpan(
                          style: TextStyle(fontSize: 12.5, color: pal.tinta2),
                          children: [
                            TextSpan(text: txt(e, 'label'), style: const TextStyle(fontWeight: FontWeight.w700)),
                            if (txt(e, 'quien').isNotEmpty) TextSpan(text: ' · ${txt(e, 'quien')}'),
                          ],
                        )),
                        if (txt(e, 'notas').isNotEmpty) NotaCitada(txt(e, 'notas')),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// Las piezas de la hoja de un paso. Son públicas desde la 0.9.44 porque la hoja de una transferencia
// (`proceso_traslado.dart`) es la de un pedido con su boleto, y tiene que verse igual.

/// Un bloque de la hoja: papel con su título y, a la derecha, lo que lleva («2 de 5»).
class PasoBloque extends StatelessWidget {
  const PasoBloque({super.key, required this.child, this.titulo, this.derecha});

  final Widget child;
  final String? titulo;
  final String? derecha;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (titulo != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(child: Text(titulo!, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta))),
                  if (derecha != null) Text(derecha!, style: TextStyle(fontSize: 12, color: pal.gris, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          child,
        ],
      ),
    );
  }
}

/// Lo que hay que saber antes de actuar: ámbar, o rojo si frena el paso.
/// Los días de crédito de la negociación de un pedido, aparte (20 nov 2026, `PedidosChat`). A crédito, el servidor manda
/// `dias_credito` (null si el vendedor no los puso) y `plazo` («15 días», «1 mes»), y para las apps ya publicadas los
/// pega también al final de `base` («Crédito · Divisa · 15 días», «Crédito · Divisa · ⚠ sin días de crédito»). La
/// verificación los enseña en su propia fila, o con el aviso de que faltan, así que aquí salen de `base`. Un servidor
/// que no manda `dias_credito` deja todo como estaba: ni fila ni aviso.
({String base, String plazo, bool faltan}) diasDeCredito(Map<String, dynamic> neg) {
  final base = txt(neg, 'base');
  if (txt(neg, 'condicion') != 'credito' || !neg.containsKey('dias_credito')) return (base: base, plazo: '', faltan: false);
  String sin(String sufijo) => base.endsWith(' · $sufijo') ? base.substring(0, base.length - ' · $sufijo'.length) : base;
  if (neg['dias_credito'] == null) return (base: sin('⚠ sin días de crédito'), plazo: '', faltan: true);
  final dias = aInt(neg['dias_credito']);
  final plazo = txt(neg, 'plazo').isNotEmpty ? txt(neg, 'plazo') : '$dias ${dias == 1 ? 'día' : 'días'}';
  return (base: sin(plazo), plazo: plazo, faltan: false);
}

class PasoAviso extends StatelessWidget {
  const PasoAviso({super.key, required this.titulo, required this.texto, this.rojo = false});

  final String titulo;
  final String texto;
  final bool rojo;

  @override
  Widget build(BuildContext context) {
    final color = rojo ? const Color(0xFFDC2626) : const Color(0xFFF59E0B);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: rojo ? pal.claro(Color(0xFFFEF2F2)) : pal.claro(Color(0xFFFFFBEB)),
        borderRadius: BorderRadius.circular(6),
        border: Border(left: BorderSide(color: color, width: 4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('⚠️ $titulo', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: rojo ? pal.oscuro(Color(0xFF991B1B)) : pal.oscuro(Color(0xFF92400E)))),
          if (texto.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(texto, style: TextStyle(fontSize: 13, color: pal.tinta2, height: 1.4))),
        ],
      ),
    );
  }
}

/// La marca de una línea: apartado o correcto.
class PasoMarca extends StatelessWidget {
  const PasoMarca({super.key, required this.on, required this.alTocar});

  final bool on;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: on,
      button: true,
      child: InkWell(
        onTap: alTocar,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: on ? const Color(0xFF16A34A) : pal.tarjeta,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: on ? const Color(0xFF16A34A) : grisClaro, width: 2),
          ),
          child: Icon(Icons.check_rounded, size: 20, color: pal.oscuro(on ? Colors.white : grisClaro)),
        ),
      ),
    );
  }
}

/// Las fotos de un paso anterior, en fila; tocar una la abre en grande.
class PasoMiniaturas extends StatelessWidget {
  const PasoMiniaturas({super.key, required this.urls});

  final List<String> urls;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 86,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (var i = 0; i < urls.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                onTap: () => verImagenes(context, [for (final u in urls) NetworkImage(u)], inicial: i),
                child: ClipRRect(borderRadius: BorderRadius.circular(10), child: FotoDeRed(u(urls[i]), ancho: 80, alto: 80)),
              ),
            ),
        ],
      ),
    );
  }

  static String u(String s) => urlDelSitio(s);
}

/// Un botón del pie de la hoja: lleno, o con borde si es el secundario ([claro]).
class PasoBoton extends StatelessWidget {
  const PasoBoton({super.key, required this.texto, required this.color, required this.alTocar, this.claro = false});

  final String texto;
  final Color color;
  final VoidCallback? alTocar;
  final bool claro;

  @override
  Widget build(BuildContext context) {
    final forma = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    if (claro) {
      return OutlinedButton(
        onPressed: alTocar,
        style: OutlinedButton.styleFrom(
          foregroundColor: pal.oscuro(color),
          side: BorderSide(color: color, width: 1.5),
          minimumSize: const Size.fromHeight(50),
          shape: forma,
        ),
        child: Text(texto, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
      );
    }
    return FilledButton(
      onPressed: alTocar,
      style: FilledButton.styleFrom(backgroundColor: color, minimumSize: const Size.fromHeight(50), shape: forma),
      child: Text(texto, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
    );
  }
}
