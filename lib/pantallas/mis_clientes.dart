import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/cache_offline.dart';
import '../api/catalogo_offline.dart';
import '../api/clientes_nuevos_offline.dart';
import '../api/ficha_credito_offline.dart';
import '../api/hora_servidor.dart';
import '../api/pos_offline.dart';
import '../api/visitas_offline.dart';
import '../config.dart' show apiBase;
import '../estado/app_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart' show formatoMonto;
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart';
import '../ui/ficha_credito_cliente.dart';
import '../ui/ficha_tarjetas.dart' show compartirPdf, porcentajeVe;
import '../ui/foto_producto.dart';
import '../ui/historia_factura.dart';
import '../ui/tema.dart';
import 'cobro_mis.dart' show abrirFichaDeCobro;
import 'ficha_pedido.dart';
import 'visita_nueva.dart';
import 'visor_imagenes.dart';
import '../ui/apariencia.dart';

/// «Mis clientes» (`rutas/chat?vista=mi`, fase 6): la ruta del día, la cartera con sus filtros (y armarse la ruta de
/// hoy con ella), la ruta asignada, la ficha de cada cliente y lo que uno pidió o cobró. Contra los MISMOS endpoints
/// de `rutas/chat`; la visita va en `visita_nueva.dart`.
Future<void> abrirMisClientes(BuildContext context, Api api, {required int conv, int pestana = 0}) {
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MisClientesPantalla(api: api, conv: conv, pestana: pestana)));
}

const _verde = Color(0xFF13753C);
const _ambar = Color(0xFF93540A);
const _rojo = Color(0xFFB42318);
const _azul = Color(0xFF1D4ED8);

const _diasLargos = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];
const _mesesCortos = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
const _mesesLargos = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];

DateTime? _fecha(String ymd) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(ymd);
  return m == null ? null : DateTime.utc(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!), 12);
}

