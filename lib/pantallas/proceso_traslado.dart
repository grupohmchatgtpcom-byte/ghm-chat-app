import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/cache_offline.dart';
import '../api/predespacho_offline.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import '../ui/reportar_problema_predespacho.dart';
import '../ui/rutas_comun.dart' show pedirMotivoDevolverVerificacion;
import '../ui/soportes_pedido.dart';
import '../ui/traslado_comun.dart';
import '../ui/zona_fotos.dart';
import 'detalle_entrega.dart';
import 'paso_pedido.dart' show PasoBloque, PasoBoton, PasoMarca, PasoMiniaturas;
import 'visor_imagenes.dart';

/// Lo que se hace con una transferencia en su hoja (`pintarHojaTraslado` de `chat/proceso.blade.php`). [ver] es la hoja sin
/// nada que hacer: el boleto, lo que lleva y lo que le ha pasado. En la web eso es «Ver en Transferencias», una pantalla con
/// sesión que con el token no se abre.
enum PasoTraslado { ver, verEntrega, autorizar, reenviar, facturar, apartar, verificar, devolverPredespacho, entregar }

/// La hoja de cada acción de la fila (`ACCION` de la web). `armar_ruta` no está: es la hoja de un pedido, que ya sabe de
/// traslados (`RutasEntregaController::armar`).
PasoTraslado? pasoDeTraslado(String accion) => switch (accion) {
      'autorizar_traslado' => PasoTraslado.autorizar,
      'reenviar_traslado' => PasoTraslado.reenviar,
      'facturar_traslado' => PasoTraslado.facturar,
      'apartar_traslado' => PasoTraslado.apartar,
      'verificar_traslado' => PasoTraslado.verificar,
      'devolver_traslado' || 'devolver_predespacho' => PasoTraslado.devolverPredespacho,
      'entregar' => PasoTraslado.entregar,
      'ver_entrega' => PasoTraslado.verEntrega,
      'ver' => PasoTraslado.ver,
      _ => null,
    };

const _verde = Color(0xFF16A34A);
const _rojo = Color(0xFFDC2626);

/// La hoja de un paso de una transferencia: los datos salen de `mi-panel/proceso/{id}` (`EnElProceso::detalle`, que trae el
/// número de cada línea y lo que quien mira puede hacer) y cada botón va a `mi-panel/proceso/traslado/{id}/{accion}`, la
/// puerta de la web. La entrega de una que no va en ruta va por la de siempre (`mi-panel/proceso/{id}/entregar`), que con un
/// traslado llama a `EnRuta::entregar`.
class TrasladoPasoPantalla extends StatefulWidget {
  const TrasladoPasoPantalla({
    super.key,
    required this.api,
    required this.paso,
    required this.id,
    required this.folio,
    this.fila = const {},
    this.maxFotos = 10,
    this.maxPredespacho = 20,
    this.maxFactura = 3,
    this.maxProblema = maxFotosProblemaDefault,
    this.motivosProblema = motivosProblemaDefault,
    this.alAprobarSalida,
  });

  final Api api;
  final PasoTraslado paso;
  final int id;
  final String folio;

  /// La fila de la lista: el chofer de la entrega.
  final Map<String, dynamic> fila;

  /// Las fotos de la entrega que caben (`max_fotos` del inicio del Proceso).
  final int maxFotos;
  final int maxPredespacho;
  final int maxFactura;
  final int maxProblema;
  final Map<String, String> motivosProblema;

  /// La salida aprobada (no al devolverla): lo que sigue, armar su ruta. Sin esto, se avisa y se vuelve.
  final VoidCallback? alAprobarSalida;

  @override
  State<TrasladoPasoPantalla> createState() => _TrasladoPasoPantallaState();
}

class _TrasladoPasoPantallaState extends State<TrasladoPasoPantalla> {
  Map<String, dynamic>? _d;
  String? _error;
  bool _ocupado = false;
  double _progreso = 0;

  /// Lo marcado en cada línea (apartado o correcto) y la nota de lo que no cuadra.
  final _marcas = <int, bool>{};
  final _notasLinea = <int, TextEditingController>{};
  final _notas = TextEditingController();
  final _motivo = TextEditingController();

  /// Rechazar: el primer toque abre el motivo, que es obligatorio.
  bool _rechazando = false;
  final _fotos = <File>[];

