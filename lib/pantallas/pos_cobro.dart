import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../estado/pos_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart' show avisoCorto;
import 'cashea.dart' show LogoCashea, czAmarillo, czTintaFija;

/// El cobro de la venta (fase 6), el modal «Finalizar venta» del POS en una pantalla. El servidor calcula todo
/// (`App\PosApp\Cobro`): la app manda qué métodos y cuánto escribió el cajero —en Bs si el método es en Bs— y enseña lo
/// que le dicen: cuánto vale cada pago en $, qué falta o sobra y lo que `store()` no dejaría pasar. Devuelve el mensaje
/// si la venta quedó registrada.
///
/// Cashea (0.9.36), como el modal de la web: un candado, no un precio. Con `cobro.cashea` del servidor, el método solo se
/// elige si todas las líneas tienen su precio Cashea (si no, dice cuál lo impide), entra con lo propuesto (el 60 %) y la
/// inicial «sin tocar» se rehace con el resto, no pasa del tope al teclear ni baja del piso al salir del campo, y el
/// total enseña lo que financia Cashea y lo que da el cliente de inicial. Sin ese bloque, Cashea es un método más.
class PosCobroPantalla extends StatefulWidget {
  const PosCobroPantalla({super.key, required this.estado, required this.color});

  final PosEstado estado;
  final Color color;

  @override
  State<PosCobroPantalla> createState() => _PosCobroPantallaState();
}

const _rojo = Color(0xFFB42318);
const _ambarTexto = Color(0xFF93540A);
const _verde = Color(0xFF13753C);

/// Lo que teclea el cajero: «1.234,56», «1234,56» o «1234.56».
double? _leer(String t) {
  var s = t.trim().replaceAll(' ', '');
  if (s.isEmpty) return null;
  if (s.contains(',')) s = s.replaceAll('.', '').replaceAll(',', '.');
  return double.tryParse(s);
}

String _escribir(double? v) => v == null ? '' : formatoMonto(v);

List<String> _textos(dynamic v) => v is List ? [for (final x in v) aTexto(x)] : const <String>[];

class _PosCobroPantallaState extends State<PosCobroPantalla> {
  final _montos = <PagoPos, TextEditingController>{};
  final _referencias = <PagoPos, TextEditingController>{};
  final _focos = <PagoPos, FocusNode>{};

  /// La [PagoPos.version] que enseña cada campo de monto: si el estado la sube, el campo se repinta con el monto nuevo.
  final _versiones = <PagoPos, int>{};
  String? _error;

