import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../api/api.dart';
import '../estado/pos_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart' show avisoCorto;
import 'cashea.dart' show LogoCashea, czAmarillo, czTintaFija;
import 'visor_imagenes.dart';

/// Hook opcional para pruebas de selección de comprobantes Banesco El Rey (`custom_pay_8`) en POS.
Future<List<File>> Function(int libres)? selectorArchivosVptDePrueba;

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

  List<String> _todosLosBloqueos(Map<String, dynamic> c) {
    final vistos = <String>{};
    final salida = <String>[];
    for (final b in [..._textos(c['bloqueos']), ..._e.bloqueosComprobantesVpt()]) {
      final t = b.trim();
      if (t.isNotEmpty && vistos.add(t)) salida.add(t);
    }
    return salida;
  }

  Future<void> _finalizar({bool confirmarStock = false}) async {
    if (_e.subiendoComprobantesVpt) return;
    if (_e.calculando) await _e.recalcular();
    if (_todosLosBloqueos(_e.cobro).isNotEmpty) return;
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
    final bloqueos = _todosLosBloqueos(c);
    final avisos = _textos(c['avisos']);
    final puede = aMapa(c['puede']);
    final verBs = aBool(puede['ver_bs']);
    final listo = c.isNotEmpty && !_e.calculando && !_e.subiendoComprobantesVpt;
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
          if (aBool(_e.descuentoUbicacion['disponible'])) ...[
            _DescuentoUbicacionCard(estado: _e),
            const SizedBox(height: 8),
          ],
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
            child: Text(_e.guardando ? '⏳ Registrando la venta…' : (_e.subiendoComprobantesVpt ? '⏳ Subiendo comprobante…' : (_e.calculando ? 'Calculando…' : 'Finalizar venta'))),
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
    final bancoApi = aTexto(m['banco_api']);
    final bancoTipo = aTexto(m['banco_tipo']);
    final minDigitos = aInt(m['min_digitos']);
    final tieneUnifBanesco = (pago.metodo == 'custom_pay_11' || pago.metodo == 'custom_pay_12') &&
        estado.metodoDe('custom_pay_11') != null &&
        estado.metodoDe('custom_pay_12') != null;
    final tieneUnifBancamiga = (pago.metodo == 'custom_pay_10' || pago.metodo == 'custom_pay_13') &&
        estado.metodoDe('custom_pay_10') != null &&
        estado.metodoDe('custom_pay_13') != null;
    final motivos = esCashea && !estado.casheaDisponible ? estado.motivosCashea : const <String>[];
    // La pista del campo: la del servidor (`ayuda`) y, sin ella, la de siempre (o la de la orden Cashea).
    final ayuda = aTexto(m['ayuda']).isNotEmpty
        ? aTexto(m['ayuda'])
        : (esCashea
            ? 'Solo números, mínimo 9 dígitos (varias: con «/»)'
            : (bancoApi == 'bancamiga'
                ? 'Referencia * (${minDigitos > 0 ? minDigitos : 10} a 12 dígitos)'
                : (obligatoria ? '6 a 12 dígitos (varias: con «/»)' : 'Opcional')));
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
          if (tieneUnifBanesco || tieneUnifBancamiga) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: _SwitchTipoBancoApi(
                esBanesco: tieneUnifBanesco,
                metodoActual: pago.metodo,
                alCambiar: alCambiarMetodo,
              ),
            ),
          ],
          if (estado.pideComprobantesBanescoRey(pago)) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: _FilaReferenciaYComprobantesBanescoRey(
                key: ValueKey('vpt_banesco_rey_${pago.hashCode}'),
                estado: estado,
                pago: pago,
                referencia: referencia,
                campoNombre: campo.isNotEmpty ? aTexto(m['campo_nombre']) : 'Referencia del banco',
                obligatoria: obligatoria,
                ayuda: ayuda,
              ),
            ),
          ] else if (campo.isNotEmpty) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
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
                  if (bancoApi == 'bancamiga' && bancoTipo == 'transferencia')
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Verificación inmediata en Bancamiga. Si el comprobante tiene 8 dígitos, completa con 00 al inicio.',
                        style: TextStyle(fontSize: 11.5, color: pal.gris),
                      ),
                    ),
                ],
              ),
            ),
            if (bancoApi == 'banesco' || pago.metodo == 'custom_pay_10') ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: _CamposBancoApi(
                  key: ValueKey('banco_api_${pago.hashCode}_${pago.metodo}'),
                  estado: estado,
                  pago: pago,
                  metodoMeta: m,
                ),
              ),
            ],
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

