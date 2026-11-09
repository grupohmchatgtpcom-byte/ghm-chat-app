import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../api/ritmo.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha, escribirleA;
import 'foto_producto.dart';

// «Cambio de negociación» (app 0.9.17, 4 nov 2026): la ficha del chat y las piezas que comparte con la herramienta del ⊞
// (`pantallas/cambio_negociacion.dart`). Es la de la web (`public/chat-negociacion.js`): el cliente, la factura con sus
// primeros productos, el antes → después, el descuento, el motivo y los pasos. El estado de HOY, los pasos y los botones
// de quien mira salen SIEMPRE de `cambios-negociacion/api/estados` (una petición para todas las que se ven): la foto de la
// ficha es de cuando se publicó, y las viejas no traen el descuento. Las reglas de quién puede qué están en el servidor
// (`App\Negociacion\Flujo`); aquí solo se pinta lo que llega.

// ── Colores (los `--n-*` de la web) ──

Color get negTinta => pal.tinta;
Color get negTexto => pal.oscuro(const Color(0xFF334155));
Color get negSuave => pal.oscuro(const Color(0xFF556274));
Color get negLinea => pal.claro(const Color(0xFFE2E7EF));
Color get negLinea2 => pal.claro(const Color(0xFFCFD7E3));
Color get negFondo => pal.claro(const Color(0xFFF4F6FA));
Color get negAzul => pal.oscuro(const Color(0xFF00286A));
Color get negAzulT => pal.claro(const Color(0xFFE9EFF9));
Color get negAmbar => pal.oscuro(const Color(0xFF93540A));
Color get negAmbarT => pal.claro(const Color(0xFFFFF4E2));
Color get negRojo => pal.oscuro(const Color(0xFFB42318));
Color get negRojoT => pal.claro(const Color(0xFFFDEEED));
Color get negVerde => pal.oscuro(const Color(0xFF13753C));
Color get negVerdeT => pal.claro(const Color(0xFFE7F6ED));

/// La moneda de una negociación: Divisa violeta y BCV petróleo, los del cobro del chat y de CxC2 (`Negociacion::COLORES`).
(Color letra, Color fondo) tonoDeMoneda(String moneda) => switch (moneda) {
      'divisa' => (pal.oscuro(const Color(0xFF5B21B6)), pal.claro(const Color(0xFFF1EBFE))),
      'bcv' => (pal.oscuro(const Color(0xFF0B5D6E)), pal.claro(const Color(0xFFE3F2F5))),
      _ => (negSuave, negFondo),
    };

/// Un color `#rrggbb` del servidor (el del estado), o [otro] si no se entiende.
Color colorDeHex(String hex, Color otro) {
  final h = hex.trim().replaceFirst('#', '');
  final v = h.length == 6 ? int.tryParse(h, radix: 16) : null;
  return v == null ? otro : Color(0xFF000000 | v);
}

// ── Textos ──

const _meses = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];

/// «4 nov», con el año si no es este (`fecha` de la web).
String fechaNeg(String s) {
  final d = DateTime.tryParse(s.trim().replaceFirst(' ', 'T'));
  if (d == null) return s.trim();
  return '${d.day} ${_meses[d.month - 1]}${d.year != DateTime.now().year ? ' ${d.year}' : ''}';
}

/// «4 nov, 9:04 a. m.».
String fechaHoraNeg(String s) {
  final d = DateTime.tryParse(s.trim().replaceFirst(' ', 'T'));
  if (d == null) return s.trim();
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${fechaNeg(s)}, $h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'a. m.' : 'p. m.'}';
}

/// En minúsculas y sin acentos, para buscar («Crédito» = «credito»), como `sinAcentos` de la web.
String sinAcentosNeg(String t) {
  const de = 'áàäâéèëêíìïîóòöôúùüûñç';
  const a = 'aaaaeeeeiiiioooouuuunc';
  final s = t.toLowerCase();
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    final i = de.indexOf(ch);
    b.write(i >= 0 ? a[i] : ch);
  }
  return b.toString();
}

/// «12,5 %»: hasta dos decimales, sin ceros de más (`pct` de la web).
String pctNeg(dynamic n) {
  var t = aNum(n).toStringAsFixed(2);
  t = t.replaceFirst(RegExp(r'\.?0+$'), '');
  return '${t.replaceFirst('.', ',')} %';
}

// ── Piezas ──

