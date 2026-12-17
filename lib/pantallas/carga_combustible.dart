import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/checkin_piezas.dart' show BotonObservacionCheckin;
import '../ui/ficha_combustible.dart';
import '../ui/ficha_comun.dart' show CargandoFicha;

// Herramienta «Carga de combustible» del ⊞ (Vehículos, 24 nov 2026):
// recargas de gasolina o diésel hacia depósitos propios con aprobación en 3 pasos
// (Solicitar → Operaciones verifica → Dirección aprueba).

/// Abre la herramienta «Carga de combustible» y devuelve un aviso para el chat si hubo cambios.
Future<String?> abrirCargaCombustible(BuildContext context, {required Api api, int conv = 0}) =>
    Navigator.of(context).push<String>(MaterialPageRoute<String>(builder: (_) => CargaCombustiblePantalla(api: api, conv: conv)));

class CargaCombustiblePantalla extends StatefulWidget {
  const CargaCombustiblePantalla({super.key, required this.api, this.conv = 0});

  final Api api;
  final int conv;

  @override
  State<CargaCombustiblePantalla> createState() => _CargaCombustiblePantallaState();
}

class _CargaCombustiblePantallaState extends State<CargaCombustiblePantalla> {
  final _litrosCtrl = TextEditingController();
  final _origenCtrl = TextEditingController();
  final _montoCtrl = TextEditingController();
  final _obsCtrl = TextEditingController();

  bool _cargando = true;
  String? _errorInicio;
  bool _errorFijo = false;

  Map<String, dynamic> _puede = const {};
  List<Map<String, dynamic>> _depositos = const [];
  Map<String, dynamic> _tipos = const {'gasolina': 'Gasolina', 'diesel': 'Diésel'};
  Map<String, dynamic> _monedas = const {'USD': '\$ USD', 'VES': 'Bs'};
  List<Map<String, dynamic>> _pendientes = const [];

  int _tab = 0; // 0 = Nueva solicitud, 1 = Solicitudes
  int _lugarId = 0;
  String _tipoComb = 'gasolina';
  String _moneda = 'USD';
  File? _fotoComprobante;
  String _falta = '';
  bool _enviando = false;
  late String _clienteUuid = nuevoUuid();
  String? _avisoParaChat;

  bool get _puedeSolicitar => aBool(_puede['solicitar']);

  void _aviso(String texto, {bool mal = false}) =>
      avisoCombustible(context, texto, mal: mal, conPie: _puedeSolicitar && _tab == 0);

  @override
  void initState() {
    super.initState();
    _cargarInicio();
  }

