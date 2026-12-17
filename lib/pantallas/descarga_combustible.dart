import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/checkin_piezas.dart' show BotonObservacionCheckin;
import '../ui/ficha_combustible.dart';
import '../ui/ficha_comun.dart' show CargandoFicha;
import '../ui/vehiculos_comun.dart' show PlacaVehiculo;

// Herramienta «Descarga de combustible» del ⊞ (Vehículos, 24 nov 2026):
// salidas de combustible hacia vehículos de la flota u otros usos desde depósito propio,
// bomba de gasolina (gasto + foto bomba + foto litraje obligatorios) o reserva propia,
// con flujo de 3 pasos (Solicitar → Operaciones verifica → Dirección aprueba).

/// Abre la herramienta «Descarga de combustible» y devuelve un aviso para el chat si hubo cambios.
Future<String?> abrirDescargaCombustible(BuildContext context, {required Api api, int conv = 0}) =>
    Navigator.of(context).push<String>(MaterialPageRoute<String>(builder: (_) => DescargaCombustiblePantalla(api: api, conv: conv)));

class DescargaCombustiblePantalla extends StatefulWidget {
  const DescargaCombustiblePantalla({super.key, required this.api, this.conv = 0});

  final Api api;
  final int conv;

  @override
  State<DescargaCombustiblePantalla> createState() => _DescargaCombustiblePantallaState();
}

class _DescargaCombustiblePantallaState extends State<DescargaCombustiblePantalla> {
  final _estacionCtrl = TextEditingController();
  final _buscarVehCtrl = TextEditingController();
  final _destinoOtroCtrl = TextEditingController();
  final _litrosCtrl = TextEditingController();
  final _montoCtrl = TextEditingController();
  final _obsCtrl = TextEditingController();

  bool _cargando = true;
  String? _errorInicio;
  bool _errorFijo = false;

  Map<String, dynamic> _puede = const {};
  List<Map<String, dynamic>> _depositos = const [];
  List<Map<String, dynamic>> _vehiculos = const [];
  Map<String, dynamic> _origenes = const {
    'deposito': 'Depósito de la empresa',
    'bomba': 'Bomba de gasolina',
    'reserva_propia': 'Reserva propia',
  };
  Map<String, dynamic> _tipos = const {'gasolina': 'Gasolina', 'diesel': 'Diésel'};
  Map<String, dynamic> _monedas = const {'USD': '\$ USD', 'VES': 'Bs'};
  List<Map<String, dynamic>> _pendientes = const [];

  int _tab = 0; // 0 = Nueva solicitud, 1 = Solicitudes
  String _claveDeposito = 'deposito';
  String _origenTipo = 'deposito';
  int _lugarId = 0;
  String _destinoTipo = 'vehiculo';
  int _vehiculoId = 0;
  bool _buscandoVeh = true;
  String _tipoComb = 'gasolina';
  String _moneda = 'USD';
  File? _fotoBomba;
  File? _fotoLitraje;
  String _falta = '';
  bool _enviando = false;
  late String _clienteUuid = nuevoUuid();
  String? _avisoParaChat;

  bool get _puedeSolicitar => aBool(_puede['solicitar']);
  bool get _esDep => esOrigenDeposito(_origenTipo);
  bool get _esBomba => _origenTipo == 'bomba';

  void _aviso(String texto, {bool mal = false}) =>
      avisoCombustible(context, texto, mal: mal, conPie: _puedeSolicitar && _tab == 0);

  @override
  void initState() {
    super.initState();
    _cargarInicio();
  }