/// La negociación en una pastilla: el punto y el nombre, del color de su moneda; sin negociación, en gris con borde.
class PastillaNegociacion extends StatelessWidget {
  const PastillaNegociacion(this.n, {super.key, this.grande = false});

  final Map<String, dynamic> n;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    final moneda = aTexto(n['moneda']);
    final vacia = aBool(n['vacia']) || moneda.isEmpty;
    final (letra, fondo) = vacia ? (negSuave, negFondo) : tonoDeMoneda(moneda);
    final nombre = aTexto(n['nombre']).trim().isEmpty ? 'Sin negociación' : aTexto(n['nombre']).trim();
    return Container(
      height: grande ? 32 : 28,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(999),
        border: vacia ? Border.all(color: negLinea2) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 7, height: 7, decoration: BoxDecoration(color: vacia ? negLinea2 : letra, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Flexible(
            child: Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: grande ? 13.5 : 12.5, fontWeight: FontWeight.w700, color: letra)),
          ),
        ],
      ),
    );
  }
}

/// De qué negociación a cuál: «Crédito · BCV → Contado · Divisa».
class CambioDeNegociacion extends StatelessWidget {
  const CambioDeNegociacion({super.key, required this.antes, required this.nueva, this.grande = false});

  final Map<String, dynamic> antes;
  final Map<String, dynamic> nueva;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'De ${aTexto(antes['nombre']).isEmpty ? 'sin negociación' : aTexto(antes['nombre'])} a ${aTexto(nueva['nombre'])}',
      excludeSemantics: true,
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          PastillaNegociacion(antes, grande: grande),
          Icon(Icons.arrow_forward_rounded, size: 16, color: negSuave),
          PastillaNegociacion(nueva, grande: grande),
        ],
      ),
    );
  }
}

/// El estado de la solicitud, con los colores que manda el servidor (`estado_color` sobre `estado_fondo`).
class EstadoNegociacion extends StatelessWidget {
  const EstadoNegociacion(this.e, {super.key});

  final Map<String, dynamic> e;

  @override
  Widget build(BuildContext context) {
    final fondo = pal.claro(colorDeHex(aTexto(e['estado_fondo']), const Color(0xFFF2F4F7)));
    final letra = pal.oscuro(colorDeHex(aTexto(e['estado_color']), const Color(0xFF475467)));
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(999)),
      child: Text(aTexto(e['estado_label']), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: letra)),
    );
  }
}

/// Qué descuento lleva la factura, en % y en $ (Marcos, 4 nov 2026): el total arriba y, debajo, de qué se compone. El
/// Desc.2 de pronto pago no es rebaja de la factura: con solo él, el total dice «Sin rebaja en la factura».
class BloqueDescuentoNegociacion extends StatelessWidget {
  const BloqueDescuentoNegociacion(this.d, {super.key});

  final Map<String, dynamic> d;

  @override
  Widget build(BuildContext context) {
    if (d.isEmpty) return const SizedBox.shrink();
    final items = aListaDeMapas(d['items']);
    final rebaja = items.where((i) => aTexto(i['clave']) != 'desc2').toList();
    final valor = items.isEmpty ? 'Sin descuento' : (rebaja.isEmpty ? 'Sin rebaja en la factura' : '${pctNeg(d['total_pct'])} · ${usd(d['total_usd'])}');
    final conValor = items.isNotEmpty && rebaja.isNotEmpty;
    return Container(
      key: const ValueKey('neg_descuento'),
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(11), border: Border.all(color: negLinea)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('Descuento', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: negSuave)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  valor,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: conValor ? FontWeight.w800 : FontWeight.w500,
                    color: conValor ? negTinta : negSuave,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          for (final i in items)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: aTexto(i['nombre'])),
                        if (aTexto(i['nota']).isNotEmpty) TextSpan(text: ' (${aTexto(i['nota'])})', style: TextStyle(fontSize: 11.5, color: negSuave)),
                      ]),
                      style: TextStyle(fontSize: 12.5, color: negTexto),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('${pctNeg(i['pct'])} · ${usd(i['usd'])}',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: negTexto, fontFeatures: const [FontFeature.tabularFigures()])),
                ],
              ),
            ),
          if (aNum(d['del_dia_pct']) > 0)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text('El día de la venta, esa negociación permitía hasta ${pctNeg(d['del_dia_pct'])}', style: TextStyle(fontSize: 12, color: negSuave)),
            ),
        ],
      ),
    );
  }
}