String _ymd(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

/// «22 oct 2026».
String fechaRuta(String ymd) {
  final d = _fecha(ymd);
  return d == null ? ymd : '${d.day} ${_mesesCortos[d.month - 1]} ${d.year}';
}

/// «Hoy», «Mañana», «Ayer» o «jueves 22 de octubre», contra el hoy del servidor.
String diaRelativo(String ymd, String hoy) {
  final d = _fecha(ymd);
  final h = _fecha(hoy);
  if (d == null || h == null) return ymd;
  return switch (d.difference(h).inDays) {
    0 => 'Hoy',
    1 => 'Mañana',
    -1 => 'Ayer',
    _ => '${_diasLargos[d.weekday - 1]} ${d.day} de ${_mesesLargos[d.month - 1]}',
  };
}

/// El número de WhatsApp de un móvil venezolano (`App\Rutas\Telefono::whatsapp`), o null si es un fijo.
String? whatsappDe(String telefono) {
  final d = telefono.replaceAll(RegExp(r'\D'), '');
  String? n;
  if (d.length == 12 && d.startsWith('58')) {
    n = d;
  } else if (d.length == 11 && d.startsWith('0')) {
    n = '58${d.substring(1)}';
  } else if (d.length == 10 && d.startsWith('4')) {
    n = '58$d';
  }
  return n != null && const ['412', '414', '416', '422', '424', '426'].contains(n.substring(2, 5)) ? n : null;
}

String _plata(dynamic n, String moneda) => '$moneda ${formatoMonto(aNum(n))}';

/// Un getter, no una constante: «Otro» lleva el gris del modo.
Map<String, (String, Color)> get _resultados => {
  'cobro': ('💵 Cobró', _verde),
  'no_estaba': ('🚫 No estaba', _rojo),
  'reagendar': ('📅 Reagendar', _ambar),
  'otro': ('📌 Otro', pal.gris),
};

const _etiquetasFiltro = {
  'todos': 'Todos',
  'asignados': 'Asignados',
  'con_deuda': 'Con deuda',
  'sin_deuda': 'Sin deuda',
  'visitados': 'Visitados',
  'pendientes': 'Pendientes',
  'sin_expediente': 'Falta expediente',
  'por_vencer': 'Por vencer (4 días o menos)',
  'vencidos_1': 'Vencidos (1 día o más)',
  'vencidos_5': 'Vencidos: justo 5 días',
  'vencidos_15': 'Vencidos: justo 15 días',
  'vencidos_30': 'Vencidos +30 días',
  'vencidos_60': 'Vencidos +60 días',
  'vencidos_90': 'Vencidos +90 días',
  'vencidos_120': 'Vencidos +120 días',
};

const _motivos = {'no_estaba': 'No estaba', 'reagendar': 'Reagendado', 'cobro': 'Cobró', 'otro': 'Otro'};

String _plural(int n, String uno, String varios) => n == 1 ? uno : varios;

const _sinVisita = {'': 'Sin visitar: todos', 'mas_1_mes': 'Última visita hace +1 mes', 'mas_3_meses': 'Hace +3 meses', 'mas_6_meses': 'Hace +6 meses', 'nunca': 'Nunca visitados'};

class MisClientesPantalla extends StatefulWidget {
  const MisClientesPantalla({super.key, required this.api, required this.conv, this.pestana = 0});

  final Api api;
  final int conv;

  /// 0 Hoy, 1 Clientes, 2 Asignada: la ficha «Ruta asignada» del chat abre en la suya.
  final int pestana;

  @override
  State<MisClientesPantalla> createState() => _MisClientesPantallaState();
}

class _MisClientesPantallaState extends State<MisClientesPantalla> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this, initialIndex: widget.pestana.clamp(0, 2))..addListener(_alCambiarPestana);
  Map<String, dynamic>? _inicio;
  String? _error;

  // Hoy
  String _fechaHoy = '';
  Map<String, dynamic>? _mi;
  bool _cargandoMi = false;
  int _vendedor = 0;

  // Clientes
  final _clientes = <Map<String, dynamic>>[];
  Map<String, dynamic>? _conteos;
  String _filtro = 'todos';
  String _sinVisitaSel = '';
  final _buscar = TextEditingController();
  Timer? _espera;
  int _pagina = 1;
  bool _hayMas = false;
  bool _cargandoClientes = false;
  double? _deudaTotal;
  bool _armando = false;
  final _elegidos = <int>[];
  bool _enviando = false;

  // Asignada
  Map<String, dynamic>? _asignada;

  // Offline
  bool _clientesOffline = false;
  String _clientesOfflineEn = '';
  bool _sincronizandoCola = false;

  AppEstado? get _app => context.read<AppEstado?>();
  int get _miUid => _app?.arranque?.usuarioId ?? aInt(aMapa(_inicio?['yo'])['id']);
  ColaVisitasOffline? get _colaVisitas => _app?.colaVisitas;

  @override
  void initState() {
    super.initState();
    _cargarInicio();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _buscar.dispose();
    _espera?.cancel();
    super.dispose();
  }

  void _alCambiarPestana() {
    if (_tabs.indexIsChanging) return;
    if (_tabs.index == 1 && _conteos == null && !_cargandoClientes) _cargarClientes(reiniciar: true);
    if (_tabs.index == 2 && _asignada == null) _cargarAsignada();
    setState(() {});
  }

  Future<void> _cargarInicio() async {
    final uid = _miUid;
    if (uid > 0) {
      unawaited(VisitasOffline.instancia.cargarResumen(uid).then((_) {
        if (mounted) setState(() {});
      }));
    }
    if (_inicio == null) {
      final cache = await widget.api.leerCache('/rutas/chat/inicio');
      if (cache != null && mounted && _inicio == null) {
        setState(() {
          _inicio = cache;
          _fechaHoy = aTexto(cache['hoy']);
          _error = null;
        });
      }
    }
    try {
      final r = exigirExito(await widget.api.get('/rutas/chat/inicio'));
      if (!mounted) return;
      if (!esRespuestaOffline(r) && _miUid > 0) {
        unawaited(VisitasOffline.instancia.guardarInicio(_miUid, r));
      }
      setState(() {
        _inicio = r;
        _fechaHoy = aTexto(r['hoy']);
        _error = null;
      });
      if (_colaVisitas != null && _miUid > 0) {
        unawaited(_colaVisitas!.cargar(_miUid, local: _app?.local));
      }
      _cargarMi();
      // La pestaña con la que se abrió no pasa por `_alCambiarPestana`.
      if (_tabs.index == 1) _cargarClientes(reiniciar: true);
      if (_tabs.index == 2) _cargarAsignada();
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.sinRed && _miUid > 0) {
        final sintetico = _inicio ??
            await VisitasOffline.instancia.leerOSintetizarInicio(
              _miUid,
              nombreUsuario: _app?.arranque?.nombre ?? '',
            );
        if (!mounted) return;
        setState(() {
          _inicio = sintetico;
          _fechaHoy = aTexto(sintetico['hoy']);
          _error = null;
        });
        if (_colaVisitas != null) {
          unawaited(_colaVisitas!.cargar(_miUid, local: _app?.local));
        }
        _cargarMi(silencioso: true);
        if (_tabs.index == 1) _cargarClientes(reiniciar: true);
        if (_tabs.index == 2) _cargarAsignada(silencioso: true);
        return;
      }
      setState(() => _error = e.status == 403 ? 'Tu rol no tiene rutas.' : (e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje));
    }
  }

  String get _hoy => aTexto(_inicio?['hoy']);
  bool get _puedeArmar => aBool(_inicio?['puede_armar']);
  bool get _puedeEvaluar =>
      (_inicio != null && _inicio!.containsKey('puede_evaluar'))
          ? aBool(_inicio!['puede_evaluar'])
          : (_mi != null && _mi!.containsKey('puede_evaluar') ? aBool(_mi!['puede_evaluar']) : true);

  int get _yoId => aInt(aMapa(_inicio?['yo'])['id']) > 0 ? aInt(aMapa(_inicio?['yo'])['id']) : _miUid;
  bool get _esOtroVendedor => _vendedor > 0 && _vendedor != _yoId;

  Future<void> _cargarMi({bool silencioso = false}) async {
    setState(() => _cargandoMi = true);
    try {
      final r = exigirExito(await widget.api.get('/rutas/chat/mi-ruta', query: {
        'fecha': _fechaHoy,
        if (_esOtroVendedor) 'vendedor_id': '$_vendedor',
      }));
      if (!mounted) return;
      if (!esRespuestaOffline(r) && _miUid > 0 && _fechaHoy == _hoy) {
        unawaited(VisitasOffline.instancia.guardarMiRuta(_miUid, r, vendedorId: _esOtroVendedor ? _vendedor : 0));
      }
      setState(() {
        _mi = r;
        _vendedor = aInt(r['vendedor_id']);
        _cargandoMi = false;
      });
      if (!esRespuestaOffline(r) && _app != null && _miUid > 0 && _fechaHoy == _hoy && r['ruta'] is Map) {
        unawaited(VisitasOffline.instancia.precalentarParadasDeHoy(
          widget.api,
          usuarioId: _miUid,
          paradas: aListaDeMapas(aMapa(r['ruta'])['paradas']),
        ));
      }
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.sinRed && _miUid > 0) {
        final localMi = await VisitasOffline.instancia.leerMiRuta(
          _miUid,
          vendedorId: _esOtroVendedor ? _vendedor : 0,
          fecha: _fechaHoy,
        );
        if (!mounted) return;
        if (localMi != null) {
          setState(() {
            _mi = localMi;
            if (aInt(localMi['vendedor_id']) > 0) _vendedor = aInt(localMi['vendedor_id']);
            _cargandoMi = false;
          });
          return;
        }
        setState(() {
          _mi ??= {
            'success': true,
            '_offline': true,
            'fecha': _fechaHoy,
            'hoy': _hoy,
            'vendedor_id': _vendedor > 0 ? _vendedor : _miUid,
            'puede_evaluar': _puedeEvaluar,
            'ruta': null,
          };
          _cargandoMi = false;
        });
        return;
      }
      setState(() => _cargandoMi = false);
      if (!silencioso) {
        avisoCorto(context, e.sinRed ? 'Sin conexión: no se pudo cargar la ruta.' : e.mensaje, mal: true);
      }
    }
  }

  Future<void> _cargarClientes({bool reiniciar = false}) async {
    if (reiniciar) {
      _pagina = 1;
    }
    setState(() => _cargandoClientes = true);
    final vidQuery = _esOtroVendedor ? _vendedor : 0;
    try {
      final r = exigirExito(await widget.api.get('/rutas/chat/mis-clientes', query: {
        'filtro': _filtro,
        if (_sinVisitaSel.isNotEmpty) 'sin_visita': _sinVisitaSel,
        if (_buscar.text.trim().isNotEmpty) 'buscar': _buscar.text.trim(),
        'pagina': '$_pagina',
        if (vidQuery > 0) 'vendedor_id': '$vidQuery',
      }));
      if (!mounted) return;
      final offline = esRespuestaOffline(r);
      final listaLlegada = aListaDeMapas(r['clientes']);
      // Si en modo offline la caché de «Yo» vino vacía (ej. Gerente/Admin), probamos la cartera consolidada del equipo.
      if (offline && listaLlegada.isEmpty && vidQuery == 0 && _miUid > 0) {
        final deEquipo = await VisitasOffline.instancia.consultarClientesLocal(
          _miUid,
          vendedorId: 0,
          filtro: _filtro,
          sinVisita: _sinVisitaSel,
          buscar: _buscar.text,
          pagina: _pagina,
          diasAlerta: aInt(_inicio?['dias_alerta']) > 0 ? aInt(_inicio?['dias_alerta']) : 15,
        );
        if (!mounted) return;
        if (deEquipo != null && aListaDeMapas(deEquipo['clientes']).isNotEmpty) {
          setState(() {
            if (reiniciar) _clientes.clear();
            _clientes.addAll(aListaDeMapas(deEquipo['clientes']));
            if (deEquipo['conteos'] is Map) _conteos = aMapa(deEquipo['conteos']);
            _hayMas = aBool(deEquipo['hay_mas']);
            _deudaTotal = deEquipo['deuda_total'] == null ? null : aNum(deEquipo['deuda_total']);
            _cargandoClientes = false;
            _clientesOffline = true;
            _clientesOfflineEn = fechaRespuestaOffline(deEquipo);
          });
          return;
        }
      }
      setState(() {
        if (reiniciar) _clientes.clear();
        _clientes.addAll(listaLlegada);
        if (r['conteos'] is Map) _conteos = aMapa(r['conteos']);
        _hayMas = aBool(r['hay_mas']);
        _deudaTotal = r['deuda_total'] == null ? null : aNum(r['deuda_total']);
        _cargandoClientes = false;
        _clientesOffline = offline;
        _clientesOfflineEn = offline ? fechaRespuestaOffline(r) : '';
      });
      if (!offline && _filtro == 'todos' && _sinVisitaSel.isEmpty && _buscar.text.trim().isEmpty && _pagina == 1 && _miUid > 0 && _app != null) {
        unawaited(VisitasOffline.instancia.guardarCartera(
          _miUid,
          listaLlegada,
          vendedorId: vidQuery,
          conteos: r['conteos'] is Map ? aMapa(r['conteos']) : null,
          deudaTotal: r['deuda_total'] == null ? null : aNum(r['deuda_total']),
          completa: !aBool(r['hay_mas']),
        ));
      }
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.sinRed && _miUid > 0) {
        final localRes = await VisitasOffline.instancia.consultarClientesLocal(
          _miUid,
          vendedorId: vidQuery,
          filtro: _filtro,
          sinVisita: _sinVisitaSel,
          buscar: _buscar.text,
          pagina: _pagina,
          diasAlerta: aInt(_inicio?['dias_alerta']) > 0 ? aInt(_inicio?['dias_alerta']) : 15,
        );
        if (!mounted) return;
        if (localRes != null) {
          setState(() {
            if (reiniciar) _clientes.clear();
            _clientes.addAll(aListaDeMapas(localRes['clientes']));
            if (localRes['conteos'] is Map) _conteos = aMapa(localRes['conteos']);
            _hayMas = aBool(localRes['hay_mas']);
            _deudaTotal = localRes['deuda_total'] == null ? null : aNum(localRes['deuda_total']);
            _cargandoClientes = false;
            _clientesOffline = true;
            _clientesOfflineEn = fechaRespuestaOffline(localRes);
          });
          return;
        }
      }
      setState(() => _cargandoClientes = false);
      avisoCorto(context, e.sinRed ? 'Sin conexión: no se pudieron cargar tus clientes.' : e.mensaje, mal: true);
    }
  }

  Future<void> _cargarAsignada({bool silencioso = false}) async {
    final vidQuery = _esOtroVendedor ? _vendedor : 0;
    try {
      final r = exigirExito(await widget.api.get('/rutas/chat/ruta-asignada', query: {if (vidQuery > 0) 'vendedor_id': '$vidQuery'}));
      if (!mounted) return;
      if (!esRespuestaOffline(r) && _miUid > 0) {
        unawaited(VisitasOffline.instancia.guardarRutaAsignada(_miUid, r, vendedorId: vidQuery));
      }
      setState(() => _asignada = r);
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.sinRed && _miUid > 0) {
        final localAsig = await VisitasOffline.instancia.leerRutaAsignada(_miUid, vendedorId: vidQuery);
        if (!mounted) return;
        if (localAsig != null) {
          setState(() => _asignada = localAsig);
          return;
        }
        setState(() => _asignada ??= {'success': true, '_offline': true, 'rutas': const [], 'puede_evaluar': _puedeEvaluar});
        return;
      }
      if (!silencioso) avisoCorto(context, e.sinRed ? 'Sin conexión.' : e.mensaje, mal: true);
    }
  }

  Future<void> _armar() async {
    if (_elegidos.isEmpty) return;
    setState(() => _enviando = true);
    try {
      final campos = <String, String>{for (var i = 0; i < _elegidos.length; i++) 'contactos[$i]': '${_elegidos[i]}'};
      final r = exigirExito(await widget.api.post('/rutas/mi-ruta/armar', campos));
      if (!mounted) return;
      avisoCorto(context, aTexto(r['msg']));
      setState(() {
        _armando = false;
        _elegidos.clear();
        _enviando = false;
        _fechaHoy = _hoy;
      });
      _tabs.index = 0;
      _cargarMi();
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _enviando = false);
      avisoCorto(context, e.sinRed ? 'No se pudo armar la ruta.' : e.mensaje, mal: true);
    }
  }

  Map<String, dynamic>? _buscarClienteLocal(int cliente) {
    for (final p in aListaDeMapas(aMapa(_mi?['ruta'])['paradas'])) {
      if (aInt(p['contact_id']) == cliente) return p;
    }
    for (final c in _clientes) {
      if (aInt(c['id']) == cliente) return c;
    }
    for (final r in aListaDeMapas(_asignada?['rutas'])) {
      for (final c in aListaDeMapas(r['clientes'])) {
        if (aInt(c['contact_id']) == cliente) return c;
      }
    }
    return null;
  }

  Future<void> _sincronizarPendientes() async {
    final cola = _colaVisitas;
    if (cola == null || _sincronizandoCola || _miUid <= 0) return;
    setState(() => _sincronizandoCola = true);
    try {
      final subidas = await cola.sincronizar(widget.api, _miUid, local: _app?.local);
      if (!mounted) return;
      if (subidas > 0) {
        avisoCorto(context, subidas == 1 ? '✅ Se subió 1 visita pendiente.' : '✅ Se subieron $subidas visitas pendientes.');
        _cargarMi(silencioso: true);
        if (_asignada != null) _cargarAsignada(silencioso: true);
      } else {
        final quedan = cola.pendientesDe(_miUid);
        final err = quedan.map((v) => v.ultimoError).whereType<String>().firstOrNull;
        avisoCorto(context, err ?? 'Todavía no hay conexión para subir las visitas.', mal: true);
      }
    } finally {
      if (mounted) setState(() => _sincronizandoCola = false);
    }
  }

  Future<void> _abrirHojaOffline() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (_) => _HojaRutaOffline(
        api: widget.api,
        usuarioId: _miUid,
        vendedorId: _vendedor,
        local: _app?.local,
        alSincronizar: () {
          if (!mounted) return;
          _cargarMi(silencioso: true);
          if (_asignada != null) _cargarAsignada(silencioso: true);
        },
        alPreparar: () {
          if (!mounted) return;
          setState(() {});
          _cargarInicio();
        },
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _visitar(int cliente, {int parada = 0, int ruta = 0, Map<String, dynamic>? clienteRespaldo}) async {
    var p = parada, r = ruta;
    // Desde la cartera: si el cliente está pendiente en MI ruta de hoy, la visita cierra esa parada y marca la llegada
    // (lo mismo que hace `paradaDeHoy` en el servidor, que sin la ruta no sabría a qué ruta apuntar la llegada).
    final mi = _mi;
    if (p == 0 && mi != null && aTexto(mi['fecha']) == _hoy && aInt(mi['vendedor_id']) == aInt(aMapa(_inicio?['yo'])['id']) && mi['ruta'] is Map) {
      final deHoy = aMapa(mi['ruta']);
      for (final x in aListaDeMapas(deHoy['paradas'])) {
        if (aInt(x['contact_id']) == cliente && aTexto(x['estado']) == 'pendiente') {
          p = aInt(x['id']);
          r = aInt(deHoy['id']);
          break;
        }
      }
    }
    final respaldo = clienteRespaldo ?? _buscarClienteLocal(cliente);
    final guardada = await abrirVisita(
      context,
      widget.api,
      cliente: cliente,
      parada: p,
      ruta: r,
      conv: widget.conv,
      clienteRespaldo: respaldo,
    );
    if (guardada != true || !mounted) return;
    _cargarMi(silencioso: true);
    if (_asignada != null) _cargarAsignada(silencioso: true);
  }

  Widget _bannerPendientes(List<VisitaPendiente> pendientes) {
    final err = pendientes.map((x) => x.ultimoError).whereType<String>().firstOrNull;
    return Material(
      color: const Color(0xFFFFF4E2),
      child: InkWell(
        onTap: _abrirHojaOffline,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Row(
            children: [
              const Text('⏳', style: TextStyle(fontSize: 16)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pendientes.length == 1
                          ? '1 visita guardada sin señal (${pendientes.first.horaCorta}) · se subirá al volver internet'
                          : '${pendientes.length} visitas guardadas sin señal · se subirán al volver internet',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(_ambar)),
                    ),
                    if (err != null && err.isNotEmpty)
                      Text(err, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: pal.oscuro(_rojo))),
                  ],
                ),
              ),
              TextButton(
                onPressed: _sincronizandoCola ? null : _sincronizarPendientes,
                child: Text(_sincronizandoCola ? 'Subiendo…' : 'Subir'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final i = _inicio;
    final preparado = VisitasOffline.instancia.resumenEnMemoria(_miUid) != null;
    final enOffline = esRespuestaOffline(_inicio) || esRespuestaOffline(_mi) || _clientesOffline || esRespuestaOffline(_asignada);
    final fechaOff = [
      fechaRespuestaOffline(_mi),
      _clientesOfflineEn,
      fechaRespuestaOffline(_asignada),
      fechaRespuestaOffline(_inicio),
    ].firstWhere((x) => x.isNotEmpty, orElse: () => '');
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.fondo,
        surfaceTintColor: Colors.white,
        foregroundColor: pal.tinta,
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(aTexto(aMapa(i?['yo'])['nombre']).isEmpty ? 'Mis clientes' : aTexto(aMapa(i?['yo'])['nombre']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            Text(const ['Ruta del día', 'Mis clientes', 'Ruta asignada'][_tabs.index], style: TextStyle(fontSize: 12.5, color: pal.gris)),
          ],
        ),
        actions: [
          IconButton(
            key: const ValueKey('mc_descarga_offline'),
            tooltip: 'Ruta y clientes sin conexión',
            onPressed: _abrirHojaOffline,
            icon: Icon(
              preparado ? Icons.offline_pin_rounded : Icons.download_for_offline_outlined,
              color: preparado ? _verde : pal.tinta,
            ),
          ),
          TextButton.icon(
            onPressed: i == null ? null : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MisPedidosPantalla(api: widget.api, conv: widget.conv))),
            icon: const Text('🧾'),
            label: const Text('Pedidos'),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          labelColor: pal.oscuro(azulGhm),
          indicatorColor: azulGhm,
          unselectedLabelColor: pal.gris,
          tabs: const [Tab(text: '🗺️ Hoy'), Tab(text: '👥 Clientes'), Tab(text: '📌 Asignada')],
        ),
      ),
      body: ValueListenableBuilder<int>(
        valueListenable: ColaVisitasOffline.instancia.cambios,
        builder: (context, _, __) {
          final pendientes = _colaVisitas != null ? _colaVisitas!.pendientesDe(_miUid) : const <VisitaPendiente>[];
          return Column(
            children: [
              if (pendientes.isNotEmpty) _bannerPendientes(pendientes),
              if (enOffline)
                BannerDatosOffline(
                  guardadoEn: fechaOff,
                  margen: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  alReintentar: () {
                    _cargarInicio();
                    if (_tabs.index == 1) _cargarClientes(reiniciar: true);
                    if (_tabs.index == 2) _cargarAsignada();
                  },
                ),
              Expanded(
                child: i == null
                    ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargarInicio)
                    : TabBarView(controller: _tabs, children: [_hoyTab(), _clientesTab(), _asignadaTab()]),
              ),
            ],
          );
        },
      ),
      bottomNavigationBar: _armando && _tabs.index == 1
          ? SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(_elegidos.isEmpty ? 'Toca los clientes' : (_elegidos.length == 1 ? '1 elegido' : '${_elegidos.length} elegidos'),
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                    ),
                    TextButton(onPressed: () => setState(() {
                          _armando = false;
                          _elegidos.clear();
                        }), child: const Text('Cancelar')),
                    FilledButton(
                      onPressed: _elegidos.isEmpty || _enviando ? null : _armar,
                      style: FilledButton.styleFrom(backgroundColor: azulGhm),
                      child: Text(_enviando ? 'Armando…' : 'Armar'),
                    ),
                  ],
                ),
              ),
            )
          : null,
      floatingActionButton: (_tabs.index == 1 && !_armando && _puedeCrearCliente != false)
          ? FloatingActionButton.extended(
              key: const ValueKey('mc_fab_nuevo_cliente'),
              onPressed: _abrirNuevoCliente,
              backgroundColor: azulGhm,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Nuevo cliente', style: TextStyle(fontWeight: FontWeight.w700)),
            )
          : null,
    );
  }

  // ── Nuevo cliente desde Mis clientes (FAB, online y offline) ──

  List<Map<String, dynamic>>? _locsNuevoCliente;
  int _locPredetNuevoCliente = 0;
  bool? _puedeCrearCliente;

  Future<List<Map<String, dynamic>>> _ubicacionesRespaldoOffline() async {
    final enCache = await widget.api.leerCache('/rutas/chat/cliente-nuevo/datos');
    if (enCache != null && aBool(enCache['puede_crear'])) {
      final locs = aListaDeMapas(enCache['ubicaciones']);
      if (locs.isNotEmpty) {
        _locPredetNuevoCliente = aInt(enCache['predeterminada_id']);
        return locs;
      }
    }
    if (_miUid > 0) {
      final posIni = await PosOffline.leerInicioCache(_miUid, 'pedido');
      if (posIni != null) {
        final locs = aListaDeMapas(posIni['ubicaciones']);
        if (locs.isNotEmpty) {
          _locPredetNuevoCliente = aInt(posIni['ubicacion']);
          return locs;
        }
      }
      final resCat = await CatalogoOffline.instancia.listarResumenes(_miUid);
      if (resCat.isNotEmpty) {
        final locs = [
          for (final r in resCat.values) {'id': r.locationId, 'nombre': r.nombre},
        ];
        _locPredetNuevoCliente = aInt(locs.first['id']);
        return locs;
      }
    }
    return const [];
  }

  Future<void> _abrirNuevoCliente() async {
    if (_puedeCrearCliente == null || _locsNuevoCliente == null) {
      try {
        final r = await widget.api.get('/rutas/chat/cliente-nuevo/datos');
        if (!mounted) return;
        setState(() {
          _puedeCrearCliente = aBool(r['puede_crear']);
          _locPredetNuevoCliente = aInt(r['predeterminada_id']);
          _locsNuevoCliente = aListaDeMapas(r['ubicaciones']);
        });
      } on ApiError catch (e) {
        if (!mounted) return;
        if (e.sinRed) {
          final respaldoLocs = await _ubicacionesRespaldoOffline();
          if (!mounted) return;
          if (respaldoLocs.isNotEmpty) {
            setState(() {
              _puedeCrearCliente = true;
              _locsNuevoCliente = respaldoLocs;
            });
          } else {
            avisoCorto(
              context,
              'Sin conexión: descarga al menos un almacén o paquete offline para registrar clientes sin señal.',
              mal: true,
            );
            return;
          }
        } else {
          avisoCorto(context, e.mensaje, mal: true);
          return;
        }
      } catch (e) {
        if (!mounted) return;
        avisoCorto(context, 'No se pudieron cargar las sedes: $e', mal: true);
        return;
      }
    }

    if (!mounted) return;
    if (_puedeCrearCliente != true) {
      avisoCorto(context, 'No tienes permiso para crear clientes.', mal: true);
      return;
    }

    final locs = _locsNuevoCliente ?? const <Map<String, dynamic>>[];
    if (locs.isEmpty) {
      avisoCorto(context, 'No tienes ninguna sede asignada para crear clientes.', mal: true);
      return;
    }

    final locInicial = locs.any((l) => aInt(l['id']) == _locPredetNuevoCliente)
        ? _locPredetNuevoCliente
        : aInt(locs.first['id']);

    final resultado = await showModalBottomSheet<({int id, Map<String, dynamic> cliente, bool iniciar, String msg})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: pal.tarjeta,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _HojaNuevoClienteCartera(
        api: widget.api,
        ubicaciones: locs,
        ubicacionInicial: locInicial,
        puedeIniciarVisita: _puedeEvaluar,
        usuarioId: _miUid,
        local: _app?.local,
      ),
    );

    if (resultado == null || !mounted) return;
    avisoCorto(context, resultado.msg.isNotEmpty ? resultado.msg : 'Cliente registrado.');
    _buscar.clear();
    unawaited(_cargarClientes(reiniciar: true));
    if (resultado.iniciar && resultado.id != 0 && _puedeEvaluar) {
      final cli = resultado.cliente;
      final respaldo = <String, dynamic>{
        ...cli,
        if (aTexto(cli['mobile']).isEmpty && aTexto(cli['telefono']).isNotEmpty) 'mobile': aTexto(cli['telefono']),
      };
      unawaited(_visitar(resultado.id, clienteRespaldo: respaldo));
    }
  }

  // ── Hoy ──

  Widget _hoyTab() {
    final d = _mi;
    final hoy = _hoy;
    final esHoy = _fechaHoy == hoy;
    return RefreshIndicator(
      onRefresh: _cargarMi,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () {
                  _fechaHoy = _ymd((_fecha(_fechaHoy) ?? DateTime.now()).subtract(const Duration(days: 1)));
                  _cargarMi();
                },
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    _fechaHoy = hoy;
                    _cargarMi();
                  },
                  child: Column(
                    children: [
                      Text(diaRelativo(_fechaHoy, hoy), textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
                      Text('${fechaRuta(_fechaHoy)}${esHoy ? '' : ' · toca para volver a hoy'}', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: pal.gris)),
                    ],
                  ),
                ),
              ),
              IconButton(
                onPressed: () {
                  _fechaHoy = _ymd((_fecha(_fechaHoy) ?? DateTime.now()).add(const Duration(days: 1)));
                  _cargarMi();
                },
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          if (d != null && aBool(d['elige_vendedor']) && aListaDeMapas(d['vendedores']).isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<int>(
                  value: aListaDeMapas(d['vendedores']).any((v) => aInt(v['id']) == _vendedor) ? _vendedor : null,
                  isExpanded: true,
                  items: [for (final v in aListaDeMapas(d['vendedores'])) DropdownMenuItem(value: aInt(v['id']), child: Text(aTexto(v['nombre'])))],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() {
                      _vendedor = v;
                      _conteos = null;
                      _asignada = null;
                    });
                    _cargarMi();
                  },
                ),
              ),
            ),
          if (_cargandoMi && d == null) const CargandoFicha() else if (d != null) ..._paradas(d),
        ],
      ),
    );
  }

  List<Widget> _paradas(Map<String, dynamic> d) {
    final r = d['ruta'] is Map ? aMapa(d['ruta']) : null;
    if (r == null) {
      return [
        _Vacio(
          icono: '🗓️',
          titulo: 'Sin ruta para ${diaRelativo(_fechaHoy, _hoy).toLowerCase()}',
          texto: aBool(d['puede_planificar']) ? 'Puedes armarla desde «Planificar».' : (_puedeArmar ? 'Ármala desde «Clientes» con «📌 Armar ruta».' : 'Tu gerente todavía no te la planificó.'),
        ),
      ];
    }
    final paradas = aListaDeMapas(r['paradas']);
    final total = aInt(r['total']);
    final visitados = aInt(r['visitados']);
    final pct = total == 0 ? 0 : (visitados * 100 / total).round();
    final pendientes = paradas.where((p) => aTexto(p['estado']) == 'pendiente').toList();
    final destinos = pendientes.map((p) => aTexto(p['destino'])).where((x) => x.isNotEmpty).toList();
    String? mapa;
    if (destinos.length >= 2) {
      final paso = destinos.sublist(0, destinos.length - 1).take(9).join('|');
      mapa = 'https://www.google.com/maps/dir/?api=1&destination=${Uri.encodeComponent(destinos.last)}&waypoints=${Uri.encodeComponent(paso)}&travelmode=driving';
    } else if (destinos.length == 1) {
      mapa = 'https://www.google.com/maps/dir/?api=1&destination=${Uri.encodeComponent(destinos.first)}&travelmode=driving';
    }
    final estado = aTexto(r['estado']);
    final puedeEvaluar = aBool(d['puede_evaluar']);
    return [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
        child: Row(
          children: [
            SizedBox(
              width: 76,
              height: 76,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CircularProgressIndicator(value: pct / 100, strokeWidth: 8, color: _verde, backgroundColor: pal.claro(Color(0xFFEEF1F5))),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('$pct%', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
                        Text('VISITADO', style: TextStyle(fontSize: 8, fontWeight: FontWeight.w800, color: pal.gris)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Row(
                children: [
                  Expanded(child: _Cifra(valor: '$visitados', titulo: 'visitados', color: _verde)),
                  const SizedBox(width: 8),
                  Expanded(child: _Cifra(valor: '${total - visitados}', titulo: 'pendientes', color: _ambar)),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('🛣️ ${aTexto(r['nombre'])}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta))),
                Pastilla(
                  const {'pendiente': 'Pendiente', 'en_progreso': 'En progreso', 'completada': 'Completada'}[estado] ?? estado,
                  fondo: estado == 'completada' ? const Color(0xFFE7F6ED) : (estado == 'en_progreso' ? const Color(0xFFFFF4E2) : const Color(0xFFF1F5F9)),
                  letra: estado == 'completada' ? _verde : (estado == 'en_progreso' ? _ambar : pal.gris),
                ),
              ],
            ),
            Text('👤 ${aTexto(r['vendedor'])}${aTexto(r['notas']).isEmpty ? '' : ' · 📝 ${aTexto(r['notas'])}'}', style: TextStyle(fontSize: 12.5, color: pal.gris)),
            if (mapa != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton(onPressed: () => abrirEnlace(context, mapa!), child: Text('🗺️ Ver en el mapa lo que falta (${destinos.length})')),
              ),
          ],
        ),
      ),
      if (!puedeEvaluar)
        Padding(
          padding: EdgeInsets.only(top: 10),
          child: Text('Tu rol no puede registrar visitas: ves la ruta, pero no puedes iniciar una.', style: TextStyle(fontSize: 13, color: pal.oscuro(_ambar))),
        ),
      const SizedBox(height: 10),
      for (final p in paradas) _parada(p, aInt(r['id']), puedeEvaluar),
    ];
  }

  Widget _parada(Map<String, dynamic> p, int rutaId, bool puedeEvaluar) {
    final visitada = aTexto(p['estado']) == 'visitado';
    final res = _resultados[aTexto(p['resultado'])];
    final destino = aTexto(p['destino']);
    final pend = !visitada && _colaVisitas != null
        ? _colaVisitas!.pendienteParaParadaOCliente(_miUid, paradaId: aInt(p['id']), clienteId: aInt(p['contact_id']))
        : null;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: visitada ? pal.claro(Color(0xFFBBE5C8)) : pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: visitada ? _verde : azulGhm, shape: BoxShape.circle),
                child: Text('${aInt(p['orden'])}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  onTap: aInt(p['contact_id']) > 0 ? () => abrirFichaCliente(context, widget.api, aInt(p['contact_id']), conv: widget.conv, alVisitar: () => _visitar(aInt(p['contact_id']), parada: aInt(p['id']), ruta: rutaId, clienteRespaldo: p)) : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(aTexto(p['nombre']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.tinta)),
                      if (aTexto(p['direccion']).isNotEmpty)
                        Text.rich(TextSpan(children: [
                          TextSpan(text: '📍 ${aTexto(p['direccion'])} '),
                          if (destino.isNotEmpty)
                            WidgetSpan(
                              child: GestureDetector(
                                onTap: () => abrirEnlace(context, 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(destino)}'),
                                child: Text('Mapa', style: TextStyle(fontSize: 12.5, color: pal.oscuro(_azul), fontWeight: FontWeight.w700)),
                              ),
                            ),
                        ]), style: TextStyle(fontSize: 12.5, color: pal.gris)),
                      if (aTexto(p['mobile']).isNotEmpty)
                        GestureDetector(
                          onTap: () => abrirEnlace(context, 'tel:${aTexto(p['mobile'])}'),
                          child: Text('📞 ${aTexto(p['mobile'])}', style: TextStyle(fontSize: 12.5, color: pal.oscuro(_azul))),
                        ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (visitada)
                            Pastilla('✅ Visitado${aTexto(p['hora_visita']).isEmpty ? '' : ' ${aTexto(p['hora_visita'])}'}', fondo: const Color(0xFFE7F6ED), letra: _verde)
                          else if (pend != null)
                            Pastilla('⏳ Guardada sin señal ${pend.horaCorta}', fondo: const Color(0xFFFFF4E2), letra: _ambar)
                          else
                            Pastilla('Pendiente', fondo: Color(0xFFF1F5F9), letra: pal.gris),
                          if (aTexto(p['hora_llegada']).isNotEmpty) Pastilla('🕒 Llegaste ${aTexto(p['hora_llegada'])}', fondo: const Color(0xFFE9EFF9), letra: _azul),
                          if (visitada && res != null) Pastilla(res.$1, fondo: res.$2.withValues(alpha: 0.1), letra: res.$2),
                        ],
                      ),
                      if (aTexto(p['nota']).isNotEmpty)
                        Padding(padding: const EdgeInsets.only(top: 4), child: Text('“${aTexto(p['nota'])}”', style: TextStyle(fontSize: 12.5, fontStyle: FontStyle.italic, color: pal.tinta2))),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (puedeEvaluar && aInt(p['contact_id']) > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: visitada
                  ? OutlinedButton(onPressed: () => _visitar(aInt(p['contact_id']), parada: aInt(p['id']), ruta: rutaId, clienteRespaldo: p), child: const Text('🔁 Visitar de nuevo'))
                  : FilledButton(
                      onPressed: () => _visitar(aInt(p['contact_id']), parada: aInt(p['id']), ruta: rutaId, clienteRespaldo: p),
                      style: FilledButton.styleFrom(backgroundColor: azulGhm),
                      child: const Text('🚀 Iniciar visita'),
                    ),
            ),
        ],
      ),
    );
  }

  // ── Clientes ──

  Widget _clientesTab() {
    final conteos = _conteos ?? const <String, dynamic>{};
    final sinVisita = aMapa(conteos['sin_visita']);
    final dMi = _mi;
    final vendedoresLista = dMi != null && aBool(dMi['elige_vendedor']) ? aListaDeMapas(dMi['vendedores']) : const <Map<String, dynamic>>[];
    return Column(
      children: [
        Container(
          color: pal.tarjeta,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            children: [
              if (vendedoresLista.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      key: const ValueKey('mc_clientes_vendedor_dd'),
                      value: vendedoresLista.any((v) => aInt(v['id']) == _vendedor) ? _vendedor : null,
                      isExpanded: true,
                      items: [for (final v in vendedoresLista) DropdownMenuItem(value: aInt(v['id']), child: Text(aTexto(v['nombre'])))],
                      onChanged: (v) {
                        if (v == null || v == _vendedor) return;
                        setState(() {
                          _vendedor = v;
                          _conteos = null;
                          _asignada = null;
                        });
                        _cargarMi(silencioso: true);
                        _cargarClientes(reiniciar: true);
                      },
                    ),
                  ),
                ),
              TextField(
                controller: _buscar,
                onChanged: (_) {
                  _espera?.cancel();
                  _espera = Timer(const Duration(milliseconds: 350), () => _cargarClientes(reiniciar: true));
                },
                decoration: InputDecoration(
                  hintText: 'Buscar por nombre, teléfono o RIF…',
                  prefixIcon: const Icon(Icons.search_rounded),
                  isDense: true,
                  filled: true,
                  fillColor: pal.superficie,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _Selector(
                      valor: _filtro,
                      opciones: [for (final e in _etiquetasFiltro.entries) (e.key, conteos.containsKey(e.key) ? '${e.value} (${aInt(conteos[e.key])})' : e.value)],
                      alElegir: (v) {
                        setState(() => _filtro = v);
                        _cargarClientes(reiniciar: true);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _Selector(
                      valor: _sinVisitaSel,
                      opciones: [for (final e in _sinVisita.entries) (e.key, sinVisita.containsKey(e.key) ? '${e.value} (${aInt(sinVisita[e.key])})' : e.value)],
                      alElegir: (v) {
                        setState(() => _sinVisitaSel = v);
                        _cargarClientes(reiniciar: true);
                      },
                    ),
                  ),
                ],
              ),
              if (_puedeArmar)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => setState(() {
                      _armando = !_armando;
                      _elegidos.clear();
                    }),
                    child: Text(_armando ? '✕ Dejar' : '📌 Armar ruta'),
                  ),
                ),
              if (_filtro == 'con_deuda' && _deudaTotal != null)
                Text('${_clientes.length} clientes deben · ${usd(_deudaTotal)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(_rojo))),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _cargarClientes(reiniciar: true),
            child: _clientes.isEmpty && !_cargandoClientes
                ? ListView(children: [
                    _Vacio(icono: '👥', titulo: 'Ningún cliente aquí', texto: _buscar.text.trim().isNotEmpty ? 'Prueba con otra búsqueda.' : 'Con este filtro no hay ninguno.'),
                  ])
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
                    itemCount: _clientes.length + 1,
                    itemBuilder: (context, i) {
                      if (i == _clientes.length) {
                        if (_cargandoClientes) return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
                        if (!_hayMas) return const SizedBox.shrink();
                        return TextButton(
                          onPressed: () {
                            _pagina++;
                            _cargarClientes();
                          },
                          child: const Text('Ver más'),
                        );
                      }
                      return _filaCliente(_clientes[i]);
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _filaCliente(Map<String, dynamic> c) {
    final id = aInt(c['id']);
    final pend = _colaVisitas?.pendienteParaParadaOCliente(_miUid, clienteId: id);
    final elegido = _elegidos.contains(id);
    final asignado = aBool(c['asignado']);
    final deuda = aNum(c['deuda']);
    final dias = c['dias_sin_visitar'];
    final wa = whatsappDe(aTexto(c['mobile']));
    final alerta = aInt(_inicio?['dias_alerta']) > 0 ? aInt(_inicio?['dias_alerta']) : 15;
    final expDisponible = aBool(c['expediente_disponible']);
    final expTotal = aInt(c['expediente_total']) > 0 ? aInt(c['expediente_total']) : 7;
    final expListos = aInt(c['expediente_listos']);
    final expCompleto = aBool(c['expediente_completo']) || expListos >= expTotal;
    final faltanInfo = [
      for (final x in (c['datos_faltantes'] is List ? c['datos_faltantes'] as List : const []))
        if (aTexto(x).isNotEmpty) aTexto(x),
    ];

    void actualizarExp(Map<String, dynamic> estado) {
      if (!mounted) return;
      final idx = _clientes.indexWhere((x) => aInt(x['id']) == id);
      if (idx < 0) return;
      final total = aInt(estado['obligatorios_total']) > 0 ? aInt(estado['obligatorios_total']) : expTotal;
      final listos = aInt(estado['obligatorios_listos']);
      setState(() {
        _clientes[idx] = {
          ..._clientes[idx],
          'expediente_total': total,
          'expediente_listos': listos,
          'expediente_completo': aBool(estado['completo']) || listos >= total,
        };
      });
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: elegido ? pal.claro(Color(0xFFE9EFF9)) : pal.tarjeta,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: elegido ? azulGhm : (asignado ? const Color(0xFF93C5FD) : pal.borde), width: elegido ? 2 : 1)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            if (_armando) {
              setState(() => elegido ? _elegidos.remove(id) : _elegidos.add(id));
            } else {
              abrirFichaCliente(
                context,
                widget.api,
                id,
                conv: widget.conv,
                clienteRespaldo: c,
                alVisitar: _puedeEvaluar ? () => _visitar(id, clienteRespaldo: c) : null,
                alCambiarExpediente: actualizarExp,
              );
            }
          },
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (_armando) Padding(padding: const EdgeInsets.only(right: 8), child: Icon(elegido ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: pal.oscuro(elegido ? azulGhm : pal.gris2))),
                    Expanded(child: Text(aTexto(c['nombre']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.tinta))),
                  ],
                ),
                if (aTexto(c['direccion']).isNotEmpty) Text('📍 ${aTexto(c['direccion'])}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                if (aTexto(c['mobile']).isNotEmpty)
                  Row(
                    children: [
                      GestureDetector(onTap: () => abrirEnlace(context, 'tel:${aTexto(c['mobile'])}'), child: Text('📞 ${aTexto(c['mobile'])}', style: TextStyle(fontSize: 12.5, color: pal.oscuro(_azul)))),
                      if (wa != null) ...[
                        const SizedBox(width: 10),
                        GestureDetector(onTap: () => abrirEnlace(context, 'https://wa.me/$wa'), child: Text('✆ WhatsApp', style: TextStyle(fontSize: 12.5, color: pal.oscuro(_verde), fontWeight: FontWeight.w700))),
                      ],
                    ],
                  ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (asignado) const Pastilla('📌 Asignado', fondo: Color(0xFFE9EFF9), letra: _azul),
                    if (aBool(c['con_deuda']))
                      GestureDetector(
                        onTap: () => _verDeuda(id, aTexto(c['nombre'])),
                        child: Pastilla('💰 Debe ${usd(deuda)} · ver', fondo: const Color(0xFFFDEEED), letra: _rojo),
                      ),
                    if (aBool(c['con_deuda']) && aInt(c['dias_vencidos']) > 0)
                      Pastilla(
                        '🔴 ${aInt(c['dias_vencidos'])} ${_plural(aInt(c['dias_vencidos']), 'día vencido', 'días vencidos')}${aTexto(c['factura_vencida']).isEmpty ? '' : ' · ${aTexto(c['factura_vencida'])}'}',
                        fondo: const Color(0xFFFDEEED),
                        letra: _rojo,
                      ),
                    if (aBool(c['pendiente'])) const Pastilla('⏰ Pendiente', fondo: Color(0xFFFFF4E2), letra: _ambar),
                    if (asignado)
                      dias == null
                          ? const Pastilla('🔴 Nunca visitado', fondo: Color(0xFFFDEEED), letra: _rojo)
                          : Pastilla('${aInt(dias) >= alerta ? '🔴' : '🕒'} ${aInt(dias)} días sin visitar',
                              fondo: aInt(dias) >= alerta ? const Color(0xFFFDEEED) : const Color(0xFFF1F5F9), letra: aInt(dias) >= alerta ? _rojo : pal.gris),
                    if (expDisponible)
                      GestureDetector(
                        key: ValueKey('mc_exp_badge_$id'),
                        onTap: () => abrirFichaCliente(
                          context,
                          widget.api,
                          id,
                          conv: widget.conv,
                          abrirExpediente: true,
                          clienteRespaldo: c,
                          alVisitar: _puedeEvaluar ? () => _visitar(id, clienteRespaldo: c) : null,
                          alCambiarExpediente: actualizarExp,
                        ),
                        child: expCompleto
                            ? Pastilla('📄 Expediente $expListos/$expTotal', fondo: const Color(0xFFE7F6ED), letra: _verde)
                            : expListos == 0
                                ? Pastilla('📄 Sin documentos (0/$expTotal)', fondo: const Color(0xFFFDEEED), letra: _rojo)
                                : Pastilla('📄 Falta expediente ($expListos/$expTotal)', fondo: const Color(0xFFFFF4E2), letra: _ambar),
                      ),
                    if (faltanInfo.isNotEmpty)
                      Pastilla('⚠️ Falta info: ${faltanInfo.join(', ')}', fondo: const Color(0xFFFFF4E2), letra: _ambar),
                    if (aBool(c['pendiente_entrega'])) const Pastilla('🚚 Falta dirección de entrega', fondo: Color(0xFFFFF4E2), letra: _ambar),
                    if (pend != null) Pastilla('⏳ Pendiente de subir · ${pend.horaCorta}', fondo: const Color(0xFFFFF4E2), letra: _ambar),
                    if (aTexto(c['ultima_visita']).isNotEmpty) Pastilla('✅ ${fechaRuta(aTexto(c['ultima_visita']))}', fondo: const Color(0xFFE7F6ED), letra: _verde),
                  ],
                ),
                if (!_armando && _puedeEvaluar && id > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        key: ValueKey('mc_iniciar_visita_$id'),
                        onPressed: () => _visitar(id, clienteRespaldo: c),
                        icon: const Icon(Icons.place_outlined, size: 17),
                        label: const Text('Iniciar visita'),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _verDeuda(int cliente, String nombre) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (_) => _HojaDeuda(api: widget.api, cliente: cliente, nombre: nombre),
    );
  }

  // ── Asignada ──

  Widget _asignadaTab() {
    final a = _asignada;
    if (a == null) return const CargandoFicha();
    final rutas = aListaDeMapas(a['rutas']);
    final puedeEvaluar = aBool(a['puede_evaluar']);
    // «¿A quién visité el martes pasado?»: el calendario se mira desde aquí, haya ruta o no.
    final calendario = Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: OutlinedButton(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => CalendarioVisitasPantalla(api: widget.api, vendedorId: _vendedor),
        )),
        child: const Text('📅 Ver el calendario de visitas'),
      ),
    );
    return RefreshIndicator(
      onRefresh: _cargarAsignada,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
        children: [
          calendario,
          if (rutas.isEmpty) const _Vacio(icono: '📌', titulo: 'No tienes ruta asignada', texto: 'Tu gerente todavía no te ha asignado clientes con una frecuencia de visita.'),
          for (final r in rutas) ..._rutaAsignada(r, puedeEvaluar),
        ],
      ),
    );
  }

  List<Widget> _rutaAsignada(Map<String, dynamic> r, bool puedeEvaluar) {
    const orden = {'vencido': 0, 'hoy': 1, 'pronto': 2, 'al_dia': 3};
    final clientes = aListaDeMapas(r['clientes'])
      ..sort((a, b) {
        final c = (orden[aTexto(a['ciclo'])] ?? 9).compareTo(orden[aTexto(b['ciclo'])] ?? 9);
        return c != 0 ? c : aInt(a['dias']).compareTo(aInt(b['dias']));
      });
    final intervalo = aInt(r['intervalo_dias']) > 0 ? aInt(r['intervalo_dias']) : 7;
    final unidad = switch (intervalo) { 7 => ('semana', 'semanas'), 15 => ('quincena', 'quincenas'), 30 => ('mes', 'meses'), _ => ('visita', 'visitas') };
    return [
      Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: pal.claro(Color(0xFFE9EFF9)), borderRadius: BorderRadius.circular(14)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('📌 ${aTexto(r['nombre'])}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
            Text.rich(
              TextSpan(children: [
                TextSpan(text: 'Cada $intervalo ${_plural(intervalo, 'día', 'días')} · ${aInt(r['total'])} ${_plural(aInt(r['total']), 'cliente', 'clientes')}'),
                if (aInt(r['vencidos']) > 0)
                  TextSpan(text: ' · ${aInt(r['vencidos'])} ${_plural(aInt(r['vencidos']), 'vencido', 'vencidos')}', style: TextStyle(fontWeight: FontWeight.w800, color: pal.oscuro(_rojo))),
              ]),
              style: TextStyle(fontSize: 12.5, color: pal.tinta2),
            ),
            if (aTexto(r['notas']).isNotEmpty) Text('📝 ${aTexto(r['notas'])}', style: TextStyle(fontSize: 12.5, color: pal.gris)),
          ],
        ),
      ),
      for (final c in clientes) _clienteAsignado(c, aInt(r['id']), unidad, puedeEvaluar),
      const SizedBox(height: 10),
    ];
  }

  Widget _clienteAsignado(Map<String, dynamic> c, int rutaId, (String, String) unidad, bool puedeEvaluar) {
    final ciclo = aTexto(c['ciclo']);
    final dias = aInt(c['dias']);
    final (texto, color) = switch (ciclo) {
      'vencido' => ('⏰ Vencido hace ${dias.abs()} d', _rojo),
      'hoy' => ('📍 Toca hoy', _azul),
      'pronto' => ('🔔 Pronto · en $dias d', _ambar),
      _ => ('✅ Al día · en $dias d', _verde),
    };
    final perdidos = aInt(c['perdidos']);
    final resultado = aTexto(c['resultado']);
    final pend = _colaVisitas?.pendienteParaParadaOCliente(_miUid, paradaId: aInt(c['id']), clienteId: aInt(c['contact_id']));
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => abrirFichaCliente(context, widget.api, aInt(c['contact_id']), conv: widget.conv, alVisitar: () => _visitar(aInt(c['contact_id']), parada: aInt(c['id']), ruta: rutaId, clienteRespaldo: c)),
            child: Text(aTexto(c['nombre']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.tinta)),
          ),
          if (aTexto(c['direccion']).isNotEmpty) Text('📍 ${aTexto(c['direccion'])}', style: TextStyle(fontSize: 12.5, color: pal.gris)),
          if (aTexto(c['mobile']).isNotEmpty)
            GestureDetector(
              onTap: () => abrirEnlace(context, 'tel:${aTexto(c['mobile'])}'),
              child: Text('📞 ${aTexto(c['mobile'])}', style: TextStyle(fontSize: 12.5, color: pal.oscuro(_azul))),
            ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              Pastilla(texto, fondo: color.withValues(alpha: 0.1), letra: color),
              if (pend != null) Pastilla('⏳ Guardada sin señal ${pend.horaCorta}', fondo: const Color(0xFFFFF4E2), letra: _ambar),
              if (perdidos > 0) Pastilla('🔁 $perdidos ${perdidos == 1 ? unidad.$1 : unidad.$2} sin visitar', fondo: const Color(0xFFFDEEED), letra: _rojo),
              aTexto(c['ultima_visita']).isEmpty
                  ? Pastilla('Sin visitar', fondo: Color(0xFFF1F5F9), letra: pal.gris)
                  : Pastilla('✅ ${fechaRuta(aTexto(c['ultima_visita']))}', fondo: const Color(0xFFE7F6ED), letra: _verde),
            ],
          ),
          if (ciclo == 'vencido' && (resultado == 'no_estaba' || resultado == 'reagendar'))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('↩️ ${_motivos[resultado]}${aTexto(c['nota']).isEmpty ? '' : ': ${aTexto(c['nota'])}'}', style: TextStyle(fontSize: 12.5, color: pal.oscuro(_ambar))),
            ),
          // Al que ya se visitó se le puede repasar el historial; y se visita desde aquí igual que desde la ruta del día:
          // es la misma parada (`ruta_clientes`) y el mismo asistente.
          if (aTexto(c['ultima_visita']).isNotEmpty && aInt(c['contact_id']) > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(onPressed: () => verHistorialCliente(context, widget.api, aInt(c['contact_id']), aTexto(c['nombre'])), child: const Text('📋 Ver historial de visitas')),
            ),
          if (puedeEvaluar && aInt(c['contact_id']) > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: ciclo == 'al_dia'
                  ? OutlinedButton(
                      onPressed: () => _visitar(aInt(c['contact_id']), parada: aInt(c['id']), ruta: rutaId, clienteRespaldo: c),
                      child: Text(aTexto(c['ultima_visita']).isEmpty ? '🚀 Iniciar visita' : '🔁 Visitar de nuevo'),
                    )
                  : FilledButton(
                      onPressed: () => _visitar(aInt(c['contact_id']), parada: aInt(c['id']), ruta: rutaId, clienteRespaldo: c),
                      style: FilledButton.styleFrom(backgroundColor: azulGhm),
                      child: Text(aTexto(c['ultima_visita']).isEmpty ? '🚀 Iniciar visita' : '🔁 Visitar de nuevo'),
                    ),
            ),
        ],
      ),
    );
  }
}