/// Exclusivo para «Transferencia Banesco El Rey» (`custom_pay_8`) en venta final de contado:
/// coloca el selector de comprobantes (1 a 3 fotos JPG/PNG/WEBP y/o PDF) al lado de la referencia.
class _FilaReferenciaYComprobantesBanescoRey extends StatelessWidget {
  const _FilaReferenciaYComprobantesBanescoRey({
    super.key,
    required this.estado,
    required this.pago,
    required this.referencia,
    required this.campoNombre,
    required this.obligatoria,
    required this.ayuda,
  });

  final PosEstado estado;
  final PagoPos pago;
  final TextEditingController referencia;
  final String campoNombre;
  final bool obligatoria;
  final String ayuda;

  int get _libres => kMaxComprobantesBanescoRey - pago.comprobantesVpt.length - pago.subiendoComprobantesVpt;

  Future<void> _elegirOrigen(BuildContext context) async {
    if (_libres <= 0) {
      avisoCorto(context, 'Máximo $kMaxComprobantesBanescoRey comprobantes por pago.');
      return;
    }
    if (selectorArchivosVptDePrueba != null) {
      final archivos = await selectorArchivosVptDePrueba!(_libres);
      for (final f in archivos.take(_libres)) {
        await estado.subirComprobanteBanescoRey(pago, f);
      }
      return;
    }
    final opcion = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (hoja) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                child: Text('Adjuntar comprobante Banesco El Rey', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
                child: Text(
                  'Obligatorio: mínimo 1 y máximo 3 archivos (foto JPG, PNG, WEBP o documento PDF).',
                  style: TextStyle(fontSize: 12.5, color: pal.tinta2),
                ),
              ),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                leading: CircleAvatar(backgroundColor: pal.claro(const Color(0xFFE0F2FE)), child: const Icon(Icons.photo_camera_rounded, color: Color(0xFF0284C7))),
                title: Text('Tomar foto con cámara', style: TextStyle(fontWeight: FontWeight.w700, color: pal.tinta)),
                subtitle: Text('Fotografía directa del comprobante', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                onTap: () => Navigator.of(hoja).pop('camara'),
              ),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                leading: CircleAvatar(backgroundColor: pal.claro(const Color(0xFFDCFCE7)), child: const Icon(Icons.photo_library_rounded, color: Color(0xFF15803D))),
                title: Text('Elegir foto de galería', style: TextStyle(fontWeight: FontWeight.w700, color: pal.tinta)),
                subtitle: Text('JPG, JPEG, PNG o WEBP', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                onTap: () => Navigator.of(hoja).pop('galeria'),
              ),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                leading: CircleAvatar(backgroundColor: pal.claro(const Color(0xFFFEE2E2)), child: const Icon(Icons.picture_as_pdf_rounded, color: Color(0xFFDC2626))),
                title: Text('Elegir archivo PDF o imagen', style: TextStyle(fontWeight: FontWeight.w700, color: pal.tinta)),
                subtitle: Text('Recibo PDF del banco o imagen (máx. 15 MB)', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                onTap: () => Navigator.of(hoja).pop('archivo'),
              ),
            ],
          ),
        ),
      ),
    );
    if (opcion == null || !context.mounted) return;
    try {
      if (opcion == 'camara') {
        final x = await tomarFotoEnLaApp(context, lado: 1600, calidad: 80);
        if (x == null) return;
        await estado.subirComprobanteBanescoRey(pago, File(x.path), nombreOriginal: x.name.isNotEmpty ? x.name : 'comprobante.jpg');
      } else if (opcion == 'galeria') {
        final picker = ImagePicker();
        final libres = _libres;
        final List<XFile> fotos = libres > 1 ? await picker.pickMultiImage(limit: libres) : [if (await picker.pickImage(source: ImageSource.gallery) case final x?) x];
        for (final x in fotos.take(libres)) {
          final bytes = await x.readAsBytes();
          if (bytes.isEmpty) continue;
          final extOrig = x.name.split('.').last.toLowerCase();
          final ext = const {'jpg', 'jpeg', 'png', 'webp'}.contains(extOrig) ? extOrig : 'jpg';
          final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}vpt_pos_stage');
          if (!await dir.exists()) await dir.create(recursive: true);
          final tmp = File('${dir.path}${Platform.pathSeparator}vpt_${DateTime.now().microsecondsSinceEpoch}.$ext');
          await tmp.writeAsBytes(bytes, flush: true);
          await estado.subirComprobanteBanescoRey(pago, tmp, nombreOriginal: x.name.isNotEmpty ? x.name : 'comprobante.$ext');
        }
      } else if (opcion == 'archivo') {
        final libres = _libres;
        final res = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
          allowMultiple: libres > 1,
        );
        if (res == null || res.files.isEmpty) return;
        for (final pf in res.files.take(libres)) {
          final ruta = pf.path;
          if (ruta == null || ruta.isEmpty) continue;
          await estado.subirComprobanteBanescoRey(pago, File(ruta), nombreOriginal: pf.name);
        }
      }
    } on PlatformException {
      if (context.mounted) avisoCorto(context, 'No se pudo abrir el selector de archivos.', mal: true);
    }
  }

  void _abrirComprobante(BuildContext context, ComprobanteVptPos item) {
    final imgUrl = (item.previewUrl ?? (!item.esPdf ? item.url : null));
    if (imgUrl != null && imgUrl.trim().isNotEmpty) {
      final resuelta = urlDelSitio(imgUrl);
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => VisorImagenes(
            imagenes: [NetworkImage(resuelta)],
            titulo: item.nombre,
          ),
        ),
      );
      return;
    }
    if (item.url.trim().isNotEmpty) {
      abrirEnlace(context, urlDelSitio(item.url));
    }
  }

  @override
  Widget build(BuildContext context) {
    final lista = pago.comprobantesVpt;
    final subiendo = pago.subiendoComprobantesVpt > 0;
    final n = lista.length;
    final ok = n >= kMinComprobantesBanescoRey && n <= kMaxComprobantesBanescoRey;
    final lleno = n >= kMaxComprobantesBanescoRey;
    final montoActivo = (pago.monto ?? 0) > 0;
    final faltaObligatorio = montoActivo && !ok && !subiendo;

    final Color colorBorde = ok
        ? pal.claro(const Color(0xFF86EFAC))
        : (faltaObligatorio ? pal.oscuro(_rojo) : pal.borde);
    final Color colorFondo = ok
        ? pal.claro(const Color(0xFFF0FDF4))
        : (faltaObligatorio ? pal.claro(const Color(0xFFFEF2F2)) : pal.superficie);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 11,
              child: TextField(
                key: const ValueKey('cobro_banesco_rey_referencia'),
                controller: referencia,
                keyboardType: obligatoria ? TextInputType.number : TextInputType.text,
                maxLength: 80,
                decoration: _decoracion(ayuda).copyWith(labelText: '$campoNombre${obligatoria ? ' *' : ''}'),
                onChanged: (t) => estado.cambiarPago(pago, referencia: t),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 12,
              child: Material(
                color: colorFondo,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  key: const ValueKey('cobro_banesco_rey_adjuntar'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: lleno || subiendo ? null : () => _elegirOrigen(context),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: colorBorde, width: faltaObligatorio ? 1.4 : 1),
                    ),
                    child: Row(
                      children: [
                        if (subiendo)
                          const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2.2))
                        else
                          Icon(
                            lleno ? Icons.check_circle_rounded : Icons.attach_file_rounded,
                            size: 18,
                            color: ok ? pal.oscuro(_verde) : (faltaObligatorio ? pal.oscuro(_rojo) : pal.azulPrimario),
                          ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                subiendo
                                    ? 'Subiendo…'
                                    : (lleno
                                        ? 'Listo (3/3)'
                                        : (n == 0 ? 'Comprobante *' : 'Agregar otro')),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: ok ? pal.oscuro(_verde) : (faltaObligatorio ? pal.oscuro(_rojo) : pal.tinta),
                                ),
                              ),
                              Text(
                                '$n/$kMaxComprobantesBanescoRey · Foto o PDF',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: ok ? pal.oscuro(_verde) : (faltaObligatorio ? pal.oscuro(_rojo) : pal.gris),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        if (pago.errorComprobanteVpt != null)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
              pago.errorComprobanteVpt!,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.oscuro(_rojo)),
            ),
          ),
        if (lista.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < lista.length; i++)
                _ChipComprobanteBanescoRey(
                  item: lista[i],
                  alVer: () => _abrirComprobante(context, lista[i]),
                  alQuitar: () => estado.quitarComprobanteBanescoRey(pago, i),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _ChipComprobanteBanescoRey extends StatelessWidget {
  const _ChipComprobanteBanescoRey({
    required this.item,
    required this.alVer,
    required this.alQuitar,
  });

  final ComprobanteVptPos item;
  final VoidCallback alVer;
  final VoidCallback alQuitar;

  @override
  Widget build(BuildContext context) {
    final thumbUrl = item.previewUrl ?? (!item.esPdf && item.url.isNotEmpty ? item.url : null);
    return Container(
      constraints: const BoxConstraints(maxWidth: 215, minHeight: 36),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: pal.claro(const Color(0xFF86EFAC))),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            borderRadius: const BorderRadius.horizontal(left: Radius.circular(8)),
            onTap: alVer,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(5, 4, 6, 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (thumbUrl != null && thumbUrl.isNotEmpty)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          Image.network(
                            urlDelSitio(thumbUrl),
                            width: 28,
                            height: 28,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              width: 28,
                              height: 28,
                              alignment: Alignment.center,
                              color: item.esPdf ? const Color(0xFFFEE2E2) : const Color(0xFFE0F2FE),
                              child: Text(
                                item.esPdf ? 'PDF' : 'IMG',
                                style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w900, color: item.esPdf ? const Color(0xFFB91C1C) : const Color(0xFF0369A1)),
                              ),
                            ),
                          ),
                          if (item.esPdf)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 2.5, vertical: 0.5),
                              decoration: BoxDecoration(color: const Color(0xFFDC2626), borderRadius: BorderRadius.circular(3)),
                              child: const Text('PDF', style: TextStyle(fontSize: 6.5, fontWeight: FontWeight.w900, color: Colors.white)),
                            ),
                        ],
                      ),
                    )
                  else
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: item.esPdf ? const Color(0xFFFEE2E2) : const Color(0xFFE0F2FE),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        item.esPdf ? 'PDF' : 'IMG',
                        style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: item.esPdf ? const Color(0xFFB91C1C) : const Color(0xFF0369A1)),
                      ),
                    ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      item.nombre,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.tinta),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (item.esPdf && item.url.isNotEmpty)
            InkWell(
              onTap: () => abrirEnlace(context, urlDelSitio(item.url)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Icon(Icons.open_in_new_rounded, size: 15, color: pal.oscuro(const Color(0xFFB91C1C))),
              ),
            ),
          InkWell(
            borderRadius: const BorderRadius.horizontal(right: Radius.circular(8)),
            onTap: alQuitar,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 7, 6),
              child: Icon(Icons.close_rounded, size: 16, color: pal.gris),
            ),
          ),
        ],
      ),
    );
  }
}