/// Los pasos de la solicitud: el punto lleno con ✓ (hecho), rojo con ✕ (rechazo) o vacío (falta). En la ficha, del que lo
/// hizo solo el nombre; en la hoja ([completo]), el nombre entero y también la nota de quien la pidió.
class PasosNegociacion extends StatelessWidget {
  const PasosNegociacion(this.pasos, {super.key, this.completo = false});

  final List<Map<String, dynamic>> pasos;
  final bool completo;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < pasos.length; i++) _paso(pasos[i], ultimo: i == pasos.length - 1),
      ],
    );
  }

  Widget _paso(Map<String, dynamic> p, {required bool ultimo}) {
    final hecho = aBool(p['hecho']);
    final mal = aBool(p['mal']);
    final quien = aTexto(p['quien']).trim();
    final nota = aTexto(p['nota']).trim();
    final verNota = hecho && nota.isNotEmpty && (completo || aTexto(p['clave']) != 'solicitada');
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 18,
            child: Column(
              children: [
                Container(
                  width: 18,
                  height: 18,
                  margin: const EdgeInsets.only(top: 1),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: hecho ? (mal ? negRojo : negTinta) : pal.tarjeta,
                    border: hecho ? null : Border.all(color: negLinea2, width: 2),
                  ),
                  child: hecho ? Icon(mal ? Icons.close_rounded : Icons.check_rounded, size: 12, color: pal.tarjeta) : null,
                ),
                if (!ultimo) Expanded(child: Container(width: 2, color: negLinea)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: ultimo ? 0 : 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(aTexto(p['t']), style: TextStyle(fontSize: 13, fontWeight: hecho ? FontWeight.w700 : FontWeight.w600, color: hecho ? negTinta : negSuave)),
                  if (hecho && quien.isNotEmpty)
                    Text('${completo ? quien : quien.split(' ').first} · ${fechaHoraNeg(aTexto(p['cuando']))}', style: TextStyle(fontSize: 12, color: negSuave)),
                  if (verNota)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text('«$nota»', style: TextStyle(fontSize: 12.5, color: negTexto, height: 1.35)),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Un botón de la ficha: el principal (azul), el de peligro (rojo claro) o el de al lado (claro, con borde).
class BotonNegociacion extends StatelessWidget {
  const BotonNegociacion({super.key, required this.texto, required this.icono, required this.alTocar, this.estilo = 'segundo', this.grande = false});

  final String texto;
  final IconData icono;
  final VoidCallback? alTocar;
  final String estilo;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    final (fondo, letra, borde) = switch (estilo) {
      'principal' => (negAzul, pal.tarjeta, null),
      'peligro' => (negRojoT, negRojo, null),
      _ => (negFondo, negAzul, negLinea),
    };
    return Material(
      color: fondo,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(grande ? 14 : 11), side: borde == null ? BorderSide.none : BorderSide(color: borde)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: alTocar,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: grande ? 50 : 40),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icono, size: 17, color: letra),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: grande ? 15 : 13.5, fontWeight: FontWeight.w700, color: letra)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── El estado de hoy de cada ficha ──

/// Lo último que dijo el servidor de cada solicitud: una petición para todas las fichas que se ven y lo de hace menos de
/// 20 segundos no se vuelve a pedir, como la web (`FRESCOS`) y la ficha del cobro.
class EstadosNegociacion {
  EstadosNegociacion._();

  static final _frescos = <int, ({DateTime cuando, Map<String, dynamic> e})>{};
  static final _pedidos = <int>{};
  static final _avisar = StreamController<void>.broadcast();
  static Timer? _espera;
  static Api? _api;

  static Stream<void> get cambios => _avisar.stream;

  static Map<String, dynamic>? de(int id) => _frescos[id]?.e;

  /// Lo que contestó una acción (`estado` de `aprobar`/`procesar`/`rechazar`): se pinta ya, sin volver a pedirlo.
  static void poner(int id, Map<String, dynamic> e) {
    _frescos[id] = (cuando: DateTime.now(), e: e);
    _avisar.add(null);
  }

  static void pedir(Api api, int id, {bool forzar = false}) {
    if (id <= 0) return;
    final f = _frescos[id];
    if (!forzar && f != null && DateTime.now().difference(f.cuando) < const Duration(seconds: 20)) return;
    _api = api;
    _pedidos.add(id);
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 350), _refrescar);
  }

  static Future<void> _refrescar() async {
    final api = _api;
    if (api == null || _pedidos.isEmpty) return;
    final ids = _pedidos.take(60).toList();
    _pedidos.removeAll(ids);
    try {
      final r = exigirExito(await api.get('/cambios-negociacion/api/estados', query: {'ids': ids.join(',')}));
      final estados = aMapa(r['estados']);
      final ahora = DateTime.now();
      for (final id in ids) {
        final e = estados['$id'];
        if (e is Map<String, dynamic>) _frescos[id] = (cuando: ahora, e: e);
      }
      _avisar.add(null);
    } on ApiError {
      // La ficha se queda como llegó; el minuto siguiente lo intenta otra vez.
    }
  }

  /// Para las pruebas: cada una empieza sin nada guardado.
  static void olvidar() {
    _frescos.clear();
    _pedidos.clear();
    _espera?.cancel();
  }
}

