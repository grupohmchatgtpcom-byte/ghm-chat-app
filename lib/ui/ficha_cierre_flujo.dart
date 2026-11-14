import 'package:flutter/material.dart';

import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import 'abrir_archivo.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;

// La ficha «Cierre del flujo de caja» en el chat (app 0.9.39, 14 nov 2026), la `renderizarTarjetaCierreFlujo` de la web: el
// día del Flujo de Caja como quedó al cerrarlo (`App\Gastos\AvisoCierreFlujo::ficha`). Sale por las Reglas de notificación
// (eventos `cierre_flujo.cerrado` y `.revertido`) desde que el cierre es obligatorio (13 nov 2026). Todo viene ya escrito
// en el snapshot («Bs 1.500.000,00»): aquí solo se acomoda. En el hilo de comentarios llega la de hoy (`fichaActual`), con
// los movimientos que entraron después del cierre.

const _verde = Color(0xFF15803D);
const _rojo = Color(0xFFB91C1C);
const _ambar = Color(0xFFB45309);
const _teal = Color(0xFF0F766E);
const _oscuro = Color(0xFF0F172A);
const _letra = Color(0xFF1E293B);
const _gris = Color(0xFF64748B);
const _raya = Color(0xFFEEF2F7);
const _cifras = [FontFeature.tabularFigures()];

/// Cuántos movimientos se ven antes de «Ver los N restantes», como la web.
const movimientosALaVista = 5;

/// «Bs 1.500,00» → «1.500,00»: en la tabla de totales la moneda ya la dice la fila.
String _sinMoneda(String v) => v.replaceFirst(RegExp(r'^\s*(Bs\.?|\$|USD)\s*'), '').trim();

/// «0,00», «0» o vacío: lo que no se movió va en gris.
bool _esCero(String v) => RegExp(r'^[0.,\s]*$').hasMatch(_sinMoneda(v));

class TarjetaCierreFlujo extends StatefulWidget {
  const TarjetaCierreFlujo({super.key, required this.ficha, required this.c, required this.comentar});

  final FichaAccion ficha;
  final ContextoFicha c;
  final Widget comentar;

  @override
  State<TarjetaCierreFlujo> createState() => _TarjetaCierreFlujoState();
}

class _TarjetaCierreFlujoState extends State<TarjetaCierreFlujo> {
  bool _todos = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.ficha.snapshot;
    final revertido = aBool(s['revertido']) || txt(s, 'evento') == 'revertido';
    final cabecera = aColor(s['color_cab']) ?? (revertido ? _ambar : _teal);
    final titulo = txt(s, 'titulo').isEmpty ? 'Cierre del flujo de caja' : txt(s, 'titulo');
    final id = aInt(s['id']) > 0 ? aInt(s['id']) : widget.ficha.entidadId;
    final n = aInt(s['n']);
    final sub = [
      if (id > 0) 'Cierre #$id',
      if (txt(s, 'tasa').isNotEmpty) 'Tasa ${txt(s, 'tasa')} Bs/\$',
      '$n movimiento${n == 1 ? '' : 's'}',
    ].join(' · ');
    final canales = aListaDeMapas(s['canales']);
    final movs = aListaDeMapas(s['movimientos']);
    final posteriores = aListaDeMapas(s['posteriores']);
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final restantes = movs.length - movimientosALaVista;