class _DescuentoUbicacionCard extends StatelessWidget {
  const _DescuentoUbicacionCard({required this.estado});

  final PosEstado estado;

  @override
  Widget build(BuildContext context) {
    final cfg = estado.descuentoUbicacion;
    final pct = aNum(cfg['pct']);
    final motivo = aTexto(cfg['motivo']);
    final modo = aTexto(cfg['modo']);
    final habilitado = pct > 0 || motivo.isEmpty;
    return Material(
      color: pal.tarjeta,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: pal.borde)),
      child: SwitchListTile(
        key: const ValueKey('cobro_switch_desc_ubicacion'),
        value: estado.aplicarDescuentoUbicacion && pct > 0,
        onChanged: habilitado ? estado.cambiarDescuentoUbicacion : null,
        title: Text(
          pct > 0 ? 'Aplicar descuento de esta ubicación (${formatoMonto(pct)} %)' : 'Descuento de esta ubicación',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          motivo.isNotEmpty
              ? motivo
              : (modo == 'metodo_pago'
                  ? 'Aplica al contado pagando únicamente con este método.'
                  : 'Descuento general de la ubicación en ventas al contado.'),
          style: TextStyle(fontSize: 12.5, color: motivo.isNotEmpty ? pal.oscuro(_ambarTexto) : pal.gris),
        ),
      ),
    );
  }
}