// ── La ficha ──

class TarjetaCambioNegociacion extends StatefulWidget {
  const TarjetaCambioNegociacion({super.key, required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  State<TarjetaCambioNegociacion> createState() => _TarjetaCambioNegociacionState();
}

class _TarjetaCambioNegociacionState extends State<TarjetaCambioNegociacion> {
  StreamSubscription<void>? _escucha;
  Timer? _cada;

  int get _id => widget.ficha.entidadId > 0 ? widget.ficha.entidadId : aInt(widget.ficha.snapshot['id']);

  @override
  void initState() {
    super.initState();
    _escucha = EstadosNegociacion.cambios.listen((_) {
      if (mounted) setState(() {});
    });
    EstadosNegociacion.pedir(widget.c.api, _id);
    // Cada 2 min (9 nov 2026; antes 1 por ficha) y solo con la app a la vista.
    _cada = Timer.periodic(const Duration(minutes: 2), (_) {
      if (Ritmo.instancia.puedePedir) EstadosNegociacion.pedir(widget.c.api, _id);
    });
  }

  @override
  void dispose() {
    _escucha?.cancel();
    _cada?.cancel();
    super.dispose();
  }

  Future<void> _accion(Map<String, dynamic> a) async {
    final r = await pedirNotaNegociacion(context, api: widget.c.api, id: _id, accion: a);
    if (r == null || !mounted) return;
    final e = aMapa(r['estado']);
    if (e.isNotEmpty) EstadosNegociacion.poner(_id, e);
    avisoCorto(context, aTexto(r['msg']).isEmpty ? 'Listo.' : aTexto(r['msg']));
    widget.c.alCambiar?.call();
  }

  @override
  Widget build(BuildContext context) {
    final id = _id;
    final s = widget.ficha.snapshot;
    final e = EstadosNegociacion.de(id);
    if (e != null && e['existe'] == false) {
      return _caja([
        _Cabecera(id: id),
        Text('Ya no puedes ver esta solicitud.', style: TextStyle(fontSize: 13, color: negSuave)),
      ]);
    }
    final f = aMapa(s['factura']);
    final est = e ?? s;
    final lineas = aListaDeMapas(f['lineas']);
    final pasos = aListaDeMapas(e != null && e['pasos'] != null ? e['pasos'] : s['pasos']);
    final sol = aMapa(s['solicitante']);
    final descuento = aMapa(e != null && e['descuento'] != null ? e['descuento'] : f['descuento']);
    final acciones = e == null ? const <Map<String, dynamic>>[] : aListaDeMapas(e['acciones']);
    final motivo = aTexto(s['motivo']).trim();
    final masLineas = aInt(f['mas_lineas']);
    final cabFactura = [
      if (aTexto(f['ubicacion']).isNotEmpty) aTexto(f['ubicacion']),
      if (aTexto(f['fecha']).isNotEmpty) fechaNeg(aTexto(f['fecha'])),
    ];
    return _caja([
      _Cabecera(id: id),
      Padding(padding: const EdgeInsets.only(top: 8, bottom: 6), child: Align(alignment: Alignment.centerLeft, child: EstadoNegociacion(est))),
      Text(aTexto(aMapa(s['cliente'])['nombre']), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.25, color: negTinta)),
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'Factura '),
            TextSpan(text: aTexto(f['numero']), style: TextStyle(fontWeight: FontWeight.w700, color: negTexto)),
            if (cabFactura.isNotEmpty) TextSpan(text: ' · ${cabFactura.join(' · ')}'),
          ]),
          style: TextStyle(fontSize: 13, color: negSuave),
        ),
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 16,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: [
          _Monto(etiqueta: 'Saldo', valor: usd(f['saldo'])),
          _Monto(etiqueta: 'Total', valor: usd(f['total'])),
          if (aInt(f['dias_vencida']) > 0) _SelloVencida(aInt(f['dias_vencida'])),
        ],
      ),
      const SizedBox(height: 8),
      CambioDeNegociacion(antes: aMapa(s['antes']), nueva: aMapa(s['nueva'])),
      if (descuento.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: BloqueDescuentoNegociacion(descuento)),
      if (motivo.isNotEmpty)
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: BoxDecoration(color: negFondo, borderRadius: BorderRadius.circular(10)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('«$motivo»', maxLines: 4, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.35, color: negTexto)),
              if (aTexto(sol['nombre']).isNotEmpty) Text(aTexto(sol['nombre']), style: TextStyle(fontSize: 12, color: negSuave)),
            ],
          ),
        ),
      if (lineas.isNotEmpty) ...[
        const SizedBox(height: 8),
        for (final l in lineas.take(4))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                FotoProducto(aTexto(l['imagen']), lado: 32, nombre: aTexto(l['producto'])),
                const SizedBox(width: 8),
                Expanded(child: Text(aTexto(l['producto']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: negTinta))),
                const SizedBox(width: 6),
                Text('× ${cantidad(l['cantidad'])}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: negTexto, fontFeatures: const [FontFeature.tabularFigures()])),
              ],
            ),
          ),
        if (masLineas > 0 || lineas.length > 4)
          Padding(
            padding: const EdgeInsets.only(left: 40, bottom: 2),
            child: Text(
              () {
                final n = masLineas + (lineas.length > 4 ? lineas.length - 4 : 0);
                return 'y $n ${n == 1 ? 'producto más' : 'productos más'}';
              }(),
              style: TextStyle(fontSize: 12.5, color: negSuave),
            ),
          ),
      ],
      if (pasos.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: PasosNegociacion(pasos)),
      const SizedBox(height: 10),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          BotonNegociacion(
            key: const ValueKey('neg_ver_factura'),
            texto: 'Ver la factura',
            icono: Icons.receipt_long_rounded,
            alTocar: () => verFacturaNegociacion(context, api: widget.c.api, solicitud: id),
          ),
          if (aInt(sol['id']) > 0 && aInt(sol['id']) != widget.c.miId)
            BotonNegociacion(
              texto: 'Escribirle',
              icono: Icons.chat_bubble_outline_rounded,
              alTocar: () => escribirleA(context, widget.c.api, widget.c.chats, aInt(sol['id'])),
            ),
        ],
      ),
      if (acciones.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              for (var i = 0; i < acciones.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: BotonNegociacion(
                    key: ValueKey('neg_accion_${aTexto(acciones[i]['clave'])}'),
                    texto: aTexto(acciones[i]['etiqueta']),
                    icono: aTexto(acciones[i]['clave']) == 'rechazar' ? Icons.close_rounded : Icons.check_rounded,
                    estilo: aTexto(acciones[i]['estilo']) == 'peligro' ? 'peligro' : 'principal',
                    alTocar: () => _accion(acciones[i]),
                  ),
                ),
              ],
            ],
          ),
        ),
    ]);
  }

  Widget _caja(List<Widget> hijos) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: negLinea),
        boxShadow: const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: hijos),
    );
  }
}