  @override
  void dispose() {
    _litrosCtrl.dispose();
    _origenCtrl.dispose();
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
      final d = exigirExito(await widget.api.get('$rutaCargaCombustible/inicio', query: {'conv': '${widget.conv}'}));
      if (!mounted) return;
      final deps = aListaDeMapas(d['depositos']);
      final puede = aMapa(d['puede']);
      final tiposSrv = aMapa(d['tipos']);
      final monedasSrv = aMapa(d['monedas']);
      setState(() {
        _cargando = false;
        _puede = puede;
        _depositos = deps;
        if (tiposSrv.isNotEmpty) _tipos = tiposSrv;
        if (monedasSrv.isNotEmpty) _monedas = monedasSrv;
        if (!_monedas.containsKey(_moneda) && _monedas.isNotEmpty) _moneda = _monedas.keys.first;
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
      final d = exigirExito(await widget.api.get('$rutaCargaCombustible/pendientes'));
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

  double _saldoActual(Map<String, dynamic> d) {
    final saldos = aMapa(d['saldos']);
    return _tipoComb == 'diesel'
        ? (aNumONulo(d['saldo_diesel']) ?? aNum(saldos['diesel']))
        : (aNumONulo(d['saldo_gasolina']) ?? aNum(saldos['gasolina']));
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
    if (_lugarId <= 0) {
      setState(() => _falta = 'deposito');
      _aviso('Elige el depósito propio a cargar.', mal: true);
      return;
    }
    final litros = parseDecimalComb(_litrosCtrl.text);
    if (litros == null || litros <= 0 || litros > 1000000) {
      setState(() => _falta = 'litros');
      _aviso('Escribe una cantidad válida de litros (> 0).', mal: true);
      return;
    }
    final origen = _origenCtrl.text.trim();
    if (origen.length < 2) {
      setState(() => _falta = 'origen');
      _aviso('Indica el proveedor u origen (mínimo 2 letras).', mal: true);
      return;
    }
    final montoTxt = _montoCtrl.text.trim();
    double? monto;
    if (montoTxt.isNotEmpty) {
      monto = parseDecimalComb(montoTxt);
      if (monto == null || monto <= 0) {
        setState(() => _falta = 'monto');
        _aviso('El costo total debe ser mayor que cero.', mal: true);
        return;
      }
    }

    setState(() {
      _enviando = true;
      _falta = '';
    });

    final campos = <String, String>{
      'lugar_id': '$_lugarId',
      'tipo_combustible': _tipoComb,
      'litros': litros.toStringAsFixed(2),
      'origen_proveedor': origen,
      if (monto != null) 'monto_total': monto.toStringAsFixed(2),
      if (monto != null) 'moneda': _moneda,
      if (_obsCtrl.text.trim().isNotEmpty) 'observacion': _obsCtrl.text.trim(),
      'conv': '${widget.conv}',
      'cliente_uuid': _clienteUuid,
    };
    final archivos = <({String campo, File archivo, String nombre, String? tipo})>[
      if (_fotoComprobante != null) adjuntoFotoCombustible('foto_comprobante', _fotoComprobante!, 'comprobante'),
    ];

    try {
      final r = exigirExito(await widget.api.enviarConArchivos(rutaCargaCombustible, campos: campos, archivos: archivos));
      if (!mounted) return;
      final est = aMapa(r['estado']);
      final nuevoId = aInt(r['id']);
      if (est.isNotEmpty && nuevoId > 0) {
        EstadosCombustible.poner('carga_combustible', nuevoId, est);
      }
      final msg = aTexto(r['msg']).trim().isEmpty ? 'Solicitud enviada.' : aTexto(r['msg']).trim();
      setState(() {
        _enviando = false;
        _clienteUuid = nuevoUuid();
        _litrosCtrl.clear();
        _origenCtrl.clear();
        _montoCtrl.clear();
        _obsCtrl.clear();
        _fotoComprobante = null;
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
          title: const Text('Carga de combustible', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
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
                                tipo: 'carga_combustible',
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
                    decoration: BoxDecoration(
                      color: pal.claro(const Color(0xFFDBEAFE)),
                      borderRadius: BorderRadius.circular(999),
                    ),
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
        tabBtn(0, 'Nueva solicitud', clave: const ValueKey('cc_tab_nueva')),
        tabBtn(1, 'Solicitudes', badge: cuentaBadge, clave: const ValueKey('cc_tab_solicitudes')),
      ],
    );
  }

  Widget _vistaNueva() {
    if (_depositos.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No hay depósitos propios activos para cargar combustible.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, color: pal.gris),
          ),
        ),
      );
    }

    final dep = _depositoElegido;
    final saldoActual = dep == null ? null : _saldoActual(dep);
    final litrosNum = parseDecimalComb(_litrosCtrl.text) ?? 0;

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
                  _etiqueta('Depósito propio *'),
                  for (final d in _depositos) ...[
                    _tarjetaDeposito(d),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 6),
                  _etiqueta('Tipo de combustible *'),
                  _selectorCombustible(),
                  const SizedBox(height: 14),
                  _etiqueta('Litros a cargar *'),
                  TextField(
                    key: const ValueKey('cc_litros'),
                    controller: _litrosCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {
                      if (_falta == 'litros') _falta = '';
                    }),
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta),
                    decoration: _decoracion(hint: '0.00', sufijo: 'L', error: _falta == 'litros'),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final n in const [50, 100, 200, 500])
                        ActionChip(
                          label: Text('+$n L', style: TextStyle(fontWeight: FontWeight.w700, color: pal.tinta)),
                          backgroundColor: pal.tarjeta,
                          side: BorderSide(color: pal.claro(const Color(0xFFCBD5E1))),
                          onPressed: () => _sumarLitros(n),
                        ),
                    ],
                  ),
                  if (saldoActual != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      litrosNum > 0
                          ? 'Saldo actual: ${litrosComb(saldoActual)} L → Al aprobar: ${litrosComb(saldoActual + litrosNum)} L'
                          : 'Saldo actual: ${litrosComb(saldoActual)} L',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF15803D))),
                    ),
                  ],
                  const SizedBox(height: 14),
                  _etiqueta('Proveedor / Origen *'),
                  TextField(
                    key: const ValueKey('cc_origen'),
                    controller: _origenCtrl,
                    maxLength: 180,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => setState(() {
                      if (_falta == 'origen') _falta = '';
                    }),
                    decoration: _decoracion(hint: 'Ej: Planta PDVSA, Cisterna, Factura…', error: _falta == 'origen'),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final sug in const ['Planta PDVSA', 'Cisterna', 'Estación de Servicio'])
                        ActionChip(
                          label: Text(sug, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.tinta)),
                          backgroundColor: pal.tarjeta,
                          side: BorderSide(color: pal.claro(const Color(0xFFCBD5E1))),
                          onPressed: () => setState(() {
                            _origenCtrl.text = sug;
                            if (_falta == 'origen') _falta = '';
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _etiqueta('Costo total (opcional)'),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          key: const ValueKey('cc_monto'),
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
                          key: const ValueKey('cc_moneda'),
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
                  _etiqueta('Foto de factura / comprobante (opcional)'),
                  SelectorFotoCombustible(
                    key: const ValueKey('cc_foto_comprobante'),
                    titulo: 'Comprobante de carga',
                    archivo: _fotoComprobante,
                    alCambiar: (f) => setState(() => _fotoComprobante = f),
                  ),
                  const SizedBox(height: 10),
                  _etiqueta('Observación (opcional)'),
                  TextField(
                    key: const ValueKey('cc_obs'),
                    controller: _obsCtrl,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 1000,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: _decoracion(hint: 'Factura, chofer, guía o nota…'),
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
                  key: const ValueKey('cc_enviar'),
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

  Widget _tarjetaDeposito(Map<String, dynamic> d) {
    final id = aInt(d['id']);
    final seleccionado = id == _lugarId;
    final saldos = aMapa(d['saldos']);
    final gas = aNumONulo(d['saldo_gasolina']) ?? aNum(saldos['gasolina']);
    final die = aNumONulo(d['saldo_diesel']) ?? aNum(saldos['diesel']);
    final borde = _falta == 'deposito'
        ? pal.oscuro(const Color(0xFFB91C1C))
        : (seleccionado ? pal.azulPrimario : pal.claro(const Color(0xFFE2E8F0)));
    return Material(
      color: seleccionado ? pal.claro(const Color(0xFFEFF6FF)) : pal.tarjeta,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: ValueKey('cc_dep_$id'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() {
          _lugarId = id;
          if (_falta == 'deposito') _falta = '';
        }),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borde, width: seleccionado ? 2 : 1),
          ),
          child: Row(
            children: [
              Icon(
                seleccionado ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                color: seleccionado ? pal.oscuro(const Color(0xFF1D4ED8)) : pal.gris,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(aTexto(d['nombre']), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                    const SizedBox(height: 2),
                    Text(
                      'Gasolina: ${litrosComb(gas)} L · Diésel: ${litrosComb(die)} L',
                      style: TextStyle(fontSize: 12, color: pal.gris),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _selectorCombustible() {
    final claves = _tipos.keys.toList();
    return Row(
      children: [
        for (var i = 0; i < claves.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Builder(builder: (_) {
              final k = claves[i];
              final on = _tipoComb == k;
              return Material(
                color: on ? pal.claro(const Color(0xFFDBEAFE)) : pal.tarjeta,
                borderRadius: BorderRadius.circular(11),
                child: InkWell(
                  key: ValueKey('cc_tipo_$k'),
                  borderRadius: BorderRadius.circular(11),
                  onTap: () => setState(() => _tipoComb = k),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: on ? const Color(0xFF1D4ED8) : pal.claro(const Color(0xFFCBD5E1)), width: on ? 1.8 : 1),
                    ),
                    child: Text(
                      etiquetaTipoCombustible(k, _tipos),
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: on ? pal.oscuro(const Color(0xFF1D4ED8)) : pal.tinta),
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ],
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