  /// Las fotos de la factura del traslado en el predespacho: de 1 a [widget.maxFactura].
  final _factura = <File>[];
  PredespachoPendiente? _predespachoOffline;

  int get _uidCola {
    final u = widget.api.cacheOffline?.usuarioActual ?? 0;
    return u > 0 ? u : (ColaPredespachoOffline.enModoPrueba ? 1 : 0);
  }

  AlmacenLocal? get _localCola => widget.api.cacheOffline?.almacen;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    for (final c in _notasLinea.values) {
      c.dispose();
    }
    _notas.dispose();
    _motivo.dispose();
    super.dispose();
  }

  void _aplicarDetalle(Map<String, dynamic> r) {
    for (final l in aListaDeMapas(r['lineas'])) {
      final id = aInt(l['id']);
      _marcas[id] = widget.paso == PasoTraslado.apartar ? aBool(l['apartado']) : aBool(l['ok']);
      _notasLinea[id] ??= TextEditingController(text: txt(l, 'nota'));
    }
    _d = r;
    _aplicarPredespachoOffline();
  }

  void _aplicarPredespachoOffline() {
    if (widget.paso != PasoTraslado.apartar || _uidCola <= 0) return;
    final pend = ColaPredespachoOffline.instancia.buscar(
      _uidCola,
      esTraslado: true,
      entidadId: widget.id,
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
    if (widget.paso == PasoTraslado.apartar && _uidCola > 0) {
      await ColaPredespachoOffline.instancia.cargar(_uidCola, local: _localCola);
    }
    final ruta = '/mi-panel/proceso/${widget.id}';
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
  Map<String, dynamic> get _puede => aMapa(_d?['puede']);
  String get _origen => txt(aMapa(_d?['origen']), 'nombre');
  String get _destino => txt(aMapa(_d?['destino']), 'nombre');
  int get _faltan => aInt(_d?['faltan']);
  String get _base => '/mi-panel/proceso/traslado/${widget.id}';
  Color get _fondo => pal.pantalla(pal.superficie);

  /// Lo que se hace de verdad: el paso pedido, si el traslado sigue ahí y quien mira puede. Si otro ya lo movió, la hoja
  /// solo se ve (como la web, que en ese caso pinta la hoja sin botones).
  PasoTraslado get _modo {
    final pu = _puede;
    return switch (widget.paso) {
      PasoTraslado.autorizar when aBool(pu['autorizar']) => PasoTraslado.autorizar,
      PasoTraslado.reenviar when aBool(pu['reenviar']) => PasoTraslado.reenviar,
      PasoTraslado.facturar when aBool(pu['facturar']) => PasoTraslado.facturar,
      PasoTraslado.apartar when aBool(pu['apartar']) => PasoTraslado.apartar,
      PasoTraslado.verificar when aBool(pu['verificar']) => PasoTraslado.verificar,
      PasoTraslado.devolverPredespacho when aBool(pu['devolver_predespacho']) || aBool(pu['verificar']) => PasoTraslado.devolverPredespacho,
      PasoTraslado.entregar => PasoTraslado.entregar,
      PasoTraslado.verEntrega => PasoTraslado.verEntrega,
      _ => PasoTraslado.ver,
    };
  }

  String get _titulo => switch (widget.paso) {
        PasoTraslado.ver => 'Transferencia',
        PasoTraslado.verEntrega => 'Detalle de entrega',
        PasoTraslado.autorizar => 'Autorizar',
        PasoTraslado.reenviar => 'Rechazada',
        PasoTraslado.facturar => 'Facturar',
        PasoTraslado.apartar => 'Predespacho',
        PasoTraslado.verificar => 'Verificación',
        PasoTraslado.devolverPredespacho => 'Devolver a predespacho',
        PasoTraslado.entregar => 'Entrega',
      };

  /// El paso hecho: el aviso del servidor y de vuelta a la lista, que se pone al día.
  Future<void> _hacer(Future<Map<String, dynamic>> Function() pedir, {bool cerrar = true, VoidCallback? alLograr}) async {
    if (_ocupado) return;
    setState(() {
      _ocupado = true;
      _progreso = 0;
    });
    try {
      final r = exigirExito(await pedir());
      if (!mounted) return;
      // Quien sigue en otra pantalla (armar la ruta) lo dice ahí, y el aviso le taparía lo que hay que elegir.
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

  /// Lo marcado, como `marcadas` de la web: `{línea: {apartado}}` en el predespacho y `{línea: {ok, nota}}` al verificar.
  String _lineasJson() {
    final m = <String, dynamic>{};
    for (final l in _lineas) {
      final id = aInt(l['id']);
      final on = _marcas[id] ?? false;
      m['$id'] = _modo == PasoTraslado.apartar ? {'apartado': on ? 1 : 0} : {'ok': on ? 1 : 0, 'nota': on ? '' : (_notasLinea[id]?.text.trim() ?? '')};
    }
    return jsonEncode(m);
  }

  int get _marcadas => _lineas.where((l) => _marcas[aInt(l['id'])] ?? false).length;

  // ── Los botones ──

  /// Autorizar ES facturar (`Autorizacion::autorizar`): sale del stock del origen y queda en tránsito.
  Future<void> _autorizar() => _hacer(() => widget.api.post('$_base/autorizar'));

  /// Rechazar no la borra: vuelve a quien la pidió, con el motivo, para que la corrija.
  Future<void> _rechazar() async {
    if (!_rechazando) {
      setState(() => _rechazando = true);
      return;
    }
    final motivo = _motivo.text.trim();
    if (motivo.length < 5) {
      avisoCorto(context, 'Escribe el motivo del rechazo: quien lo pidió lo necesita para corregirlo.', mal: true);
      return;
    }
    await _hacer(() => widget.api.post('$_base/rechazar', {'motivo': motivo}));
  }

  Future<void> _reenviar() => _hacer(() => widget.api.post('$_base/reenviar'));

  Future<void> _facturar() => _hacer(() => widget.api.post('$_base/facturar'));

  Future<void> _guardarPredespachoLocal({required bool confirmar}) async {
    final uid = _uidCola;
    if (uid <= 0) return;
    final clave = PredespachoPendiente.armarClave(esTraslado: true, entidadId: widget.id);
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
        esTraslado: true,
        entidadId: widget.id,
        folio: widget.folio,
        clienteODestino: _destino.isNotEmpty ? _destino : txt(aMapa(widget.fila['traslado']), 'destino'),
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
        '$_base/apartar',
        {'lineas': _lineasJson(), 'notas': _notas.text.trim(), 'confirmar': '0'},
      ));
      if (_uidCola > 0 && _factura.isEmpty && _fotos.isEmpty) {
        await ColaPredespachoOffline.instancia.eliminar(
          _uidCola,
          esTraslado: true,
          entidadId: widget.id,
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
      avisoCorto(context, 'Falta la foto de la factura del traslado: es obligatoria.', mal: true);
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
        '$_base/apartar',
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
          esTraslado: true,
          entidadId: widget.id,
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
        avisoCorto(context, '📦 Predespacho de transferencia guardado sin conexión. Se enviará al volver la señal.');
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
      avisoCorto(context, 'Faltan $faltan producto(s) por marcar como correctos. Si no cuadran, devuélvela al almacén.', mal: true);
      return;
    }
    await _hacer(() => widget.api.post('$_base/verificar', {'lineas': _lineasJson(), 'notas': _notas.text.trim(), 'decision': 'aprobar'}),
        alLograr: widget.alAprobarSalida);
  }

  /// Devolverla al almacén NO la mueve de paso en el stock (`Despacho`): vuelve a «Devueltos» del predespacho.
  Future<void> _devolver() async {
    if (_notas.text.trim().isEmpty) {
      avisoCorto(context, 'Escribe la observación para el almacén.', mal: true);
      return;
    }
    await _hacer(() => widget.api.post('$_base/verificar', {'lineas': _lineasJson(), 'notas': _notas.text.trim(), 'decision': 'rechazar'}));
  }

  /// Una transferencia en camino que no va en una ruta (la sacaron en la web): se entrega aquí con sus fotos, y entra el
  /// stock al destino.
  Future<void> _entregar() async {
    if (_fotos.isEmpty) {
      avisoCorto(context, 'Falta la foto de la entrega: es obligatoria.', mal: true);
      return;
    }
    await _hacer(() => widget.api.enviarConFotos(
          '/mi-panel/proceso/${widget.id}/entregar',
          campos: {'notas': _notas.text.trim()},
          fotos: _fotos,
          alProgreso: (p) => setState(() => _progreso = p),
        ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _fondo,
      appBar: AppBar(title: Text('$_titulo · ${widget.folio}'), backgroundColor: _fondo),
      body: _d == null ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar) : _cuerpo(),
      bottomNavigationBar: _d == null ? null : _pie(),
    );
  }

  Widget? _pie() {
    final facturaUrl = txt(_d ?? const {}, 'factura_url');
    final botones = switch (_modo) {
      PasoTraslado.autorizar => [
          PasoBoton(texto: _rechazando ? 'Confirmar rechazo' : 'Rechazar', color: _rojo, claro: !_rechazando, alTocar: _rechazar),
          // Con lo que no alcanza en el origen no se autoriza (`Autorizacion::faltantes`): se corrige o se rechaza.
          PasoBoton(texto: '✓ Autorizar y facturar', color: _verde, alTocar: _faltan > 0 ? null : _autorizar),
        ],
      PasoTraslado.reenviar => [PasoBoton(texto: 'Enviar otra vez', color: _verde, alTocar: _reenviar)],
      PasoTraslado.facturar => [PasoBoton(texto: '🧾 Facturar', color: _verde, alTocar: _facturar)],
      PasoTraslado.apartar => [
          PasoBoton(texto: 'Guardar avance', color: pal.azulPrimario, claro: true, alTocar: _guardarAvance),
          PasoBoton(texto: '✓ Confirmar', color: _verde, alTocar: _confirmarApartado),
        ],
      PasoTraslado.verificar => [
          PasoBoton(texto: '↩ Devolver al almacén', color: _rojo, claro: true, alTocar: _devolver),
          PasoBoton(texto: '✓ Aprobar salida', color: _verde, alTocar: _aprobarSalida),
        ],
      PasoTraslado.devolverPredespacho => [
          PasoBoton(texto: '↩ Devolver al almacén (predespacho)', color: _rojo, alTocar: _devolver),
        ],
      PasoTraslado.entregar => [PasoBoton(texto: '✓ Marcar entregado', color: _verde, alTocar: _entregar)],
      PasoTraslado.ver || PasoTraslado.verEntrega => [
          if (facturaUrl.isNotEmpty)
            PasoBoton(
              texto: '🧾 Ver factura',
              color: pal.azulPrimario,
              claro: true,
              alTocar: () => abrirFacturaTraslado(context, widget.api, id: widget.id, folio: widget.folio),
            ),
        ],
    };
    if (botones.isEmpty) return null;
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
              if (_ocupado && _progreso > 0 && _progreso < 1)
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
    final modo = _modo;
    final hijos = <Widget>[
      if (esRespuestaOffline(d))
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: BannerDatosOffline(guardadoEn: fechaRespuestaOffline(d), alReintentar: _cargar),
        ),
      BoletoTraslado(d: d, fondo: _fondo),
    ];
    if (modo == PasoTraslado.apartar && _predespachoOffline != null) {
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
    if (widget.paso != PasoTraslado.ver && modo == PasoTraslado.ver) {
      hijos.add(Recuadro(
        tono: Recuadro.ambar,
        titulo: 'Ya cambió de paso',
        texto: 'Esta transferencia ya no está en «$_titulo», o no te toca a ti: aquí solo se ve. Vuelve y actualiza la lista.',
      ));
    }
    final rechazo = aMapa(d['rechazo']);
    if (rechazo.isNotEmpty) {
      final esAlm = txt(rechazo, 'origen') == 'almacen';
      final quien = txt(rechazo, 'quien').isEmpty ? (esAlm ? 'Almacén' : 'Dirección') : txt(rechazo, 'quien');
      hijos.add(Recuadro(
        tono: Recuadro.rojo,
        titulo: '${esAlm ? '⚠ Problema reportado en almacén · ' : '✕ Rechazada por '}$quien${txt(rechazo, 'cuando').isEmpty ? '' : ' · ${txt(rechazo, 'cuando')}'}',
        texto: txt(rechazo, 'motivo'),
      ));
      final fotosProb = _fotosDe(d, 'problema_almacen');
      if (fotosProb.isNotEmpty) hijos.add(PasoBloque(titulo: 'Fotos del problema', child: PasoMiniaturas(urls: fotosProb)));
    }
    final rutaActiva = aMapa(d['ruta_activa']);
    if (aBool(_puede['sacar_de_ruta']) && rutaActiva.isNotEmpty) {
      final choferAct = txt(rutaActiva, 'chofer').isNotEmpty ? txt(rutaActiva, 'chofer') : txt(d, 'chofer');
      hijos.add(PasoBloque(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '🚚 En ruta (${txt(rutaActiva, 'nombre')})${choferAct.isEmpty ? '' : ' con $choferAct'}',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF991B1B))),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              key: const ValueKey('tr_sacar_de_ruta'),
              onPressed: _ocupado
                  ? null
                  : () async {
                      final motivo = await pedirMotivoDevolverVerificacion(
                        context,
                        folio: widget.folio,
                        chofer: choferAct,
                        rutaNombre: txt(rutaActiva, 'nombre'),
                        esTraslado: true,
                      );
                      if (motivo == null || !mounted) return;
                      await _hacer(
                        () => widget.api.post('/mi-panel/rutas/paradas/${aInt(rutaActiva['parada'])}/quitar', {'motivo': motivo}),
                      );
                    },
              style: OutlinedButton.styleFrom(
                backgroundColor: pal.claro(const Color(0xFFFEF2F2)),
                foregroundColor: pal.oscuro(const Color(0xFFB91C1C)),
                side: BorderSide(color: pal.claro(const Color(0xFFFCA5A5))),
                minimumSize: const Size.fromHeight(44),
              ),
              child: const Text('↩ Devolver de la ruta a Verificación', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ));
    }
    if (txt(d, 'nota').isNotEmpty) {
      hijos.add(PasoBloque(titulo: '📝 Nota de la solicitud', child: Text(txt(d, 'nota'), style: TextStyle(fontSize: 13.5, color: pal.tinta2, height: 1.4))));
    }
    if (aBool(_puede['autorizar']) && _faltan > 0) {
      hijos.add(Recuadro(
        tono: Recuadro.rojo,
        titulo: 'No alcanza el stock en $_origen',
        texto: '${_faltan == 1 ? 'Un producto pide' : '$_faltan productos piden'} más de lo que hay. '
            'Corrígela en Transferencias de stock, en el sistema, o recházala con el motivo.',
      ));
    }
    switch (modo) {
      case PasoTraslado.apartar:
        final devuelto = aMapa(d['devuelto']);
        if (devuelto.isNotEmpty) {
          hijos.add(Recuadro(
            tono: Recuadro.ambar,
            titulo: '↩ Lo devolvió logística${txt(devuelto, 'quien').isEmpty ? '' : ' · ${txt(devuelto, 'quien')}'}',
            texto: txt(devuelto, 'notas'),
            pie: txt(devuelto, 'diferencias').isEmpty ? '' : 'No cuadra: ${txt(devuelto, 'diferencias')}',
          ));
        }
        hijos
          ..add(_bloqueLineas(marcar: true))
          ..add(_zonaFotos(
            clave: 'factura',
            titulo: '🧾 Foto de la factura del traslado',
            derecha: widget.maxFactura > 1 ? 'obligatoria · de 1 a ${widget.maxFactura}' : 'obligatoria · solo una',
            lista: _factura,
            max: widget.maxFactura,
          ));
        if (txt(d, 'factura_url').isNotEmpty) {
          hijos.add(Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Center(
              child: TextButton.icon(
                key: const ValueKey('tr_imprimir_factura'),
                onPressed: () => abrirFacturaTraslado(context, widget.api, id: widget.id, folio: widget.folio),
                icon: const Icon(Icons.print_outlined, size: 18),
                label: const Text('Ver la factura para imprimirla'),
              ),
            ),
          ));
        }
        hijos
          ..add(_zonaFotos(
            clave: 'productos',
            titulo: '📷 Fotos de los productos',
            derecha: 'obligatoria · de 1 a ${widget.maxPredespacho}',
            lista: _fotos,
            max: widget.maxPredespacho,
          ))
          ..add(PasoBloque(child: _campoNotas('Nota para logística (opcional)', _notas)));
        if (aBool(_puede['reportar_problema'])) {
          hijos.add(ReportarProblemaPredespacho(
            api: widget.api,
            ruta: '$_base/reportar_problema',
            esTraslado: true,
            lineas: _lineas,
            maxFotos: widget.maxProblema,
            motivos: widget.motivosProblema,
            ocupado: _ocupado,
            alCambiarOcupado: (v) => setState(() => _ocupado = v),
            alReportar: () {
              if (mounted) Navigator.of(context).pop(true);
            },
          ));
        }
        hijos.add(_historial(d));
      case PasoTraslado.verificar || PasoTraslado.devolverPredespacho:
        final noEnt = aMapa(d['no_entregado']).isNotEmpty ? aMapa(d['no_entregado']) : aMapa(widget.fila['no_entregado']);
        if (noEnt.isNotEmpty) {
          hijos.add(Recuadro(
            tono: Recuadro.ambar,
            titulo: '⚠ Devuelto por el chofer${txt(noEnt, 'quien').isEmpty ? '' : ' · ${txt(noEnt, 'quien')}'}${txt(noEnt, 'cuando').isEmpty ? '' : ' · ${txt(noEnt, 'cuando')}'}',
            texto: txt(noEnt, 'notas'),
          ));
        }
        final factura = _fotosDe(d, 'factura');
        final apartado = _fotosDe(d, 'apartado');
        if (factura.isNotEmpty) hijos.add(PasoBloque(titulo: 'Factura del traslado', child: PasoMiniaturas(urls: factura)));
        if (apartado.isNotEmpty) hijos.add(PasoBloque(titulo: 'Así lo dejó el almacén', child: PasoMiniaturas(urls: apartado)));
        hijos
          ..add(_bloqueLineas(marcar: true, conNota: true))
          ..add(PasoBloque(
              child: _campoNotas(
                  modo == PasoTraslado.devolverPredespacho
                      ? 'Observación para el almacén (obligatoria)'
                      : 'Observación (obligatoria para devolver)',
                  _notas)))
          ..add(_historial(d));
      case PasoTraslado.entregar:
        final chofer = txt(widget.fila, 'chofer');
        hijos
          ..add(PasoBloque(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MiniEtiqueta('Llega a'),
                Text(_destino.isEmpty ? '—' : _destino, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                if (chofer.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  MiniEtiqueta('Chofer'),
                  Text(chofer, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                ],
              ],
            ),
          ))
          ..add(_bloqueLineas(marcar: false))
          ..add(_zonaFotos(clave: 'entrega', titulo: '📷 Fotos de la entrega', derecha: 'obligatoria · de 1 a ${widget.maxFotos}', lista: _fotos, max: widget.maxFotos))
          ..add(PasoBloque(child: _campoNotas('Nota de la entrega (opcional)', _notas)))
          ..add(_historial(d));
      case PasoTraslado.verEntrega:
        final ent = aMapa(d['entregado']).isNotEmpty ? aMapa(d['entregado']) : aMapa(widget.fila['entregado']);
        final fotos = aMapa(d['fotos']).isNotEmpty ? aMapa(d['fotos']) : aMapa(widget.fila['fotos']);
        final fotosMini = aMapa(d['fotos_mini']).isNotEmpty ? aMapa(d['fotos_mini']) : aMapa(widget.fila['fotos_mini']);
        final soportes = aListaDeMapas(d['soportes']).isNotEmpty ? aListaDeMapas(d['soportes']) : aListaDeMapas(widget.fila['soportes']);
        final quienEnt = [txt(ent, 'quien'), txt(d, 'chofer'), txt(widget.fila, 'chofer')].firstWhere((s) => s.isNotEmpty, orElse: () => '—');
        final fechaEnt = txt(ent, 'fecha_completa').isNotEmpty ? txt(ent, 'fecha_completa') : txt(ent, 'cuando');
        final dirEnt = txt(d, 'direccion').isNotEmpty ? txt(d, 'direccion') : txt(widget.fila, 'direccion');
        final mapaEnt = txt(d, 'mapa').isNotEmpty ? txt(d, 'mapa') : txt(widget.fila, 'mapa');
        final facNum = txt(d, 'factura').isNotEmpty ? txt(d, 'factura') : (txt(widget.fila, 'factura').isNotEmpty ? txt(widget.fila, 'factura') : widget.folio);
        hijos
          ..add(HeroEntrega(
            tituloEstado: '✅ Transferencia entregada',
            fechaEnt: fechaEnt,
            quienEnt: quienEnt,
            etiquetaModalidad: 'Destino',
            valorModalidad: _destino,
            etiquetaFactura: 'Factura / Folio',
            facNum: facNum,
            etiquetaDireccion: 'Ubicación destino',
            dirEnt: dirEnt,
            notasEnt: txt(ent, 'notas'),
            mapaEnt: mapaEnt,
          ))
          ..add(SoportesDelPedido(
            soportes: soportes,
            fotos: fotos,
            fotosMini: fotosMini,
            entregado: true,
            esTraslado: true,
            enHoja: true,
            margen: const EdgeInsets.only(top: 12, bottom: 12),
          ))
          ..add(_bloqueLineas(marcar: false, conPrecio: true))
          ..add(_historial(d));
      case PasoTraslado.ver || PasoTraslado.autorizar || PasoTraslado.reenviar || PasoTraslado.facturar:
        hijos.add(_bloqueLineas(marcar: false, conPrecio: true));
        if (modo == PasoTraslado.autorizar) {
          // Rechazando, lo que importa es el motivo: la nota de autorizar ya no viene al caso.
          hijos.add(_rechazando
              ? PasoBloque(child: _campoNotas('Motivo del rechazo · vuelve a quien la pidió *', _motivo, enfocar: true))
              : NotaDeTraslado(
                  titulo: 'Al autorizar se factura sola:',
                  texto: 'sale del stock de $_origen y queda en tránsito hasta que se entregue en $_destino.',
                ));
        } else if (modo == PasoTraslado.reenviar) {
          hijos.add(const NotaDeTraslado(
            titulo: 'Para corregirla',
            texto: 'entra a Transferencias de stock, en el sistema: al guardarla vuelve sola a Dirección. Si ya está bien, envíala otra vez desde aquí.',
          ));
        } else if (modo == PasoTraslado.facturar) {
          hijos.add(NotaDeTraslado(titulo: 'Al facturar', texto: 'sale del stock de $_origen y queda en tránsito.'));
        }
        hijos.add(_historial(d));
    }
    return ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 24), children: hijos);
  }

  Widget _bloqueLineas({required bool marcar, bool conNota = false, bool conPrecio = false}) {
    final total = _lineas.length;
    final hechas = _marcadas;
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
            LineaDeTraslado(
              l: _lineas[i],
              origen: _origen,
              primera: i == 0,
              conPrecio: conPrecio,
              izquierda: marcar
                  ? PasoMarca(
                      on: _marcas[aInt(_lineas[i]['id'])] ?? false,
                      alTocar: () => setState(() => _marcas[aInt(_lineas[i]['id'])] = !(_marcas[aInt(_lineas[i]['id'])] ?? false)),
                    )
                  : null,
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

  /// Lo que le ha pasado (el registro de actividad de la web), del primer paso al último como el historial de un pedido.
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

/// Un producto de la transferencia (`lineasTrasladoHtml`): lo que sale (en bultos o sueltas, como se pidió) y lo que entra
/// en el destino en unidades. Con [conPrecio], su P1 y lo que hay en el origen; en rojo si no alcanza. Al marcar
/// (predespacho, verificación) la cantidad va debajo del nombre y a todo lo ancho: con la marca y una columna a la derecha,
/// el nombre se quedaba en palabras sueltas en un teléfono de 360.
class LineaDeTraslado extends StatelessWidget {
  const LineaDeTraslado({super.key, required this.l, required this.origen, this.primera = false, this.conPrecio = false, this.izquierda, this.debajo});

  final Map<String, dynamic> l;
  final String origen;
  final bool primera;
  final bool conPrecio;

  /// La marca de apartado o de correcto, en los pasos.
  final Widget? izquierda;

  /// La nota de lo que no cuadra, al verificar.
  final Widget? debajo;

  @override
  Widget build(BuildContext context) {
    final imagen = urlDelSitio(txt(l, 'imagen'));
    final sub = [if (txt(l, 'sku').isNotEmpty) 'Cód. ${txt(l, 'sku')}', txt(l, 'tipo')].where((x) => x.isNotEmpty).join(' · ');
    final alcanza = l['alcanza'] == null || aBool(l['alcanza']);
    final hay = txt(l, 'hay');
    final entra = txt(l, 'entrada');
    final marcando = izquierda != null;
    final alinear = marcando ? TextAlign.left : TextAlign.right;
    final sale = Text.rich(
      TextSpan(children: [
        TextSpan(text: txt(l, 'cantidad'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
        TextSpan(text: ' ${txt(l, 'unidad')}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.gris)),
      ]),
      textAlign: alinear,
      style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
    );
    final entran = entra.isEmpty
        ? null
        : Text('entran $entra', textAlign: alinear, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.oscuro(cianTraslado)));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(border: primera ? null : Border(top: BorderSide(color: pal.rayaSuave))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (izquierda != null) ...[izquierda!, const SizedBox(width: 8)],
              // Sin foto no va la caja vacía: le quitaba al nombre el ancho que necesita.
              if (imagen.isNotEmpty) ...[
                GestureDetector(
                  onTap: () => verImagenes(context, [NetworkImage(imagen)], titulo: txt(l, 'producto')),
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
                    clipBehavior: Clip.antiAlias,
                    child: FotoDeRed(imagen, respaldo: const Center(child: Text('📦', style: TextStyle(fontSize: 18)))),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(txt(l, 'producto'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                    if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 11.5, color: pal.gris)),
                    if (conPrecio && l['precio'] != null)
                      Text('${usd(l['precio'])} c/u al P1', style: TextStyle(fontSize: 11.5, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()])),
                    if (conPrecio && hay.isNotEmpty)
                      Text(
                        alcanza ? 'Hay en $origen: $hay' : '⚠ No alcanza: en $origen hay $hay',
                        key: ValueKey('tr_hay_${aInt(l['id'])}'),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: alcanza ? FontWeight.w400 : FontWeight.w700,
                          color: alcanza ? pal.gris : pal.oscuro(const Color(0xFFB91C1C)),
                        ),
                      ),
                    if (marcando)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Wrap(spacing: 8, runSpacing: 1, crossAxisAlignment: WrapCrossAlignment.center, children: [sale, if (entran != null) entran]),
                      ),
                  ],
                ),
              ),
              if (!marcando) ...[
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 128),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      sale,
                      if (entran != null) entran,
                      if (conPrecio && l['subtotal'] != null)
                        Text(usd(l['subtotal']), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                    ],
                  ),
                ),
              ],
            ],
          ),
          if (debajo != null) Padding(padding: const EdgeInsets.only(top: 6), child: debajo!),
        ],
      ),
    );
  }
}