class _Cabecera extends StatelessWidget {
  const _Cabecera({required this.id});

  final int id;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(color: negAzulT, borderRadius: BorderRadius.circular(9)),
          child: Icon(Icons.swap_horiz_rounded, size: 19, color: negAzul),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text('Cambio de negociación #$id', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: negTexto)),
        ),
      ],
    );
  }
}

class _Monto extends StatelessWidget {
  const _Monto({required this.etiqueta, required this.valor});

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(etiqueta, style: TextStyle(fontSize: 12, color: negSuave)),
        Text(valor, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: negTinta, fontFeatures: const [FontFeature.tabularFigures()])),
      ],
    );
  }
}

class _SelloVencida extends StatelessWidget {
  const _SelloVencida(this.dias);

  final int dias;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      margin: const EdgeInsets.only(bottom: 2),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: negAmbarT, borderRadius: BorderRadius.circular(999)),
      child: Text('Vencida $dias d', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: negAmbar)),
    );
  }
}

// ── La hoja de una acción: la observación y el botón ──

/// La hoja de «Aprobar», «Procesar» o «Rechazar»: la pregunta del servidor, la observación (obligatoria donde lo es,
/// con su mínimo) y el botón, que manda `POST cambios-negociacion/{id}/{acción}`. Devuelve la respuesta (`msg` y el
/// `estado` nuevo de la ficha) o null si se cerró sin hacerlo. El error se queda en la hoja con lo escrito.
Future<Map<String, dynamic>?> pedirNotaNegociacion(BuildContext context, {required Api api, required int id, required Map<String, dynamic> accion}) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (_) => _HojaNota(api: api, id: id, a: accion),
  );
}

