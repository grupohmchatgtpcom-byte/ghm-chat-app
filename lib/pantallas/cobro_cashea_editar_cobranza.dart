import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../estado/cashea_estado.dart' show czBs, czTasa, czUsd;
import '../estado/cobro_cashea_estado.dart';
import '../modelos/mensaje.dart' show formatoMonto;
import '../modelos/montos.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import 'cashea.dart'
    show
        LogoCashea,
        czAmarillo,
        czFondo,
        czGris,
        czLinea,
        czNegro,
        czRojo,
        czSuelo,
        czTarjeta,
        czTinta,
        czTinta2,
        czTintaFija;

const _tabular = [FontFeature.tabularFigures()];

/// Selector reutilizable del porcentaje o monto de inicial en Cashea (`[ 40 % | 50 % | 60 % | Otro ]` + `[ % | $ | Bs ]`
/// con hasta 7 decimales en `%` y `$`, y 2 decimales en `Bs`).
class SelectorInicialCashea extends StatefulWidget {
  const SelectorInicialCashea({
    super.key,
    required this.estado,
    required this.monto,
    required this.alCambiar,
    this.tasa = 0,
    this.minPct = 40,
    this.maxPct = 90,
    this.fijos = const [40, 50, 60],
    this.sobreNegro = false,
    this.mostrarResumen = true,
    this.clavePrefijo = 'cz_ini',
    this.titulo = '¿Qué porcentaje de inicial pagó en Cashea?',
  });

  final EstadoInicialCashea estado;
  final double monto;
  final double tasa;
  final double minPct;
  final double maxPct;
  final List<int> fijos;
  final bool sobreNegro;
  final bool mostrarResumen;
  final String clavePrefijo;
  final String titulo;
  final VoidCallback alCambiar;

  @override
  State<SelectorInicialCashea> createState() => _SelectorInicialCasheaState();
}

class _SelectorInicialCasheaState extends State<SelectorInicialCashea> {
  late final TextEditingController _ctl = TextEditingController(text: widget.estado.valor);
  final FocusNode _foco = FocusNode();