  PosEstado get _e => widget.estado;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    // Como el POS, el cobro abre con un pago por lo que falta, en efectivo si la tienda lo cobra. Nunca con Cashea: Cashea
    // siempre entra en su propia fila y la primera queda de inicial.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (_e.carrito == null || _e.calculando) await _e.recalcular();
      final claves = [for (final m in _e.metodos) aTexto(m['clave'])].where((k) => !_e.esCashea(k)).toList();
      if (_e.pagos.isEmpty && claves.isNotEmpty) {
        _e.agregarPago(claves.contains('cash') ? 'cash' : claves.first);
      }
    });
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    for (final c in [..._montos.values, ..._referencias.values]) {
      c.dispose();
    }
    for (final f in _focos.values) {
      f.dispose();
    }
    super.dispose();
  }

  void _alCambiar() {
    if (!mounted) return;
    // Lo que el estado puso por su cuenta (lo propuesto para Cashea, su tope o su piso, la inicial que la sigue) se ve en
    // el campo; lo que el cajero teclea no sube la versión y no se toca.
    for (final p in _e.pagos) {
      final c = _montos[p];
      if (c == null || _versiones[p] == p.version) continue;
      _versiones[p] = p.version;
      final t = _escribir(p.monto);
      if (c.text != t) c.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
    }
    final aviso = _e.avisoCobro;
    if (aviso != null) {
      _e.avisoCobro = null;
      avisoCorto(context, aviso, mal: true);
    }
    setState(() {});
  }

  TextEditingController _monto(PagoPos p) => _montos.putIfAbsent(p, () {
        _versiones[p] = p.version;
        return TextEditingController(text: _escribir(p.monto));
      });
  TextEditingController _referencia(PagoPos p) => _referencias.putIfAbsent(p, () => TextEditingController(text: p.referencia));

  /// El del monto: al salir del campo, la fila Cashea sube a su piso si quedó debajo (el estado decide si es Cashea).
  /// Solo con el cobro a la vista: al volver atrás el campo también pierde el foco, y ahí no hay nada que avisar.
  FocusNode _foco(PagoPos p) => _focos.putIfAbsent(p, () {
        final f = FocusNode();
        f.addListener(() {
          if (!f.hasFocus && mounted && (ModalRoute.isCurrentOf(context) ?? true)) _e.alSalirDelMonto(p);
        });
        return f;
      });

  Future<void> _agregar() async {
    final clave = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: pal.tarjeta,
      builder: (c) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.8),
        child: SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text('¿Con qué paga?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
              ),
              for (final m in _e.metodos)
                _e.esCashea(aTexto(m['clave']))
                    ? _OpcionCashea(key: const ValueKey('cobro_opcion_cashea'), estado: _e, metodo: m, alElegir: () => Navigator.of(c).pop(aTexto(m['clave'])))
                    : ListTile(
                        leading: CircleAvatar(
                          radius: 16,
                          backgroundColor: pal.superficie,
                          child: Text(aBool(m['en_bs']) ? 'Bs' : r'$', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.tinta2)),
                        ),
                        title: Text(aTexto(m['nombre'])),
                        onTap: () => Navigator.of(c).pop(aTexto(m['clave'])),
                      ),
            ],
          ),
        ),
      ),
    );
    if (clave != null) _e.agregarPago(clave);
  }

  Future<void> _finalizar({bool confirmarStock = false}) async {
    if (_e.calculando) await _e.recalcular();
    if (_textos(_e.cobro['bloqueos']).isNotEmpty) return;
    setState(() => _error = null);
    try {
      final venta = await _e.finalizarVenta(confirmarStock: confirmarStock);
      if (!mounted) return;
      await avisarEnvioRepetido(context, _e.avisoEnvio);
      if (!mounted) return;
      final msg = await Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => _VentaHecha(venta: venta, color: widget.color)));
      if (mounted) Navigator.of(context).pop(msg ?? 'Venta registrada.');
    } on ApiError catch (e) {
      if (!mounted) return;
      final codigo = aTexto(e.cuerpo?['codigo']);
      if (codigo == 'stock') {
        final si = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('¿Vender igual?'),
            content: Text(e.mensaje),
            actions: [
              TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Revisar')),
              TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Vender igual')),
            ],
          ),
        );
        if (si == true) await _finalizar(confirmarStock: true);
        return;
      }
      // Sin respuesta no se sabe si `store()` llegó a guardarla, pero reintentar ya no la duplica: va con la misma
      // clave de envío y, si había llegado, el servidor contesta la de la primera vez.
      setState(() => _error = e.sinRed
          ? 'Sin conexión: no sabemos si la venta quedó registrada. Vuelve a intentarlo: si ya había llegado, no se registra dos veces.'
          : e.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _e.cobro;
    final bloqueos = _textos(c['bloqueos']);
    final avisos = _textos(c['avisos']);
    final puede = aMapa(c['puede']);
    final verBs = aBool(puede['ver_bs']);
    final listo = c.isNotEmpty && !_e.calculando;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(backgroundColor: pal.fondo, surfaceTintColor: Colors.white, foregroundColor: pal.tinta, title: const Text('Cobrar')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          if (_error != null) _Aviso(textos: [_error!], color: _rojo, fondo: const Color(0xFFFDEEED)),
          _TotalACobrar(cobro: c, total: _e.total, verBs: verBs, color: widget.color, cashea: _e.pagoCashea == null ? null : _e),
          const SizedBox(height: 14),
          Text('Pagos', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta2)),
          const SizedBox(height: 6),
          for (final p in _e.pagos)
            _FilaPago(
              estado: _e,
              pago: p,
              monto: _monto(p),
              referencia: _referencia(p),
              foco: _foco(p),
              calculado: _e.pagoCalculado(p),
              alQuitar: _e.pagos.length > 1 ? () => _e.quitarPago(p) : null,
              alCambiarMetodo: (m) {
                // El monto lo repinta el estado (sube la versión); la referencia era del otro método.
                if (_e.cambiarMetodo(p, m)) _referencia(p).clear();
              },
            ),
          if (_e.metodos.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(onPressed: _agregar, icon: const Icon(Icons.add_rounded), label: const Text('Agregar otro pago')),
            ),
          const SizedBox(height: 6),
          if (c.isNotEmpty) _Resumen(cobro: c, calculando: _e.calculando),
          if (aBool(puede['anticipo']) && aNum(c['sobrante']) > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Material(
                color: pal.tarjeta,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: pal.borde)),
                child: SwitchListTile(
                  value: _e.anticipo,
                  onChanged: _e.cambiarAnticipo,
                  title: const Text('Lo de más, como saldo a favor del cliente', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  subtitle: const Text('Si no, queda en la caja como remanente.', style: TextStyle(fontSize: 12.5)),
                ),
              ),
            ),
          if (avisos.isNotEmpty) ...[const SizedBox(height: 10), _Aviso(textos: avisos, color: _ambarTexto, fondo: const Color(0xFFFFF4E0))],
          if (bloqueos.isNotEmpty && listo) ...[const SizedBox(height: 10), _Aviso(textos: bloqueos, color: _rojo, fondo: const Color(0xFFFDEEED))],
          if (_e.errorCarrito != null) ...[const SizedBox(height: 10), _Aviso(textos: [_e.errorCarrito!], color: _rojo, fondo: const Color(0xFFFDEEED))],
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
          child: FilledButton(
            onPressed: _e.guardando || !listo || bloqueos.isNotEmpty ? null : _finalizar,
            style: FilledButton.styleFrom(backgroundColor: widget.color, minimumSize: const Size.fromHeight(48)),
            child: Text(_e.guardando ? '⏳ Registrando la venta…' : (_e.calculando ? 'Calculando…' : 'Finalizar venta')),
          ),
        ),
      ),
    );
  }
}