class _HojaNota extends StatefulWidget {
  const _HojaNota({required this.api, required this.id, required this.a});

  final Api api;
  final int id;
  final Map<String, dynamic> a;

  @override
  State<_HojaNota> createState() => _HojaNotaState();
}

class _HojaNotaState extends State<_HojaNota> {
  final _nota = TextEditingController();
  bool _enviando = false;
  String? _error;

  bool get _obligatoria => aBool(widget.a['obligatoria']);
  int get _min => aInt(widget.a['min']) > 0 ? aInt(widget.a['min']) : 1;
  bool get _peligro => aTexto(widget.a['estilo']) == 'peligro';

  @override
  void dispose() {
    _nota.dispose();
    super.dispose();
  }

  Future<void> _hacer() async {
    if (_enviando) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.post('/cambios-negociacion/${widget.id}/${aTexto(widget.a['clave'])}', {'nota': _nota.text.trim()}));
      if (!mounted) return;
      HapticFeedback.lightImpact();
      Navigator.of(context).pop(r);
    } on ApiError catch (e) {
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _enviando = false;
        _error = e.sinRed ? 'Sin conexión: no salió. Inténtalo otra vez.' : e.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final etiqueta = aTexto(widget.a['etiqueta']);
    final falta = _obligatoria && _nota.text.trim().length < _min;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 0, 18, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('$etiqueta · Cambio #${widget.id}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: negTinta)),
            const SizedBox(height: 12),
            if (_error != null)
              Container(
                key: const ValueKey('neg_nota_error'),
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(color: negRojoT, borderRadius: BorderRadius.circular(12)),
                child: Text(_error!, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: negRojo)),
              ),
            Text(aTexto(widget.a['pregunta']), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: negTinta)),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('neg_nota'),
              controller: _nota,
              autofocus: true,
              minLines: 4,
              maxLines: 6,
              maxLength: 2000,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: _obligatoria ? 'Escríbela aquí (obligatoria)' : 'Si quieres, deja una nota',
                counterText: '',
                filled: true,
                fillColor: pal.tarjeta,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: negLinea2, width: 1.5)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: negLinea2, width: 1.5)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: negAzul, width: 2)),
              ),
            ),
            if (aTexto(widget.a['ayuda']).isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 6), child: Text(aTexto(widget.a['ayuda']), style: TextStyle(fontSize: 13, color: negSuave))),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: BotonNegociacion(texto: 'Cancelar', icono: Icons.arrow_back_rounded, grande: true, alTocar: _enviando ? null : () => Navigator.of(context).pop()),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Opacity(
                    opacity: falta ? 0.5 : 1,
                    child: BotonNegociacion(
                      key: const ValueKey('neg_nota_si'),
                      texto: _enviando ? '$etiqueta…' : etiqueta,
                      icono: _peligro ? Icons.close_rounded : Icons.check_rounded,
                      estilo: _peligro ? 'peligro' : 'principal',
                      grande: true,
                      alTocar: falta || _enviando ? null : _hacer,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── La hoja de la factura ──

/// «Ver la factura»: la factura entera —los datos, la negociación de hoy, el descuento, cada producto con su foto, los
/// pagos y la nota—. Con [solicitud], la de esa solicitud (`api/{id}/factura`), con su estado, el antes → después y en
/// qué va; con [conAcciones], también los botones de quien mira (los de la herramienta). Sin [solicitud], la factura
/// [factura] elegida para pedir el cambio (`api/facturas/{id}`). Devuelve el `msg` de lo que se hizo desde ella, o null.
Future<String?> verFacturaNegociacion(BuildContext context, {required Api api, int? solicitud, int? factura, bool conAcciones = false}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (_) => _HojaFactura(api: api, solicitud: solicitud, factura: factura, conAcciones: conAcciones),
  );
}

class _HojaFactura extends StatefulWidget {
  const _HojaFactura({required this.api, this.solicitud, this.factura, required this.conAcciones});

  final Api api;
  final int? solicitud;
  final int? factura;
  final bool conAcciones;

  @override
  State<_HojaFactura> createState() => _HojaFacturaState();
}

class _HojaFacturaState extends State<_HojaFactura> {
  Map<String, dynamic>? _f;
  Map<String, dynamic> _sol = const {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final id = widget.solicitud;
      if (id != null) {
        final r = await Future.wait([
          widget.api.get('/cambios-negociacion/api/$id/factura'),
          widget.api.get('/cambios-negociacion/api/estados', query: {'ids': '$id'}),
        ]);
        final d = exigirExito(r[0]);
        final e = aMapa(aMapa(r[1]['estados'])['$id']);
        if (e.isNotEmpty) EstadosNegociacion.poner(id, e);
        if (!mounted) return;
        setState(() {
          _f = aMapa(d['factura']);
          _sol = {...aMapa(d['solicitud']), if (e['existe'] != false) ...e};
        });
      } else {
        final d = exigirExito(await widget.api.get('/cambios-negociacion/api/facturas/${widget.factura}'));
        if (!mounted) return;
        setState(() => _f = aMapa(d['factura']));
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? 'Sin conexión. Revisa la señal e inténtalo otra vez.' : e.mensaje);
    }
  }

  Future<void> _accion(Map<String, dynamic> a) async {
    final id = widget.solicitud;
    if (id == null) return;
    final r = await pedirNotaNegociacion(context, api: widget.api, id: id, accion: a);
    if (r == null || !mounted) return;
    final e = aMapa(r['estado']);
    if (e.isNotEmpty) EstadosNegociacion.poner(id, e);
    Navigator.of(context).pop(aTexto(r['msg']).isEmpty ? 'Listo.' : aTexto(r['msg']));
  }

  @override
  Widget build(BuildContext context) {
    final f = _f;
    final titulo = f != null && aTexto(f['numero']).isNotEmpty
        ? 'Factura ${aTexto(f['numero'])}'
        : (widget.solicitud != null ? 'Cambio de negociación #${widget.solicitud}' : 'La factura');
    final acciones = widget.conAcciones ? aListaDeMapas(_sol['acciones']) : const <Map<String, dynamic>>[];
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
              child: Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: negTinta)),
            ),
            if (f == null)
              CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
            else
              Flexible(
                child: ListView(
                  key: const ValueKey('neg_hoja_factura'),
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: [
                    if (_sol.isNotEmpty) ...[
                      Align(alignment: Alignment.centerLeft, child: EstadoNegociacion(_sol)),
                      const SizedBox(height: 8),
                      CambioDeNegociacion(antes: aMapa(_sol['antes']), nueva: aMapa(_sol['nueva']), grande: true),
                      const SizedBox(height: 12),
                    ],
                    _bloque(null, [_datos(f)]),
                    _bloque(null, [_productos(f)]),
                    _bloque('Pagos', [_pagos(f)]),
                    if (aTexto(f['nota']).trim().isNotEmpty)
                      _bloque('Nota de la factura', [Text(aTexto(f['nota']).trim(), style: TextStyle(fontSize: 13, height: 1.4, color: negSuave))]),
                    if (aListaDeMapas(_sol['pasos']).isNotEmpty) _bloque('En qué va', [PasosNegociacion(aListaDeMapas(_sol['pasos']), completo: true)]),
                  ],
                ),
              ),
            if (acciones.isNotEmpty)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: negLinea))),
                child: Row(
                  children: [
                    for (var i = 0; i < acciones.length; i++) ...[
                      if (i > 0) const SizedBox(width: 10),
                      Expanded(
                        child: BotonNegociacion(
                          key: ValueKey('neg_hoja_accion_${aTexto(acciones[i]['clave'])}'),
                          texto: aTexto(acciones[i]['etiqueta']),
                          icono: aTexto(acciones[i]['clave']) == 'rechazar' ? Icons.close_rounded : Icons.check_rounded,
                          estilo: aTexto(acciones[i]['estilo']) == 'peligro' ? 'peligro' : 'principal',
                          grande: true,
                          alTocar: () => _accion(acciones[i]),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _bloque(String? titulo, List<Widget> hijos) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: negFondo, borderRadius: BorderRadius.circular(16), border: Border.all(color: negLinea)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (titulo != null) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(titulo, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: negTexto))),
          ...hijos,
        ],
      ),
    );
  }

  Widget _datos(Map<String, dynamic> f) {
    final vence = aTexto(f['vence']).isEmpty ? '—' : fechaNeg(aTexto(f['vence']));
    final datos = <(String, String, bool)>[
      ('Cliente', aTexto(f['cliente']), false),
      ('Factura', aTexto(f['numero']), false),
      ('Total', usd(f['total']), true),
      ('Saldo', usd(f['saldo']), true),
      ('Fecha', fechaNeg(aTexto(f['fecha'])), false),
      ('Vence', '$vence${aInt(f['dias_vencida']) > 0 ? ' · ${aInt(f['dias_vencida'])} d vencida' : ''}', false),
      ('Tienda', aTexto(f['ubicacion']).isEmpty ? '—' : aTexto(f['ubicacion']), false),
      ('Vendedor', aTexto(f['vendedor']).isEmpty ? '—' : aTexto(f['vendedor']), false),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (context, caja) {
          final media = (caja.maxWidth - 14) / 2;
          return Wrap(
            spacing: 14,
            runSpacing: 10,
            children: [
              for (final d in datos)
                SizedBox(
                  width: media,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(d.$1, style: TextStyle(fontSize: 12.5, color: negSuave)),
                      Text(d.$2,
                          style: TextStyle(
                            fontSize: d.$3 ? 15 : 14,
                            fontWeight: d.$3 ? FontWeight.w800 : FontWeight.w700,
                            color: negTinta,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          )),
                    ],
                  ),
                ),
            ],
          );
        }),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Negociación hoy', style: TextStyle(fontSize: 12.5, color: negSuave)),
            PastillaNegociacion(aMapa(f['negociacion'])),
          ],
        ),
        if (aMapa(f['descuento']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: BloqueDescuentoNegociacion(aMapa(f['descuento']))),
      ],
    );
  }

  Widget _productos(Map<String, dynamic> f) {
    final lineas = aListaDeMapas(f['lineas']);
    final total = lineas.length + aInt(f['mas_lineas']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(total > 0 ? '$total ${total == 1 ? 'producto' : 'productos'}' : 'Productos',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: negTexto)),
        ),
        if (lineas.isEmpty)
          Text(aBool(f['valery']) ? 'Factura migrada de Valery: no trae productos.' : 'Esta factura no tiene productos.',
              style: TextStyle(fontSize: 13, color: negSuave)),
        for (var i = 0; i < lineas.length; i++)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(border: i == lineas.length - 1 ? null : Border(bottom: BorderSide(color: negLinea))),
            child: Row(
              children: [
                FotoProducto(aTexto(lineas[i]['imagen']), lado: 46, nombre: aTexto(lineas[i]['producto'])),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(aTexto(lineas[i]['producto']), maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, height: 1.25, color: negTinta)),
                      Text.rich(
                        TextSpan(children: [
                          TextSpan(text: '${cantidad(lineas[i]['cantidad'])} × ${usd(lineas[i]['precio'])}'),
                          if (aNum(lineas[i]['descuento_pct']) > 0) ...[
                            const TextSpan(text: ' · '),
                            TextSpan(text: '−${pctNeg(lineas[i]['descuento_pct'])}', style: TextStyle(fontWeight: FontWeight.w700, color: negVerde)),
                          ],
                          if (aTexto(lineas[i]['sku']).isNotEmpty) TextSpan(text: ' · ${aTexto(lineas[i]['sku'])}'),
                        ]),
                        style: TextStyle(fontSize: 12.5, color: negSuave, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(usd(lineas[i]['subtotal']),
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: negTinta, fontFeatures: const [FontFeature.tabularFigures()])),
              ],
            ),
          ),
        if (aInt(f['mas_lineas']) > 0)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text('y ${aInt(f['mas_lineas'])} más', style: TextStyle(fontSize: 13, color: negSuave))),
      ],
    );
  }

  Widget _pagos(Map<String, dynamic> f) {
    final pagos = aListaDeMapas(f['pagos']);
    if (pagos.isEmpty) return Text('Todavía no tiene pagos.', style: TextStyle(fontSize: 13, color: negSuave));
    return Column(
      children: [
        for (final p in pagos)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    [aTexto(p['metodo']), fechaNeg(aTexto(p['fecha'])), aTexto(p['referencia'])].where((x) => x.isNotEmpty).join(' · '),
                    style: TextStyle(fontSize: 13.5, color: negSuave),
                  ),
                ),
                const SizedBox(width: 10),
                Text(usd(p['monto']), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: negTinta, fontFeatures: const [FontFeature.tabularFigures()])),
              ],
            ),
          ),
      ],
    );
  }
}
