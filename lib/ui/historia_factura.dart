import 'package:flutter/material.dart';

import '../modelos/util.dart';
import '../pantallas/cashea.dart' show CMiniCashea, czAmarillo;
import '../pantallas/cobro.dart';
import 'apariencia.dart';
import 'ficha_tarjetas.dart' show porcentajeVe;

// La hoja «Factura N» contada para leerla (19 nov 2026, el usuario: «en los movimientos de la factura quiero que lo mejores,
// que se lea mucho más fácil; que en la factura diga el descuento que tenía y si lo perdió que me dé un historial fácil de
// leer»). Lo arma el servidor —`historia` (`App\Cxc2\HistoriaDeFactura`) y `descuento` (`App\Ventas\DescuentoDeLaFactura`)—
// y aquí solo se pinta, como la web (`historiaHtml` y `descuentoHtml` de chat-cobro.js): los textos, los tonos y lo que
// queda después de cada pago vienen hechos.

/// Los colores de un tono del servidor (verde, rojo, ambar, azul o gris): (fondo, letra).
(Color, Color) _tono(String t) => switch (t) {
      'verde' => (cobVerdeT, cobVerde),
      'rojo' => (cobRojoT, cobRojo),
      'ambar' => (cobAmbarT, cobAmbar),
      'azul' => (cobAzulT, cobAzul),
      _ => (const Color(0xFFEEF1F5), cobSuave),
    };

/// El punto de un paso del historial: más vivo que la letra del chip, que va sobre su velo.
Color _punto(String t) => switch (t) {
      'verde' => cobVerde,
      'rojo' => cobRojo,
      'ambar' => const Color(0xFFC97A0C),
      'azul' => cobAzul,
      _ => const Color(0xFFC3CAD6),
    };

/// Los pasos del descuento que se abren solos: los de algo que le pasó (lo perdió, lo recuperó o se le venció).
const _abiertoSolo = {'perdido', 'perdio_parte', 'recuperado', 'por_perder'};

/// El descuento de la factura: cuánto era, cómo va (la etiqueta y su frase) y su historial paso a paso. Perdido del todo,
/// el monto sale tachado.
class TarjetaDescuentoFactura extends StatefulWidget {
  const TarjetaDescuentoFactura({super.key, required this.d});

  final Map<String, dynamic> d;

  @override
  State<TarjetaDescuentoFactura> createState() => _TarjetaDescuentoFacturaState();
}