class _Selector extends StatelessWidget {
  const _Selector({required this.valor, required this.opciones, required this.alElegir});

  final String valor;
  final List<(String, String)> opciones;
  final ValueChanged<String> alElegir;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(10)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: opciones.any((o) => o.$1 == valor) ? valor : null,
          isExpanded: true,
          style: TextStyle(fontSize: 13, color: pal.tinta),
          items: [for (final o in opciones) DropdownMenuItem(value: o.$1, child: Text(o.$2, maxLines: 1, overflow: TextOverflow.ellipsis))],
          onChanged: (v) {
            if (v != null) alElegir(v);
          },
        ),
      ),
    );
  }
}

class _Cifra extends StatelessWidget {
  const _Cifra({required this.valor, required this.titulo, required this.color});

  final String valor;
  final String titulo;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
      child: Column(
        children: [
          Text(valor, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: pal.oscuro(color))),
          Text(titulo, style: TextStyle(fontSize: 12, color: pal.gris)),
        ],
      ),
    );
  }
}

class _Vacio extends StatelessWidget {
  const _Vacio({required this.icono, required this.titulo, required this.texto});

  final String icono;
  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 40, 20, 20),
      child: Column(
        children: [
          Text(icono, style: const TextStyle(fontSize: 40)),
          const SizedBox(height: 8),
          Text(titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
          const SizedBox(height: 4),
          Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: pal.gris, height: 1.4)),
        ],
      ),
    );
  }
}