  @override
  void didUpdateWidget(covariant SelectorInicialCashea oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_foco.hasFocus && _ctl.text != widget.estado.valor) {
      _ctl.text = widget.estado.valor;
    }
  }

  @override
  void dispose() {
    _ctl.dispose();
    _foco.dispose();
    super.dispose();
  }

  CalculoInicialCashea get _calc => calcularInicialCashea(
        widget.monto,
        widget.estado,
        minPct: widget.minPct,
        maxPct: widget.maxPct,
        tasa: widget.tasa,
      );

  void _elegirModo(String modo) {
    if (widget.estado.modo == modo) return;
    widget.estado.modo = modo;
    widget.alCambiar();
    if (modo == 'otro') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _foco.requestFocus();
      });
    }
  }

  void _elegirTipo(String nuevoTipo) {
    if (widget.estado.tipo == nuevoTipo) return;
    final actual = _calc;
    widget.estado.tipo = nuevoTipo;
    if (widget.monto > 0 && widget.estado.valor.trim().isNotEmpty && actual.inicialExacto > 0) {
      if (nuevoTipo == 'pct') {
        widget.estado.valor = fmtPrecisoCashea(actual.pagaPct, 7);
      } else if (nuevoTipo == 'usd') {
        widget.estado.valor = fmtPrecisoCashea(actual.inicialExacto, 7);
      } else if (nuevoTipo == 'bs' && widget.tasa > 0) {
        final bs = actual.bs > 0 ? actual.bs : r2(actual.inicialExacto * widget.tasa);
        widget.estado.valor = fmtPrecisoCashea(bs, 2);
      }
      _ctl.value = TextEditingValue(
        text: widget.estado.valor,
        selection: TextSelection.collapsed(offset: widget.estado.valor.length),
      );
    } else {
      widget.estado.valor = '';
      _ctl.clear();
    }
    widget.alCambiar();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _foco.requestFocus();
    });
  }

  String _pista() {
    final m = widget.monto;
    final minUsd = m > 0 ? r2(m - r2(m * (100 - widget.minPct) / 100)) : 0.0;
    if (widget.estado.tipo == 'usd') {
      return m > 0 ? 'Ej. ${formatoMonto(minUsd)} (mín. ${fmtPctCashea(widget.minPct)} %)' : 'Monto en \$ (mín. ${fmtPctCashea(widget.minPct)} %)';
    }
    if (widget.estado.tipo == 'bs') {
      return m > 0 && widget.tasa > 0
          ? 'Ej. ${formatoMonto(r2(minUsd * widget.tasa))} Bs (mín. ${fmtPctCashea(widget.minPct)} %)'
          : 'Monto exacto en Bs';
    }
    return 'Ej. 55 o 54,721345 (entre ${fmtPctCashea(widget.minPct)} y ${fmtPctCashea(widget.maxPct)} %)';
  }

  @override
  Widget build(BuildContext context) {
    final oscuro = widget.sobreNegro;
    final c = _calc;
    final fondoCaja = oscuro ? const Color(0xFF1C1C1A) : czSuelo;
    final bordeCaja = oscuro ? const Color(0xFF33332F) : czLinea;
    final colorTitulo = oscuro ? const Color(0xFFD8D7CE) : czTinta;
    final colorSub = oscuro ? const Color(0xFFAEADA3) : czGris;
    final opciones = <String>[for (final f in widget.fijos) '$f', 'otro'];

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        color: fondoCaja,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: bordeCaja),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.titulo,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: colorTitulo),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'Mín. ${fmtPctCashea(widget.minPct)} %',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: colorSub, fontFeatures: _tabular),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < opciones.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: _BotonPreset(
                    key: ValueKey('${widget.clavePrefijo}_modo_${opciones[i]}'),
                    etiqueta: opciones[i] == 'otro' ? 'Otro' : '${opciones[i]} %',
                    activo: widget.estado.modo == opciones[i],
                    sobreNegro: oscuro,
                    alTocar: () => _elegirModo(opciones[i]),
                  ),
                ),
              ],
            ],
          ),
          if (widget.estado.modo == 'otro') ...[
            const SizedBox(height: 9),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: oscuro ? const Color(0xFF2A2A27) : czLinea,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final t in const [('pct', '%'), ('usd', '\$'), ('bs', 'Bs')])
                        GestureDetector(
                          key: ValueKey('${widget.clavePrefijo}_tipo_${t.$1}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _elegirTipo(t.$1),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: widget.estado.tipo == t.$1 ? czAmarillo : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              t.$2,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: widget.estado.tipo == t.$1 ? czTintaFija : colorTitulo,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: ValueKey('${widget.clavePrefijo}_valor'),
                    controller: _ctl,
                    focusNode: _foco,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                      LengthLimitingTextInputFormatter(22),
                    ],
                    onChanged: (v) {
                      widget.estado.valor = v;
                      widget.alCambiar();
                    },
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: oscuro ? Colors.white : czTinta,
                      fontFeatures: _tabular,
                    ),
                    decoration: InputDecoration(
                      hintText: _pista(),
                      hintStyle: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: colorSub),
                      isDense: true,
                      filled: true,
                      fillColor: oscuro ? const Color(0xFF121211) : czTarjeta,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(11),
                        borderSide: BorderSide(color: bordeCaja, width: 1.2),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(11),
                        borderSide: BorderSide(color: oscuro ? czAmarillo : czTinta, width: 1.6),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (widget.monto > 0 && !c.valido && c.motivo.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Text(
                c.motivo,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: oscuro ? const Color(0xFFFFB4A4) : czRojo,
                ),
              ),
            )
          else if (widget.mostrarResumen && widget.monto > 0 && c.valido)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Text.rich(
                TextSpan(children: [
                  const TextSpan(text: 'Inicial: '),
                  TextSpan(
                    text: '${czUsd(c.inicial)} (${fmtPctCashea(c.pagaPct)} %)',
                    style: TextStyle(fontWeight: FontWeight.w800, color: colorTitulo),
                  ),
                  const TextSpan(text: ' · Cashea: '),
                  TextSpan(
                    text: '${czUsd(c.financiado)} (${fmtPctCashea(c.financiaPct)} %)',
                    style: TextStyle(fontWeight: FontWeight.w800, color: colorTitulo),
                  ),
                  if (c.bs > 0) TextSpan(text: ' · ${czBs(c.bs)}'),
                ]),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: colorSub, fontFeatures: _tabular),
              ),
            ),
        ],
      ),
    );
  }
}