/// Lo que pasa al tocar el botón de la hoja, en el cian de los traslados (`.pf-tr-nota`): «Al autorizar se factura sola…».
class NotaDeTraslado extends StatelessWidget {
  const NotaDeTraslado({super.key, required this.titulo, required this.texto});

  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFECFEFF)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.claro(const Color(0xFFA5F3FC))),
      ),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: '$titulo ', style: TextStyle(fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF164E63)))),
          TextSpan(text: texto),
        ]),
        style: TextStyle(fontSize: 13.5, height: 1.4, color: pal.oscuro(const Color(0xFF155E75))),
      ),
    );
  }
}

/// Un recuadro de lo que se torció o hay que saber: rojo (rechazada, no alcanza) o ámbar (devuelta por logística).
class Recuadro extends StatelessWidget {
  const Recuadro({super.key, required this.tono, required this.titulo, this.texto = '', this.pie = '', this.margen = const EdgeInsets.only(bottom: 12)});

  static const rojo = (fondo: Color(0xFFFEF2F2), borde: Color(0xFFFECACA), letra: Color(0xFF991B1B));
  static const ambar = (fondo: Color(0xFFFFFBEB), borde: Color(0xFFFDE68A), letra: Color(0xFF92400E));
  static const verde = (fondo: Color(0xFFECFDF5), borde: Color(0xFF86EFAC), letra: Color(0xFF047857));

  final ({Color fondo, Color borde, Color letra}) tono;
  final String titulo;
  final String texto;
  final String pie;
  final EdgeInsets margen;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: margen,
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
      decoration: BoxDecoration(color: pal.claro(tono.fondo), borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.claro(tono.borde))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.oscuro(tono.letra))),
          if (texto.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(texto, style: TextStyle(fontSize: 13, height: 1.4, color: pal.tinta2))),
          if (pie.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(pie, style: TextStyle(fontSize: 11.5, color: pal.gris))),
        ],
      ),
    );
  }
}
