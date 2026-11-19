import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../api/api.dart';
import '../config.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';

// Las transferencias de stock en la app (0.9.44, 19 nov 2026, contrato de «sistema normal»): en el Proceso de facturación
// salen junto a los pedidos con su etiqueta cian, su hoja es un boleto (de dónde sale y a dónde llega) y su ficha del chat es
// ese boleto en pequeño. Son `rutaTr`, `boletoHtml` y `tarjetaTraslado` de `chat/proceso.blade.php` y
// `renderizarTarjetaTraslado` de `chat/index.blade.php`: si allí cambian, se cambian aquí. El cian es el de los traslados en
// todo el sistema; nunca se pinta un traslado con el `tipo` de un pedido (saldría como POP o «0 al cliente»).

/// El cian de los traslados (`.pf-chip.tr`, el `--trf` de la ficha del chat).
const cianTraslado = Color(0xFF0E7490);
const _veloTraslado = Color(0xFFCFFAFE);

/// «🔁 Transferencia»: lo que dice de un vistazo que no es un pedido.
class ChipTraslado extends StatelessWidget {
  const ChipTraslado({super.key, this.grande = false});

  final bool grande;

  @override
  Widget build(BuildContext context) => Pastilla('🔁 Transferencia', fondo: _veloTraslado, letra: cianTraslado, grande: grande);
}

/// La flecha punteada de «sale de → llega a» (`FLECHA_TR` de la web, dibujada en 44 × 24 y escalada al tamaño pedido).
class FlechaTraslado extends StatelessWidget {
  const FlechaTraslado({super.key, this.ancho = 44, this.alto = 24, this.color});

  final double ancho;
  final double alto;

  /// Si no se da, el cian de los traslados.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(child: CustomPaint(size: Size(ancho, alto), painter: _Flecha(pal.oscuro(color ?? cianTraslado))));
  }
}

class _Flecha extends CustomPainter {
  _Flecha(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 44;
    final sy = size.height / 24;
    final p = Paint()
      ..color = color
      ..strokeWidth = (2 * math.min(sx, sy)).clamp(1.4, 2.0).toDouble()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // `M3 12h36` con `stroke-dasharray="3 4"`, y la punta `M33 6l7 6-7 6`.
    for (double x = 3; x < 39; x += 7) {
      canvas.drawLine(Offset(x * sx, 12 * sy), Offset(math.min(x + 3, 39) * sx, 12 * sy), p);
    }
    canvas.drawPath(Path()..moveTo(33 * sx, 6 * sy)..lineTo(40 * sx, 12 * sy)..lineTo(33 * sx, 18 * sy), p);
  }

  @override
  bool shouldRepaint(_Flecha viejo) => viejo.color != color;
}

/// «Origen → Destino» de la fila del Proceso (`rutaTr`): los dos nombres en negrita con la flecha en medio. Un nombre largo
/// baja de línea; nunca se corta.
class RutaDeTraslado extends StatelessWidget {
  const RutaDeTraslado({super.key, required this.origen, required this.destino});

  final String origen;
  final String destino;

  @override
  Widget build(BuildContext context) {
    final estilo = TextStyle(fontSize: 15, fontWeight: FontWeight.w800, height: 1.25, color: pal.tinta);
    return Semantics(
      label: 'De ${origen.isEmpty ? 'sin origen' : origen} a ${destino.isEmpty ? 'sin destino' : destino}',
      excludeSemantics: true,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 2,
        children: [
          Text(origen.isEmpty ? '—' : origen, style: estilo),
          const FlechaTraslado(ancho: 22, alto: 14),
          Text(destino.isEmpty ? '—' : destino, style: estilo),
        ],
      ),
    );
  }
}

/// El boleto de la hoja (`boletoHtml`): de dónde sale y a dónde llega con cómo cuenta cada una y, tras el corte, quién lo
/// pidió y su valor al P1. [d] es el detalle (`EnElProceso::detalle`); [fondo], el de la pantalla, que es el de las muescas.
class BoletoTraslado extends StatelessWidget {
  const BoletoTraslado({super.key, required this.d, required this.fondo});

  final Map<String, dynamic> d;
  final Color fondo;