class _BotonPreset extends StatelessWidget {
  const _BotonPreset({
    super.key,
    required this.etiqueta,
    required this.activo,
    required this.sobreNegro,
    required this.alTocar,
  });

  final String etiqueta;
  final bool activo;
  final bool sobreNegro;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final fondo = activo ? czAmarillo : (sobreNegro ? const Color(0xFF282825) : czTarjeta);
    final borde = activo ? czTintaFija : (sobreNegro ? const Color(0xFF3A3A36) : czLinea);
    final letra = activo ? czTintaFija : (sobreNegro ? const Color(0xFFEAE9E1) : czTinta);
    return Semantics(
      button: true,
      selected: activo,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: alTocar,
        child: Container(
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: fondo,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: borde, width: activo ? 1.5 : 1),
          ),
          child: Text(
            etiqueta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: letra, fontFeatures: _tabular),
          ),
        ),
      ),
    );
  }
}

/// Línea de tiempo de ediciones y correcciones de un cobro Cashea (`historial` / `historial_cambios`).
class ListaHistorialCashea extends StatelessWidget {
  const ListaHistorialCashea({super.key, required this.cambios, this.titulo = 'Historial de cambios'});

  final List<CambioHistorialCashea> cambios;
  final String titulo;

  Color _colorTono(String tono) => switch (tono) {
        'azul' => const Color(0xFF1D4ED8),
        'ambar' => const Color(0xFFB45309),
        'verde' => const Color(0xFF15803D),
        'rojo' => const Color(0xFFB91C1C),
        _ => const Color(0xFF475569),
      };

  Color _fondoTono(String tono) => switch (tono) {
        'azul' => const Color(0xFFDBEAFE),
        'ambar' => const Color(0xFFFEF3C7),
        'verde' => const Color(0xFFDCFCE7),
        'rojo' => const Color(0xFFFEE2E2),
        _ => const Color(0xFFF1F5F9),
      };

  @override
  Widget build(BuildContext context) {
    if (cambios.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.history_rounded, size: 17, color: Color(0xFF64748B)),
              const SizedBox(width: 6),
              Text(titulo, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta)),
            ],
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < cambios.length; i++) ...[
            if (i > 0) Divider(height: 16, color: pal.borde),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: pal.claro(_fondoTono(cambios[i].tono)),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        cambios[i].titulo,
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(_colorTono(cambios[i].tono))),
                      ),
                    ),
                    if (cambios[i].quien.isNotEmpty)
                      Text(cambios[i].quien, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tinta2)),
                    if (cambios[i].fechaFmt.isNotEmpty)
                      Text('· ${cambios[i].fechaFmt}', style: TextStyle(fontSize: 11.5, color: pal.gris, fontFeatures: _tabular)),
                  ],
                ),
                if (cambios[i].resumen.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(cambios[i].resumen, style: TextStyle(fontSize: 12.5, color: pal.tinta, height: 1.35)),
                  ),
                if (cambios[i].motivo.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      '«${cambios[i].motivo}»',
                      style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: pal.gris, height: 1.35),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Abre la edición de Cobranza sobre un cobro Cashea (`GET accion=para_editar_cobranza` y `POST /cobro-cashea/registro/{id}/editar`).
/// Devuelve el snapshot actualizado de la ficha (o `null` si se canceló).
Future<Map<String, dynamic>?> abrirEditarCasheaCobranza(
  BuildContext context, {
  required Api api,
  required int registroId,
}) {
  return Navigator.of(context).push<Map<String, dynamic>>(
    MaterialPageRoute<Map<String, dynamic>>(
      builder: (_) => EditarCasheaCobranzaPantalla(api: api, registroId: registroId),
    ),
  );
}

const _motivosCobranza = [
  'Ajuste a inicial real en Cashea',
  'Corrección de porcentaje inicial',
  'Ajuste de tasa BCV / monto Bs',
  'Corrección de orden o referencia',
];

class EditarCasheaCobranzaPantalla extends StatefulWidget {
  const EditarCasheaCobranzaPantalla({super.key, required this.api, required this.registroId});