  @override
  void dispose() {
    _estacionCtrl.dispose();
    _buscarVehCtrl.dispose();
    _destinoOtroCtrl.dispose();
    _litrosCtrl.dispose();
    _montoCtrl.dispose();
    _obsCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargarInicio() async {
    setState(() {
      _cargando = true;
      _errorInicio = null;
      _errorFijo = false;
    });
    try {
      final d = exigirExito(await widget.api.get('$rutaDescargaCombustible/inicio', query: {'conv': '${widget.conv}'}));
      if (!mounted) return;
      final deps = aListaDeMapas(d['depositos']);
      final puede = aMapa(d['puede']);
      final origSrv = aMapa(d['origenes']);
      final tiposSrv = aMapa(d['tipos']);
      final monedasSrv = aMapa(d['monedas']);
      final claveDep = origSrv.isNotEmpty ? claveOrigenDeposito(origSrv) : 'deposito';
      setState(() {
        _cargando = false;
        _puede = puede;
        _depositos = deps;
        _vehiculos = aListaDeMapas(d['vehiculos']);
        if (origSrv.isNotEmpty) _origenes = origSrv;
        if (tiposSrv.isNotEmpty) _tipos = tiposSrv;
        if (monedasSrv.isNotEmpty) _monedas = monedasSrv;
        if (!_monedas.containsKey(_moneda) && _monedas.isNotEmpty) _moneda = _monedas.keys.first;
        _claveDeposito = claveDep;
        if (esOrigenDeposito(_origenTipo) || !_origenes.containsKey(_origenTipo)) {
          _origenTipo = claveDep;
        }
        _pendientes = aListaDeMapas(d['pendientes']);
        _tab = aBool(puede['solicitar']) ? 0 : 1;
        if (_lugarId == 0 && deps.length == 1) {
          _lugarId = aInt(deps.first['id']);
        }
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _errorFijo = e.status == 403 || e.status == 404;
        _errorInicio = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
      });
    }
  }

  Future<void> _recargarPendientes({bool silencioso = false}) async {
    try {
      final d = exigirExito(await widget.api.get('$rutaDescargaCombustible/pendientes'));
      if (!mounted) return;
      setState(() {
        final deps = aListaDeMapas(d['depositos']);
        if (deps.isNotEmpty) _depositos = deps;
        _pendientes = aListaDeMapas(d['pendientes']);
      });
    } on ApiError catch (e) {
      if (!silencioso && mounted) {
        _aviso(e.sinRed ? e.avisoCorto : e.mensaje, mal: true);
      }
    }
  }

  Map<String, dynamic>? get _depositoElegido {
    for (final d in _depositos) {
      if (aInt(d['id']) == _lugarId) return d;
    }
    return null;
  }

  Map<String, dynamic>? get _vehiculoElegido {
    for (final v in _vehiculos) {
      if (aInt(v['id']) == _vehiculoId) return v;
    }
    return null;
  }

  double? get _disponibleDeposito {
    if (!_esDep) return null;
    final d = _depositoElegido;
    if (d == null) return null;
    final saldos = aMapa(d['saldos']);
    return _tipoComb == 'diesel'
        ? (aNumONulo(d['saldo_diesel']) ?? aNum(saldos['diesel']))
        : (aNumONulo(d['saldo_gasolina']) ?? aNum(saldos['gasolina']));
  }

  List<Map<String, dynamic>> get _vehiculosFiltrados {
    final q = _buscarVehCtrl.text;
    return _vehiculos.where((v) {
      final texto = '${aTexto(v['placa'])} ${aTexto(v['nombre'])} ${aTexto(v['detalle'])}';
      return coincideSinAcentos(texto, q);
    }).toList();
  }

  void _elegirOrigen(String clave) {
    setState(() {
      _origenTipo = clave;
      _falta = '';
      if (esOrigenDeposito(clave) && _lugarId == 0 && _depositos.isNotEmpty) {
        _lugarId = aInt(_depositos.first['id']);
      }
    });
  }

  void _elegirVehiculo(Map<String, dynamic> v) {
    final comb = aTexto(v['combustible']).trim();
    setState(() {
      _vehiculoId = aInt(v['id']);
      _buscandoVeh = false;
      if (_tipos.containsKey(comb) || comb == 'gasolina' || comb == 'diesel') {
        _tipoComb = comb;
      }
      if (_falta == 'vehiculo') _falta = '';
    });
  }

  void _sumarLitros(int suma) {
    final actual = parseDecimalComb(_litrosCtrl.text) ?? 0;
    final total = actual + suma;
    _litrosCtrl.text = total == total.roundToDouble() ? total.round().toString() : total.toStringAsFixed(2);
    setState(() {
      if (_falta == 'litros') _falta = '';
    });
  }

  Future<void> _enviar() async {
    if (_enviando) return;
    if (_esDep && _lugarId <= 0) {
      setState(() => _falta = 'deposito');
      _aviso('Selecciona un depósito propio activo.', mal: true);
      return;
    }
    if (_destinoTipo == 'vehiculo' && _vehiculoId <= 0) {
      setState(() {
        _falta = 'vehiculo';
        _buscandoVeh = true;
      });
      _aviso('Selecciona un vehículo activo de la flota.', mal: true);
      return;
    }
    if (_destinoTipo == 'otro' && _destinoOtroCtrl.text.trim().length < 3) {
      setState(() => _falta = 'otro');
      _aviso('Escribe para qué será el combustible (mínimo 3 letras).', mal: true);
      return;
    }
    final litros = parseDecimalComb(_litrosCtrl.text);
    if (litros == null || litros <= 0 || litros > 1000000) {
      setState(() => _falta = 'litros');
      _aviso('Escribe una cantidad válida de litros (> 0).', mal: true);
      return;
    }
    final disp = _disponibleDeposito;
    if (_esDep && disp != null && litros > disp) {
      setState(() => _falta = 'litros');
      _aviso('Saldo insuficiente en depósito: solo hay ${litrosComb(disp)} L disponibles.', mal: true);
      return;
    }

    final montoTxt = _montoCtrl.text.trim();
    double? monto;
    if (montoTxt.isNotEmpty) {
      monto = parseDecimalComb(montoTxt);
      if (monto == null || monto <= 0) {
        setState(() => _falta = 'monto');
        _aviso('El gasto registrado debe ser mayor que cero.', mal: true);
        return;
      }
    }
    if (_esBomba) {
      if (monto == null || monto <= 0) {
        setState(() => _falta = 'monto');
        _aviso('En bomba de gasolina debes indicar cuánto se gastó.', mal: true);
        return;
      }
      if (_fotoBomba == null) {
        setState(() => _falta = 'bomba');
        _aviso('Adjunta la foto de la bomba.', mal: true);
        return;
      }
      if (_fotoLitraje == null) {
        setState(() => _falta = 'litraje');
        _aviso('Adjunta la foto del litraje lleno.', mal: true);
        return;
      }
    }

    setState(() {
      _enviando = true;
      _falta = '';
    });

    final campos = <String, String>{
      'origen_tipo': _origenTipo,
      if (_esDep) 'lugar_id': '$_lugarId',
      if (_esBomba && _estacionCtrl.text.trim().isNotEmpty) 'estacion_nombre': _estacionCtrl.text.trim(),
      'destino_tipo': _destinoTipo,
      if (_destinoTipo == 'vehiculo') 'vehiculo_id': '$_vehiculoId' else 'destino_otro': _destinoOtroCtrl.text.trim(),
      'tipo_combustible': _tipoComb,
      'litros': litros.toStringAsFixed(2),
      if (monto != null) 'monto_gastado': monto.toStringAsFixed(2),
      if (monto != null) 'moneda': _moneda,
      if (_obsCtrl.text.trim().isNotEmpty) 'observacion': _obsCtrl.text.trim(),
      'conv': '${widget.conv}',
      'cliente_uuid': _clienteUuid,
    };
    final archivos = <({String campo, File archivo, String nombre, String? tipo})>[
      if (_fotoBomba != null) adjuntoFotoCombustible('foto_bomba', _fotoBomba!, 'bomba'),
      if (_fotoLitraje != null) adjuntoFotoCombustible('foto_litraje', _fotoLitraje!, 'litraje'),
    ];

    try {
      final r = exigirExito(await widget.api.enviarConArchivos(rutaDescargaCombustible, campos: campos, archivos: archivos));
      if (!mounted) return;
      final est = aMapa(r['estado']);
      final nuevoId = aInt(r['id']);
      if (est.isNotEmpty && nuevoId > 0) {
        EstadosCombustible.poner('descarga_combustible', nuevoId, est);
      }
      final msg = aTexto(r['msg']).trim().isEmpty ? 'Solicitud enviada.' : aTexto(r['msg']).trim();
      setState(() {
        _enviando = false;
        _clienteUuid = nuevoUuid();
        _estacionCtrl.clear();
        _destinoOtroCtrl.clear();
        _litrosCtrl.clear();
        _montoCtrl.clear();
        _obsCtrl.clear();
        _fotoBomba = null;
        _fotoLitraje = null;
        _vehiculoId = 0;
        _buscandoVeh = true;
        _buscarVehCtrl.clear();
        _avisoParaChat = msg;
        if (est.isNotEmpty) {
          _pendientes = [est, ..._pendientes.where((x) => aInt(x['id']) != aInt(est['id']))];
        }
        _tab = 1;
      });
      _aviso(msg);
      unawaited(_recargarPendientes(silencioso: true));
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _enviando = false);
      _aviso(e.sinRed ? 'Sin conexión. Reintenta sin perder tus datos.' : e.mensaje, mal: true);
    }
  }