/// Lo que hay que cobrar, con su equivalente en Bs a la tasa de esta venta (si el rol los ve, `pos.ver_bs`). En una venta
/// Cashea ([cashea], el estado con su fila Cashea), además cómo se reparte: lo que financia Cashea y la inicial del cliente.
class _TotalACobrar extends StatelessWidget {
  const _TotalACobrar({required this.cobro, required this.total, required this.verBs, required this.color, this.cashea});

  final Map<String, dynamic> cobro;
  final double? total;
  final bool verBs;
  final Color color;
  final PosEstado? cashea;

  @override
  Widget build(BuildContext context) {
    final tasa = aNum(cobro['tasa']);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Total a cobrar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(color))),
          const SizedBox(height: 2),
          Text(total == null ? '—' : usd(total), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: [FontFeature.tabularFigures()])),
          if (verBs && cobro['total_bs'] != null)
            Text('≈ Bs ${formatoMonto(aNum(cobro['total_bs']))} · tasa ${formatoMonto(tasa)}', style: TextStyle(fontSize: 13.5, color: pal.tinta2)),
          if (aBool(cobro['mezcla']))
            Text('Tasa mezclada: cada producto a la tasa de su precio (BCV o USDT).', style: TextStyle(fontSize: 12, color: pal.gris)),
          if (cashea != null) _RepartoCashea(key: const ValueKey('cobro_cashea_reparto'), estado: cashea!),
        ],
      ),
    );
  }
}

/// El reparto de una venta Cashea, con lo que calculó el servidor: Cashea financia una parte y el cliente da el resto de
/// inicial. Si aún falta cobrar de la inicial, lo dice.
class _RepartoCashea extends StatelessWidget {
  const _RepartoCashea({super.key, required this.estado});

  final PosEstado estado;

  @override
  Widget build(BuildContext context) {
    final e = estado;
    final financia = e.casheaFinancia;
    final inicial = e.casheaInicial;
    final falta = aNum(e.cobro['faltante']);
    final cifra = TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]);
    final pct = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.tinta2, fontFeatures: const [FontFeature.tabularFigures()]);
    Widget fila(Widget icono, String titulo, double monto) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              SizedBox(width: 26, child: Align(alignment: Alignment.centerLeft, child: icono)),
              Expanded(child: Text(titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.tinta))),
              Text(usd(monto), style: cifra),
              SizedBox(width: 48, child: Text('${e.pctDelTotal(monto)} %', textAlign: TextAlign.end, style: pct)),
            ],
          ),
        );
    return Semantics(
      container: true,
      label: 'Cashea financia ${usd(financia)}, la inicial del cliente es ${usd(inicial)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Divider(height: 1, color: pal.borde)),
          ExcludeSemantics(
            child: Column(
              children: [
                fila(const _CirculoCashea(lado: 20), 'Financia Cashea', financia),
                fila(Icon(Icons.person_outline_rounded, size: 20, color: pal.tinta2), 'Inicial del cliente', inicial),
              ],
            ),
          ),
          if (falta > 0.004)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 26),
              child: Text(
                'Falta cobrar ${usd(falta)} de la inicial: agrega cómo la paga.',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.oscuro(_ambarTexto)),
              ),
            ),
        ],
      ),
    );
  }
}