class _SwitchTipoBancoApi extends StatelessWidget {
  const _SwitchTipoBancoApi({required this.esBanesco, required this.metodoActual, required this.alCambiar});

  final bool esBanesco;
  final String metodoActual;
  final ValueChanged<String> alCambiar;

  @override
  Widget build(BuildContext context) {
    final trx = esBanesco ? 'custom_pay_11' : 'custom_pay_13';
    final pm = esBanesco ? 'custom_pay_12' : 'custom_pay_10';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Tipo de operación', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tinta2)),
        const SizedBox(height: 4),
        SegmentedButton<String>(
          key: ValueKey('cobro_switch_${esBanesco ? 'banesco' : 'bancamiga'}'),
          showSelectedIcon: false,
          segments: [
            ButtonSegment<String>(value: trx, label: const Text('Transferencia'), icon: const Icon(Icons.account_balance_outlined, size: 16)),
            ButtonSegment<String>(value: pm, label: const Text('Pago Móvil'), icon: const Icon(Icons.smartphone_rounded, size: 16)),
          ],
          selected: {metodoActual == pm ? pm : trx},
          onSelectionChanged: (s) {
            if (s.isNotEmpty) alCambiar(s.first);
          },
        ),
      ],
    );
  }
}

class _CamposBancoApi extends StatefulWidget {
  const _CamposBancoApi({super.key, required this.estado, required this.pago, required this.metodoMeta});