// ── El calendario de visitas ──

/// El calendario de visitas (`abrirCalendario`): un mes con lo visitado y lo que quedó sin visitar cada día, y debajo
/// la lista del día o de la semana elegida. Se pide por mes (`rutas/chat/calendario`).
class CalendarioVisitasPantalla extends StatefulWidget {
  const CalendarioVisitasPantalla({super.key, required this.api, this.vendedorId = 0});

  final Api api;
  final int vendedorId;

  @override
  State<CalendarioVisitasPantalla> createState() => _CalendarioVisitasPantallaState();
}

class _CalendarioVisitasPantallaState extends State<CalendarioVisitasPantalla> {
  DateTime _mes = DateTime(DateTime.now().year, DateTime.now().month);
  String _hoy = _ymd(DateTime.now());
  Map<String, dynamic> _dias = {};
  Map<String, dynamic> _pendientes = {};
  String? _sel;
  bool _semana = false;
  bool _cargando = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/rutas/chat/calendario', query: {
        'desde': _ymd(_mes),
        if (widget.vendedorId > 0) 'vendedor_id': '${widget.vendedorId}',
      }));
      if (!mounted) return;
      setState(() {
        _dias = aMapa(r['dias']);
        _pendientes = aMapa(r['pendientes']);
        if (aTexto(r['hoy']).isNotEmpty) _hoy = aTexto(r['hoy']);
        _cargando = false;
        // Al abrir, hoy si tiene algo; si no, el día con algo más reciente, que es lo que se viene a mirar.
        bool tiene(String? x) => x != null && (_dias.containsKey(x) || _pendientes.containsKey(x));
        final conAlgo = {..._dias.keys, ..._pendientes.keys}.toList()..sort();
        _sel = tiene(_sel) ? _sel : (tiene(_hoy) ? _hoy : (conAlgo.isNotEmpty ? conAlgo.last : _hoy));
      });
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _cargando = false;
          _error = e.sinRed ? 'Sin conexión.' : e.mensaje;
        });
      }
    }
  }

  /// Los días que abarca lo elegido: uno, o los siete de su semana (de lunes a domingo).
  List<String> get _rango {
    final base = _fecha(_sel ?? _hoy) ?? DateTime.now();
    if (!_semana) return [_ymd(base)];
    final lunes = base.subtract(Duration(days: base.weekday - 1));
    return [for (var i = 0; i < 7; i++) _ymd(lunes.add(Duration(days: i)))];
  }

  void _moverMes(int n) {
    _mes = DateTime(_mes.year, _mes.month + n);
    _cargar();
  }

  String _cuenta(int visitas, int faltan) {
    if (visitas == 0 && faltan == 0) return 'sin nada planificado';
    return [
      if (visitas > 0) '✅ $visitas ${_plural(visitas, 'visitada', 'visitadas')}',
      if (faltan > 0) '⏳ $faltan sin visitar',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final rango = _rango;
    final visitas = [
      for (final d in rango)
        for (final v in aListaDeMapas(_dias[d])) {'dia': d, ...v},
    ];
    final faltan = [
      for (final d in rango)
        for (final v in aListaDeMapas(_pendientes[d])) {'dia': d, ...v},
    ];
    final mes = _mesesLargos[_mes.month - 1];
    final titulo = _semana ? 'Semana del ${fechaRuta(rango.first)} al ${fechaRuta(rango.last)}' : '${diaRelativo(rango.first, _hoy)} · ${fechaRuta(rango.first)}';
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(backgroundColor: pal.fondo, surfaceTintColor: Colors.white, foregroundColor: pal.tinta, title: const Text('Calendario de visitas')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: [
          Row(
            children: [
              IconButton(tooltip: 'Mes anterior', onPressed: () => _moverMes(-1), icon: const Icon(Icons.chevron_left_rounded)),
              Expanded(
                child: Text('${mes[0].toUpperCase()}${mes.substring(1)} ${_mes.year}',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
              ),
              IconButton(tooltip: 'Mes siguiente', onPressed: () => _moverMes(1), icon: const Icon(Icons.chevron_right_rounded)),
            ],
          ),
          Center(
            child: SegmentedButton<bool>(
              segments: const [ButtonSegment(value: false, label: Text('Día')), ButtonSegment(value: true, label: Text('Semana'))],
              selected: {_semana},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() {
                _semana = s.first;
                _sel ??= _hoy;
              }),
            ),
          ),
          const SizedBox(height: 10),
          if (_cargando)
            const CargandoFicha()
          else if (_error != null)
            CargandoFicha(error: _error, alReintentar: _cargar)
          else ...[
            _rejilla(rango),
            const SizedBox(height: 12),
            Text('$titulo — ${_cuenta(visitas.length, faltan.length)}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
            const SizedBox(height: 8),
            for (final v in visitas) _visitada(v),
            for (final v in faltan)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: pal.claro(Color(0xFFFFFBF2)), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFF3D9A4))),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('⏳ ${aTexto(v['nombre'])}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.oscuro(_ambar))),
                    Text('${_semana ? '📅 ${fechaRuta(aTexto(v['dia']))} · ' : ''}Estaba en la ruta y no se visitó', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _visitada(Map<String, dynamic> v) {
    final res = _resultados[aTexto(v['resultado'])];
    final datos = [
      if (_semana) '📅 ${fechaRuta(aTexto(v['dia']))}',
      if (aTexto(v['hora']).isNotEmpty) '🕒 ${aTexto(v['hora'])}',
      if (res != null) res.$1,
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('✅ ${aTexto(v['nombre'])}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
          if (datos.isNotEmpty) Text(datos.join(' · '), style: TextStyle(fontSize: 12.5, color: pal.gris)),
          if (aTexto(v['nota']).isNotEmpty) Text('“${aTexto(v['nota'])}”', style: TextStyle(fontSize: 12.5, fontStyle: FontStyle.italic, color: pal.tinta2)),
          if (aInt(v['contact_id']) > 0)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => verHistorialCliente(context, widget.api, aInt(v['contact_id']), aTexto(v['nombre'])),
                child: const Text('📋 Ver historial de visitas'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _rejilla(List<String> rango) {
    final hueco = DateTime(_mes.year, _mes.month, 1).weekday - 1;
    final cuantos = DateTime(_mes.year, _mes.month + 1, 0).day;
    return GridView.count(
      crossAxisCount: 7,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 4,
      crossAxisSpacing: 4,
      childAspectRatio: 0.8,
      children: [
        for (final d in const ['L', 'M', 'M', 'J', 'V', 'S', 'D'])
          Center(child: Text(d, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.gris))),
        for (var i = 0; i < hueco; i++) const SizedBox.shrink(),
        for (var n = 1; n <= cuantos; n++) _celda(_ymd(DateTime(_mes.year, _mes.month, n)), n, rango),
      ],
    );
  }

  Widget _celda(String iso, int n, List<String> rango) {
    final hechas = aListaDeMapas(_dias[iso]).length;
    final faltan = aListaDeMapas(_pendientes[iso]).length;
    final elegida = rango.contains(iso);
    final esHoy = iso == _hoy;
    return Material(
      color: elegida ? pal.claro(Color(0xFFE9EFF9)) : pal.tarjeta,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: elegida ? azulGhm : (esHoy ? _azul : pal.borde), width: elegida || esHoy ? 1.5 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _sel = iso),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('$n', style: TextStyle(fontSize: 13, fontWeight: esHoy ? FontWeight.w900 : FontWeight.w600, color: pal.tinta)),
              if (hechas > 0) Text('✅$hechas', style: TextStyle(fontSize: 9.5, color: pal.oscuro(_verde))),
              if (faltan > 0) Text('⏳$faltan', style: TextStyle(fontSize: 9.5, color: pal.oscuro(_ambar))),
            ],
          ),
        ),
      ),
    );
  }
}

// ── La ficha del cliente ──

Future<void> abrirFichaCliente(
  BuildContext context,
  Api api,
  int cliente, {
  int conv = 0,
  bool abrirExpediente = false,
  bool abrirFichaCredito = false,
  Map<String, dynamic>? clienteRespaldo,
  VoidCallback? alVisitar,
  void Function(Map<String, dynamic> estado)? alCambiarExpediente,
  void Function(Map<String, dynamic> estado)? alCambiarFichaCredito,
}) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => FichaClientePantalla(
      api: api,
      cliente: cliente,
      conv: conv,
      abrirExpediente: abrirExpediente,
      abrirFichaCredito: abrirFichaCredito,
      clienteRespaldo: clienteRespaldo,
      alVisitar: alVisitar,
      alCambiarExpediente: alCambiarExpediente,
      alCambiarFichaCredito: alCambiarFichaCredito,
    ),
  ));
}

/// La ficha de un cliente de la cartera (`chatFichaCliente`): el resumen, el expediente (PDFs + 5 fotos del local),
/// la ficha de crédito, la cuenta, las visitas y el material POP.
class FichaClientePantalla extends StatefulWidget {
  const FichaClientePantalla({
    super.key,
    required this.api,
    required this.cliente,
    this.conv = 0,
    this.abrirExpediente = false,
    this.abrirFichaCredito = false,
    this.clienteRespaldo,
    this.alVisitar,
    this.alCambiarExpediente,
    this.alCambiarFichaCredito,
    this.elegirArchivo,
    this.alExportarPdfFicha,
  });