class _TarjetaDescuentoFacturaState extends State<TarjetaDescuentoFactura> {
  late bool _abierto = _abiertoSolo.contains(aTexto(widget.d['estado']));

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final estado = aTexto(d['estado']);
    final (fondoChip, letraChip) = _tono(aTexto(d['tono']));
    final etiqueta = aTexto(d['etiqueta']);
    final resumen = aTexto(d['resumen']);
    final pasos = aListaDeMapas(d['historial']);
    final tachado = estado == 'perdido';
    // El título lo manda el servidor: «Se le perdió el descuento» cuando lo perdió (19 nov 2026, el usuario: «que digan que
    // se le perdió el descuento»), en rojo. Un servidor de antes no lo manda.
    final titulo = aTexto(d['titulo']).isEmpty ? 'Descuento' : aTexto(d['titulo']);
    final enRojo = aTexto(d['tono']) == 'rojo';
    return Container(
      key: const ValueKey('dto_tarjeta'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 2),
      decoration: BoxDecoration(color: pal.claro(cobFondo), borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.sell_outlined, size: 17, color: pal.oscuro(enRojo ? cobRojo : cobSuave)),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  titulo,
                  key: const ValueKey('dto_titulo'),
                  style: TextStyle(
                    fontSize: enRojo ? 15 : 14,
                    fontWeight: enRojo ? FontWeight.w700 : FontWeight.w600,
                    color: pal.oscuro(enRojo ? cobRojo : cobTexto),
                  ),
                ),
              ),
              if (etiqueta.isNotEmpty)
                Container(
                  key: const ValueKey('dto_etiqueta'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(color: pal.claro(fondoChip), borderRadius: BorderRadius.circular(999)),
                  child: Text(etiqueta, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(letraChip))),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 9,
            children: [
              Text(
                cobUsd(aNum(d['tenia'])),
                key: const ValueKey('dto_monto'),
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  height: 1.15,
                  color: pal.oscuro(tachado ? cobSuave : cobTinta),
                  decoration: tachado ? TextDecoration.lineThrough : null,
                  decorationColor: pal.oscuro(cobRojo),
                  decorationThickness: 2,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(porcentajeVe(aNum(d['pct'])), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: pal.oscuro(cobSuave))),
              ),
            ],
          ),
          if (resumen.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5, bottom: 8),
              child: Text(resumen, style: TextStyle(fontSize: 13.5, height: 1.45, color: pal.oscuro(cobTexto))),
            )
          else
            const SizedBox(height: 8),
          if (pasos.isNotEmpty) ...[
            Divider(height: 1, thickness: 1, color: pal.claro(cobLinea)),
            Semantics(
              button: true,
              expanded: _abierto,
              child: InkWell(
                key: const ValueKey('dto_historial'),
                borderRadius: BorderRadius.circular(8),
                onTap: () => setState(() => _abierto = !_abierto),
                child: SizedBox(
                  height: 44,
                  child: Row(
                    children: [
                      Expanded(child: Text('Historial del descuento', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.oscuro(cobAzul)))),
                      AnimatedRotation(
                        turns: _abierto ? 0.25 : 0,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        child: Icon(Icons.chevron_right_rounded, size: 20, color: pal.oscuro(cobAzul)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _abierto
                  ? Padding(
                      padding: const EdgeInsets.only(top: 2, bottom: 12),
                      child: Column(children: [for (var i = 0; i < pasos.length; i++) _Paso(p: pasos[i], ultimo: i == pasos.length - 1)]),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ],
      ),
    );
  }
}

class _Paso extends StatelessWidget {
  const _Paso({required this.p, required this.ultimo});

  final Map<String, dynamic> p;
  final bool ultimo;

  @override
  Widget build(BuildContext context) {
    final tono = aTexto(p['tono']);
    final futuro = p['futuro'] == true;
    final hora = aTexto(p['hora']);
    final detalle = aTexto(p['detalle']);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 12,
            child: Column(
              children: [
                const SizedBox(height: 3),
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: futuro ? pal.tarjeta : pal.oscuro(_punto(tono)),
                    border: futuro ? Border.all(color: pal.oscuro(_punto(tono)), width: 2) : null,
                  ),
                ),
                if (!ultimo) Expanded(child: Container(width: 2, margin: const EdgeInsets.only(top: 2), color: pal.claro(cobLinea))),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: ultimo ? 0 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Un paso que falta no tiene fecha.
                  if (aTexto(p['dia']).isNotEmpty)
                    Text('${aTexto(p['dia'])}${hora.isEmpty ? '' : ' · $hora'}',
                        style: TextStyle(fontSize: 12, color: pal.oscuro(cobSuave), fontFeatures: const [FontFeature.tabularFigures()])),
                  Text(aTexto(p['titulo']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.35, color: pal.oscuro(cobTinta))),
                  if (detalle.isNotEmpty) Text(detalle, style: TextStyle(fontSize: 13, height: 1.45, color: pal.oscuro(cobTexto))),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Los movimientos como una historia, por día (`historiaHtml` de la web): cada cobro de CxC2 junto con el pago que dejó,
/// lo que no baja la deuda en gris, y debajo de cada monto lo que quedaba por pagar.
List<Widget> panelHistoriaFactura(
  List<Map<String, dynamic>> items, {
  void Function(int cobroId)? alAbrirCobro,
}) {
  if (items.isEmpty) {
    return [
      Padding(
        padding: const EdgeInsets.all(24),
        child: Text('Sin movimientos.', textAlign: TextAlign.center, style: TextStyle(color: pal.oscuro(cobSuave))),
      ),
    ];
  }
  final dias = <(String, String, List<(int, Map<String, dynamic>)>)>[];
  for (var i = 0; i < items.length; i++) {
    final it = items[i];
    final dia = aTexto(it['dia']);
    if (dias.isNotEmpty && dias.last.$1 == dia) {
      dias.last.$3.add((i, it));
    } else {
      dias.add((dia, aTexto(it['dia_titulo']), [(i, it)]));
    }
  }
  return [
    for (var g = 0; g < dias.length; g++) ...[
      Padding(
        padding: EdgeInsets.fromLTRB(4, g == 0 ? 0 : 16, 4, 7),
        child: Text(dias[g].$2, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.oscuro(cobSuave))),
      ),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(color: pal.claro(cobFondo), borderRadius: BorderRadius.circular(14)),
        child: Column(
          children: [
            for (var k = 0; k < dias[g].$3.length; k++) ...[
              if (k > 0) Divider(height: 1, thickness: 1, color: pal.claro(cobLinea)),
              _FilaDeHistoria(
                key: ValueKey('hist_fila_${dias[g].$3[k].$1}'),
                it: dias[g].$3[k].$2,
                alAbrirCobro: alAbrirCobro,
              ),
            ],
          ],
        ),
      ),
    ],
  ];
}

/// Una línea de la historia. Un cobro de CxC2 y la factura de un pedido traen su `proceso` (19 nov 2026, el usuario: «que al
/// darle a cada cobro me muestre el proceso de cada cobro… igual con la factura, el proceso hasta su entrega y quién aprobó el
/// pasito»): tocar «Ver el proceso» lo despliega debajo, y si la línea corresponde a un cobro (`cobro_id > 0`) con
/// [alAbrirCobro], tocar el cobro o su pastilla «Ver ficha del cobro» abre directamente la ficha del cobro.
class _FilaDeHistoria extends StatefulWidget {
  const _FilaDeHistoria({super.key, required this.it, this.alAbrirCobro});

  final Map<String, dynamic> it;
  final void Function(int cobroId)? alAbrirCobro;

  @override
  State<_FilaDeHistoria> createState() => _FilaDeHistoriaState();
}

class _FilaDeHistoriaState extends State<_FilaDeHistoria> {
  bool _abierto = false;

  Map<String, dynamic> get it => widget.it;

  /// El icono y su círculo por clase, como la web (`HIST_ICONO`, `.cob-hist-fila[data-clase]`).
  static (IconData, Color, Color) _icono(String clase) => switch (clase) {
        'factura' => (Icons.receipt_long_rounded, cobAzulT, cobAzul),
        'pago' || 'abono' => (Icons.check_rounded, cobVerdeT, cobVerde),
        'nota_credito' => (Icons.description_outlined, cobVerdeT, cobVerde),
        'descuento_cxc2' || 'descuento_recuperado' => (Icons.sell_outlined, cobVerdeT, cobVerde),
        'descuento_perdido' => (Icons.sell_outlined, cobRojoT, cobRojo),
        'devolucion_dinero' => (Icons.undo_rounded, cobRojoT, cobRojo),
        'cobro_pendiente' => (Icons.schedule_rounded, cobAmbarT, cobAmbar),
        'devolucion' => (Icons.shopping_bag_outlined, const Color(0xFFEEF1F5), cobSuave),
        _ => (Icons.info_outline_rounded, const Color(0xFFEEF1F5), cobSuave),
      };

  @override
  Widget build(BuildContext context) {
    final clase = aTexto(it['clase']);
    final signo = aInt(it['signo']);
    final monto = aNum(it['monto']).abs();
    final saldo = it['saldo'] == null ? null : aNum(it['saldo']);
    final hora = aTexto(it['hora']);
    final cashea = it['cashea'] == true;
    final cobroId = aInt(it['cobro_id']);
    final puedeAbrirCobro = cobroId > 0 && widget.alAbrirCobro != null;
    final (icono, fondo, color) = _icono(clase);
    final colorMonto = signo < 0 ? cobVerde : (signo > 0 ? cobRojo : (clase == 'factura' ? cobTinta : cobSuave));
    final suave = TextStyle(fontSize: 12.5, height: 1.45, color: pal.oscuro(cobSuave));
    final lineas = [aTexto(it['detalle']), aTexto(it['quien'])].where((x) => x.isNotEmpty);
    final extra = aTexto(it['extra']);
    final estado = aTexto(it['estado']);
    final proceso = aListaDeMapas(it['proceso']);
    final deQue = clase == 'factura'
        ? 'del pedido'
        : (clase == 'descuento_cxc2' || aTexto(it['titulo']).startsWith('Descuento') ? 'del descuento' : 'del cobro');
    final fila = Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Cashea con su C en amarillo: es la marca y no cambia de noche.
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: cashea ? czAmarillo : pal.claro(fondo)),
            child: cashea
                ? const CMiniCashea(tamano: 20)
                : Icon(icono, size: 17, color: pal.oscuro(color)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 8,
                  children: [
                    Text(aTexto(it['titulo']), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, height: 1.3, color: pal.oscuro(cobTinta))),
                    if (hora.isNotEmpty) Text(hora, style: TextStyle(fontSize: 12, height: 1.5, color: pal.oscuro(cobSuave))),
                    if (cobroId > 0)
                      Text(
                        '#$cobroId',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          height: 1.5,
                          color: pal.oscuro(cobAzul),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
                for (final l in lineas) Text(l, style: suave),
                if (extra.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(extra, style: TextStyle(fontSize: 12.5, height: 1.45, color: pal.oscuro(cobTexto))),
                  ),
                if (estado.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 5),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 1),
                    decoration: BoxDecoration(color: pal.claro(cobAmbarT), borderRadius: BorderRadius.circular(999)),
                    child: Text(estado, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.5, color: pal.oscuro(cobAmbar))),
                  ),
                if (proceso.isNotEmpty || puedeAbrirCobro)
                  Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (puedeAbrirCobro)
                          Semantics(
                            button: true,
                            label: 'Ver ficha del cobro #$cobroId',
                            child: InkWell(
                              key: ValueKey('hist_ver_cobro_$cobroId'),
                              borderRadius: BorderRadius.circular(999),
                              onTap: () => widget.alAbrirCobro!(cobroId),
                              child: Container(
                                constraints: const BoxConstraints(minHeight: 32),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: pal.claro(cobAzulT),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.open_in_new_rounded, size: 13.5, color: pal.oscuro(cobAzul)),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        'Ver ficha del cobro',
                                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(cobAzul)),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        if (proceso.isNotEmpty)
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => setState(() => _abierto = !_abierto),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      _abierto ? 'Ocultar el proceso' : 'Ver el proceso $deQue',
                                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.oscuro(cobAzul)),
                                    ),
                                  ),
                                  AnimatedRotation(
                                    turns: _abierto ? 0.25 : 0,
                                    duration: const Duration(milliseconds: 200),
                                    curve: Curves.easeOutCubic,
                                    child: Icon(Icons.chevron_right_rounded, size: 17, color: pal.oscuro(cobAzul)),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (monto > 0.004)
                Text(
                  '${signo < 0 ? '−' : (signo > 0 ? '+' : '')}${cobUsd(monto)}',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: signo == 0 && clase != 'factura' ? FontWeight.w600 : FontWeight.w700,
                    color: pal.oscuro(colorMonto),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              if (saldo != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: saldo <= 0.005
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.check_rounded, size: 14, color: pal.oscuro(cobVerde)),
                            const SizedBox(width: 3),
                            Text('Pagada', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.oscuro(cobVerde))),
                          ],
                        )
                      : Text('Queda ${cobUsd(saldo)}',
                          style: TextStyle(fontSize: 12, color: pal.oscuro(cobSuave), fontFeatures: const [FontFeature.tabularFigures()])),
                ),
            ],
          ),
        ],
      ),
    );
    if (proceso.isEmpty && !puedeAbrirCobro) return fila;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: proceso.isNotEmpty ? _abierto : null,
          child: InkWell(
            key: const ValueKey('hist_proceso'),
            borderRadius: BorderRadius.circular(10),
            onTap: puedeAbrirCobro
                ? () => widget.alAbrirCobro!(cobroId)
                : () => setState(() => _abierto = !_abierto),
            child: fila,
          ),
        ),
        if (proceso.isNotEmpty)
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _abierto
                ? Padding(
                    // Debajo del texto de la línea, no del icono.
                    padding: const EdgeInsets.only(left: 44, bottom: 14),
                    child: Column(children: [for (var i = 0; i < proceso.length; i++) _Paso(p: proceso[i], ultimo: i == proceso.length - 1)]),
                  )
                : const SizedBox(width: double.infinity),
          ),
      ],
    );
  }
}