  final PosEstado estado;
  final PagoPos pago;
  final Map<String, dynamic> metodoMeta;

  @override
  State<_CamposBancoApi> createState() => _CamposBancoApiState();
}

class _CamposBancoApiState extends State<_CamposBancoApi> {
  late final TextEditingController _telBanesco;
  late final TextEditingController _cidBanesco;
  late final TextEditingController _telBancamiga;

  @override
  void initState() {
    super.initState();
    _telBanesco = TextEditingController(text: widget.pago.banescoTelefono);
    _cidBanesco = TextEditingController(text: widget.pago.banescoClienteNum);
    _telBancamiga = TextEditingController(text: widget.pago.bancamigaTelefono);
  }

  @override
  void didUpdateWidget(covariant _CamposBancoApi oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_telBanesco.text != widget.pago.banescoTelefono) _telBanesco.text = widget.pago.banescoTelefono;
    if (_cidBanesco.text != widget.pago.banescoClienteNum) _cidBanesco.text = widget.pago.banescoClienteNum;
    if (_telBancamiga.text != widget.pago.bancamigaTelefono) _telBancamiga.text = widget.pago.bancamigaTelefono;
  }

  @override
  void dispose() {
    _telBanesco.dispose();
    _cidBanesco.dispose();
    _telBancamiga.dispose();
    super.dispose();
  }

  List<MapEntry<String, String>> _bancos() {
    final raw = widget.metodoMeta['bancos_origen'];
    if (raw is! Map) return const [];
    return [for (final e in raw.entries) MapEntry(aTexto(e.key), aTexto(e.value))];
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.pago;
    final e = widget.estado;
    final bancos = _bancos();

    if (p.metodo == 'custom_pay_11' || p.metodo == 'custom_pay_12') {
      final esPm = p.metodo == 'custom_pay_12';
      final bancoSeleccionado = bancos.any((b) => b.key == p.banescoBancoOrigen) ? p.banescoBancoOrigen : null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (esPm)
            TextField(
              key: const ValueKey('cobro_banesco_telefono'),
              controller: _telBanesco,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 11,
              decoration: _decoracion('Ej. 04141234567').copyWith(labelText: 'N° Pago Móvil emisor *'),
              onChanged: (t) => e.cambiarPagoBanco(p, banescoTelefono: t),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 82,
                  child: DropdownButtonFormField<String>(
                    key: const ValueKey('cobro_banesco_cliente_tipo'),
                    value: p.banescoClienteTipo,
                    decoration: _decoracion('').copyWith(labelText: 'Tipo'),
                    items: const [
                      DropdownMenuItem(value: 'V', child: Text('V')),
                      DropdownMenuItem(value: 'J', child: Text('J')),
                      DropdownMenuItem(value: 'E', child: Text('E')),
                      DropdownMenuItem(value: 'G', child: Text('G')),
                      DropdownMenuItem(value: 'P', child: Text('P')),
                    ],
                    onChanged: (v) {
                      if (v != null) e.cambiarPagoBanco(p, banescoClienteTipo: v);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const ValueKey('cobro_banesco_cliente_num'),
                    controller: _cidBanesco,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    maxLength: 10,
                    decoration: _decoracion('Ej. 12345678').copyWith(labelText: 'ID de cliente emisor *'),
                    onChanged: (t) => e.cambiarPagoBanco(p, banescoClienteNum: t),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: const ValueKey('cobro_banesco_origen_tipo'),
            value: p.banescoOrigenTipo == 'otro' ? 'otro' : 'banesco',
            isExpanded: true,
            decoration: _decoracion('').copyWith(labelText: 'Banco emisor'),
            items: const [
              DropdownMenuItem(value: 'banesco', child: Text('Desde Banesco')),
              DropdownMenuItem(value: 'otro', child: Text('Desde otro banco')),
            ],
            onChanged: (v) {
              if (v != null) e.cambiarPagoBanco(p, banescoOrigenTipo: v);
            },
          ),
          if (p.banescoOrigenTipo == 'otro') ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              key: const ValueKey('cobro_banesco_banco_origen'),
              value: bancoSeleccionado,
              isExpanded: true,
              hint: const Text('Seleccione el banco emisor…'),
              decoration: _decoracion('').copyWith(labelText: 'Código de banco emisor *'),
              items: [for (final b in bancos) DropdownMenuItem(value: b.key, child: Text('${b.key} - ${b.value}', overflow: TextOverflow.ellipsis))],
              onChanged: (v) {
                if (v != null) e.cambiarPagoBanco(p, banescoBancoOrigen: v);
              },
            ),
          ],
        ],
      );
    }

    // custom_pay_10 (Pago Móvil Bancamiga)
    final bancoBca = p.bancamigaBancoOrigen.isEmpty || !bancos.any((b) => b.key == p.bancamigaBancoOrigen) ? '' : p.bancamigaBancoOrigen;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('cobro_bancamiga_telefono'),
          controller: _telBancamiga,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: 11,
          decoration: _decoracion('Ej. 04141234567').copyWith(labelText: 'N° Pago Móvil emisor (opcional)'),
          onChanged: (t) => e.cambiarPagoBanco(p, bancamigaTelefono: t),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: const ValueKey('cobro_bancamiga_banco_origen'),
          value: bancoBca,
          isExpanded: true,
          decoration: _decoracion('').copyWith(labelText: 'Banco emisor (opcional)'),
          items: [
            const DropdownMenuItem(value: '', child: Text('Sin especificar')),
            for (final b in bancos) DropdownMenuItem(value: b.key, child: Text('${b.key} - ${b.value}', overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) {
            if (v != null) e.cambiarPagoBanco(p, bancamigaBancoOrigen: v);
          },
        ),
        const SizedBox(height: 4),
        Text(
          'Si indicas teléfono y banco emisor, se verifica al instante y valida al pagador.',
          style: TextStyle(fontSize: 11.5, color: pal.gris),
        ),
      ],
    );
  }
}