  final Api api;
  final int cliente;
  final int conv;
  final bool abrirExpediente;
  final bool abrirFichaCredito;
  final Map<String, dynamic>? clienteRespaldo;
  final VoidCallback? alVisitar;
  final void Function(Map<String, dynamic> estado)? alCambiarExpediente;
  final void Function(Map<String, dynamic> estado)? alCambiarFichaCredito;

  /// Hook opcional para pruebas: devuelve el archivo elegido para [slot] (`esPdf` = true para PDF, false para foto).
  final Future<({File archivo, String nombre})?> Function(String slot, bool esPdf)? elegirArchivo;

  /// Hook opcional para pruebas: recibe los bytes y el nombre del PDF exportado desde la pestaña de ficha de crédito.
  final Future<void> Function(Uint8List bytes, String nombreArchivo, bool compartir)? alExportarPdfFicha;

  @override
  State<FichaClientePantalla> createState() => _FichaClientePantallaState();
}

class _FichaClientePantallaState extends State<FichaClientePantalla> {
  Map<String, dynamic>? _f;
  String? _error;
  final _ocupados = <String>{};

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  int _uidActual() {
    try {
      final u = context.read<AppEstado?>()?.arranque?.usuarioId ?? 0;
      if (u > 0) return u;
    } catch (_) {}
    return widget.api.cacheOffline?.usuarioActual ?? 0;
  }

  AlmacenLocal? _localActual() {
    try {
      final l = context.read<AppEstado?>()?.local;
      if (l != null) return l;
    } catch (_) {}
    return widget.api.cacheOffline?.almacen;
  }

  Future<Map<String, dynamic>> _sobreponerFichaCreditoCola(Map<String, dynamic> datos) async {
    final uid = _uidActual();
    final loc = _localActual();
    if (uid <= 0) return datos;
    if (!ColaFichaCreditoOffline.instancia.tieneAlmacenListo && loc == null) {
      return datos;
    }
    final pend = await ColaFichaCreditoOffline.instancia.buscarPorCliente(
      uid,
      widget.cliente,
      local: loc,
    );
    return pend == null ? datos : ColaFichaCreditoOffline.aplicarSobreDatosFicha(datos, pend);
  }

  static bool _tieneClienteValido(Map<String, dynamic>? m) =>
      m != null && m['cliente'] is Map && (m['cliente'] as Map).isNotEmpty;

  Future<void> _cargar() async {
    setState(() => _error = null);
    if (widget.cliente < 0) {
      final sintetica = await VisitasOffline.instancia.sintetizarFichaCliente(
        _uidActual(),
        widget.cliente,
        respaldo: widget.clienteRespaldo,
      );
      if (!mounted) return;
      if (sintetica != null) {
        final conCola = await _sobreponerFichaCreditoCola(sintetica);
        if (mounted) setState(() => _f = conCola);
        return;
      }
    }
    final ruta = '/rutas/chat/ficha/${widget.cliente}';
    if (_f == null) {
      final cache = await widget.api.leerCache(ruta);
      if (_tieneClienteValido(cache) && mounted && _f == null) {
        final conCola = await _sobreponerFichaCreditoCola(cache!);
        if (mounted && _f == null) setState(() => _f = conCola);
      }
    }
    try {
      final r = exigirExito(await widget.api.get(ruta));
      if (!_tieneClienteValido(r)) {
        throw ApiError(0, 'Sin datos del cliente.', 'red');
      }
      final conCola = await _sobreponerFichaCreditoCola(r);
      if (mounted) setState(() => _f = conCola);
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.sinRed) {
        if (_f != null) return;
        final sintetica = await VisitasOffline.instancia.sintetizarFichaCliente(
          _uidActual(),
          widget.cliente,
          respaldo: widget.clienteRespaldo,
        );
        if (!mounted) return;
        if (sintetica != null) {
          final conCola = await _sobreponerFichaCreditoCola(sintetica);
          if (mounted) setState(() => _f = conCola);
          return;
        }
      }
      setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
  }

  void _aplicarEstadoExpediente(Map<String, dynamic> estado) {
    if (!mounted || _f == null) return;
    setState(() => _f = {..._f!, 'expediente': estado});
    widget.alCambiarExpediente?.call(estado);
  }

  void _aplicarFichaCredito({
    required Map<String, dynamic> estado,
    required Map<String, dynamic> ficha,
    Map<String, dynamic>? credito,
  }) {
    if (!mounted || _f == null) return;
    final actualizado = <String, dynamic>{
      ..._f!,
      'ficha_estado': estado,
      'ficha_credito': ficha,
      'ficha_credito_aprobado': credito,
    };
    setState(() => _f = actualizado);
    final cache = widget.api.cacheOffline;
    if (cache != null) {
      unawaited(cache.guardar('/rutas/chat/ficha/${widget.cliente}', null, actualizado));
    }
    widget.alCambiarFichaCredito?.call(estado);
  }

  Future<({File archivo, String nombre})?> _elegirPdf() async {
    try {
      final res = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf'], allowMultiple: false);
      final f = res?.files.singleOrNull;
      final ruta = f?.path;
      if (ruta == null || ruta.isEmpty) return null;
      return (archivo: File(ruta), nombre: (f?.name.isNotEmpty ?? false) ? f!.name : ruta.split(Platform.pathSeparator).last);
    } on PlatformException {
      if (mounted) avisoCorto(context, 'No se pudo abrir el selector de archivos.', mal: true);
      return null;
    }
  }