/// La C de Cashea en su círculo amarillo, como el botón de Mi panel: el amarillo es la marca y se queda también de noche.
class _CirculoCashea extends StatelessWidget {
  const _CirculoCashea({this.lado = 32});

  final double lado;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: lado,
      height: lado,
      alignment: Alignment.center,
      decoration: const BoxDecoration(color: czAmarillo, shape: BoxShape.circle),
      child: LogoCashea(tamano: lado * 0.56, color: czTintaFija),
    );
  }
}

/// Cashea en «¿Con qué paga?»: lo que financia como máximo si se puede elegir; si no, por qué (los textos del servidor,
/// que nombran el producto) o que ya está en los pagos.
class _OpcionCashea extends StatelessWidget {
  const _OpcionCashea({super.key, required this.estado, required this.metodo, required this.alElegir});

  final PosEstado estado;
  final Map<String, dynamic> metodo;
  final VoidCallback alElegir;

  @override
  Widget build(BuildContext context) {
    final e = estado;
    final ya = e.pagoCashea != null;
    final puede = e.casheaDisponible && !ya;
    final motivos = e.motivosCashea;
    final porQue = motivos.isEmpty
        ? 'No se puede cobrar con Cashea.'
        : [...motivos.take(3), if (motivos.length > 3) 'y ${motivos.length - 3} más'].join('\n');
    return ListTile(
      leading: Opacity(opacity: puede ? 1 : 0.55, child: const _CirculoCashea()),
      title: Text(aTexto(metodo['nombre']), style: TextStyle(color: puede ? pal.tinta : pal.gris, fontWeight: FontWeight.w600)),
      subtitle: Text(
        ya
            ? 'Ya está en los pagos: cambia su monto ahí.'
            : (puede ? 'Financia hasta el ${e.casheaPctMaximo} % (${usd(e.casheaMaximo)}); el cliente da el resto de inicial.' : porQue),
        style: TextStyle(fontSize: 12.5, height: 1.35, color: puede || ya ? pal.tinta2 : pal.oscuro(_rojo), fontWeight: puede || ya ? FontWeight.w400 : FontWeight.w600),
      ),
      isThreeLine: !puede && !ya && motivos.length > 1,
      onTap: puede ? alElegir : null,
    );
  }
}

/// Un pago: el método, el monto en su moneda, su equivalente en $ y lo que ese método pide (referencia, punto de venta).
/// La fila Cashea dice además entre cuánto y cuánto puede financiar y, si ya no se puede cobrar con Cashea, por qué.
class _FilaPago extends StatelessWidget {
  const _FilaPago({
    required this.estado,
    required this.pago,
    required this.monto,
    required this.referencia,
    required this.foco,
    required this.calculado,
    required this.alQuitar,
    required this.alCambiarMetodo,
  });

  final PosEstado estado;
  final PagoPos pago;
  final TextEditingController monto;
  final TextEditingController referencia;
  final FocusNode foco;
  final Map<String, dynamic>? calculado;
  final VoidCallback? alQuitar;
  final ValueChanged<String> alCambiarMetodo;

  /// Cashea solo se ofrece en el desplegable si se puede elegir y no hay ya otra fila Cashea; la fila Cashea lo tiene.
  bool _elegible(String clave) {
    if (!estado.esCashea(clave) || clave == pago.metodo) return true;
    return estado.casheaDisponible && estado.pagoCashea == null;
  }