    return CajaFicha(
      key: const ValueKey('ficha_cierre_flujo'),
      recortar: true,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // `.ccj-cab`.
          Container(
            color: cabecera,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Text(
              '${txt(s, 'emoji').isEmpty ? (revertido ? '⏪' : '🔒') : txt(s, 'emoji')} ${titulo.toUpperCase()}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.3),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Flujo de caja del día ${txt(s, 'fecha')}'.trim(),
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, height: 1.3, color: pal.oscuro(_oscuro)),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(sub, style: TextStyle(fontSize: 12, color: pal.oscuro(_gris), fontFeatures: _cifras)),
                ),
                if (revertido)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Sello('CIERRE REVERTIDO', tonoAmbar, key: const ValueKey('cierre_flujo_revertido')),
                  ),
                if (txt(s, 'motivo').isNotEmpty)
                  _Recuadro(
                    fondo: const Color(0xFFFFFBEB),
                    borde: const Color(0xFFFDE68A),
                    child: Text.rich(
                      TextSpan(children: [
                        const TextSpan(text: 'Motivo de la reapertura: ', style: TextStyle(fontWeight: FontWeight.w800)),
                        TextSpan(text: txt(s, 'motivo')),
                      ]),
                      style: TextStyle(fontSize: 12.5, height: 1.35, color: pal.oscuro(const Color(0xFF92400E))),
                    ),
                  ),
                _Totales(totales: aMapa(s['totales'])),
                if (canales.isNotEmpty) ...[
                  const _Seccion('Saldos finales por canal'),
                  for (final k in canales) _FilaCanal(k),
                ],
                if (movs.isNotEmpty) ...[
                  _Seccion('Movimientos del día (${movs.length})'),
                  for (final x in movs.take(movimientosALaVista)) _FilaMovimiento(x),
                  if (restantes > 0) ...[
                    AnimatedSize(
                      duration: quieto ? Duration.zero : const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: _todos
                          ? Column(children: [for (final x in movs.skip(movimientosALaVista)) _FilaMovimiento(x)])
                          : const SizedBox(width: double.infinity),
                    ),
                    TextButton(
                      key: const ValueKey('cierre_flujo_ver_mas'),
                      onPressed: () => setState(() => _todos = !_todos),
                      style: TextButton.styleFrom(
                        foregroundColor: pal.oscuro(azulPedido),
                        minimumSize: const Size(64, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        alignment: Alignment.centerLeft,
                      ),
                      // La letra en el texto: un `textStyle` del botón reemplaza entero el del tema y se pierde la Inter.
                      child: Text(
                        _todos ? 'Ver menos' : (restantes == 1 ? 'Ver 1 más' : 'Ver los $restantes restantes'),
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ],
                if (posteriores.isNotEmpty) ...[
                  _Seccion('Movimientos posteriores al cierre (${posteriores.length})', color: _ambar),
                  for (final x in posteriores) _FilaMovimiento(x, posterior: true),
                ],
                if (txt(s, 'observacion').isNotEmpty)
                  _Recuadro(
                    child: Text('📝 ${txt(s, 'observacion')}', style: TextStyle(fontSize: 12.5, height: 1.35, color: pal.oscuro(_letra))),
                  ),
                if (txt(s, 'soporte').isNotEmpty)
                  BotonFicha(
                    key: const ValueKey('cierre_flujo_soporte'),
                    texto: 'Abrir el soporte PDF',
                    etiqueta: 'Abrir el soporte PDF del cierre',
                    color: _teal,
                    alto: 44,
                    alTocar: () => abrirEnlace(context, urlDelSitio(txt(s, 'soporte'))),
                  ),
                if (txt(s, 'link').isNotEmpty)
                  BotonFicha(
                    key: const ValueKey('cierre_flujo_ver_flujo'),
                    texto: 'Ver en Flujo de Caja',
                    etiqueta: 'Ver este día en Flujo de Caja',
                    color: _teal,
                    claro: true,
                    alto: 44,
                    alTocar: () => abrirEnlace(context, urlDelSitio(txt(s, 'link'))),
                  ),
                // `.ccj-pie`: quién (en negrita) y cuándo.
                if (txt(s, 'quien').isNotEmpty || txt(s, 'cuando').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 9),
                    child: Text.rich(
                      TextSpan(children: [
                        if (txt(s, 'quien').isNotEmpty) ...[
                          TextSpan(text: txt(s, 'quien'), style: TextStyle(fontWeight: FontWeight.w700, color: pal.oscuro(_oscuro))),
                          if (txt(s, 'cuando').isNotEmpty) const TextSpan(text: ' · '),
                        ],
                        TextSpan(text: txt(s, 'cuando')),
                      ]),
                      style: TextStyle(fontSize: 12, height: 1.4, color: pal.oscuro(_gris)),
                    ),
                  ),
                widget.comentar,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// `.ccj-sec`: el nombre de un bloque, en mayúsculas pequeñas.
class _Seccion extends StatelessWidget {
  const _Seccion(this.texto, {this.color = _gris});

  final String texto;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 3),
      child: Semantics(
        header: true,
        child: Text(texto.toUpperCase(), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.3, color: pal.oscuro(color))),
      ),
    );
  }
}

class _Recuadro extends StatelessWidget {
  const _Recuadro({required this.child, this.fondo = const Color(0xFFF8FAFC), this.borde = const Color(0xFFE2E8F0)});

  final Widget child;
  final Color fondo;
  final Color borde;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.claro(borde))),
      child: child,
    );
  }
}

/// Lo que entró y salió en el día, en bolívares y en dólares: una tabla de dos por dos, la moneda en la fila.
class _Totales extends StatelessWidget {
  const _Totales({required this.totales});

  final Map<String, dynamic> totales;