  Future<({File archivo, String nombre})?> _elegirFoto(String titulo) async {
    final origen = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(titulo, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: pal.tinta)),
              const SizedBox(height: 10),
              ListTile(
                leading: const Icon(Icons.photo_camera_rounded),
                title: const Text('Tomar foto con la cámara'),
                onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_rounded),
                title: const Text('Elegir de la galería'),
                onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
    if (origen == null || !mounted) return null;
    try {
      final XFile? x;
      if (origen == ImageSource.camera) {
        x = await tomarFotoEnLaApp(context, lado: 1600, calidad: 72);
      } else {
        x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 72);
      }
      if (x == null || x.path.isEmpty) return null;
      final nombre = x.name.isNotEmpty ? x.name : x.path.split(Platform.pathSeparator).last;
      return (archivo: File(x.path), nombre: nombre);
    } on PlatformException {
      if (mounted) avisoCorto(context, 'No se pudo abrir la cámara o la galería.', mal: true);
      return null;
    }
  }

  Future<void> _subirExpediente(String slot, {required bool esPdf, required String titulo}) async {
    if (_ocupados.contains(slot)) return;
    final elegido = widget.elegirArchivo != null
        ? await widget.elegirArchivo!(slot, esPdf)
        : (esPdf ? await _elegirPdf() : await _elegirFoto(titulo));
    if (elegido == null || !mounted) return;
    setState(() => _ocupados.add(slot));
    try {
      final res = exigirExito(await widget.api.subir(
        '/clientes/${widget.cliente}/expediente',
        campos: {'slot': slot},
        archivo: elegido.archivo,
        nombre: elegido.nombre,
        campoArchivo: 'archivo',
      ));
      if (!mounted) return;
      if (res['estado'] is Map) _aplicarEstadoExpediente(aMapa(res['estado']));
      avisoCorto(context, aTexto(res['msg']).isEmpty ? 'Archivo guardado.' : aTexto(res['msg']));
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? 'Sin conexión: no se pudo subir el archivo.' : e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _ocupados.remove(slot));
    }
  }

  Future<void> _eliminarExpediente(String slot, String titulo) async {
    if (_ocupados.contains(slot)) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quitar archivo'),
        content: Text('¿Quitar «$titulo» del expediente de este cliente?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _rojo),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Quitar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _ocupados.add(slot));
    try {
      final res = exigirExito(await widget.api.post('/clientes/${widget.cliente}/expediente/$slot/eliminar'));
      if (!mounted) return;
      if (res['estado'] is Map) _aplicarEstadoExpediente(aMapa(res['estado']));
      avisoCorto(context, aTexto(res['msg']).isEmpty ? 'Archivo eliminado.' : aTexto(res['msg']));
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? 'Sin conexión: no se pudo quitar el archivo.' : e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _ocupados.remove(slot));
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = _f;
    final c = aMapa(f?['cliente']);
    final conExpediente = aBool(f?['expediente_disponible']);
    final exp = aMapa(f?['expediente']);
    final expTotal = aInt(exp['obligatorios_total']) > 0 ? aInt(exp['obligatorios_total']) : 7;
    final expListos = aInt(exp['obligatorios_listos']);

    final conFicha = aBool(f?['ficha_disponible']);
    final fcEst = aMapa(f?['ficha_estado']);
    final fcTotal = aInt(fcEst['total']) > 0 ? aInt(fcEst['total']) : 9;
    final fcLlenos = aInt(fcEst['llenos']);

    final idxExpediente = conExpediente ? 1 : -1;
    final idxFicha = conFicha ? (conExpediente ? 2 : 1) : -1;
    final totalTabs = 4 + (conExpediente ? 1 : 0) + (conFicha ? 1 : 0);
    final tabInicial = (conFicha && widget.abrirFichaCredito && idxFicha >= 0)
        ? idxFicha
        : ((conExpediente && widget.abrirExpediente && idxExpediente >= 0) ? idxExpediente : 0);

    return DefaultTabController(
      key: ValueKey('fic_tabs_${conExpediente}_$conFicha'),
      length: totalTabs,
      initialIndex: tabInicial,
      child: Builder(
        builder: (tabContext) => Scaffold(
          backgroundColor: pal.pantalla(pal.superficie),
          appBar: AppBar(
            backgroundColor: pal.fondo,
            surfaceTintColor: Colors.white,
            foregroundColor: pal.tinta,
            title: Text(aTexto(c['nombre']).isEmpty ? 'Cliente' : aTexto(c['nombre']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            bottom: TabBar(
              isScrollable: true,
              labelColor: pal.oscuro(azulGhm),
              indicatorColor: azulGhm,
              unselectedLabelColor: pal.gris,
              tabs: [
                const Tab(text: '📋 Resumen'),
                if (conExpediente) Tab(text: '📄 Expediente ($expListos/$expTotal)'),
                if (conFicha) Tab(text: '📝 Ficha ($fcLlenos/$fcTotal)'),
                const Tab(text: '💰 Cuenta'),
                const Tab(text: '🗺️ Visitas'),
                const Tab(text: '📣 POP'),
              ],
            ),
          ),
          body: f == null
              ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
              : TabBarView(
                  children: [
                    _resumen(f, tabContext),
                    if (conExpediente) _expediente(f),
                    if (conFicha)
                      FichaCreditoClienteTab(
                        api: widget.api,
                        clienteId: widget.cliente,
                        datosFicha: f,
                        alActualizar: _aplicarFichaCredito,
                        alExportarPdf: widget.alExportarPdfFicha,
                      ),
                    _cuenta(f),
                    _HistorialVisitas(api: widget.api, cliente: widget.cliente),
                    _pop(f),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _resumen(Map<String, dynamic> f, BuildContext tabContext) {
    final c = aMapa(f['cliente']);
    final conExpediente = aBool(f['expediente_disponible']);
    final exp = aMapa(f['expediente']);
    final expTotal = aInt(exp['obligatorios_total']) > 0 ? aInt(exp['obligatorios_total']) : 7;
    final expListos = aInt(exp['obligatorios_listos']);
    final expCompleto = aBool(exp['completo']) || expListos >= expTotal;
    final expFaltan = [
      for (final x in (exp['faltan'] is List ? exp['faltan'] as List : const []))
        if (aTexto(x).isNotEmpty) aTexto(x),
    ];

    final conFicha = aBool(f['ficha_disponible']);
    final fcEst = aMapa(f['ficha_estado']);
    final fcTotal = aInt(fcEst['total']) > 0 ? aInt(fcEst['total']) : 9;
    final fcLlenos = aInt(fcEst['llenos']);
    final fcExiste = aBool(fcEst['existe']);
    final fcCompleta = aBool(fcEst['completa']) || (fcExiste && fcLlenos >= fcTotal);
    final fcPuedeLlenar = aBool(f['ficha_puede_llenar']);
    final fcFaltan = [
      for (final x in (fcEst['faltan'] is List ? fcEst['faltan'] as List : const []))
        if (aTexto(x).isNotEmpty) aTexto(x),
    ];
    final credAprob = f['ficha_credito_aprobado'] is Map && (f['ficha_credito_aprobado'] as Map).isNotEmpty
        ? aMapa(f['ficha_credito_aprobado'])
        : null;
    final idxFicha = conExpediente ? 2 : 1;

    final moneda = aTexto(f['moneda']).isEmpty ? '\$' : aTexto(f['moneda']);
    final deuda = aNum(f['deuda']);
    final dias = f['dias_sin_visitar'];
    final tel = aTexto(c['telefono']);
    final wa = whatsappDe(tel);
    // Las filas de la web (`panelResumen`): avisa cuando faltan RIF, teléfono, dirección, expediente o ficha de crédito.
    final filas = <(String, String, Color?)>[
      if (aTexto(c['contacto']).isNotEmpty) ('Cliente', aTexto(c['contacto']), null),
      aTexto(c['rif']).isNotEmpty ? ('RIF', aTexto(c['rif']), null) : ('RIF', '⚠️ Falta cargar RIF / Cédula', pal.oscuro(_ambar)),
      tel.isNotEmpty ? ('Teléfono', tel, null) : ('Teléfono', '⚠️ Falta teléfono', pal.oscuro(_ambar)),
      if (aTexto(c['correo']).isNotEmpty) ('Correo', aTexto(c['correo']), null),
      aTexto(c['direccion']).isNotEmpty ? ('Dirección', aTexto(c['direccion']), null) : ('Dirección', '⚠️ Falta dirección', pal.oscuro(_ambar)),
      aTexto(c['vendedor']).isEmpty ? ('Vendedor', 'Sin vendedor', pal.gris) : ('Vendedor', aTexto(c['vendedor']), null),
      if (conExpediente)
        expCompleto
            ? ('Expediente', '✅ Completo ($expListos/$expTotal)', pal.oscuro(_verde))
            : expListos == 0
                ? ('Expediente', '⚠️ Sin documentos ni fotos (0/$expTotal)', pal.oscuro(_rojo))
                : ('Expediente', '⚠️ Incompleto ($expListos/$expTotal)${expFaltan.isEmpty ? '' : ' · faltan: ${expFaltan.join(', ')}'}', pal.oscuro(_ambar)),
      if (conFicha)
        fcCompleta
            ? ('Ficha de crédito', '✅ Completa ($fcLlenos/$fcTotal)', pal.oscuro(_verde))
            : !fcExiste
                ? ('Ficha de crédito', '⚠️ Sin llenar (0/$fcTotal)', pal.oscuro(_rojo))
                : ('Ficha de crédito', '⚠️ Incompleta ($fcLlenos/$fcTotal)${fcFaltan.isEmpty ? '' : ' · faltan: ${fcFaltan.join(', ')}'}', pal.oscuro(_ambar)),
      if (conFicha && credAprob != null)
        ('Crédito aprobado', '✅ ${aInt(credAprob['dias'])} días · ${usd(aNum(credAprob['monto']))}', pal.oscuro(_verde)),
      aTexto(f['ultima_visita']).isEmpty
          ? ('Última visita', 'Nunca visitado', pal.gris)
          : (
              'Última visita',
              '${fechaRuta(aTexto(f['ultima_visita']))}${dias == null ? '' : ' · hace ${aInt(dias)} ${_plural(aInt(dias), 'día', 'días')}'}',
              dias != null && aInt(dias) >= 15 ? _rojo : null,
            ),
      deuda > 0.01 ? ('Debe', _plata(deuda, moneda), _rojo) : ('Debe', 'Nada pendiente', _verde),
      if (c['tiene_ubicacion'] != true) ('Ubicación', 'Sin dirección fija guardada', pal.gris),
      if (aTexto(c['entrega']).isEmpty) ('Entrega', 'Falta la dirección de entrega', pal.gris),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        if (esRespuestaOffline(f))
          BannerDatosOffline(guardadoEn: fechaRespuestaOffline(f), alReintentar: _cargar),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (widget.alVisitar != null)
              FilledButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.alVisitar!();
                },
                style: FilledButton.styleFrom(backgroundColor: azulGhm),
                child: const Text('🗺️ Iniciar visita'),
              ),
            if (conExpediente)
              expCompleto
                  ? OutlinedButton(
                      key: const ValueKey('mc_ir_expediente'),
                      onPressed: () => DefaultTabController.of(tabContext).animateTo(1),
                      child: Text('📄 Ver expediente ($expListos/$expTotal)'),
                    )
                  : FilledButton(
                      key: const ValueKey('mc_ir_expediente'),
                      onPressed: () => DefaultTabController.of(tabContext).animateTo(1),
                      style: FilledButton.styleFrom(backgroundColor: _ambar),
                      child: Text('📄 Subir docs/fotos ($expListos/$expTotal)'),
                    ),
            if (conFicha)
              (fcCompleta || !fcPuedeLlenar)
                  ? OutlinedButton(
                      key: const ValueKey('mc_ir_ficha_credito'),
                      onPressed: () => DefaultTabController.of(tabContext).animateTo(idxFicha),
                      child: Text('📝 Ver ficha ($fcLlenos/$fcTotal)'),
                    )
                  : FilledButton(
                      key: const ValueKey('mc_ir_ficha_credito'),
                      onPressed: () => DefaultTabController.of(tabContext).animateTo(idxFicha),
                      style: FilledButton.styleFrom(backgroundColor: _ambar),
                      child: Text('📝 Llenar ficha ($fcLlenos/$fcTotal)'),
                    ),
            if (tel.isNotEmpty) OutlinedButton(onPressed: () => abrirEnlace(context, 'tel:$tel'), child: const Text('📞 Llamar')),
            if (wa != null) OutlinedButton(onPressed: () => abrirEnlace(context, 'https://wa.me/$wa'), child: const Text('✆ WhatsApp')),
            if (aTexto(c['mapa']).isNotEmpty) OutlinedButton(onPressed: () => abrirEnlace(context, aTexto(c['mapa'])), child: const Text('📍 Cómo llegar')),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
          child: Column(
            children: [
              for (final x in filas)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 100, child: Text(x.$1, style: TextStyle(fontSize: 13, color: pal.gris))),
                      Expanded(child: Text(x.$2, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: x.$3 ?? pal.tinta))),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Expediente del cliente: documentos PDF (Cédula, RIF, Acta constitutiva) y 5 fotos de referencia del local.
  Widget _expediente(Map<String, dynamic> f) {
    final exp = aMapa(f['expediente']);
    final archivos = aMapa(exp['archivos']);
    final slots = aMapa(f['expediente_slots']);
    final docsSlots = aMapa(slots['documentos']);
    final fotosSlots = aMapa(slots['fotos']);
    final puede = aBool(f['expediente_puede_subir']);
    final total = aInt(exp['obligatorios_total']) > 0 ? aInt(exp['obligatorios_total']) : 7;
    final listos = aInt(exp['obligatorios_listos']);
    final opcListos = aInt(exp['opcionales_listos']);
    final completo = aBool(exp['completo']) || listos >= total;
    final faltan = [
      for (final x in (exp['faltan'] is List ? exp['faltan'] as List : const []))
        if (aTexto(x).isNotEmpty) aTexto(x),
    ];

    final Color barraFondo;
    final Color barraBorde;
    final Color barraTexto;
    final String barraTitulo;
    final String barraDetalle;
    if (completo) {
      barraFondo = pal.claro(const Color(0xFFE7F6ED));
      barraBorde = _verde;
      barraTexto = pal.oscuro(_verde);
      barraTitulo = '✅ Expediente completo ($listos/$total): ';
      barraDetalle = 'Cédula, RIF y las 5 fotos del local cargados${opcListos > 0 ? ' (incluye Acta constitutiva).' : '.'}';
    } else if (listos == 0) {
      barraFondo = pal.claro(const Color(0xFFFDEEED));
      barraBorde = _rojo;
      barraTexto = pal.oscuro(_rojo);
      barraTitulo = '⚠️ Sin documentos ni fotos cargados (0/$total): ';
      barraDetalle = 'Sube la Cédula, el RIF en PDF y las 5 fotos de referencia del local.';
    } else {
      barraFondo = pal.claro(const Color(0xFFFFF4E2));
      barraBorde = _ambar;
      barraTexto = pal.oscuro(_ambar);
      barraTitulo = 'Pendientes por subir (${faltan.length}): ';
      barraDetalle = '${faltan.join(', ')}.';
    }

    // Todas las fotos cargadas para poder deslizar entre ellas al ampliar una.
    final fotosCargadas = <(String slot, String titulo, String url)>[];
    for (final entry in fotosSlots.entries) {
      final a = aMapa(archivos[entry.key]);
      final u = aTexto(a['url']);
      if (u.isNotEmpty) {
        final meta = aMapa(entry.value);
        fotosCargadas.add((entry.key, aTexto(meta['titulo']).isEmpty ? entry.key : aTexto(meta['titulo']), u));
      }
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        Container(
          key: const ValueKey('mc_exp_barra'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: barraFondo,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: barraBorde),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: barraTitulo, style: const TextStyle(fontWeight: FontWeight.w800)),
                  TextSpan(text: barraDetalle),
                ]),
                style: TextStyle(fontSize: 13, height: 1.35, color: barraTexto),
              ),
              if (!puede)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Solo el vendedor asignado o quien edita clientes puede subir archivos.',
                    style: TextStyle(fontSize: 11.5, color: barraTexto.withValues(alpha: 0.85)),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text('1. Documentos del cliente (PDF)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.gris)),
        const SizedBox(height: 8),
        for (final entry in docsSlots.entries) _tarjetaDocExpediente(entry.key, aMapa(entry.value), archivos[entry.key] is Map ? aMapa(archivos[entry.key]) : null, puede),
        const SizedBox(height: 14),
        Text('2. Fotos de referencia del local (5 obligatorias)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.gris)),
        const SizedBox(height: 8),
        for (final entry in fotosSlots.entries)
          _tarjetaFotoExpediente(
            entry.key,
            aMapa(entry.value),
            archivos[entry.key] is Map ? aMapa(archivos[entry.key]) : null,
            puede,
            fotosCargadas,
          ),
      ],
    );
  }

  Widget _tarjetaDocExpediente(String slot, Map<String, dynamic> meta, Map<String, dynamic>? a, bool puede) {
    final titulo = aTexto(meta['titulo']).isEmpty ? slot : aTexto(meta['titulo']);
    final ayuda = aTexto(meta['ayuda']);
    final obligatorio = aBool(meta['obligatorio']);
    final subiendo = _ocupados.contains(slot);
    final url = aTexto(a?['url']);
    final info = [
      aTexto(a?['nombre_original']),
      aTexto(a?['tamano']),
      aTexto(a?['cuando']),
      aTexto(a?['quien']),
    ].where((x) => x.isNotEmpty).join(' · ');

    return Container(
      key: ValueKey('mc_exp_slot_$slot'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: a != null ? _verde : (obligatorio ? _ambar : pal.borde)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('📄 $titulo', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                    if (ayuda.isNotEmpty) Text(ayuda, style: TextStyle(fontSize: 12, color: pal.gris)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              a != null
                  ? const Pastilla('✓ Cargado', fondo: Color(0xFFE7F6ED), letra: _verde)
                  : obligatorio
                      ? const Pastilla('Obligatorio', fondo: Color(0xFFFFF4E2), letra: _ambar)
                      : Pastilla('Opcional', fondo: const Color(0xFFF1F5F9), letra: pal.gris),
            ],
          ),
          if (info.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(info, style: TextStyle(fontSize: 11.5, color: pal.gris)),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (url.isNotEmpty)
                OutlinedButton(
                  onPressed: () => abrirEnlace(context, url),
                  child: const Text('👁 Ver PDF'),
                ),
              if (puede)
                a == null
                    ? FilledButton(
                        key: ValueKey('mc_exp_subir_$slot'),
                        onPressed: subiendo ? null : () => _subirExpediente(slot, esPdf: true, titulo: titulo),
                        style: FilledButton.styleFrom(backgroundColor: azulGhm),
                        child: Text(subiendo ? 'Subiendo…' : '📤 Subir PDF'),
                      )
                    : OutlinedButton(
                        key: ValueKey('mc_exp_subir_$slot'),
                        onPressed: subiendo ? null : () => _subirExpediente(slot, esPdf: true, titulo: titulo),
                        child: Text(subiendo ? 'Subiendo…' : '↻ Reemplazar PDF'),
                      ),
              if (puede && a != null)
                OutlinedButton(
                  key: ValueKey('mc_exp_del_$slot'),
                  onPressed: subiendo ? null : () => _eliminarExpediente(slot, titulo),
                  style: OutlinedButton.styleFrom(foregroundColor: _rojo),
                  child: const Text('🗑'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tarjetaFotoExpediente(
    String slot,
    Map<String, dynamic> meta,
    Map<String, dynamic>? a,
    bool puede,
    List<(String slot, String titulo, String url)> fotosCargadas,
  ) {
    final titulo = aTexto(meta['titulo']).isEmpty ? slot : aTexto(meta['titulo']);
    final ayuda = aTexto(meta['ayuda']);
    final subiendo = _ocupados.contains(slot);
    final url = aTexto(a?['url']);
    final info = [aTexto(a?['cuando']), aTexto(a?['quien'])].where((x) => x.isNotEmpty).join(' · ');

    void abrirFoto() {
      if (url.isEmpty) return;
      final idx = fotosCargadas.indexWhere((x) => x.$1 == slot);
      if (idx >= 0) {
        verImagenes(
          context,
          [for (final x in fotosCargadas) NetworkImage(x.$3, headers: widget.api.cabeceras)],
          inicial: idx,
          titulos: [for (final x in fotosCargadas) x.$2],
        );
      } else {
        verImagenes(context, [NetworkImage(url, headers: widget.api.cabeceras)], titulo: titulo);
      }
    }

    return Container(
      key: ValueKey('mc_exp_slot_$slot'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: a != null ? _verde : _ambar),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('📷 $titulo', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                    if (ayuda.isNotEmpty) Text(ayuda, style: TextStyle(fontSize: 12, color: pal.gris)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              a != null
                  ? const Pastilla('✓ Cargada', fondo: Color(0xFFE7F6ED), letra: _verde)
                  : const Pastilla('Falta', fondo: Color(0xFFFFF4E2), letra: _ambar),
            ],
          ),
          const SizedBox(height: 8),
          if (url.isNotEmpty)
            GestureDetector(
              onTap: abrirFoto,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  height: 155,
                  width: double.infinity,
                  child: Image.network(
                    url,
                    headers: widget.api.cabeceras,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      color: pal.superficie,
                      alignment: Alignment.center,
                      child: Text('No se pudo cargar la vista previa', style: TextStyle(fontSize: 12, color: pal.gris)),
                    ),
                  ),
                ),
              ),
            )
          else
            Container(
              height: 92,
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: pal.superficie,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: pal.borde),
              ),
              alignment: Alignment.center,
              child: Text(
                '📷 Sin foto${ayuda.isEmpty ? '' : ' · $ayuda'}',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: pal.gris),
              ),
            ),
          if (info.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(info, style: TextStyle(fontSize: 11.5, color: pal.gris)),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (url.isNotEmpty)
                OutlinedButton(
                  onPressed: abrirFoto,
                  child: const Text('👁 Ver'),
                ),
              if (puede)
                a == null
                    ? FilledButton(
                        key: ValueKey('mc_exp_subir_$slot'),
                        onPressed: subiendo ? null : () => _subirExpediente(slot, esPdf: false, titulo: titulo),
                        style: FilledButton.styleFrom(backgroundColor: azulGhm),
                        child: Text(subiendo ? 'Subiendo…' : '📷 Tomar / subir foto'),
                      )
                    : OutlinedButton(
                        key: ValueKey('mc_exp_subir_$slot'),
                        onPressed: subiendo ? null : () => _subirExpediente(slot, esPdf: false, titulo: titulo),
                        child: Text(subiendo ? 'Subiendo…' : '↻ Cambiar foto'),
                      ),
              if (puede && a != null)
                OutlinedButton(
                  key: ValueKey('mc_exp_del_$slot'),
                  onPressed: subiendo ? null : () => _eliminarExpediente(slot, titulo),
                  style: OutlinedButton.styleFrom(foregroundColor: _rojo),
                  child: const Text('🗑'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// UNA fila por documento, como la web (`panelCuenta`): lo que complementa a una factura —abonos, notas de crédito,
  /// devoluciones— se ve al abrirla.
  Widget _cuenta(Map<String, dynamic> f) {
    final docs = aListaDeMapas(f['documentos']);
    final moneda = aTexto(f['moneda']).isEmpty ? '\$' : aTexto(f['moneda']);
    if (docs.isEmpty) return ListView(children: const [_Vacio(icono: '✅', titulo: 'Sin facturas', texto: 'Este cliente no tiene facturas.')]);
    final pendientes = docs.where((x) => aNum(x['saldo']) > 0).length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Text(pendientes == 0 ? 'Sin facturas pendientes' : 'Por cobrar · ${_plata(f['deuda'], moneda)} en $pendientes ${_plural(pendientes, 'factura', 'facturas')}',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
        Text('Toca una factura para ver sus abonos y notas de crédito.', style: TextStyle(fontSize: 12.5, color: pal.gris)),
        const SizedBox(height: 10),
        for (final x in docs)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: pal.tarjeta,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: aInt(x['tx']) > 0 ? () => verDocumento(context, widget.api, aInt(x['tx'])) : null,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text('${aTexto(x['tipo'])} ${aTexto(x['numero'])} ›', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta))),
                          Text(_plata(x['total'], moneda), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                        ],
                      ),
                      Text.rich(
                        TextSpan(children: [
                          TextSpan(text: '📅 ${fechaRuta(aTexto(x['fecha']))}'),
                          if (aInt(x['dias_vencidos']) > 0)
                            TextSpan(
                              text: ' · 🔴 ${aInt(x['dias_vencidos'])} ${_plural(aInt(x['dias_vencidos']), 'día vencida', 'días vencida')}',
                              style: TextStyle(fontWeight: FontWeight.w700, color: pal.oscuro(_rojo)),
                            ),
                        ]),
                        style: TextStyle(fontSize: 12.5, color: pal.gris),
                      ),
                      if (x['descuento_perdido'] is Map && aTexto(aMapa(x['descuento_perdido'])['titulo']).isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            '⚠️ ${aTexto(aMapa(x['descuento_perdido'])['titulo'])} (${_plata(aMapa(x['descuento_perdido'])['monto'], moneda)})',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(_rojo)),
                          ),
                        ),
                      const SizedBox(height: 3),
                      Text(
                        aNum(x['saldo']) > 0
                            ? 'Faltan ${_plata(x['saldo'], moneda)} por pagar${aNum(x['abonado']) > 0 ? ' · abonado ${_plata(x['abonado'], moneda)}' : ''}'
                            : '✅ Pagada',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(aNum(x['saldo']) > 0 ? _rojo : _verde)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _pop(Map<String, dynamic> f) {
    final pop = aListaDeMapas(f['pop']);
    if (pop.isEmpty) return ListView(children: const [_Vacio(icono: '📣', titulo: 'Sin material POP', texto: 'A este cliente no se le ha entregado material POP.')]);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Text('Material entregado', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
        const SizedBox(height: 8),
        for (final p in pop)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${cantidad(p['cantidad'])} × ${aTexto(p['articulo'])}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                Text([fechaErp(aTexto(p['fecha'])), aTexto(p['motivo']), aTexto(p['nota'])].where((x) => x.isNotEmpty).join(' · '), style: TextStyle(fontSize: 12.5, color: pal.gris)),
              ],
            ),
          ),
      ],
    );
  }
}

/// Las visitas de un cliente (`chatHistorialCliente`), con sus fotos y lo que salió de cada una.
class _HistorialVisitas extends StatefulWidget {
  const _HistorialVisitas({required this.api, required this.cliente});

  final Api api;
  final int cliente;

  @override
  State<_HistorialVisitas> createState() => _HistorialVisitasState();
}

class _HistorialVisitasState extends State<_HistorialVisitas> with AutomaticKeepAliveClientMixin {
  Map<String, dynamic>? _d;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final r = exigirExito(await widget.api.get('/rutas/chat/historial/${widget.cliente}'));
      if (mounted) setState(() => _d = r);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? 'Sin conexión.' : e.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final d = _d;
    if (d == null) return CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar);
    final visitas = aListaDeMapas(d['visitas']);
    if (visitas.isEmpty) return ListView(children: const [_Vacio(icono: '🗺️', titulo: 'Sin visitas', texto: 'Todavía no se le ha visitado.')]);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [for (final v in visitas) _TarjetaVisita(v: v)],
    );
  }
}

class _TarjetaVisita extends StatelessWidget {
  const _TarjetaVisita({required this.v});

  final Map<String, dynamic> v;

  @override
  Widget build(BuildContext context) {
    final fotos = aListaDeMapas(v['fotos']);
    final pedidos = aListaDeMapas(v['pedidos']);
    // El porcentaje solo dice algo si la visita se evaluó (`total_puntos`); el color lo pone el servidor.
    final pct = aInt(v['total_puntos']) > 0 ? aInt(v['porcentaje']) : null;
    final color = aColor(v['color']) ?? pal.gris;
    final perdidas = aInt(v['fotos_perdidas']);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('${fechaErp(aTexto(v['fecha']))}${aTexto(v['hora']).isEmpty ? '' : ' · ${aTexto(v['hora'])}'}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta))),
              if (pct != null) Text('$pct%', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.oscuro(color))),
            ],
          ),
          Text(
            '${aTexto(v['quien']).isEmpty ? 'Sin nombre' : aTexto(v['quien'])}${perdidas > 0 ? ' · 📷 $perdidas ${perdidas == 1 ? 'foto ya no está' : 'fotos ya no están'} en el servidor' : ''}',
            style: TextStyle(fontSize: 12.5, color: pal.gris),
          ),
          if (aTexto(v['observacion']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(aTexto(v['observacion']), style: TextStyle(fontSize: 13, color: pal.tinta2))),
          if (fotos.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SizedBox(
                height: 64,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (var i = 0; i < fotos.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: GestureDetector(
                          onTap: () => verImagenes(context, [for (final f in fotos) NetworkImage(aTexto(f['url']))], inicial: i, titulo: 'Visita · ${fechaErp(aTexto(v['fecha']))}'),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.network(aTexto(fotos[i]['url']), width: 64, height: 64, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(width: 64, height: 64, color: pal.claro(Color(0xFFEEF1F5)), child: Icon(Icons.broken_image_outlined, color: pal.gris2))),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (pedidos.isEmpty)
            Padding(padding: EdgeInsets.only(top: 6), child: Text('No se le tomó pedido ni se le cobró en esta visita.', style: TextStyle(fontSize: 12, color: pal.gris)))
          else
            for (final p in pedidos)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${const {'pedido': '🛒', 'cotizacion': '📄', 'cobro': '💵'}[aTexto(p['tipo'])] ?? '•'} ${aTexto(p['folio'])}${p['monto'] == null ? '' : ' · ${usd(p['monto'])}'}${aTexto(p['estado']).isEmpty ? '' : ' · ${aTexto(p['estado'])}'}',
                  style: TextStyle(fontSize: 12.5, color: pal.tinta2),
                ),
              ),
        ],
      ),
    );
  }
}

