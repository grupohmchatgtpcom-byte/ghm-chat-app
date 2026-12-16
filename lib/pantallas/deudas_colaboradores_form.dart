import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/fichas.dart' show usd, bolivares;
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/checkin_equipos_comun.dart' show CaraColaborador;
import '../ui/ficha_comun.dart' show avisoCorto, txt;

/// Abre el formulario nativo de Nuevo movimiento de deuda (Crédito / Débito).
/// Devuelve el mensaje de confirmación si se guardó, o `null` si se canceló.
Future<String?> abrirNuevoMovimientoDeuda(
  BuildContext context, {
  required Api api,
  String operacionInicial = 'credito',
  int colaboradorInicial = 0,
  List<Map<String, dynamic>>? colaboradoresIniciales,
  List<Map<String, dynamic>>? tiposIniciales,
  double? tasaInicial,
  void Function(Map<String, dynamic> nuevoTipo)? alCrearTipo,
}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(
      builder: (_) => NuevoMovimientoDeudaPantalla(
        api: api,
        operacionInicial: operacionInicial,
        colaboradorInicial: colaboradorInicial,
        colaboradoresIniciales: colaboradoresIniciales,
        tiposIniciales: tiposIniciales,
        tasaInicial: tasaInicial,
        alCrearTipo: alCrearTipo,
      ),
    ),
  );
}

/// Formulario compartido entre el tablero «Deudas de colaboradores» y la herramienta del chat `deuda_colaborador`.
class NuevoMovimientoDeudaPantalla extends StatefulWidget {
  const NuevoMovimientoDeudaPantalla({
    super.key,
    required this.api,
    this.operacionInicial = 'credito',
    this.colaboradorInicial = 0,
    this.colaboradoresIniciales,
    this.tiposIniciales,
    this.tasaInicial,
    this.alCrearTipo,
  });

  final Api api;
  final String operacionInicial;
  final int colaboradorInicial;
  final List<Map<String, dynamic>>? colaboradoresIniciales;
  final List<Map<String, dynamic>>? tiposIniciales;
  final double? tasaInicial;
  final void Function(Map<String, dynamic> nuevoTipo)? alCrearTipo;

  @override
  State<NuevoMovimientoDeudaPantalla> createState() => _NuevoMovimientoDeudaPantallaState();
}

class _NuevoMovimientoDeudaPantallaState extends State<NuevoMovimientoDeudaPantalla> {
  static const _ambar = Color(0xFFD97706);
  static const _ambarFuerte = Color(0xFFB45309);
  static const _verde = Color(0xFF16A34A);
  static const _verdeFuerte = Color(0xFF15803D);
  static const _rojo = Color(0xFFDC2626);
  static const _azul = Color(0xFF007AFF);

  late String _operacion = widget.operacionInicial == 'debito' ? 'debito' : 'credito';
  late List<Map<String, dynamic>> _colaboradores =
      widget.colaboradoresIniciales != null ? [for (final c in widget.colaboradoresIniciales!) Map<String, dynamic>.from(c)] : [];
  late List<Map<String, dynamic>> _tipos =
      widget.tiposIniciales != null ? [for (final t in widget.tiposIniciales!) Map<String, dynamic>.from(t)] : [];
  late double _tasaBcv = widget.tasaInicial ?? 0;

  bool _cargando = false;
  bool _puedeCrear = true;
  String? _errorCarga;

  int _colaboradorId = 0;
  int? _tipoDeudaId;
  late DateTime _fecha = DateTime.now();

  final _montoCtrl = TextEditingController();
  final _tasaCtrl = TextEditingController();
  final _cuotasCtrl = TextEditingController(text: '1');
  final _conceptoCtrl = TextEditingController();
  final _referenciaCtrl = TextEditingController();
  final _observacionCtrl = TextEditingController();
  final _nuevoTipoCtrl = TextEditingController();