  final Api api;
  final int registroId;

  @override
  State<EditarCasheaCobranzaPantalla> createState() => _EditarCasheaCobranzaPantallaState();
}

class _EditarCasheaCobranzaPantallaState extends State<EditarCasheaCobranzaPantalla> {
  bool _cargando = true;
  bool _guardando = false;
  String? _error;

  double _minPct = 40;
  double _maxPct = 90;
  List<String> _bancos = const [];
  Map<String, dynamic> _reg = const {};
  List<CambioHistorialCashea> _historial = const [];

  final _totalCtl = TextEditingController();
  final _tasaCtl = TextEditingController();
  final _bsCtl = TextEditingController();
  final _refCtl = TextEditingController();
  final _ordenCtl = TextEditingController();
  final _notaCtl = TextEditingController();
  final _motivoCtl = TextEditingController();

  EstadoInicialCashea _ini = EstadoInicialCashea();
  String _metodo = 'transferencia';
  String? _banco;
  String _fecha = '';
  bool _bsManual = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    for (final c in [_totalCtl, _tasaCtl, _bsCtl, _refCtl, _ordenCtl, _notaCtl, _motivoCtl]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/cobro-cashea/datos', query: {
        'accion': 'para_editar_cobranza',
        'registro': '${widget.registroId}',
      }));
      final reg = aMapa(r['registro']);
      final bancos = [
        for (final b in (r['bancos'] is List ? r['bancos'] as List : const []))
          if (aTexto(b).isNotEmpty) aTexto(b),
      ];
      final bActual = aTexto(reg['banco']);
      if (bActual.isNotEmpty && !bancos.contains(bActual)) bancos.insert(0, bActual);

      final totalUsd = aNum(reg['total_usd']).toDouble();
      final tasa = aNum(reg['tasa']).toDouble();
      final montoBs = aNum(reg['monto_bs']).toDouble();
      final pct = aNum(reg['inicial_pct']).toDouble();
      final iniExacto = aNum(reg['inicial_exacto']) > 0 ? aNum(reg['inicial_exacto']).toDouble() : aNum(reg['inicial_usd']).toDouble();
      final modoSrv = aTexto(reg['inicial_modo']);

      EstadoInicialCashea ini;
      if (modoSrv == 'bs' && montoBs > 0) {
        ini = EstadoInicialCashea(modo: 'otro', tipo: 'bs', valor: fmtPrecisoCashea(montoBs, 2));
      } else if (modoSrv == 'usd' && iniExacto > 0) {
        ini = EstadoInicialCashea(modo: 'otro', tipo: 'usd', valor: fmtPrecisoCashea(iniExacto, 7));
      } else {
        int? fijo;
        for (final f in const [40, 50, 60, 70]) {
          if ((pct - f).abs() < 0.0001) {
            fijo = f;
            break;
          }
        }
        ini = fijo != null
            ? EstadoInicialCashea(modo: '$fijo', tipo: 'pct', valor: '')
            : EstadoInicialCashea(modo: 'otro', tipo: 'pct', valor: fmtPrecisoCashea(pct > 0 ? pct : 40, 7));
      }

      if (!mounted) return;
      setState(() {
        _minPct = aNum(r['inicial_min_pct']) > 0 ? aNum(r['inicial_min_pct']).toDouble() : 40;
        _maxPct = aNum(r['inicial_max_pct']) > 0 ? aNum(r['inicial_max_pct']).toDouble() : 90;
        _bancos = bancos;
        _reg = reg;
        _historial = [for (final h in aListaDeMapas(r['historial'])) CambioHistorialCashea.deServidor(h)];
        _ini = ini;
        _totalCtl.text = formatoMonto(totalUsd);
        _tasaCtl.text = tasa > 0 ? numeroParaServidor(tasa, 4).replaceFirst('.', ',') : '';
        _bsCtl.text = montoBs > 0 ? formatoMonto(montoBs) : '';
        _metodo = aTexto(reg['metodo']) == 'efectivo_bs' ? 'efectivo_bs' : 'transferencia';
        _banco = bActual.isNotEmpty ? bActual : (bancos.isNotEmpty ? bancos.first : null);
        _refCtl.text = aTexto(reg['ref']);
        _ordenCtl.text = aTexto(reg['orden']);
        _notaCtl.text = aTexto(reg['nota']);
        _fecha = aTexto(reg['fecha']);
        _bsManual = false;
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _cargando = false;
          _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
        });
      }
    }
  }

  double get _totalUsd => leerMonto(_totalCtl.text);
  double get _tasa => leerPrecisoCashea(_tasaCtl.text, tipo: 'usd', refMax: 100000);

  CalculoInicialCashea get _calc => calcularInicialCashea(
        _totalUsd,
        _ini,
        minPct: _minPct,
        maxPct: _maxPct,
        tasa: _tasa,
      );

  void _recalcularBs() {
    final c = _calc;
    if (!_bsManual && c.valido && c.bs > 0) {
      _bsCtl.text = formatoMonto(c.bs);
    }
    setState(() {});
  }

  Future<void> _elegirFecha() async {
    final hoy = DateTime.now();
    final actual = DateTime.tryParse(_fecha) ?? hoy;
    final d = await showDatePicker(
      context: context,
      initialDate: actual.isAfter(hoy) ? hoy : actual,
      firstDate: DateTime(hoy.year - 2),
      lastDate: hoy,
    );
    if (d == null || !mounted) return;
    setState(() => _fecha = '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}');
  }

  String get _errorFormulario {
    if (_totalUsd <= 0) return 'Escribe el monto total del cobro en dólares.';
    if (_tasa <= 0) return 'Escribe una tasa BCV válida.';
    final c = _calc;
    if (!c.valido) return c.motivo;
    final orden = _ordenCtl.text.replaceAll(RegExp(r'\s+'), '');
    if (orden.isNotEmpty && !ordenCasheaValida.hasMatch(orden)) {
      return 'El número de orden de Cashea son 9 dígitos o más.';
    }
    if (_metodo == 'transferencia') {
      if (_banco == null || _banco!.isEmpty) return 'Elige la cuenta receptora.';
      if (!RegExp(r'^\d{6,12}$').hasMatch(_refCtl.text.trim())) return 'La referencia son de 6 a 12 dígitos.';
    }
    if (_motivoCtl.text.trim().length < 3) return 'Escribe el motivo de la corrección.';
    return '';
  }

  Future<void> _guardar() async {
    final err = _errorFormulario;
    if (err.isNotEmpty) {
      avisoCorto(context, err, mal: true);
      return;
    }
    setState(() => _guardando = true);
    final c = _calc;
    final montoBsVal = leerMonto(_bsCtl.text);
    final campos = <String, String>{
      'total_usd': numeroParaServidor(_totalUsd, 2),
      'tasa': numeroParaServidor(_tasa, 6),
      'monto_bs': numeroParaServidor(montoBsVal > 0 ? montoBsVal : c.bs, 2),
      'metodo': _metodo,
      'banco': _metodo == 'transferencia' ? (_banco ?? '') : '',
      'ref': _metodo == 'transferencia' ? _refCtl.text.trim() : '',
      'fecha': _fecha,
      'orden': _ordenCtl.text.replaceAll(RegExp(r'\s+'), ''),
      'nota': _notaCtl.text.trim(),
      'motivo': _motivoCtl.text.trim(),
      ...camposInicialParaServidor(_ini, minPct: _minPct, maxPct: _maxPct, montoRef: _totalUsd, tasa: _tasa),
    };
    try {
      final r = exigirExito(await widget.api.post('/cobro-cashea/registro/${widget.registroId}/editar', campos));
      if (!mounted) return;
      avisoCorto(context, aTexto(r['msg']).isEmpty ? 'Cobro Cashea actualizado.' : aTexto(r['msg']));
      final ficha = r['ficha'] is Map<String, dynamic> ? r['ficha'] as Map<String, dynamic> : <String, dynamic>{};
      Navigator.of(context).pop(ficha);
    } on ApiError catch (e) {
      if (mounted) {
        avisoCorto(context, e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje, mal: true);
        setState(() => _guardando = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _calc;
    final err = _cargando ? '' : _errorFormulario;
    return Scaffold(
      backgroundColor: czFondo,
      appBar: AppBar(
        backgroundColor: pal.nocturno ? pal.tarjeta : czAmarillo,
        foregroundColor: pal.nocturno ? pal.tinta : czTintaFija,
        title: Row(
          children: [
            LogoCashea(tamano: 24, color: pal.nocturno ? czAmarillo : czTintaFija),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Editar cobro Cashea #${widget.registroId}',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
      body: _cargando
          ? const CargandoFicha()
          : _error != null
              ? CargandoFicha(error: _error, alReintentar: _cargar)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: czNegro, borderRadius: BorderRadius.circular(20)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            aTexto(_reg['cliente']),
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white),
                          ),
                          if (aTexto(_reg['vendedor']).isNotEmpty)
                            Text(
                              'Vendedor: ${aTexto(_reg['vendedor'])} · Estado: ${aTexto(_reg['estado'])}',
                              style: const TextStyle(fontSize: 12.5, color: Color(0xFFAEADA3)),
                            ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: _DatoNegro(
                                  etiqueta: 'Inicial (${fmtPctCashea(c.pagaPct)} %)',
                                  valor: czUsd(c.inicial),
                                  sub: c.bs > 0 ? czBs(c.bs) : (_tasa > 0 ? 'BCV ${czTasa(_tasa)}' : ''),
                                  colorValor: Colors.white,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _DatoNegro(
                                  etiqueta: 'Cashea (${fmtPctCashea(c.financiaPct)} %)',
                                  valor: czUsd(c.financiado),
                                  sub: _ordenCtl.text.trim().isEmpty ? 'Financiado' : 'Orden ${_ordenCtl.text.trim()}',
                                  colorValor: czAmarillo,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _CampoEdicion(
                            clave: 'cz_cob_total',
                            etiqueta: 'Total del cobro (\$)',
                            controlador: _totalCtl,
                            teclado: const TextInputType.numberWithOptions(decimal: true),
                            alCambiar: (_) {
                              _bsManual = false;
                              _recalcularBs();
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _CampoEdicion(
                            clave: 'cz_cob_tasa',
                            etiqueta: 'Tasa BCV (Bs/\$)',
                            controlador: _tasaCtl,
                            teclado: const TextInputType.numberWithOptions(decimal: true),
                            alCambiar: (_) {
                              _bsManual = false;
                              _recalcularBs();
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SelectorInicialCashea(
                      clavePrefijo: 'cz_cob_ini',
                      estado: _ini,
                      monto: _totalUsd,
                      tasa: _tasa,
                      minPct: _minPct,
                      maxPct: _maxPct,
                      fijos: const [40, 50, 60, 70],
                      titulo: 'Reparto Inicial / Cashea',
                      alCambiar: () {
                        _bsManual = false;
                        _recalcularBs();
                      },
                    ),
                    const SizedBox(height: 14),
                    Text('Pago de la inicial', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: czTinta)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            label: const SizedBox(width: double.infinity, child: Text('Transferencia / PM', textAlign: TextAlign.center)),
                            selected: _metodo == 'transferencia',
                            onSelected: (_) => setState(() => _metodo = 'transferencia'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ChoiceChip(
                            label: const SizedBox(width: double.infinity, child: Text('Efectivo Bs', textAlign: TextAlign.center)),
                            selected: _metodo == 'efectivo_bs',
                            onSelected: (_) => setState(() => _metodo = 'efectivo_bs'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_metodo == 'transferencia') ...[
                      if (_bancos.isNotEmpty)
                        DropdownButtonFormField<String>(
                          key: const ValueKey('cz_cob_banco'),
                          initialValue: _bancos.contains(_banco) ? _banco : null,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: 'Cuenta receptora',
                            filled: true,
                            fillColor: czTarjeta,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          items: [for (final b in _bancos) DropdownMenuItem(value: b, child: Text(b, overflow: TextOverflow.ellipsis))],
                          onChanged: (v) => setState(() => _banco = v),
                        ),
                      const SizedBox(height: 10),
                      _CampoEdicion(
                        clave: 'cz_cob_ref',
                        etiqueta: 'Referencia (6 a 12 dígitos)',
                        controlador: _refCtl,
                        teclado: TextInputType.number,
                        formatos: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(12)],
                        alCambiar: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: _CampoEdicion(
                            clave: 'cz_cob_bs',
                            etiqueta: 'Inicial recibida (Bs)',
                            controlador: _bsCtl,
                            teclado: const TextInputType.numberWithOptions(decimal: true),
                            alCambiar: (_) {
                              _bsManual = true;
                              setState(() {});
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _elegirFecha,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            icon: const Icon(Icons.event_rounded, size: 18),
                            label: Text(_fecha.isEmpty ? 'Fecha pago' : _fecha),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _CampoEdicion(
                      clave: 'cz_cob_orden',
                      etiqueta: 'N.º de orden de Cashea',
                      controlador: _ordenCtl,
                      teclado: TextInputType.datetime,
                      formatos: [FilteringTextInputFormatter.allow(RegExp(r'[0-9/ ]')), LengthLimitingTextInputFormatter(200)],
                      alCambiar: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 10),
                    _CampoEdicion(
                      clave: 'cz_cob_nota',
                      etiqueta: 'Nota del cobro (opcional)',
                      controlador: _notaCtl,
                      alCambiar: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 14),
                    Text('Motivo de la corrección (obligatorio)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: czTinta)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final m in _motivosCobranza)
                          ActionChip(
                            label: Text(m, style: const TextStyle(fontSize: 12)),
                            onPressed: () => setState(() => _motivoCtl.text = m),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _CampoEdicion(
                      clave: 'cz_cob_motivo',
                      etiqueta: 'Explica qué se ajustó y por qué',
                      controlador: _motivoCtl,
                      lineas: 2,
                      alCambiar: (_) => setState(() {}),
                    ),
                    if (_historial.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      ListaHistorialCashea(cambios: _historial, titulo: 'Historial previo (${_historial.length})'),
                    ],
                  ],
                ),
      bottomNavigationBar: _cargando || _error != null
          ? null
          : SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                decoration: BoxDecoration(color: czTarjeta, border: Border(top: BorderSide(color: czLinea))),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (err.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(err, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: czRojo)),
                      ),
                    FilledButton.icon(
                      key: const ValueKey('cz_cob_guardar'),
                      onPressed: _guardando || err.isNotEmpty ? null : _guardar,
                      style: FilledButton.styleFrom(
                        backgroundColor: czAmarillo,
                        foregroundColor: czTintaFija,
                        minimumSize: const Size.fromHeight(50),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: _guardando
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: czTintaFija))
                          : const Icon(Icons.save_rounded),
                      label: Text(_guardando ? 'Guardando…' : 'Guardar cambios', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _DatoNegro extends StatelessWidget {
  const _DatoNegro({required this.etiqueta, required this.valor, required this.sub, required this.colorValor});

  final String etiqueta;
  final String valor;
  final String sub;
  final Color colorValor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: const Color(0xFF1E1E1C), borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(etiqueta, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFFAEADA3))),
          const SizedBox(height: 2),
          Text(valor, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: colorValor, fontFeatures: _tabular)),
          if (sub.isNotEmpty) Text(sub, style: const TextStyle(fontSize: 11.5, color: Color(0xFFD8D7CE), fontFeatures: _tabular)),
        ],
      ),
    );
  }
}

class _CampoEdicion extends StatelessWidget {
  const _CampoEdicion({
    required this.clave,
    required this.etiqueta,
    required this.controlador,
    this.teclado,
    this.formatos,
    this.lineas = 1,
    this.alCambiar,
  });

  final String clave;
  final String etiqueta;
  final TextEditingController controlador;
  final TextInputType? teclado;
  final List<TextInputFormatter>? formatos;
  final int lineas;
  final ValueChanged<String>? alCambiar;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: ValueKey(clave),
      controller: controlador,
      keyboardType: lineas > 1 ? TextInputType.multiline : teclado,
      inputFormatters: formatos,
      minLines: lineas,
      maxLines: lineas > 1 ? lineas + 2 : 1,
      onChanged: alCambiar,
      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: czTinta, fontFeatures: _tabular),
      decoration: InputDecoration(
        labelText: etiqueta,
        labelStyle: TextStyle(fontSize: 13, color: czTinta2),
        isDense: true,
        filled: true,
        fillColor: czTarjeta,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: czLinea)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: czLinea)),
      ),
    );
  }
}