Future<void> verHistorialCliente(BuildContext context, Api api, int cliente, String nombre) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(backgroundColor: pal.fondo, surfaceTintColor: Colors.white, foregroundColor: pal.tinta, title: Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: _HistorialVisitas(api: api, cliente: cliente),
    ),
  ));
}

class _HojaDeuda extends StatefulWidget {
  const _HojaDeuda({required this.api, required this.cliente, required this.nombre});

  final Api api;
  final int cliente;
  final String nombre;

  @override
  State<_HojaDeuda> createState() => _HojaDeudaState();
}

class _HojaDeudaState extends State<_HojaDeuda> {
  Map<String, dynamic>? _d;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.api.get('/rutas/chat/deuda/${widget.cliente}').then((r) {
      if (mounted) setState(() => _d = exigirExito(r));
    }).catchError((Object e) {
      if (mounted) setState(() => _error = e is ApiError ? e.mensaje : 'No se pudo abrir.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final facturas = aListaDeMapas(d?['facturas']);
    final moneda = aTexto(d?['moneda']).isEmpty ? '\$' : aTexto(d?['moneda']);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
      child: d == null
          ? CargandoFicha(error: _error)
          : ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
              children: [
                Text(widget.nombre, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
                Text(facturas.isEmpty ? 'Sin saldo pendiente' : 'Debe ${_plata(d['total'], moneda)} en ${facturas.length} documento${facturas.length == 1 ? '' : 's'}',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.oscuro(_rojo))),
                const SizedBox(height: 10),
                for (final x in facturas)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${aTexto(x['tipo'])} ${aTexto(x['numero'])}'),
                    subtitle: Text('${fechaErp(aTexto(x['fecha']))}${aInt(x['dias_vencidos']) > 0 ? ' · ${aInt(x['dias_vencidos'])} días vencida' : ''}'),
                    trailing: Text(_plata(x['saldo'], moneda), style: const TextStyle(fontWeight: FontWeight.w800)),
                    onTap: aInt(x['id']) > 0 ? () => verDocumento(context, widget.api, aInt(x['id'])) : null,
                  ),
              ],
            ),
    );
  }
}

/// Un documento (factura o pedido) de la cartera (`chatDocumento`): lo pedido o facturado, lo abonado y su historia.
Future<void> verDocumento(BuildContext context, Api api, int transaccion) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (_) => _HojaDocumento(api: api, transaccion: transaccion),
  );
}

class _HojaDocumento extends StatefulWidget {
  const _HojaDocumento({required this.api, required this.transaccion});

  final Api api;
  final int transaccion;

  @override
  State<_HojaDocumento> createState() => _HojaDocumentoState();
}

class _HojaDocumentoState extends State<_HojaDocumento> {
  Map<String, dynamic>? _d;
  String? _error;
  bool _bajando = false;

  /// La factura (o el pedido) en PDF, con la foto de cada producto (7 nov 2026, Marcos; `chatDocumentoPdf`, el mismo de
  /// la web): se baja con el token y se comparte, para pasárselo al cliente por WhatsApp.
  Future<void> _pdf(Map<String, dynamic> doc, String cliente) async {
    if (_bajando) return;
    setState(() => _bajando = true);
    final hoy = DateTime.now();
    final fecha = '${hoy.day.toString().padLeft(2, '0')}-${hoy.month.toString().padLeft(2, '0')}-${hoy.year}';
    final titulo = '${aTexto(doc['tipo'])} ${aTexto(doc['numero'])}'.trim();
    final error = await compartirPdf(
      widget.api,
      '$apiBase/rutas/chat/documento/${widget.transaccion}/pdf',
      '$titulo - ${cliente.isEmpty ? 'cliente' : cliente} - $fecha.pdf',
      cliente.isEmpty ? titulo : '$titulo · $cliente',
    );
    if (!mounted) return;
    setState(() => _bajando = false);
    if (error != null) avisoCorto(context, error, mal: true);
  }

  @override
  void initState() {
    super.initState();
    widget.api.get('/rutas/chat/documento/${widget.transaccion}').then((r) {
      if (mounted) setState(() => _d = exigirExito(r));
    }).catchError((Object e) {
      if (mounted) setState(() => _error = e is ApiError ? e.mensaje : 'No se pudo abrir.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final doc = aMapa(d?['documento']);
    final lineas = aListaDeMapas(d?['lineas']);
    final pagos = aListaDeMapas(d?['pagos']);
    final pasos = aListaDeMapas(d?['pasos']);
    final descuento = d?['descuento'] is Map ? aMapa(d?['descuento']) : null;
    final historiaItems = d?['historia'] is Map ? aListaDeMapas(aMapa(d?['historia'])['items']) : const <Map<String, dynamic>>[];
    final nota = aTexto(d?['nota']);
    final esPedido = aBool(doc['es_pedido']);
    final moneda = aTexto(d?['moneda']).isEmpty ? '\$' : aTexto(d?['moneda']);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
      child: d == null
          ? CargandoFicha(error: _error)
          : ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
              children: [
                Text('${aTexto(doc['tipo'])} ${aTexto(doc['numero'])}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
                Text([aTexto(aMapa(d['cliente'])['nombre']), aTexto(doc['sede']), fechaErp(aTexto(doc['fecha']))].where((x) => x.isNotEmpty).join(' · '), style: TextStyle(fontSize: 12.5, color: pal.gris)),
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: FilledButton.icon(
                    key: const ValueKey('mc_doc_pdf'),
                    onPressed: _bajando ? null : () => _pdf(doc, aTexto(aMapa(d['cliente'])['nombre'])),
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 46), backgroundColor: azulGhm),
                    icon: _bajando
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                        : const Icon(Icons.picture_as_pdf_rounded, size: 19),
                    label: Text(_bajando ? 'Preparando el PDF…' : 'Descargar ${aTexto(doc['tipo']).toLowerCase()} en PDF',
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                  ),
                ),
                if (pasos.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  for (final p in pasos)
                    Row(
                      children: [
                        Icon(p['hecho'] == true ? Icons.check_circle_rounded : (p['actual'] == true ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded),
                            size: 18, color: pal.oscuro(p['hecho'] == true ? _verde : (p['actual'] == true ? azulGhm : pal.gris2))),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text('${aTexto(p['label'])}${aTexto(p['fecha']).isEmpty ? '' : ' · ${fechaErp(aTexto(p['fecha']))}'}${aTexto(p['quien']).isEmpty ? '' : ' · ${aTexto(p['quien'])}'}',
                              style: TextStyle(fontSize: 13, color: pal.tinta2)),
                        ),
                      ],
                    ),
                ] else if (aTexto(doc['estado']).isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 6), child: Text(aTexto(doc['estado']), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta2))),
                if (descuento != null) ...[
                  const SizedBox(height: 10),
                  TarjetaDescuentoFactura(key: ValueKey('mc_dto_${widget.transaccion}'), d: descuento),
                ],
                const SizedBox(height: 12),
                Text(esPedido ? 'Lo que se pidió' : 'Lo que se facturó', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                const SizedBox(height: 6),
                for (final l in lineas)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FotoProducto(aTexto(l['imagen']), lado: 48, nombre: aTexto(l['producto'])),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(aTexto(l['producto']), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tinta)),
                              Text(
                                [
                                  if (aTexto(l['sku']).isNotEmpty) aTexto(l['sku']),
                                  '${cantidad(l['cantidad'])} ${aTexto(l['unidad'])} × ${_plata(l['precio'], moneda)}',
                                ].join(' · '),
                                style: TextStyle(fontSize: 12, color: pal.gris),
                              ),
                              if (aNum(l['descuento']) > 0.004)
                                Text(
                                  'Descuento −${_plata(l['descuento'], moneda)}${l['descuento_pct'] == null || aNum(l['descuento_pct']) <= 0 ? '' : ' (${porcentajeVe(aNum(l['descuento_pct']))})'}',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(_verde)),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _plata(l['subtotal'], moneda),
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: pal.tinta,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                const Divider(height: 18),
                _FilaTotal('Total', _plata(doc['total'], moneda), fuerte: true),
                _FilaTotal('Abonado', _plata(doc['abonado'], moneda)),
                _FilaTotal(aNum(doc['saldo']) > 0.004 ? 'Saldo' : 'Sin saldo', aNum(doc['saldo']) > 0.004 ? _plata(doc['saldo'], moneda) : '✅'),
                if (nota.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('Nota del vendedor', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                  const SizedBox(height: 3),
                  Text(nota, style: TextStyle(fontSize: 13, color: pal.tinta2, height: 1.4)),
                ],
                if (historiaItems.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text('Movimientos e historial', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                  const SizedBox(height: 8),
                  ...panelHistoriaFactura(
                    historiaItems,
                    alAbrirCobro: (cid) => abrirFichaDeCobro(context, widget.api, cid),
                  ),
                ] else if (pagos.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('Qué se ha abonado', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                  for (final p in pagos)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Text(
                        '${fechaErp(aTexto(p['fecha']))} · ${aTexto(p['metodo'])}${aTexto(p['referencia']).isEmpty ? '' : ' · ${aTexto(p['referencia'])}'} · ${p['devolucion'] == true ? '−' : ''}${_plata(p['monto'], moneda)}',
                        style: TextStyle(fontSize: 12.5, color: pal.tinta2),
                      ),
                    ),
                ],
              ],
            ),
    );
  }
}

class _FilaTotal extends StatelessWidget {
  const _FilaTotal(this.titulo, this.valor, {this.fuerte = false});

  final String titulo;
  final String valor;
  final bool fuerte;

  @override
  Widget build(BuildContext context) {
    final s = TextStyle(fontSize: fuerte ? 15 : 13.5, fontWeight: fuerte ? FontWeight.w800 : FontWeight.w500, color: pal.tinta);
    return Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Row(children: [Expanded(child: Text(titulo, style: s)), Text(valor, style: s)]));
  }
}

// ── Mis pedidos ──

/// «🧾 Pedidos» (`chatMisPedidos`): los pedidos y cobros que uno registró, con sus pasos.
class MisPedidosPantalla extends StatefulWidget {
  const MisPedidosPantalla({super.key, required this.api, required this.conv});

  final Api api;
  final int conv;

  @override
  State<MisPedidosPantalla> createState() => _MisPedidosPantallaState();
}

class _MisPedidosPantallaState extends State<MisPedidosPantalla> {
  String _filtro = 'en_curso';
  Map<String, dynamic>? _d;
  String? _error;
  bool _subiendoCola = false;
  int _uid = 0;
  AlmacenLocal? _local;

  @override
  void initState() {
    super.initState();
    AppEstado? app;
    try {
      app = context.read<AppEstado>();
    } on ProviderNotFoundException {
      app = null;
    }
    _uid = app?.arranque?.usuarioId ?? 0;
    _local = app?.local;
    if (_uid > 0) {
      unawaited(ColaPedidosOffline.instancia.cargar(_uid, local: _local));
    }
    _cargar();
  }