  @override
  Widget build(BuildContext context) {
    final m = estado.metodoDe(pago.metodo) ?? const <String, dynamic>{};
    final enBs = aBool(m['en_bs']);
    final campo = aTexto(m['campo']);
    final obligatoria = aBool(m['referencia_obligatoria']);
    final esCashea = estado.esCashea(pago.metodo);
    final motivos = esCashea && !estado.casheaDisponible ? estado.motivosCashea : const <String>[];
    // La pista del campo: la del servidor (`ayuda`) y, sin ella, la de siempre (o la de la orden Cashea).
    final ayuda = aTexto(m['ayuda']).isNotEmpty
        ? aTexto(m['ayuda'])
        : (esCashea ? 'Solo números, mínimo 9 dígitos (varias: con «/»)' : (obligatoria ? '6 a 12 dígitos (varias: con «/»)' : 'Opcional'));
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: motivos.isNotEmpty ? pal.oscuro(_rojo) : pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (esCashea) const Padding(padding: EdgeInsets.only(right: 8), child: _CirculoCashea(lado: 26)),
              Expanded(
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: estado.metodoDe(pago.metodo) == null ? null : pago.metodo,
                    isExpanded: true,
                    hint: const Text('Método'),
                    items: [
                      for (final x in estado.metodos)
                        DropdownMenuItem(
                          value: aTexto(x['clave']),
                          enabled: _elegible(aTexto(x['clave'])),
                          child: Text(
                            _elegible(aTexto(x['clave'])) ? aTexto(x['nombre']) : '${aTexto(x['nombre'])} · no disponible',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) alCambiarMetodo(v);
                    },
                  ),
                ),
              ),
              if (alQuitar != null) IconButton(tooltip: 'Quitar este pago', onPressed: alQuitar, icon: Icon(Icons.close_rounded, color: pal.gris)),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: TextField(
              key: esCashea ? const ValueKey('cobro_cashea_monto') : null,
              controller: monto,
              focusNode: foco,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]),
              decoration: _decoracion(esCashea ? 'Lo que financia Cashea' : (enBs ? 'Monto en Bs' : 'Monto en dólares')).copyWith(prefixText: enBs ? 'Bs ' : r'$ '),
              onChanged: (t) {
                final v = _leer(t);
                estado.cambiarPago(pago, monto: v, borrarMonto: v == null);
              },
            ),
          ),
          if (enBs && calculado != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Equivale a ${usd(calculado!['usd'])} (tasa ${formatoMonto(aNum(calculado!['tasa']))})',
                style: TextStyle(fontSize: 12.5, color: pal.tinta2),
              ),
            ),
          // Entre el piso y el tope (10 y 60 % del total): el cliente da el resto de inicial.
          if (esCashea && estado.casheaMaximo > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4, right: 6),
              child: Text(
                'Cashea financia entre ${usd(estado.casheaMinimo)} (${estado.casheaPctMinimo} %) y ${usd(estado.casheaMaximo)} '
                '(${estado.casheaPctMaximo} %) del total; el resto es la inicial del cliente.',
                style: TextStyle(fontSize: 12.5, color: pal.tinta2),
              ),
            ),
          if (motivos.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8, right: 6),
              child: Text(
                ['Ya no se puede cobrar con Cashea: cambia el método o quita este pago.', ...motivos].join('\n'),
                style: TextStyle(fontSize: 12.5, height: 1.35, color: pal.oscuro(_rojo), fontWeight: FontWeight.w600),
              ),
            ),
          if (aBool(m['pide_punto'])) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: DropdownButtonFormField<int>(
                value: estado.puntos.any((x) => aInt(x['id']) == pago.puntoVentaId) ? pago.puntoVentaId : null,
                isExpanded: true,
                decoration: _decoracion('Punto de venta').copyWith(labelText: 'Punto de venta'),
                items: [for (final x in estado.puntos) DropdownMenuItem(value: aInt(x['id']), child: Text(aTexto(x['nombre']), overflow: TextOverflow.ellipsis))],
                onChanged: (v) {
                  if (v != null) estado.cambiarPago(pago, punto: v);
                },
              ),
            ),
          ],
          if (campo.isNotEmpty) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: TextField(
                key: esCashea ? const ValueKey('cobro_cashea_orden') : null,
                controller: referencia,
                // La orden Cashea: solo números, y «/» entre varias (`VentaCashea::ORDEN`); el teclado de fechas trae los
                // dos. Lo demás lo valida el servidor.
                keyboardType: esCashea ? TextInputType.datetime : (obligatoria ? TextInputType.number : TextInputType.text),
                inputFormatters: esCashea ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9/]'))] : null,
                maxLength: 80,
                decoration: _decoracion(ayuda).copyWith(labelText: '${aTexto(m['campo_nombre'])}${obligatoria ? ' *' : ''}'),
                onChanged: (t) => estado.cambiarPago(pago, referencia: t),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Lo pagado y lo que falta o sobra, como el resumen del modal de cobro.