  void _alActualizarLista(Map<String, dynamic> estado, String msg) {
    final id = aInt(estado['id']);
    setState(() {
      _avisoParaChat = msg;
      if (estado.isNotEmpty && id > 0) {
        final idx = _pendientes.indexWhere((x) => aInt(x['id']) == id);
        final copia = List<Map<String, dynamic>>.from(_pendientes);
        if (idx >= 0) {
          copia[idx] = estado;
        } else {
          copia.insert(0, estado);
        }
        _pendientes = copia;
      }
    });
    _aviso(msg);
    unawaited(_recargarPendientes(silencioso: true));
  }

  void _cerrar() => Navigator.of(context).pop(_avisoParaChat);

  @override
  Widget build(BuildContext context) {
    final accionables = _pendientes.where((p) => aListaDeMapas(p['acciones']).isNotEmpty).length;
    final cuentaBadge = accionables > 0 ? accionables : _pendientes.length;

    return PopScope(
      canPop: _avisoParaChat == null && !_enviando,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_enviando) _cerrar();
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          backgroundColor: pal.tarjeta,
          foregroundColor: pal.tinta,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(tooltip: 'Cerrar', onPressed: _enviando ? null : _cerrar, icon: const Icon(Icons.close_rounded)),
          title: const Text('Descarga de combustible', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Center(child: BotonObservacionCheckin(api: widget.api, conv: widget.conv)),
            ),
            if (!_cargando && _errorInicio == null)
              IconButton(
                tooltip: 'Actualizar saldos y solicitudes',
                onPressed: () => _recargarPendientes(),
                icon: const Icon(Icons.refresh_rounded),
              ),
          ],
        ),
        body: _cargando
            ? const CargandoFicha()
            : _errorInicio != null
                ? CargandoFicha(error: _errorInicio, alReintentar: _errorFijo ? null : _cargarInicio)
                : Column(
                    children: [
                      if (_puedeSolicitar) _barraPestanas(cuentaBadge),
                      FranjaDepositosCombustible(depositos: _depositos),
                      Expanded(
                        child: (_puedeSolicitar && _tab == 0)
                            ? _vistaNueva()
                            : ListaSolicitudesCombustible(
                                api: widget.api,
                                tipo: 'descarga_combustible',
                                pendientes: _pendientes,
                                alRefrescar: () => _recargarPendientes(),
                                alActualizarEstado: _alActualizarLista,
                              ),
                      ),
                    ],
                  ),
      ),
    );
  }

  Widget _barraPestanas(int cuentaBadge) {
    Widget tabBtn(int indice, String texto, {int badge = 0, required Key clave}) {
      final activo = _tab == indice;
      return Expanded(
        child: InkWell(
          key: clave,
          onTap: () => setState(() => _tab = indice),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
            decoration: BoxDecoration(
              color: pal.tarjeta,
              border: Border(
                bottom: BorderSide(color: activo ? pal.azulPrimario : pal.claro(const Color(0xFFE2E8F0)), width: activo ? 2.5 : 1),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    texto,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: activo ? FontWeight.w800 : FontWeight.w600,
                      color: activo ? pal.oscuro(pal.azulPrimario) : pal.gris,
                    ),
                  ),
                ),
                if (badge > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                    decoration: BoxDecoration(color: pal.claro(const Color(0xFFDBEAFE)), borderRadius: BorderRadius.circular(999)),
                    child: Text(
                      '$badge',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF1D4ED8))),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        tabBtn(0, 'Nueva solicitud', clave: const ValueKey('dc_tab_nueva')),
        tabBtn(1, 'Solicitudes', badge: cuentaBadge, clave: const ValueKey('dc_tab_solicitudes')),
      ],
    );
  }

  Widget _vistaNueva() {
    final disp = _disponibleDeposito;
    final litrosNum = parseDecimalComb(_litrosCtrl.text) ?? 0;
    final saldoInsuficiente = _esDep && disp != null && litrosNum > disp;

    return Column(
      children: [
        Expanded(
          child: AbsorbPointer(
            absorbing: _enviando,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _etiqueta('¿De dónde sale el combustible? *'),
                  _tarjetaOrigen(
                    claveWidget: const ValueKey('dc_origen_deposito'),
                    seleccionado: _esDep,
                    titulo: aTexto(_origenes[_claveDeposito]).isEmpty ? 'Depósito de la empresa' : aTexto(_origenes[_claveDeposito]),
                    subtitulo: _depositos.isEmpty ? 'No hay depósitos propios activos' : 'Descuenta inventario al aprobar Dirección',
                    icono: Icons.local_gas_station_rounded,
                    habilitado: _depositos.isNotEmpty,
                    alTocar: () => _elegirOrigen(_claveDeposito),
                  ),
                  const SizedBox(height: 8),
                  _tarjetaOrigen(
                    claveWidget: const ValueKey('dc_origen_bomba'),
                    seleccionado: _esBomba,
                    titulo: aTexto(_origenes['bomba']).isEmpty ? 'Bomba de gasolina' : aTexto(_origenes['bomba']),
                    subtitulo: 'Pide gasto, foto de la bomba y foto del litraje lleno',
                    icono: Icons.ev_station_rounded,
                    alTocar: () => _elegirOrigen('bomba'),
                  ),
                  const SizedBox(height: 8),
                  _tarjetaOrigen(
                    claveWidget: const ValueKey('dc_origen_reserva'),
                    seleccionado: _origenTipo == 'reserva_propia',
                    titulo: aTexto(_origenes['reserva_propia']).isEmpty ? 'Reserva propia' : aTexto(_origenes['reserva_propia']),
                    subtitulo: 'Reserva externa sin descontar depósitos de la empresa',
                    icono: Icons.propane_tank_outlined,
                    alTocar: () => _elegirOrigen('reserva_propia'),
                  ),
                  if (_esDep && _depositos.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _etiqueta('Depósito propio *'),
                    for (final d in _depositos) ...[
                      _tarjetaDeposito(d),
                      const SizedBox(height: 6),
                    ],
                  ],
                  if (_esBomba) ...[
                    const SizedBox(height: 12),
                    _etiqueta('Nombre de la bomba (opcional)'),
                    TextField(
                      key: const ValueKey('dc_estacion'),
                      controller: _estacionCtrl,
                      maxLength: 180,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: _decoracion(hint: 'Ej: E/S El Centro…'),
                    ),
                  ],
                  const SizedBox(height: 14),
                  _etiqueta('Destino *'),
                  Row(
                    children: [
                      Expanded(
                        child: _botonSegmento(
                          claveWidget: const ValueKey('dc_dest_vehiculo'),
                          activo: _destinoTipo == 'vehiculo',
                          texto: 'Vehículo',
                          alTocar: () => setState(() {
                            _destinoTipo = 'vehiculo';
                            _falta = '';
                          }),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _botonSegmento(
                          claveWidget: const ValueKey('dc_dest_otro'),
                          activo: _destinoTipo == 'otro',
                          texto: 'Otro uso',
                          alTocar: () => setState(() {
                            _destinoTipo = 'otro';
                            _falta = '';
                          }),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_destinoTipo == 'vehiculo') _bloqueVehiculo() else _bloqueOtroUso(),
                  const SizedBox(height: 14),
                  _etiqueta('Tipo de combustible *'),
                  Row(
                    children: [
                      for (var i = 0; i < _tipos.keys.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: Builder(builder: (_) {
                            final k = _tipos.keys.elementAt(i);
                            return _botonSegmento(
                              claveWidget: ValueKey('dc_tipo_$k'),
                              activo: _tipoComb == k,
                              texto: etiquetaTipoCombustible(k, _tipos),
                              alTocar: () => setState(() => _tipoComb = k),
                            );
                          }),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 14),
                  _etiqueta('Litros a descargar *'),
                  TextField(
                    key: const ValueKey('dc_litros'),
                    controller: _litrosCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {
                      if (_falta == 'litros') _falta = '';
                    }),
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta),
                    decoration: _decoracion(hint: '0.00', sufijo: 'L', error: _falta == 'litros' || saldoInsuficiente),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final n in const [10, 20, 40, 60])
                        ActionChip(
                          label: Text('+$n L', style: TextStyle(fontWeight: FontWeight.w700, color: pal.tinta)),
                          backgroundColor: pal.tarjeta,
                          side: BorderSide(color: pal.claro(const Color(0xFFCBD5E1))),
                          onPressed: () => _sumarLitros(n),
                        ),
                    ],
                  ),
                  if (_esDep && disp != null) ...[
                    const SizedBox(height: 6),
                    Container(
                      key: saldoInsuficiente ? const ValueKey('dc_saldo_mal') : null,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: saldoInsuficiente ? pal.claro(const Color(0xFFFEE2E2)) : pal.claro(const Color(0xFFDCFCE7)),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        saldoInsuficiente
                            ? 'Saldo insuficiente: solo hay ${litrosComb(disp)} L disponibles'
                            : (litrosNum > 0
                                ? 'Disponible: ${litrosComb(disp)} L → Al aprobar: ${litrosComb(disp - litrosNum)} L'
                                : 'Disponible: ${litrosComb(disp)} L'),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: pal.oscuro(saldoInsuficiente ? const Color(0xFFB91C1C) : const Color(0xFF15803D)),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  _etiqueta(_esBomba ? '¿Cuánto se gastó? * (obligatorio)' : 'Gasto (opcional)'),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          key: const ValueKey('dc_monto'),
                          controller: _montoCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setState(() {
                            if (_falta == 'monto') _falta = '';
                          }),
                          decoration: _decoracion(hint: '0.00', error: _falta == 'monto'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String>(
                          key: const ValueKey('dc_moneda'),
                          initialValue: _monedas.containsKey(_moneda) ? _moneda : _monedas.keys.first,
                          dropdownColor: pal.tarjeta,
                          decoration: _decoracion(),
                          items: [
                            for (final e in _monedas.entries)
                              DropdownMenuItem<String>(
                                value: e.key,
                                child: Text(e.key == 'VES' ? 'Bs' : 'USD', style: TextStyle(fontWeight: FontWeight.w700, color: pal.tinta)),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _moneda = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _etiqueta(_esBomba ? 'Fotos obligatorias (bomba y litraje lleno) *' : 'Fotos de respaldo (opcional)'),
                  SelectorFotoCombustible(
                    key: const ValueKey('dc_foto_bomba'),
                    titulo: _esBomba ? 'Foto de la bomba' : 'Foto de respaldo',
                    obligatoria: _esBomba,
                    conError: _falta == 'bomba',
                    archivo: _fotoBomba,
                    alCambiar: (f) => setState(() {
                      _fotoBomba = f;
                      if (_falta == 'bomba') _falta = '';
                    }),
                  ),
                  const SizedBox(height: 8),
                  SelectorFotoCombustible(
                    key: const ValueKey('dc_foto_litraje'),
                    titulo: _destinoTipo == 'vehiculo' ? 'Foto del litraje lleno del carro' : 'Foto del litraje / entrega',
                    obligatoria: _esBomba,
                    conError: _falta == 'litraje',
                    archivo: _fotoLitraje,
                    alCambiar: (f) => setState(() {
                      _fotoLitraje = f;
                      if (_falta == 'litraje') _falta = '';
                    }),
                  ),
                  const SizedBox(height: 10),
                  _etiqueta('Observación (opcional)'),
                  TextField(
                    key: const ValueKey('dc_obs'),
                    controller: _obsCtrl,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 1000,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: _decoracion(hint: 'Kilometraje, ruta o detalle…'),
                  ),
                ],
              ),
            ),
          ),
        ),
        Material(
          color: pal.tarjeta,
          elevation: 8,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton.icon(
                  key: const ValueKey('dc_enviar'),
                  onPressed: _enviando ? null : _enviar,
                  icon: _enviando
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.check_rounded),
                  label: Text(_enviando ? 'Enviando solicitud…' : 'Enviar solicitud', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF15803D),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _bloqueVehiculo() {
    final elegido = _vehiculoElegido;
    if (elegido != null && !_buscandoVeh) {
      return Container(
        key: const ValueKey('dc_veh_elegido'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: pal.claro(const Color(0xFFEFF6FF)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: pal.azulPrimario, width: 1.8),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      PlacaVehiculo(aTexto(elegido['placa'])),
                      Text(aTexto(elegido['nombre']), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Usa ${aTexto(elegido['combustible_label']).isEmpty ? etiquetaTipoCombustible(aTexto(elegido['combustible']), _tipos) : aTexto(elegido['combustible_label'])}',
                    style: TextStyle(fontSize: 12.5, color: pal.oscuro(const Color(0xFF1D4ED8)), fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _buscandoVeh = true),
              child: const Text('Cambiar'),
            ),
          ],
        ),
      );
    }

    final lista = _vehiculosFiltrados;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('dc_buscar_veh'),
          controller: _buscarVehCtrl,
          autocorrect: false,
          onChanged: (_) => setState(() {}),
          decoration: _decoracion(hint: 'Buscar por placa o modelo…', error: _falta == 'vehiculo').copyWith(
            prefixIcon: Icon(Icons.search_rounded, color: pal.gris),
          ),
        ),
        const SizedBox(height: 8),
        if (_vehiculos.isEmpty)
          Text('No hay vehículos activos en la flota.', style: TextStyle(fontSize: 13, color: pal.gris))
        else if (lista.isEmpty)
          Text('Ningún vehículo coincide con la búsqueda.', style: TextStyle(fontSize: 13, color: pal.gris))
        else ...[
          for (var i = 0; i < (lista.length > 8 ? 8 : lista.length); i++) ...[
            if (i > 0) const SizedBox(height: 6),
            Builder(builder: (_) {
              final v = lista[i];
              final id = aInt(v['id']);
              final on = id == _vehiculoId;
              final combLbl = aTexto(v['combustible_label']).isEmpty
                  ? etiquetaTipoCombustible(aTexto(v['combustible']), _tipos)
                  : aTexto(v['combustible_label']);
              final detalle = aTexto(v['detalle']).trim();
              return Material(
                color: on ? pal.claro(const Color(0xFFEFF6FF)) : pal.tarjeta,
                borderRadius: BorderRadius.circular(11),
                child: InkWell(
                  key: ValueKey('dc_veh_$id'),
                  borderRadius: BorderRadius.circular(11),
                  onTap: () => _elegirVehiculo(v),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: on ? pal.azulPrimario : pal.claro(const Color(0xFFE2E8F0)), width: on ? 1.8 : 1),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  PlacaVehiculo(aTexto(v['placa'])),
                                  Text(aTexto(v['nombre']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                detalle.isEmpty ? 'Usa $combLbl' : '$detalle · Usa $combLbl',
                                style: TextStyle(fontSize: 12, color: pal.gris),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, color: pal.gris),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
          if (lista.length > 8)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Mostrando 8 de ${lista.length} vehículos. Escribe placa o modelo para filtrar.',
                style: TextStyle(fontSize: 12, color: pal.gris),
              ),
            ),
        ],
      ],
    );
  }

  Widget _bloqueOtroUso() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('dc_destino_otro'),
          controller: _destinoOtroCtrl,
          maxLength: 255,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => setState(() {
            if (_falta == 'otro') _falta = '';
          }),
          decoration: _decoracion(hint: 'Ej: Planta eléctrica, montacargas…', error: _falta == 'otro'),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final sug in const ['Planta eléctrica', 'Motobomba', 'Desmalezadora', 'Bidones', 'Maquinaria'])
              ActionChip(
                label: Text(sug, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.tinta)),
                backgroundColor: pal.tarjeta,
                side: BorderSide(color: pal.claro(const Color(0xFFCBD5E1))),
                onPressed: () => setState(() {
                  _destinoOtroCtrl.text = sug;
                  if (_falta == 'otro') _falta = '';
                }),
              ),
          ],
        ),
      ],
    );
  }

  Widget _tarjetaOrigen({
    required Key claveWidget,
    required bool seleccionado,
    required String titulo,
    required String subtitulo,
    required IconData icono,
    required VoidCallback alTocar,
    bool habilitado = true,
  }) {
    return Opacity(
      opacity: habilitado ? 1 : 0.55,
      child: Material(
        color: seleccionado ? pal.claro(const Color(0xFFEFF6FF)) : pal.tarjeta,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: claveWidget,
          borderRadius: BorderRadius.circular(12),
          onTap: habilitado ? alTocar : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: seleccionado ? pal.azulPrimario : pal.claro(const Color(0xFFE2E8F0)), width: seleccionado ? 2 : 1),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: seleccionado ? pal.claro(const Color(0xFFDBEAFE)) : pal.claro(const Color(0xFFF1F5F9)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icono, size: 20, color: seleccionado ? pal.oscuro(const Color(0xFF1D4ED8)) : pal.gris),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                      Text(subtitulo, style: TextStyle(fontSize: 12, color: pal.gris)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tarjetaDeposito(Map<String, dynamic> d) {
    final id = aInt(d['id']);
    final seleccionado = id == _lugarId;
    final saldos = aMapa(d['saldos']);
    final gas = aNumONulo(d['saldo_gasolina']) ?? aNum(saldos['gasolina']);
    final die = aNumONulo(d['saldo_diesel']) ?? aNum(saldos['diesel']);
    return Material(
      color: seleccionado ? pal.claro(const Color(0xFFEFF6FF)) : pal.tarjeta,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        key: ValueKey('dc_dep_$id'),
        borderRadius: BorderRadius.circular(11),
        onTap: () => setState(() {
          _lugarId = id;
          if (_falta == 'deposito') _falta = '';
        }),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: seleccionado ? pal.azulPrimario : pal.claro(const Color(0xFFE2E8F0)), width: seleccionado ? 1.8 : 1),
          ),
          child: Row(
            children: [
              Icon(
                seleccionado ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                size: 19,
                color: seleccionado ? pal.oscuro(const Color(0xFF1D4ED8)) : pal.gris,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(aTexto(d['nombre']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                    Text('Gasolina: ${litrosComb(gas)} L · Diésel: ${litrosComb(die)} L', style: TextStyle(fontSize: 12, color: pal.gris)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _botonSegmento({
    required Key claveWidget,
    required bool activo,
    required String texto,
    required VoidCallback alTocar,
  }) {
    return Material(
      color: activo ? pal.claro(const Color(0xFFDBEAFE)) : pal.tarjeta,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        key: claveWidget,
        borderRadius: BorderRadius.circular(11),
        onTap: alTocar,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: activo ? const Color(0xFF1D4ED8) : pal.claro(const Color(0xFFCBD5E1)), width: activo ? 1.8 : 1),
          ),
          child: Text(
            texto,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: activo ? pal.oscuro(const Color(0xFF1D4ED8)) : pal.tinta),
          ),
        ),
      ),
    );
  }

  Widget _etiqueta(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta)),
      );

  InputDecoration _decoracion({String? hint, String? sufijo, bool error = false}) {
    final b = error ? pal.oscuro(const Color(0xFFB91C1C)) : pal.claro(const Color(0xFFCBD5E1));
    return InputDecoration(
      hintText: hint,
      suffixText: sufijo,
      counterText: '',
      filled: true,
      fillColor: pal.tarjeta,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: b, width: error ? 1.8 : 1)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: b, width: error ? 1.8 : 1)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.azulPrimario, width: 2)),
    );
  }
}