  @override
  Widget build(BuildContext context) {
    final origen = aMapa(d['origen']);
    final destino = aMapa(d['destino']);
    final folio = txt(d, 'folio');
    return Semantics(
      container: true,
      label: 'Transferencia $folio',
      child: Container(
        key: const ValueKey('tr_boleto'),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: Row(
                children: [
                  const ChipTraslado(),
                  const Spacer(),
                  Text(folio, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
              child: Row(
                children: [
                  Expanded(child: _Parada(etiqueta: 'Sale de', nombre: txt(origen, 'nombre'), como: txt(origen, 'como'))),
                  const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: FlechaTraslado()),
                  Expanded(child: _Parada(etiqueta: 'Llega a', nombre: txt(destino, 'nombre'), como: txt(destino, 'como'), derecha: true)),
                ],
              ),
            ),
            CorteDeBoleto(fondo: fondo),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Etiqueta('Pidió'),
                        Text(txt(d, 'solicitante').isEmpty ? '—' : txt(d, 'solicitante'), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                        if (txt(d, 'pedido').isNotEmpty) Text(txt(d, 'pedido'), style: TextStyle(fontSize: 12.5, color: pal.gris)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _Etiqueta('Valor al P1'),
                      Text(
                        usd(d['total']),
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Parada extends StatelessWidget {
  const _Parada({required this.etiqueta, required this.nombre, required this.como, this.derecha = false});

  final String etiqueta;
  final String nombre;
  final String como;
  final bool derecha;

  @override
  Widget build(BuildContext context) {
    final alineado = derecha ? TextAlign.right : TextAlign.left;
    return Column(
      crossAxisAlignment: derecha ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        _Etiqueta(etiqueta),
        const SizedBox(height: 2),
        Text(nombre.isEmpty ? '—' : nombre, textAlign: alineado, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.2, letterSpacing: -0.17, color: pal.tinta)),
        if (como.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(como, textAlign: alineado, style: TextStyle(fontSize: 12, color: pal.gris))),
      ],
    );
  }
}

class _Etiqueta extends StatelessWidget {
  const _Etiqueta(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Text(texto, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris));
}

/// El corte de un boleto: una raya discontinua con una muesca a cada lado, del color de lo que hay debajo ([fondo]).
class CorteDeBoleto extends StatelessWidget {
  const CorteDeBoleto({super.key, required this.fondo});

  final Color fondo;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(height: 20, width: double.infinity, child: CustomPaint(painter: _Corte(fondo: fondo, borde: pal.borde, raya: pal.claro(grisClaro)))),
    );
  }
}

class _Corte extends CustomPainter {
  _Corte({required this.fondo, required this.borde, required this.raya});

  final Color fondo;
  final Color borde;
  final Color raya;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final linea = Paint()
      ..color = raya
      ..strokeWidth = 1.5;
    for (double x = 14; x < size.width - 14; x += 9) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 5, size.width - 14), y), linea);
    }
    // Las muescas: un círculo del color de debajo sobre el borde de la tarjeta (que va 1 px por fuera de esto), y el borde
    // solo en su mitad de dentro.
    const r = 10.0;
    final relleno = Paint()..color = fondo;
    final contorno = Paint()
      ..color = borde
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final (cx, desde) in [(-1.0, -math.pi / 2), (size.width + 1, math.pi / 2)]) {
      canvas.drawCircle(Offset(cx, y), r, relleno);
      canvas.drawArc(Rect.fromCircle(center: Offset(cx, y), radius: r), desde, math.pi, false, contorno);
    }
  }

  @override
  bool shouldRepaint(_Corte viejo) => viejo.fondo != fondo || viejo.borde != borde || viejo.raya != raya;
}

/// Una raya discontinua de lado a lado (`.trf-corte` de la ficha del chat): separa lo que pasó de lo que lleva.
class RayaDiscontinua extends StatelessWidget {
  const RayaDiscontinua({super.key});

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(child: SizedBox(height: 2, width: double.infinity, child: CustomPaint(painter: _Raya(pal.claro(grisClaro)))));
  }
}

class _Raya extends CustomPainter {
  _Raya(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    for (double x = 0; x < size.width; x += 9) {
      canvas.drawLine(Offset(x, size.height / 2), Offset(math.min(x + 5, size.width), size.height / 2), p);
    }
  }

  @override
  bool shouldRepaint(_Raya viejo) => viejo.color != color;
}

/// La factura del traslado con el token del teléfono: la ruta de la app `formatos/{tipo}/{id}/pdf` sirve el conteo y,
/// desde el 19 nov 2026, el traslado (a quien lo ve en el Proceso: también el almacén y el chofer). Es la misma
/// `factura_url` de las filas, del detalle y de la ficha, que es de la web y va con sesión.
String urlFacturaTraslado(int id) => '$apiBase/formatos/traslado/$id/pdf';

/// Lo que se dice si la factura no se pudo bajar. Un servidor de antes no la sirve con el token (404).
String errorDeFacturaTraslado(ApiError e) {
  if (e.sinRed) return '${e.avisoCorto}: la factura no se pudo bajar.';
  if (e.status == 404) return 'La factura del traslado todavía no se puede abrir desde la app.';
  if (e.status == 403) return 'No tienes permiso para ver la factura de este traslado.';
  return e.mensaje;
}

/// La factura del traslado en la app de PDF del teléfono. Es lo único que facturación hace con un traslado: «lo más que
/// puede hacer es ver la factura para imprimirla» (el usuario).
Future<void> abrirFacturaTraslado(BuildContext context, Api api, {required int id, required String folio}) async {
  final mensajero = ScaffoldMessenger.of(context);
  void decir(String t) => mensajero.showSnackBar(SnackBar(content: Text(t)));
  try {
    final dir = await getTemporaryDirectory();
    final nombre = 'Traslado-${(folio.isEmpty ? '$id' : folio).replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '-')}.pdf';
    final f = await api.descargar(urlFacturaTraslado(id), File('${dir.path}/$nombre'));
    final r = await OpenFilex.open(f.path, type: 'application/pdf');
    if (r.type == ResultType.noAppToOpen) {
      decir('No hay en el teléfono una app que abra PDF.');
    } else if (r.type != ResultType.done) {
      decir(r.message.isEmpty ? 'No se pudo abrir el PDF.' : r.message);
    }
  } on ApiError catch (e) {
    decir(errorDeFacturaTraslado(e));
  } catch (_) {
    decir('No se pudo abrir la factura.');
  }
}