class _Resumen extends StatelessWidget {
  const _Resumen({required this.cobro, required this.calculando});

  final Map<String, dynamic> cobro;
  final bool calculando;

  @override
  Widget build(BuildContext context) {
    final estado = aTexto(cobro['estado']);
    final (texto, color) = switch (estado) {
      'falta' => ('Falta ${usd(cobro['faltante'])}', _rojo),
      'sobra' => ('Sobran ${usd(cobro['sobrante'])}', _ambarTexto),
      _ => ('Cuadra con el total', _verde),
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text('Pagado', style: TextStyle(fontSize: 14, color: pal.tinta))),
              Text(usd(cobro['pagado']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta, fontFeatures: [FontFeature.tabularFigures()])),
            ],
          ),
          const Divider(height: 16),
          Row(
            children: [
              Icon(estado == 'exacto' ? Icons.check_circle_rounded : Icons.error_outline_rounded, size: 20, color: pal.oscuro(calculando ? pal.gris2 : color)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(calculando ? 'Calculando…' : texto,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.oscuro(calculando ? pal.gris : color))),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({required this.textos, required this.color, required this.fondo});

  final List<String> textos;
  final Color color;
  final Color fondo;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final t in textos) Text(t, style: TextStyle(fontSize: 13.5, color: pal.oscuro(color), fontWeight: FontWeight.w600))],
      ),
    );
  }
}

/// La venta registrada: su factura, con el enlace para verla, imprimirla o mandarla.
class _VentaHecha extends StatelessWidget {
  const _VentaHecha({required this.venta, required this.color});

  final Map<String, dynamic> venta;
  final Color color;

  String get _mensaje => aTexto(venta['folio']).isEmpty ? 'Venta registrada.' : 'Venta ${aTexto(venta['folio'])} registrada.';

  @override
  Widget build(BuildContext context) {
    final url = aTexto(venta['url']);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_mensaje);
      },
      child: Scaffold(
        backgroundColor: pal.fondo,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            child: Column(
              children: [
                const Spacer(),
                Icon(Icons.check_circle_rounded, size: 76, color: pal.oscuro(_verde)),
                const SizedBox(height: 14),
                Text('Venta registrada', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: pal.tinta)),
                const SizedBox(height: 6),
                if (aTexto(venta['folio']).isNotEmpty)
                  Text('Factura ${aTexto(venta['folio'])}', style: TextStyle(fontSize: 15, color: pal.tinta2, fontWeight: FontWeight.w600)),
                Text(usd(venta['total']), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: [FontFeature.tabularFigures()])),
                const Spacer(),
                if (url.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => abrirEnlace(context, url),
                    icon: const Icon(Icons.receipt_long_rounded),
                    label: const Text('Ver la factura'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(_mensaje),
                  style: FilledButton.styleFrom(backgroundColor: color, minimumSize: const Size.fromHeight(48)),
                  child: const Text('Listo'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

InputDecoration _decoracion(String pista) => InputDecoration(
      hintText: pista,
      isDense: true,
      filled: true,
      fillColor: pal.tarjeta,
      counterText: '',
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: pal.borde)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: pal.borde)),
    );

/// Si el envío ya estaba guardado de antes y se le cambió algo después (`PosEstado.avisoEnvio`), lo dice antes de
/// seguir: lo cambiado no entró. Sin aviso, nada.
Future<void> avisarEnvioRepetido(BuildContext context, String? aviso) async {
  if (aviso == null || aviso.isEmpty) return;
  await showDialog<void>(
    context: context,
    builder: (d) => AlertDialog(
      icon: Icon(Icons.info_outline_rounded, size: 36, color: pal.oscuro(const Color(0xFFD97706))),
      title: const Text('Ya estaba guardado'),
      content: Text(aviso),
      actions: [FilledButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Entendido'))],
    ),
  );
}