  @override
  Widget build(BuildContext context) {
    final cab = TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.3, color: pal.oscuro(_gris));
    Widget valor(String v, Color color) {
      final cero = _esCero(v);
      return Expanded(
        child: Align(
          alignment: Alignment.centerRight,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              _sinMoneda(v).isEmpty ? '0,00' : _sinMoneda(v),
              maxLines: 1,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: cero ? FontWeight.w600 : FontWeight.w800,
                color: pal.oscuro(cero ? _gris : color),
                fontFeatures: _cifras,
              ),
            ),
          ),
        ),
      );
    }

    Widget fila(String moneda, String ingresos, String egresos, {bool raya = true}) => Container(
          padding: const EdgeInsets.symmetric(vertical: 5),
          decoration: BoxDecoration(border: raya ? Border(top: BorderSide(color: pal.claro(_raya))) : null),
          child: Row(
            children: [
              SizedBox(width: 38, child: Text(moneda, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(_letra)))),
              valor(ingresos, _verde),
              const SizedBox(width: 10),
              valor(egresos, _rojo),
            ],
          ),
        );

    return Container(
      key: const ValueKey('cierre_flujo_totales'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 4),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFF8FAFC)),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: pal.claro(const Color(0xFFE2E8F0))),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 38),
              Expanded(child: Text('INGRESOS', textAlign: TextAlign.right, style: cab)),
              const SizedBox(width: 10),
              Expanded(child: Text('EGRESOS', textAlign: TextAlign.right, style: cab)),
            ],
          ),
          const SizedBox(height: 2),
          fila('Bs', txt(totales, 'ingresos_bs'), txt(totales, 'egresos_bs'), raya: false),
          fila('USD', txt(totales, 'ingresos_usd'), txt(totales, 'egresos_usd')),
        ],
      ),
    );
  }
}

/// Un canal: su nombre, lo que se movió en el día (si se movió) y cómo quedó, en rojo si quedó en negativo.
class _FilaCanal extends StatelessWidget {
  const _FilaCanal(this.k);

  final Map<String, dynamic> k;

  @override
  Widget build(BuildContext context) {
    final negativo = aBool(k['negativo']);
    final n = aInt(k['n']);
    final movido = [
      if (n > 0) '$n mov.',
      if (!_esCero(txt(k, 'ingresos'))) '+${_sinMoneda(txt(k, 'ingresos'))}',
      if (!_esCero(txt(k, 'egresos'))) '−${_sinMoneda(txt(k, 'egresos'))}',
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.claro(_raya)))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(k, 'nombre'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.oscuro(_letra))),
                if (movido.isNotEmpty) Text(movido, style: TextStyle(fontSize: 11, color: pal.oscuro(_gris), fontFeatures: _cifras)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            txt(k, 'final'),
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: negativo ? pal.oscuro(_rojo) : pal.oscuro(_letra), fontFeatures: _cifras),
          ),
        ],
      ),
    );
  }
}

/// Un movimiento: la hora, qué fue y, debajo, cuánto (verde si entró, rojo si salió) con su tipo y su canal. Uno de
/// después del cierre va sobre ámbar claro.
class _FilaMovimiento extends StatelessWidget {
  const _FilaMovimiento(this.x, {this.posterior = false});

  final Map<String, dynamic> x;
  final bool posterior;

  @override
  Widget build(BuildContext context) {
    final entra = aBool(x['entra']);
    final que = txt(x, 'descripcion').isEmpty ? txt(x, 'tipo') : txt(x, 'descripcion');
    final datos = [txt(x, 'tipo'), txt(x, 'canal')].where((t) => t.isNotEmpty && t != que).join(' · ');
    return Container(
      padding: EdgeInsets.symmetric(vertical: 5, horizontal: posterior ? 6 : 0),
      decoration: BoxDecoration(
        color: posterior ? pal.claro(const Color(0xFFFFFBEB)) : null,
        border: Border(top: BorderSide(color: pal.claro(_raya))),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Crece con la letra del teléfono: a 42 fijos, al 130 % «16:20» se partía en «16:2» y «0».
          SizedBox(
            width: MediaQuery.textScalerOf(context).scale(42),
            child: Text(
              txt(x, 'hora').isEmpty ? '—' : txt(x, 'hora'),
              softWrap: false,
              style: TextStyle(fontSize: 11.5, color: pal.oscuro(_gris), fontFeatures: _cifras),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(que, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.3, color: pal.oscuro(_letra))),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text: '${entra ? '+' : '−'} ${txt(x, 'monto')}',
                      style: TextStyle(fontWeight: FontWeight.w800, color: pal.oscuro(entra ? _verde : _rojo)),
                    ),
                    if (datos.isNotEmpty) TextSpan(text: ' · $datos', style: TextStyle(color: pal.oscuro(_gris))),
                  ]),
                  style: const TextStyle(fontSize: 11.5, height: 1.35, fontFeatures: _cifras),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