  Future<void> _cargar() async {
    final query = {'filtro': _filtro};
    if (_d == null) {
      final cache = await widget.api.leerCache('/rutas/chat/mis-pedidos', query: query);
      if (cache != null && mounted && _d == null) {
        setState(() {
          _d = cache;
          _error = null;
        });
      }
    }
    try {
      final r = exigirExito(await widget.api.get('/rutas/chat/mis-pedidos', query: query));
      if (mounted) {
        setState(() {
          _d = r;
          _error = null;
        });
      }
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.sinRed && _d != null) return;
      if (e.sinRed && _uid > 0 && ColaPedidosOffline.instancia.pendientesDe(_uid).isNotEmpty) {
        setState(() {
          _d ??= const {'conteos': {}, 'items': [], '_offline': true};
          _error = null;
        });
      } else {
        setState(() => _error = e.sinRed ? 'Sin conexión.' : e.mensaje);
      }
    }
  }

  Future<void> _sincronizarCola() async {
    if (_subiendoCola || _uid <= 0) return;
    setState(() => _subiendoCola = true);
    try {
      final enviados = await ColaPedidosOffline.instancia.sincronizar(widget.api, _uid, local: _local);
      if (!mounted) return;
      final restantes = ColaPedidosOffline.instancia.pendientesDe(_uid);
      if (enviados > 0) {
        avisoCorto(context, enviados == 1 ? '✅ 1 solicitud subida al servidor.' : '✅ $enviados solicitudes subidas al servidor.');
        await _cargar();
      } else if (restantes.isNotEmpty) {
        final err = restantes.first.ultimoError;
        avisoCorto(context, err ?? 'Sin conexión: siguen en cola para subir.', mal: err != null);
      }
    } finally {
      if (mounted) setState(() => _subiendoCola = false);
    }
  }

  Future<void> _descartarPendiente(PedidoPendiente p) async {
    final si = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Descartar de la cola?'),
        content: Text('Se borrará ${p.etiquetaTipo.toLowerCase()} de «${p.clienteNombre.isEmpty ? 'Cliente' : p.clienteNombre}» guardada sin señal.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Descartar')),
        ],
      ),
    );
    if (si != true || !mounted) return;
    await ColaPedidosOffline.instancia.eliminar(_uid, p.claveEnvio, local: _local);
    setState(() {});
  }

  Widget _seccionPendientes() {
    if (_uid <= 0) return const SizedBox.shrink();
    return ValueListenableBuilder<int>(
      valueListenable: ColaPedidosOffline.instancia.cambios,
      builder: (_, __, ___) {
        final pendientes = ColaPedidosOffline.instancia.pendientesDe(_uid);
        if (pendientes.isEmpty) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: pal.claro(const Color(0xFFFFFBEB)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: pal.claro(const Color(0xFFFDE68A))),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '⏳ En cola sin señal (${pendientes.length})',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.oscuro(_ambar)),
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: _subiendoCola ? null : _sincronizarCola,
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(_subiendoCola ? 'Subiendo…' : 'Subir ahora')),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              for (final p in pendientes)
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: pal.tarjeta,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: pal.borde),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${p.iconoTipo} ${p.etiquetaTipo} · ${p.horaCorta}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta),
                            ),
                          ),
                          Text(
                            p.tipo == 'pop' || p.tipo == 'comodato' ? 'Costo ${usd(p.costoEstimado)}' : usd(p.totalEstimado),
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          p.clienteNombre.isEmpty ? 'Cliente #${p.clienteId}' : p.clienteNombre,
                          if (p.ubicacionNombre.isNotEmpty) p.ubicacionNombre,
                          '${p.unidades == p.unidades.roundToDouble() ? '${p.unidades.round()}' : p.unidades.toStringAsFixed(2)} uds',
                        ].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: pal.gris),
                      ),
                      if (p.ultimoError != null) ...[
                        const SizedBox(height: 4),
                        Text('⚠️ ${p.ultimoError}', style: TextStyle(fontSize: 12, color: pal.oscuro(_rojo), fontWeight: FontWeight.w600)),
                      ],
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () => _descartarPendiente(p),
                          style: TextButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: pal.oscuro(_rojo)),
                          child: const Text('Descartar'),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final conteos = aMapa(d?['conteos']);
    final items = aListaDeMapas(d?['items']);
    final moneda = aTexto(d?['moneda']).isEmpty ? '\$' : aTexto(d?['moneda']);
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(backgroundColor: pal.fondo, surfaceTintColor: Colors.white, foregroundColor: pal.tinta, title: const Text('Mis pedidos')),
      body: d == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : RefreshIndicator(
              onRefresh: _cargar,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
                children: [
                  if (esRespuestaOffline(d))
                    BannerDatosOffline(
                      guardadoEn: fechaRespuestaOffline(d),
                      alReintentar: _cargar,
                    ),
                  _seccionPendientes(),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final f in const [('en_curso', 'En curso'), ('terminados', 'Terminados'), ('todos', 'Todos')])
                        ChoiceChip(
                          label: Text('${f.$2} (${aInt(conteos[f.$1])})'),
                          selected: _filtro == f.$1,
                          onSelected: (_) {
                            setState(() => _filtro = f.$1);
                            _cargar();
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (items.isEmpty) _Vacio(icono: '🧾', titulo: 'Nada por aquí', texto: _filtro == 'en_curso' ? 'No tienes pedidos ni cobros en curso.' : 'No hay nada con este filtro.'),
                  for (final x in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: pal.tarjeta,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () {
                            if (aTexto(x['clase']) == 'pedido') {
                              abrirFichaPedido(context, widget.api, pedidoId: aInt(x['id']), conv: widget.conv, alCambiar: _cargar);
                            } else {
                              _verCobro(x, moneda);
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text('${aTexto(x['icono'])} ${aTexto(x['folio'])}', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                                    const Spacer(),
                                    Text(_plata(x['monto'], moneda), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                                  ],
                                ),
                                Text('${aTexto(x['cliente'])} · ${fechaErp(aTexto(x['fecha']))}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Pastilla(aTexto(x['estado']), fondo: aBool(x['en_curso']) ? const Color(0xFFE9EFF9) : const Color(0xFFE7F6ED), letra: aBool(x['en_curso']) ? _azul : _verde),
                                    const SizedBox(width: 8),
                                    for (final p in aListaDeMapas(x['pasos']))
                                      Container(
                                        width: 9,
                                        height: 9,
                                        margin: const EdgeInsets.only(right: 4),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: p['hecho'] == true ? _verde : (p['actual'] == true ? azulGhm : pal.claro(Color(0xFFE2E8F0))),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  void _verCobro(Map<String, dynamic> x, String moneda) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('💵 Cobro ${aTexto(x['folio'])} · ${_plata(x['monto'], moneda)}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
              Text(aTexto(x['cliente']), style: TextStyle(fontSize: 13, color: pal.gris)),
              const SizedBox(height: 10),
              Text('En qué va', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta)),
              for (final p in aListaDeMapas(x['pasos']))
                Text('${p['hecho'] == true ? '✅' : (p['actual'] == true ? '🔵' : '⚪')} ${aTexto(p['label'])}', style: TextStyle(fontSize: 13.5, color: pal.tinta2)),
              const SizedBox(height: 8),
              for (final f in [
                ('Banco', aTexto(x['banco'])),
                ('Referencia', aTexto(x['referencia'])),
                ('Factura', aTexto(x['factura'])),
                ('Al registrarlo', aTexto(x['observacion'])),
                ('Al verificarlo', aTexto(x['nota_verificacion'])),
                ('Al procesarlo', aTexto(x['nota_procesado'])),
              ])
                if (f.$2.isNotEmpty) Text('${f.$1}: ${f.$2}', style: TextStyle(fontSize: 13, color: pal.tinta2)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Distancia en metros entre dos puntos (la fórmula de la web, `metrosAlCliente`).
int metrosEntre(double lat1, double lon1, double lat2, double lon2) {
  const radio = 6371000.0;
  const r = math.pi / 180;
  final dLat = (lat2 - lat1) * r;
  final dLon = (lon2 - lon1) * r;
  final h = math.pow(math.sin(dLat / 2), 2) + math.cos(lat1 * r) * math.cos(lat2 * r) * math.pow(math.sin(dLon / 2), 2);
  return (2 * radio * math.asin(math.min(1, math.sqrt(h)))).round();
}

/// Hoja de control offline en «Mis clientes»: prepara ruta + cartera + plantillas antes de salir sin señal
/// y muestra/sincroniza las visitas guardadas en cola con su hora original.
class _HojaRutaOffline extends StatefulWidget {
  const _HojaRutaOffline({
    required this.api,
    required this.usuarioId,
    required this.vendedorId,
    required this.local,
    required this.alSincronizar,
    required this.alPreparar,
  });

  final Api api;
  final int usuarioId;
  final int vendedorId;
  final dynamic local;
  final VoidCallback alSincronizar;
  final VoidCallback alPreparar;

  @override
  State<_HojaRutaOffline> createState() => _HojaRutaOfflineState();
}

class _HojaRutaOfflineState extends State<_HojaRutaOffline> {
  ResumenRutaOffline? _resumen;
  bool _descargando = false;
  bool _cancelado = false;
  bool _sincronizando = false;
  String _etapa = '';
  int _actual = 0;
  int _total = 1;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final r = await VisitasOffline.instancia.cargarResumen(widget.usuarioId);
    if (widget.usuarioId > 0) {
      await ColaVisitasOffline.instancia.cargar(widget.usuarioId, local: widget.local);
    }
    if (mounted) setState(() => _resumen = r);
  }

  Future<void> _preparar() async {
    if (widget.usuarioId <= 0 || _descargando) return;
    setState(() {
      _descargando = true;
      _cancelado = false;
      _error = null;
      _etapa = 'Preparando descarga…';
      _actual = 0;
      _total = 1;
    });
    try {
      final res = await VisitasOffline.instancia.prepararRutaOffline(
        widget.api,
        usuarioId: widget.usuarioId,
        vendedorId: widget.vendedorId,
        alProgreso: (etapa, actual, total) {
          if (!mounted) return;
          setState(() {
            _etapa = etapa;
            _actual = actual;
            _total = total < 1 ? 1 : total;
          });
        },
        cancelado: () => _cancelado,
      );
      if (!mounted) return;
      setState(() {
        _resumen = res;
        _descargando = false;
      });
      widget.alPreparar();
      avisoCorto(context, '✅ Ruta lista sin señal (${res.clientes} clientes, ${res.paradasPreparadas} formularios).');
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _descargando = false;
        _error = e.sinRed ? 'Sin conexión: conéctate un momento para preparar la ruta.' : e.mensaje;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _descargando = false;
        if (!_cancelado) _error = 'Descarga interrumpida.';
      });
    }
  }

  Future<void> _subirAhora() async {
    if (_sincronizando || widget.usuarioId <= 0) return;
    setState(() {
      _sincronizando = true;
      _error = null;
    });
    try {
      final n = await ColaVisitasOffline.instancia.sincronizar(widget.api, widget.usuarioId, local: widget.local);
      if (!mounted) return;
      setState(() => _sincronizando = false);
      if (n > 0) {
        widget.alSincronizar();
        avisoCorto(context, n == 1 ? '✅ 1 visita subida con su hora real.' : '✅ $n visitas subidas con su hora real.');
      } else {
        avisoCorto(context, 'No se pudo subir aún. Revisa la conexión.', mal: true);
      }
    } catch (_) {
      if (mounted) setState(() => _sincronizando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final res = _resumen;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        child: ValueListenableBuilder<int>(
          valueListenable: ColaVisitasOffline.instancia.cambios,
          builder: (context, _, __) {
            final pendientes = ColaVisitasOffline.instancia.pendientesDe(widget.usuarioId);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('📡 Ruta y visitas sin conexión', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                const SizedBox(height: 6),
                Text(
                  'Descarga hoy tus rutas, clientes y formulario de visita para trabajar sin cobertura. Cada visita se guarda con la hora exacta en que se hizo y sube sola al volver internet.',
                  style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35),
                ),
                const SizedBox(height: 12),
                if (res != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: pal.claro(const Color(0xFFE7F6ED)), borderRadius: BorderRadius.circular(12)),
                    child: Text(
                      '✅ Listo: ${res.clientes} clientes · ${res.paradasPreparadas} formularios'
                      '${res.tienePlantilla ? ' · plantilla guardada' : ''}',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(_verde)),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(12)),
                    child: Text('Aún no se descargó el paquete completo de ruta y cartera.', style: TextStyle(fontSize: 13, color: pal.gris)),
                  ),
                const SizedBox(height: 10),
                if (_descargando) ...[
                  Text(_etapa, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.tinta2)),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(value: _total > 0 ? (_actual / _total).clamp(0.0, 1.0) : null, color: azulGhm),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: () => setState(() => _cancelado = true),
                    child: const Text('Cancelar descarga'),
                  ),
                ] else
                  FilledButton.icon(
                    onPressed: widget.usuarioId <= 0 ? null : _preparar,
                    style: FilledButton.styleFrom(backgroundColor: azulGhm),
                    icon: const Icon(Icons.download_for_offline_rounded),
                    label: Text(res == null ? 'Preparar ruta y clientes offline' : 'Actualizar paquete offline'),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_error!, style: TextStyle(fontSize: 12.5, color: pal.oscuro(_rojo), fontWeight: FontWeight.w600)),
                  ),
                if (pendientes.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text('⏳ En cola (${pendientes.length})', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                      ),
                      TextButton(
                        onPressed: _sincronizando ? null : _subirAhora,
                        child: Text(_sincronizando ? 'Subiendo…' : '☁️ Subir ahora'),
                      ),
                    ],
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 200),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final p in pendientes)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(p.clienteNombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: pal.tinta)),
                            subtitle: Text(
                              'Hora real: ${p.fechaVisita.length >= 16 ? p.fechaVisita.substring(0, 16) : p.fechaVisita}'
                              '${p.ultimoError != null ? '\n${p.ultimoError}' : ''}',
                              style: TextStyle(fontSize: 12, color: p.ultimoError != null ? pal.oscuro(_rojo) : pal.gris),
                            ),
                            trailing: IconButton(
                              tooltip: 'Descartar visita',
                              icon: Icon(Icons.delete_outline_rounded, color: pal.oscuro(_rojo), size: 20),
                              onPressed: () async {
                                await ColaVisitasOffline.instancia.descartar(p.clave, widget.usuarioId, local: widget.local);
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _HojaNuevoClienteCartera extends StatefulWidget {
  const _HojaNuevoClienteCartera({
    required this.api,
    required this.ubicaciones,
    required this.ubicacionInicial,
    required this.puedeIniciarVisita,
    this.usuarioId = 0,
    this.local,
  });

  final Api api;
  final List<Map<String, dynamic>> ubicaciones;
  final int ubicacionInicial;
  final bool puedeIniciarVisita;
  final int usuarioId;
  final AlmacenLocal? local;

  @override
  State<_HojaNuevoClienteCartera> createState() => _HojaNuevoClienteCarteraState();
}

class _HojaNuevoClienteCarteraState extends State<_HojaNuevoClienteCartera> {
  final _nombreCtrl = TextEditingController();
  final _apellidoCtrl = TextEditingController();
  final _cedulaCtrl = TextEditingController();
  final _telCtrl = TextEditingController();
  final _dirCtrl = TextEditingController();
  final _correoCtrl = TextEditingController();

  late int _locId = widget.ubicacionInicial;
  String? _error;
  bool _guardando = false;

  @override
  void dispose() {
    _nombreCtrl.dispose();
    _apellidoCtrl.dispose();
    _cedulaCtrl.dispose();
    _telCtrl.dispose();
    _dirCtrl.dispose();
    _correoCtrl.dispose();
    super.dispose();
  }

  Future<void> _enviar(bool iniciarVisita) async {
    if (_guardando) return;
    final nombre = _nombreCtrl.text.trim();
    final tel = _telCtrl.text.trim();
    final dir = _dirCtrl.text.trim();
    if (nombre.isEmpty) {
      setState(() => _error = 'Escribe el nombre o razón social del cliente.');
      return;
    }
    if (tel.isEmpty) {
      setState(() => _error = 'El teléfono es obligatorio.');
      return;
    }
    if (dir.isEmpty) {
      setState(() => _error = 'La dirección fiscal es obligatoria.');
      return;
    }
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      final resp = await widget.api.postJson('/rutas/chat/cliente-nuevo', {
        'location_id': _locId,
        'nombre': nombre,
        'apellido': _apellidoCtrl.text.trim(),
        'cedula': _cedulaCtrl.text.trim(),
        'telefono': tel,
        'direccion': dir,
        'correo': _correoCtrl.text.trim(),
      });
      if (!mounted) return;
      if (!aBool(resp['success']) && !aBool(resp['ok'])) {
        setState(() {
          _guardando = false;
          _error = aTexto(resp['msg']).isEmpty ? 'No se pudo guardar el cliente.' : aTexto(resp['msg']);
        });
        return;
      }
      final cli = aMapa(resp['cliente']);
      final cid = aInt(cli['id']);
      Navigator.of(context).pop((
        id: cid,
        cliente: cli,
        iniciar: iniciarVisita,
        msg: aTexto(resp['msg']),
      ));
    } on ApiError catch (e) {
      if (e.sinRed) {
        final uid = widget.usuarioId > 0
            ? widget.usuarioId
            : (ColaClientesNuevosOffline.enModoPrueba ? 1 : 0);
        if (uid > 0) {
          final ahora = HoraServidor.ahora();
          final locNom = aTexto(
            widget.ubicaciones.where((l) => aInt(l['id']) == _locId).firstOrNull?['nombre'],
          );
          final pendiente = ClienteNuevoPendiente(
            usuarioId: uid,
            idTemporal: ClienteNuevoPendiente.generarIdTemporal(),
            claveEnvio: nuevoUuid(),
            locationId: _locId,
            locationNombre: locNom,
            nombre: nombre,
            apellido: _apellidoCtrl.text.trim(),
            cedula: _cedulaCtrl.text.trim(),
            telefono: tel,
            direccion: dir,
            correo: _correoCtrl.text.trim(),
            creadoEnIso: ahora.toIso8601String(),
            timestampMs: ahora.millisecondsSinceEpoch,
          );
          await ColaClientesNuevosOffline.instancia.encolar(pendiente, local: widget.local);
          if (!mounted) return;
          Navigator.of(context).pop((
            id: pendiente.idTemporal,
            cliente: pendiente.comoFilaCartera(),
            iniciar: iniciarVisita,
            msg: '📥 Sin señal: cliente guardado en el teléfono. Se registrará en el servidor al reconectar.',
          ));
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = e.sinRed ? 'Sin conexión: revisa tu señal e inténtalo de nuevo.' : e.mensaje;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = '$e';
      });
    }
  }

  InputDecoration _deco(String etiqueta, {String? pista}) => InputDecoration(
        labelText: etiqueta,
        hintText: pista,
        filled: true,
        fillColor: pal.superficie,
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: pal.borde),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: pal.borde),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final locs = widget.ubicaciones;
    final unicaSede = locs.length == 1 ? aTexto(locs.first['nombre']) : '';

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(color: pal.borde, borderRadius: BorderRadius.circular(99)),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Nuevo cliente', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
                      Text(
                        unicaSede.isNotEmpty
                            ? 'Quedará asignado a tu cartera · $unicaSede'
                            : 'Quedará asignado a tu cartera',
                        style: TextStyle(fontSize: 12.5, color: pal.gris),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _guardando ? null : () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: pal.gris),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _rojo.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _error!,
                  style: TextStyle(color: pal.oscuro(_rojo), fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ],
            if (locs.length > 1) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                key: const ValueKey('mc_nuevo_dd_sede'),
                initialValue: _locId,
                dropdownColor: pal.tarjeta,
                style: TextStyle(color: pal.tinta, fontSize: 14.5),
                decoration: _deco('Sede / Depósito'),
                items: [
                  for (final l in locs)
                    DropdownMenuItem<int>(
                      value: aInt(l['id']),
                      child: Text(aTexto(l['nombre']), overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: _guardando ? null : (v) => setState(() => _locId = v ?? _locId),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('mc_nuevo_nombre'),
              controller: _nombreCtrl,
              enabled: !_guardando,
              style: TextStyle(color: pal.tinta),
              textCapitalization: TextCapitalization.words,
              decoration: _deco('Nombre o razón social *'),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('mc_nuevo_apellido'),
              controller: _apellidoCtrl,
              enabled: !_guardando,
              style: TextStyle(color: pal.tinta),
              textCapitalization: TextCapitalization.words,
              decoration: _deco('Apellido (opcional)'),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('mc_nuevo_cedula'),
              controller: _cedulaCtrl,
              enabled: !_guardando,
              style: TextStyle(color: pal.tinta),
              textCapitalization: TextCapitalization.characters,
              decoration: _deco('Cédula / RIF', pista: 'J-123456789 / V-12345678'),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('mc_nuevo_telefono'),
              controller: _telCtrl,
              enabled: !_guardando,
              style: TextStyle(color: pal.tinta),
              keyboardType: TextInputType.phone,
              decoration: _deco('Teléfono *'),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('mc_nuevo_direccion'),
              controller: _dirCtrl,
              enabled: !_guardando,
              style: TextStyle(color: pal.tinta),
              maxLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: _deco('Dirección fiscal *'),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('mc_nuevo_correo'),
              controller: _correoCtrl,
              enabled: !_guardando,
              style: TextStyle(color: pal.tinta),
              keyboardType: TextInputType.emailAddress,
              decoration: _deco('Correo (opcional)'),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('mc_nuevo_btn_guardar'),
                    onPressed: _guardando ? null : () => _enviar(false),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      side: BorderSide(color: pal.borde),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text(_guardando ? 'Guardando…' : 'Guardar', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
                if (widget.puedeIniciarVisita) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      key: const ValueKey('mc_nuevo_btn_guardar_visitar'),
                      onPressed: _guardando ? null : () => _enviar(true),
                      style: FilledButton.styleFrom(
                        backgroundColor: azulGhm,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text(
                        _guardando ? 'Guardando…' : 'Guardar e iniciar visita',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