  bool _mostrandoNuevoTipo = false;
  bool _creandoTipo = false;
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    _colaboradorId = widget.colaboradorInicial;
    if (_tasaBcv > 0) {
      _tasaCtrl.text = _tasaBcv.toStringAsFixed(2);
    }
    if (_tipos.isNotEmpty) {
      _tipoDeudaId = aInt(_tipos.first['id']);
    }
    _montoCtrl.addListener(_alCambiarCampos);
    _tasaCtrl.addListener(_alCambiarCampos);
    _cuotasCtrl.addListener(_alCambiarCampos);

    if (widget.colaboradoresIniciales == null || widget.tiposIniciales == null) {
      _cargarDatos();
    }
  }

  @override
  void dispose() {
    _montoCtrl.dispose();
    _tasaCtrl.dispose();
    _cuotasCtrl.dispose();
    _conceptoCtrl.dispose();
    _referenciaCtrl.dispose();
    _observacionCtrl.dispose();
    _nuevoTipoCtrl.dispose();
    super.dispose();
  }

  void _alCambiarCampos() {
    if (mounted) setState(() {});
  }

  Future<void> _cargarDatos() async {
    setState(() {
      _cargando = true;
      _errorCarga = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/deudas-colaboradores/datos'));
      if (!mounted) return;
      final colabs = aListaDeMapas(r['colaboradores']);
      final tipos = aListaDeMapas(r['tipos_deuda']);
      final tasa = aNum(r['tasa_bcv']).toDouble();
      setState(() {
        _colaboradores = colabs;
        _tipos = tipos;
        _tasaBcv = tasa;
        _puedeCrear = r['puede_crear'] != false;
        if (_tasaCtrl.text.trim().isEmpty && tasa > 0) {
          _tasaCtrl.text = tasa.toStringAsFixed(2);
        }
        if (_tipoDeudaId == null && tipos.isNotEmpty) {
          _tipoDeudaId = aInt(tipos.first['id']);
        }
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _errorCarga = e.mensaje;
        _cargando = false;
      });
    }
  }

  Map<String, dynamic>? get _colaboradorActual {
    if (_colaboradorId <= 0) return null;
    for (final c in _colaboradores) {
      if (aInt(c['id']) == _colaboradorId) return c;
    }
    return null;
  }

  double _parseNum(String s) {
    final limpio = s.trim().replaceAll(',', '.');
    return double.tryParse(limpio) ?? 0.0;
  }

  double get _saldoActual => aNum(_colaboradorActual?['saldo_usd']).toDouble();
  double get _monto => _parseNum(_montoCtrl.text);
  double get _tasa => _parseNum(_tasaCtrl.text);
  int get _cuotas => int.tryParse(_cuotasCtrl.text.trim()) ?? 0;
  bool get _esCredito => _operacion == 'credito';
  bool get _debitoExcede => !_esCredito && _colaboradorId > 0 && _monto > (_saldoActual + 0.01);
  double get _saldoProyectado {
    if (_esCredito) return (_saldoActual + _monto).clamp(0, double.infinity);
    return (_saldoActual - _monto).clamp(0, double.infinity);
  }

  String _formatoFechaIso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _formatoFechaCorta(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  Future<void> _elegirFecha() async {
    final elegida = await showDatePicker(
      context: context,
      initialDate: _fecha,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (elegida != null && mounted) {
      setState(() => _fecha = elegida);
    }
  }

  Future<void> _elegirColaborador() async {
    final elegido = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.fondo,
      builder: (ctx) => _HojaSelectorColaborador(
        api: widget.api,
        colaboradores: _colaboradores,
        seleccionadoId: _colaboradorId,
        priorizarConDeuda: !_esCredito,
      ),
    );
    if (elegido != null && mounted) {
      setState(() => _colaboradorId = elegido);
    }
  }

  Future<void> _crearTipoInline() async {
    final nombre = _nuevoTipoCtrl.text.trim();
    if (nombre.isEmpty) {
      avisoCorto(context, 'Escribe el nombre del nuevo tipo de deuda.', mal: true);
      return;
    }
    setState(() => _creandoTipo = true);
    try {
      final r = exigirExito(await widget.api.post('/mi-panel/deudas-colaboradores/tipos', {'nombre': nombre}));
      if (!mounted) return;
      final tipo = aMapa(r['tipo']);
      if (tipo.isNotEmpty) {
        setState(() {
          _tipos = [..._tipos, tipo];
          _tipoDeudaId = aInt(tipo['id']);
          _nuevoTipoCtrl.clear();
          _mostrandoNuevoTipo = false;
        });
        widget.alCrearTipo?.call(tipo);
        avisoCorto(context, 'Tipo «${txt(tipo, 'nombre')}» agregado.');
      }
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _creandoTipo = false);
    }
  }

  Future<void> _guardar() async {
    if (_guardando) return;
    if (_colaboradorId <= 0) {
      avisoCorto(context, 'Selecciona un colaborador.', mal: true);
      return;
    }
    if (_esCredito && _tipos.isNotEmpty && (_tipoDeudaId == null || _tipoDeudaId! <= 0)) {
      avisoCorto(context, 'Elige el tipo de deuda para un crédito.', mal: true);
      return;
    }
    if (_monto <= 0) {
      avisoCorto(context, 'Indica un monto mayor a 0.', mal: true);
      return;
    }
    if (_debitoExcede) {
      avisoCorto(context, 'El abono supera el saldo actual (${usd(_saldoActual)}).', mal: true);
      return;
    }
    final concepto = _conceptoCtrl.text.trim();
    if (concepto.isEmpty) {
      avisoCorto(context, 'Escribe el concepto del movimiento.', mal: true);
      return;
    }

    setState(() => _guardando = true);
    try {
      final body = <String, String>{
        'colaborador_id': '$_colaboradorId',
        'tipo': _operacion,
        if (_esCredito && _tipoDeudaId != null && _tipoDeudaId! > 0) 'tipo_deuda_id': '$_tipoDeudaId',
        'monto_usd': _monto.toStringAsFixed(2),
        if (_tasa > 0) 'tasa': _tasa.toStringAsFixed(4),
        'fecha': _formatoFechaIso(_fecha),
        if (_esCredito && _cuotas > 0) 'cuotas_sugeridas': '$_cuotas',
        'concepto': concepto,
        if (_referenciaCtrl.text.trim().isNotEmpty) 'referencia': _referenciaCtrl.text.trim(),
        if (_observacionCtrl.text.trim().isNotEmpty) 'observacion': _observacionCtrl.text.trim(),
      };
      final r = exigirExito(await widget.api.post('/mi-panel/deudas-colaboradores/movimiento', body));
      if (!mounted) return;
      final msg = txt(r, 'mensaje').isNotEmpty
          ? txt(r, 'mensaje')
          : (_esCredito ? 'Crédito registrado correctamente.' : 'Pago/abono registrado correctamente.');
      Navigator.of(context).pop(msg);
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final esCred = _esCredito;
    final colab = _colaboradorActual;
    final montoBs = _tasa > 0 ? _monto * _tasa : 0.0;
    final saldadoProy = _saldoProyectado <= 0.01;
    final puedeEnviar = !_guardando && !_debitoExcede && _puedeCrear;

    return Scaffold(
      backgroundColor: pal.fondo,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Deuda de colaborador', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            Text(
              'Publica ficha en CxP de colaboradores',
              style: TextStyle(fontSize: 11.5, color: pal.gris, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : _errorCarga != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_errorCarga!, textAlign: TextAlign.center, style: TextStyle(color: pal.oscuro(_rojo))),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: _cargarDatos, child: const Text('Reintentar')),
                      ],
                    ),
                  ),
                )
              : !_puedeCrear
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Text(
                          'Tu rol tiene permiso de consulta, pero no para registrar movimientos de deuda.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: pal.gris, fontSize: 14.5),
                        ),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                      children: [
                        // 1. Operación
                        _TarjetaForm(
                          titulo: '1. OPERACIÓN',
                          child: Row(
                            children: [
                              Expanded(
                                child: _BotonOperacion(
                                  key: const ValueKey('dc_op_credito'),
                                  activo: esCred,
                                  colorActivo: _ambar,
                                  fondoActivo: pal.claro(const Color(0xFFFFFBEB)),
                                  tintaActiva: pal.oscuro(_ambarFuerte),
                                  icono: '↑',
                                  titulo: 'Crédito',
                                  subtitulo: 'Suma deuda / cargo',
                                  alTocar: () => setState(() => _operacion = 'credito'),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _BotonOperacion(
                                  key: const ValueKey('dc_op_debito'),
                                  activo: !esCred,
                                  colorActivo: _verde,
                                  fondoActivo: pal.claro(const Color(0xFFF0FDF4)),
                                  tintaActiva: pal.oscuro(_verdeFuerte),
                                  icono: '↓',
                                  titulo: 'Débito',
                                  subtitulo: 'Pago / abono',
                                  alTocar: () => setState(() => _operacion = 'debito'),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),

                        // 2. Colaborador y fecha
                        _TarjetaForm(
                          titulo: '2. COLABORADOR Y FECHA',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text('Colaborador *', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.gris)),
                              const SizedBox(height: 6),
                              Material(
                                color: pal.superficie,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  side: BorderSide(color: pal.borde),
                                ),
                                child: InkWell(
                                  key: const ValueKey('dc_selector_colaborador'),
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: _elegirColaborador,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    child: colab == null
                                        ? Row(
                                            children: [
                                              Icon(Icons.person_search_rounded, size: 20, color: pal.gris),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Text(
                                                  'Seleccionar colaborador…',
                                                  style: TextStyle(fontSize: 14.5, color: pal.gris),
                                                ),
                                              ),
                                              Icon(Icons.chevron_right_rounded, color: pal.gris2),
                                            ],
                                          )
                                        : Row(
                                            children: [
                                              CaraColaborador(
                                                api: widget.api,
                                                foto: txt(colab, 'foto'),
                                                nombre: txt(colab, 'nombre'),
                                                lado: 36,
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      txt(colab, 'nombre'),
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta),
                                                    ),
                                                    Text(
                                                      [
                                                        if (txt(colab, 'cargo').isNotEmpty) txt(colab, 'cargo'),
                                                        if (txt(colab, 'cedula').isNotEmpty) 'CI ${txt(colab, 'cedula')}',
                                                      ].join(' · '),
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(fontSize: 11.5, color: pal.gris),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Text(
                                                _saldoActual > 0.01 ? usd(_saldoActual) : 'Al día',
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: _saldoActual > 0.01 ? pal.oscuro(_ambarFuerte) : pal.oscuro(_verdeFuerte),
                                                  fontFeatures: const [FontFeature.tabularFigures()],
                                                ),
                                              ),
                                              const SizedBox(width: 2),
                                              Icon(Icons.chevron_right_rounded, size: 18, color: pal.gris2),
                                            ],
                                          ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text('Fecha *', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.gris)),
                              const SizedBox(height: 6),
                              Material(
                                color: pal.superficie,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  side: BorderSide(color: pal.borde),
                                ),
                                child: InkWell(
                                  key: const ValueKey('dc_selector_fecha'),
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: _elegirFecha,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                    child: Row(
                                      children: [
                                        Icon(Icons.calendar_today_rounded, size: 18, color: pal.gris),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            _formatoFechaCorta(_fecha),
                                            style: TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w600,
                                              color: pal.tinta,
                                              fontFeatures: const [FontFeature.tabularFigures()],
                                            ),
                                          ),
                                        ),
                                        Text('Cambiar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(_azul))),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (esCred) ...[
                                const SizedBox(height: 12),
                                Text('Tipo de deuda *', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.gris)),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 7,
                                  runSpacing: 7,
                                  children: [
                                    for (final t in _tipos)
                                      _ChipTipoDeuda(
                                        etiqueta: txt(t, 'nombre'),
                                        activo: _tipoDeudaId == aInt(t['id']),
                                        alTocar: () => setState(() => _tipoDeudaId = aInt(t['id'])),
                                      ),
                                    InkWell(
                                      key: const ValueKey('dc_btn_agregar_tipo'),
                                      borderRadius: BorderRadius.circular(999),
                                      onTap: () => setState(() => _mostrandoNuevoTipo = !_mostrandoNuevoTipo),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                        decoration: BoxDecoration(
                                          color: pal.claro(const Color(0x1A007AFF)),
                                          borderRadius: BorderRadius.circular(999),
                                          border: Border.all(color: pal.oscuro(_azul).withValues(alpha: 0.4)),
                                        ),
                                        child: Text(
                                          _mostrandoNuevoTipo ? 'Cancelar' : '+ Agregar tipo',
                                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(_azul)),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (_mostrandoNuevoTipo) ...[
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          key: const ValueKey('dc_input_nuevo_tipo'),
                                          controller: _nuevoTipoCtrl,
                                          maxLength: 80,
                                          decoration: InputDecoration(
                                            hintText: 'Nombre del nuevo tipo…',
                                            counterText: '',
                                            isDense: true,
                                            filled: true,
                                            fillColor: pal.superficie,
                                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      FilledButton(
                                        key: const ValueKey('dc_btn_guardar_tipo'),
                                        onPressed: _creandoTipo ? null : _crearTipoInline,
                                        style: FilledButton.styleFrom(
                                          backgroundColor: _azul,
                                          minimumSize: const Size(0, 44),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                        ),
                                        child: _creandoTipo
                                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                            : const Text('Guardar'),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),

                        // 3. Monto y condiciones
                        _TarjetaForm(
                          titulo: '3. MONTO Y CONDICIONES',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Wrap(
                                          alignment: WrapAlignment.spaceBetween,
                                          crossAxisAlignment: WrapCrossAlignment.center,
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            Text('Monto USD *', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.gris)),
                                            if (!esCred && _saldoActual > 0.01)
                                              InkWell(
                                                key: const ValueKey('dc_btn_saldar'),
                                                borderRadius: BorderRadius.circular(6),
                                                onTap: () {
                                                  _montoCtrl.text = _saldoActual.toStringAsFixed(2);
                                                },
                                                child: Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: pal.claro(const Color(0xFFDCFCE7)),
                                                    borderRadius: BorderRadius.circular(6),
                                                  ),
                                                  child: Text(
                                                    'Saldar ${usd(_saldoActual)}',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w800,
                                                      color: pal.oscuro(_verdeFuerte),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        TextField(
                                          key: const ValueKey('dc_input_monto'),
                                          controller: _montoCtrl,
                                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                          decoration: InputDecoration(
                                            hintText: '0.00',
                                            prefixText: '\$ ',
                                            isDense: true,
                                            filled: true,
                                            fillColor: pal.superficie,
                                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('Tasa (Bs/USD)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.gris)),
                                        const SizedBox(height: 6),
                                        TextField(
                                          key: const ValueKey('dc_input_tasa'),
                                          controller: _tasaCtrl,
                                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                          decoration: InputDecoration(
                                            hintText: '0.00',
                                            isDense: true,
                                            filled: true,
                                            fillColor: pal.superficie,
                                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              if (esCred) ...[
                                const SizedBox(height: 12),
                                Text('Cuotas sugeridas (opcional)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.gris)),
                                const SizedBox(height: 6),
                                TextField(
                                  key: const ValueKey('dc_input_cuotas'),
                                  controller: _cuotasCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    hintText: '1',
                                    isDense: true,
                                    filled: true,
                                    fillColor: pal.superficie,
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),

                        // 4. Detalle del movimiento
                        _TarjetaForm(
                          titulo: '4. DETALLE DEL MOVIMIENTO',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text('Concepto *', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.gris)),
                              const SizedBox(height: 6),
                              TextField(
                                key: const ValueKey('dc_input_concepto'),
                                controller: _conceptoCtrl,
                                maxLength: 255,
                                decoration: InputDecoration(
                                  hintText: esCred ? 'Ej.: Préstamo personal, adelanto…' : 'Ej.: Abono en efectivo, descuento…',
                                  counterText: '',
                                  isDense: true,
                                  filled: true,
                                  fillColor: pal.superficie,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('Referencia', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.gris)),
                                        const SizedBox(height: 6),
                                        TextField(
                                          key: const ValueKey('dc_input_referencia'),
                                          controller: _referenciaCtrl,
                                          maxLength: 100,
                                          decoration: InputDecoration(
                                            hintText: 'Nro. operación…',
                                            counterText: '',
                                            isDense: true,
                                            filled: true,
                                            fillColor: pal.superficie,
                                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('Observación', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.gris)),
                                        const SizedBox(height: 6),
                                        TextField(
                                          key: const ValueKey('dc_input_observacion'),
                                          controller: _observacionCtrl,
                                          maxLength: 500,
                                          decoration: InputDecoration(
                                            hintText: 'Nota opcional',
                                            counterText: '',
                                            isDense: true,
                                            filled: true,
                                            fillColor: pal.superficie,
                                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),

                        // 5. Resumen en vivo
                        Container(
                          key: const ValueKey('dc_resumen_vivo'),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: pal.tarjeta,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: pal.borde),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'RESUMEN EN VIVO',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: pal.gris),
                              ),
                              const SizedBox(height: 8),
                              _FilaResumen('Saldo actual', usd(_saldoActual)),
                              _FilaResumen(
                                esCred ? 'Monto a cargar' : 'Monto a abonar',
                                '${esCred ? '+' : '-'}${usd(_monto)}',
                                colorValor: esCred ? pal.oscuro(_ambarFuerte) : pal.oscuro(_verdeFuerte),
                              ),
                              _FilaResumen('Equivalente Bs', bolivares(montoBs)),
                              if (esCred && _cuotas > 0 && _monto > 0)
                                _FilaResumen('Cuota estimada', '${usd(_monto / _cuotas)} × $_cuotas'),
                              Divider(height: 18, color: pal.borde),
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  Text('Saldo proyectado', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                                  Text(
                                    saldadoProy ? '✓ Saldado (\$0,00)' : usd(_saldoProyectado),
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: saldadoProy ? pal.oscuro(_verdeFuerte) : pal.oscuro(_ambarFuerte),
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ],
                              ),
                              if (_debitoExcede) ...[
                                const SizedBox(height: 10),
                                Container(
                                  key: const ValueKey('dc_alerta_excede'),
                                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: pal.claro(const Color(0xFFFEE2E2)),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: pal.claro(const Color(0xFFFCA5A5))),
                                  ),
                                  child: Text(
                                    '⚠️ El abono supera el saldo actual de ${usd(_saldoActual)}.',
                                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(_rojo)),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        FilledButton(
                          key: const ValueKey('dc_btn_guardar'),
                          onPressed: puedeEnviar ? _guardar : null,
                          style: FilledButton.styleFrom(
                            backgroundColor: esCred ? _ambar : _verde,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(double.infinity, 50),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          child: _guardando
                              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                              : Text(
                                  esCred ? '↑ Registrar crédito' : '↓ Registrar pago / abono',
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                                ),
                        ),
                      ],
                    ),
    );
  }
}

class _TarjetaForm extends StatelessWidget {
  const _TarjetaForm({required this.titulo, required this.child});

  final String titulo;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            titulo,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: pal.gris),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _BotonOperacion extends StatelessWidget {
  const _BotonOperacion({
    super.key,
    required this.activo,
    required this.colorActivo,
    required this.fondoActivo,
    required this.tintaActiva,
    required this.icono,
    required this.titulo,
    required this.subtitulo,
    required this.alTocar,
  });

  final bool activo;
  final Color colorActivo;
  final Color fondoActivo;
  final Color tintaActiva;
  final String icono;
  final String titulo;
  final String subtitulo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: activo ? fondoActivo : pal.superficie,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: BorderSide(color: activo ? colorActivo : pal.borde, width: activo ? 1.8 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: activo ? colorActivo : pal.borde.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  icono,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: activo ? Colors.white : pal.gris,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: activo ? tintaActiva : pal.tinta,
                      ),
                    ),
                    Text(
                      subtitulo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: pal.gris),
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
}

class _ChipTipoDeuda extends StatelessWidget {
  const _ChipTipoDeuda({required this.etiqueta, required this.activo, required this.alTocar});

  final String etiqueta;
  final bool activo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: alTocar,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: activo ? const Color(0xFFD97706) : pal.superficie,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: activo ? const Color(0xFFD97706) : pal.borde),
        ),
        child: Text(
          etiqueta,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: activo ? Colors.white : pal.tinta,
          ),
        ),
      ),
    );
  }
}

class _FilaResumen extends StatelessWidget {
  const _FilaResumen(this.etiqueta, this.valor, {this.colorValor});

  final String etiqueta;
  final String valor;
  final Color? colorValor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(etiqueta, style: TextStyle(fontSize: 13, color: pal.gris))),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              valor,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: colorValor ?? pal.tinta,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HojaSelectorColaborador extends StatefulWidget {
  const _HojaSelectorColaborador({
    required this.api,
    required this.colaboradores,
    required this.seleccionadoId,
    required this.priorizarConDeuda,
  });

  final Api api;
  final List<Map<String, dynamic>> colaboradores;
  final int seleccionadoId;
  final bool priorizarConDeuda;

  @override
  State<_HojaSelectorColaborador> createState() => _HojaSelectorColaboradorState();
}

class _HojaSelectorColaboradorState extends State<_HojaSelectorColaborador> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final filtrados = widget.colaboradores.where((c) {
      if (q.isEmpty) return true;
      final pajar = '${txt(c, 'nombre')} ${txt(c, 'cedula')} ${txt(c, 'cargo')}'.toLowerCase();
      return pajar.contains(q);
    }).toList();

    if (widget.priorizarConDeuda) {
      filtrados.sort((a, b) => aNum(b['saldo_usd']).compareTo(aNum(a['saldo_usd'])));
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.82),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                key: const ValueKey('dc_buscar_colab_modal'),
                autofocus: false,
                onChanged: (v) => setState(() => _q = v),
                decoration: InputDecoration(
                  hintText: 'Buscar por nombre, cédula o cargo…',
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  isDense: true,
                  filled: true,
                  fillColor: pal.tarjeta,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                ),
              ),
            ),
            Expanded(
              child: filtrados.isEmpty
                  ? Center(child: Text('Sin colaboradores que coincidan.', style: TextStyle(color: pal.gris)))
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
                      itemCount: filtrados.length,
                      separatorBuilder: (_, __) => Divider(height: 1, color: pal.rayaSuave),
                      itemBuilder: (_, i) {
                        final c = filtrados[i];
                        final cid = aInt(c['id']);
                        final saldo = aNum(c['saldo_usd']).toDouble();
                        final debe = saldo > 0.01;
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          selected: cid == widget.seleccionadoId,
                          leading: CaraColaborador(api: widget.api, foto: txt(c, 'foto'), nombre: txt(c, 'nombre'), lado: 40),
                          title: Text(
                            txt(c, 'nombre'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: pal.tinta),
                          ),
                          subtitle: Text(
                            [if (txt(c, 'cargo').isNotEmpty) txt(c, 'cargo'), if (txt(c, 'cedula').isNotEmpty) 'CI ${txt(c, 'cedula')}'].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: pal.gris),
                          ),
                          trailing: Text(
                            debe ? usd(saldo) : '✓ Al día',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: debe ? pal.oscuro(const Color(0xFFB45309)) : pal.oscuro(const Color(0xFF15803D)),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          onTap: () => Navigator.of(context).pop(cid),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
