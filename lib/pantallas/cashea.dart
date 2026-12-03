import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../api/api.dart';
import '../api/cache_offline.dart';
import '../estado/cashea_estado.dart';
import '../estado/cobro_cashea_estado.dart' show fmtPctCashea;
import '../modelos/montos.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import 'cashea_pago.dart';

// «Cashea» de Mi panel (app 0.9.8, 29 oct 2026). Marcos: «el botón amarillo y con la C, y al entrar la estética de
// Cashea; solo la estética: el contenido, el del módulo». Es la página del teléfono de la web (`chat/cashea.blade.php`)
// en nativo: el cielo amarillo que se va a blanco, la tarjeta negra con lo que debe Cashea y su barra, el aviso azul, los
// montos con los céntimos arriba y las pestañas Resumen, Semanas, Facturas y Pagos. De noche el amarillo se queda (es la
// marca) y lo demás pasa a las capas oscuras de la app, con todo texto a 4,5:1.

// ── El mundo de Cashea (`:root` de la página web) ──

const czAmarillo = Color(0xFFFFE600);
const czAmMarca = Color(0xFFFFD400);

/// La tarjeta negra de la deuda: negra también de noche.
const czNegro = Color(0xFF121211);

/// La tinta sobre el amarillo, siempre la misma.
const czTintaFija = Color(0xFF111110);

Color get czFondo => pal.nocturno ? pal.fondo : Colors.white;
Color get czTarjeta => pal.nocturno ? pal.tarjeta : Colors.white;
Color get czTinta => pal.nocturno ? pal.tinta : czTintaFija;

/// El texto encima de un relleno de [czTinta] (la pestaña elegida, el globo de la gráfica, un chip).
Color get czSobreTinta => pal.nocturno ? pal.fondo : Colors.white;
Color get czTinta2 => pal.oscuro(const Color(0xFF3B3A35));
Color get czGris => pal.oscuro(const Color(0xFF66655E));
Color get czLinea => pal.claro(const Color(0xFFECEBE4));
Color get czPista => pal.claro(const Color(0xFFEFEEE8));
Color get czSuelo => pal.claro(const Color(0xFFF6F5F0));
Color get czVacio => pal.claro(const Color(0xFFD9D8D0));
Color get czRojo => pal.oscuro(const Color(0xFFB42318));
Color get czRojoVelo => pal.claro(const Color(0xFFFDECEA));
Color get czVerde => pal.oscuro(const Color(0xFF146C2E));
Color get czVerdeVelo => pal.claro(const Color(0xFFE5F3E8));
Color get czAzul => pal.oscuro(const Color(0xFF0B4F9C));
Color get czAzulVelo => pal.claro(const Color(0xFFE9F2FF));
Color get czAmVelo => pal.claro(const Color(0xFFFFF8C4));
Color get czAmTexto => pal.oscuro(const Color(0xFF5C4B00));

const _tabular = [FontFeature.tabularFigures()];

/// La C de Cashea: el anillo grueso sin el cuarto de arriba a la derecha (el SVG de la web, `M50 10A40 40 …`).
class LogoCashea extends StatelessWidget {
  const LogoCashea({super.key, this.tamano = 30, this.color = czTintaFija});

  final double tamano;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(tamano), painter: _PintorC(color));
}

class _PintorC extends CustomPainter {
  const _PintorC(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 100;
    final c = Path()
      ..moveTo(50 * k, 10 * k)
      ..arcToPoint(Offset(90 * k, 50 * k), radius: Radius.circular(40 * k), largeArc: true, clockwise: false)
      ..lineTo(69 * k, 50 * k)
      ..arcToPoint(Offset(50 * k, 31 * k), radius: Radius.circular(19 * k), largeArc: true)
      ..close();
    canvas.drawPath(c, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PintorC old) => old.color != color;
}

/// La C de Cashea en pequeño: amarilla sobre un círculo negro (`.cob-cashea-c-mini` de la web), igual de día y de noche.
class CMiniCashea extends StatelessWidget {
  const CMiniCashea({super.key, this.tamano = 16});

  final double tamano;

  @override
  Widget build(BuildContext context) => Container(
        width: tamano,
        height: tamano,
        alignment: Alignment.center,
        decoration: const BoxDecoration(color: czTintaFija, shape: BoxShape.circle),
        child: LogoCashea(tamano: tamano * 0.72, color: czAmarillo),
      );
}

/// «Cashea» con su C, en amarillo (`.cob-cashea-pill`, 17 nov 2026): un cobro, o un movimiento de una factura, que vino
/// de un «Cobro por Cashea». El amarillo es la marca: no cambia de noche.
class PastillaCashea extends StatelessWidget {
  const PastillaCashea({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Cobro por Cashea',
        excludeSemantics: true,
        child: Container(
          padding: const EdgeInsets.fromLTRB(3, 2, 9, 2),
          decoration: BoxDecoration(color: czAmarillo, borderRadius: BorderRadius.circular(999)),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CMiniCashea(),
              SizedBox(width: 4),
              Text('Cashea', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, height: 1.4, color: czTintaFija)),
            ],
          ),
        ),
      );
}

/// El sello de un cobro que vino de un «Cobro por Cashea» (`.cob-sello-cashea`): «Cobro por Cashea · Cashea financia
/// $X · orden Y», en el amarillo velado. Lo lleva la ficha del cobro en el chat y su detalle en «Mis cobros».
class SelloCobroCashea extends StatelessWidget {
  const SelloCobroCashea({
    super.key,
    required this.financia,
    this.orden = '',
    this.inicialUsd,
    this.inicialPct,
  });

  final double financia;
  final String orden;
  final double? inicialUsd;
  final double? inicialPct;

  @override
  Widget build(BuildContext context) {
    final iniUsd = inicialUsd ?? 0;
    final iniPct = inicialPct ?? 0;
    final conInicial = iniUsd > 0.005;
    return Container(
      key: const ValueKey('sello_cashea'),
      padding: const EdgeInsets.fromLTRB(6, 5, 10, 5),
      decoration: BoxDecoration(color: pal.claro(const Color(0xFFFFF8C4)), borderRadius: BorderRadius.circular(10)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CMiniCashea(),
          const SizedBox(width: 6),
          Flexible(
            child: Text.rich(
              TextSpan(children: [
                if (conInicial) ...[
                  TextSpan(text: 'Cobro por Cashea · Inicial${iniPct > 0 ? ' ${fmtPctCashea(iniPct)} %' : ''} '),
                  TextSpan(text: czUsd(iniUsd), style: const TextStyle(fontWeight: FontWeight.w800)),
                  const TextSpan(text: ' + Cashea '),
                  TextSpan(text: czUsd(financia), style: const TextStyle(fontWeight: FontWeight.w800)),
                ] else ...[
                  const TextSpan(text: 'Cobro por Cashea · Cashea financia '),
                  TextSpan(text: czUsd(financia), style: const TextStyle(fontWeight: FontWeight.w800)),
                ],
                if (orden.isNotEmpty) TextSpan(text: ' · orden $orden'),
              ]),
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.35, color: pal.oscuro(const Color(0xFF4A3D00)), fontFeatures: _tabular),
            ),
          ),
        ],
      ),
    );
  }
}

/// Un monto como lo enseña Cashea: el entero grande y el «$» y los céntimos arriba, pequeños. Si no cabe, se achica.
class MontoCz extends StatelessWidget {
  const MontoCz(this.valor, {super.key, required this.tamano, required this.color, this.tachado = false});

  final double valor;
  final double tamano;
  final Color color;
  final bool tachado;

  @override
  Widget build(BuildContext context) {
    final t = czNumero(valor.abs());
    final i = t.lastIndexOf(',');
    final chico = TextStyle(fontSize: tamano * 0.56, fontWeight: FontWeight.w700, color: color, height: 1);
    return Semantics(
      label: czUsd(valor),
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: tamano * 0.1, right: tamano * 0.04),
              child: Text(valor < -czCero ? '−\$' : '\$', style: chico),
            ),
            Text(
              t.substring(0, i),
              style: TextStyle(
                fontSize: tamano,
                fontWeight: FontWeight.w800,
                letterSpacing: -tamano * 0.035,
                height: 1.05,
                color: color,
                fontFeatures: _tabular,
                decoration: tachado ? TextDecoration.lineThrough : null,
                decorationColor: color,
              ),
            ),
            Padding(
              padding: EdgeInsets.only(top: tamano * 0.08, left: tamano * 0.02),
              child: Text(t.substring(i), style: TextStyle(fontSize: tamano * 0.46, fontWeight: FontWeight.w700, color: color, height: 1)),
            ),
          ],
        ),
      ),
    );
  }
}

// ── El botón de Mi panel ──

/// El botón de Mi panel: amarillo con la C negra y lo que debe Cashea hoy; debajo, en rojo, lo vencido. El número llega
/// después de pintarse el panel (`mi-panel/cashea/resumen`, que recorre las ventas Cashea del negocio). Sin señal se
/// queda sin número, nunca con un 0. [vez] cambia cada vez que el panel se pone al día: entonces lo vuelve a pedir. Es
/// siempre lo del grupo: `resumen` no mira tienda, y aquí no hay filtro.
class BotonCasheaPanel extends StatefulWidget {
  const BotonCasheaPanel({super.key, required this.api, required this.alTocar, this.vez});

  final Api api;
  final VoidCallback alTocar;
  final Object? vez;

  @override
  State<BotonCasheaPanel> createState() => _BotonCasheaPanelState();
}

class _BotonCasheaPanelState extends State<BotonCasheaPanel> {
  ({double total, double vencido, int semanas})? _r;

  @override
  void initState() {
    super.initState();
    _pedir();
  }

  @override
  void didUpdateWidget(covariant BotonCasheaPanel old) {
    super.didUpdateWidget(old);
    if (!identical(old.vez, widget.vez)) _pedir();
  }

  Future<void> _pedir() async {
    final r = await pedirResumenCashea(widget.api);
    if (mounted && r != null) setState(() => _r = r);
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final vencido = r != null && r.vencido > czCero;
    final numero = r == null ? '' : '${r.total < -0.5 ? '−' : ''}\$${czNumero(r.total.abs().round(), 0)}';
    final etiqueta = r == null
        ? 'Cashea: lo que Cashea le debe al grupo'
        : 'Cashea: debe ${czUsd(r.total)}${vencido ? ', ${czUsd(r.vencido)} vencido' : ''}';
    return Semantics(
      button: true,
      label: etiqueta,
      excludeSemantics: true,
      child: Material(
        color: czAmarillo,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: widget.alTocar,
          child: Container(
            constraints: const BoxConstraints(minHeight: 118),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFF0D400)),
              boxShadow: const [BoxShadow(color: Color(0x33A08000), blurRadius: 14, offset: Offset(0, 6))],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const LogoCashea(tamano: 42),
                    const Spacer(),
                    if (numero.isNotEmpty)
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(numero,
                              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: czTintaFija, letterSpacing: -0.2, fontFeatures: _tabular)),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text('Cashea', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: czTintaFija, height: 1.2)),
                const SizedBox(height: 4),
                if (vencido)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                    decoration: BoxDecoration(color: const Color(0xFFB42318), borderRadius: BorderRadius.circular(999)),
                    child: Text('${czUsd(r.vencido)} vencido', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white)),
                  )
                else
                  Text(r == null || r.total > czCero ? 'Lo que debe al grupo' : 'Al día',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF4A4200))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── La página ──

/// La página «Cashea» de Mi panel. [estado] solo para las pruebas.
class CasheaPantalla extends StatefulWidget {
  const CasheaPantalla({super.key, required this.api, this.estado});

  final Api api;
  final CasheaEstado? estado;

  @override
  State<CasheaPantalla> createState() => _CasheaPantallaState();
}

const _altoBarra = 60.0;
const _altoPestanas = 59.0;

class _CasheaPantallaState extends State<CasheaPantalla> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final CasheaEstado _e = widget.estado ?? CasheaEstado(widget.api);
  late final TabController _tabs = TabController(length: PestanaCashea.values.length, vsync: this, initialIndex: _e.pestana.index);
  final _scroll = ScrollController();
  final _llavePestanas = GlobalKey();
  final _buscar = TextEditingController();
  Timer? _demora;
  bool _pegada = false;

  /// La primera vez que llega lo debido, el número cuenta hasta su valor y la barra se descubre: el único momento
  /// animado de la página. Después, nada se mueve solo.
  bool _contado = false;
  String? _bajando;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _e.alAvisar = (t) {
      if (mounted) avisoCorto(context, t, mal: true);
    };
    _e.addListener(_alCambiar);
    _scroll.addListener(_alDesplazar);
    _buscar.text = _e.q;
    if (!_e.iniciado) _e.abrir();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _demora?.cancel();
    _e.removeListener(_alCambiar);
    if (widget.estado == null) _e.dispose();
    _tabs.dispose();
    _scroll.dispose();
    _buscar.dispose();
    super.dispose();
  }

  /// Al volver a la app después de un rato, se pone al día sola (sin parpadeos: lo de antes se queda mientras).
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed || !mounted) return;
    final u = _e.ultimaCarga;
    if (u == null || DateTime.now().difference(u) < const Duration(seconds: 60)) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _e.refrescar(silencio: true);
  }

  void _alCambiar() {
    if (!mounted) return;
    if (_tabs.index != _e.pestana.index) _tabs.animateTo(_e.pestana.index);
    if (_e.datos != null && !_contado) {
      // El conteo se pinta en este cuadro; después ya no se vuelve a animar.
      WidgetsBinding.instance.addPostFrameCallback((_) => _contado = true);
    }
    setState(() {});
  }

  /// La barra se queda amarilla al bajar.
  void _alDesplazar() {
    final p = _scroll.hasClients && _scroll.offset > 6;
    if (p != _pegada) setState(() => _pegada = p);
  }

  bool get _sinAnimar => MediaQuery.of(context).disableAnimations;

  void _irA(PestanaCashea p) {
    _e.irA(p);
    _alinear();
  }

  /// Al tocar una pestaña, su contenido queda a la vista justo debajo de las pestañas fijas: bajando, con un desliz;
  /// desde más abajo, de golpe al principio, como cada pestaña de una app empieza arriba (`irA` de la web).
  void _alinear() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final rs = _llavePestanas.currentContext?.findRenderObject();
      if (rs is! RenderSliver) return;
      final arriba = math.max(0.0, rs.constraints.precedingScrollExtent - MediaQuery.paddingOf(context).top - _altoBarra);
      final pos = _scroll.position;
      final destino = math.min(arriba, pos.maxScrollExtent);
      if ((pos.pixels - destino).abs() <= 4) return;
      if (pos.pixels > destino || _sinAnimar) {
        _scroll.jumpTo(destino);
      } else {
        _scroll.animateTo(destino, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
      }
    });
  }

  void _alEscribir(String t) {
    setState(() {});
    _demora?.cancel();
    _demora = Timer(const Duration(milliseconds: 450), () => _e.buscar(_buscar.text));
  }

  void _quitarBusqueda() {
    _demora?.cancel();
    _buscar.clear();
    _e.buscar('');
  }

  // ── Bajar el PDF o el Excel con el token y abrirlo con la app del teléfono que lo sepa leer ──

  Future<void> _bajarYAbrir(Uri url, String archivo, String tipo) async {
    if (_bajando != null) return;
    final mensajero = ScaffoldMessenger.of(context);
    setState(() => _bajando = archivo);
    try {
      final dir = await getTemporaryDirectory();
      final nombre = archivo.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
      final f = await widget.api.descargar(url.toString(), File('${dir.path}/$nombre'));
      final r = await OpenFilex.open(f.path, type: tipo);
      if (r.type == ResultType.noAppToOpen) {
        mensajero.showSnackBar(const SnackBar(content: Text('No hay en el teléfono una app que abra este tipo de archivo.')));
      } else if (r.type != ResultType.done) {
        mensajero.showSnackBar(SnackBar(content: Text(r.message.isEmpty ? 'No se pudo abrir el archivo.' : r.message)));
      }
    } on ApiError catch (e) {
      mensajero.showSnackBar(SnackBar(content: Text(e.sinRed ? '${e.avisoCorto}: el archivo no se pudo bajar.' : czError(e))));
    } catch (_) {
      mensajero.showSnackBar(const SnackBar(content: Text('No se pudo abrir el archivo.')));
    }
    if (mounted) setState(() => _bajando = null);
  }

  void _reportePdf() {
    final p = _e.periodoInfo;
    _bajarYAbrir(_e.urlReporte('/mi-panel/cashea/reporte/pdf'), 'Cashea_reporte_${txt(p, 'desde')}_${txt(p, 'hasta')}.pdf', 'application/pdf');
  }

  void _excel() {
    final p = _e.periodoInfo;
    _bajarYAbrir(_e.urlReporte('/mi-panel/cashea/excel'), 'Cashea_${txt(p, 'desde')}_${txt(p, 'hasta')}.xlsx',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
  }

  void _pdfSemana(String lunes) =>
      _bajarYAbrir(_e.urlReporte('/mi-panel/cashea/semana/$lunes/pdf'), 'Cashea_semana_$lunes.pdf', 'application/pdf');

  // ── Pintar ──

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width;
    final h = math.max(16.0, (ancho - 640) / 2 + 16);
    final arriba = MediaQuery.paddingOf(context).top;
    final noche = pal.nocturno;
    return Scaffold(
      backgroundColor: czFondo,
      body: Stack(
        children: [
          // El cielo amarillo de arriba, que se va a blanco (la portada de la app de Cashea), y se va con lo de arriba.
          AnimatedBuilder(
            animation: _scroll,
            builder: (context, _) {
              final y = _scroll.hasClients ? math.min(420.0, math.max(0.0, _scroll.offset)) : 0.0;
              return Positioned(top: -y, left: 0, right: 0, height: 380 + arriba, child: const CieloCz());
            },
          ),
          RefreshIndicator(
            onRefresh: () => _e.refrescar(),
            edgeOffset: arriba + _altoBarra,
            color: czTintaFija,
            backgroundColor: czAmarillo,
            child: CustomScrollView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverAppBar(
                  pinned: true,
                  toolbarHeight: _altoBarra,
                  automaticallyImplyLeading: false,
                  backgroundColor: Colors.transparent,
                  surfaceTintColor: Colors.transparent,
                  elevation: 0,
                  scrolledUnderElevation: 0,
                  systemOverlayStyle: noche ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
                  titleSpacing: h,
                  flexibleSpace: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    decoration: BoxDecoration(
                      color: _pegada ? (noche ? Color.lerp(const Color(0xFF3D3700), pal.fondo, 0.25) : czAmarillo) : Colors.transparent,
                      boxShadow: _pegada ? const [BoxShadow(color: Color(0x1A111110), offset: Offset(0, 1))] : null,
                    ),
                  ),
                  title: Row(
                    children: [
                      IconButton.filled(
                        tooltip: 'Volver a Mi panel',
                        onPressed: () => Navigator.of(context).maybePop(),
                        style: IconButton.styleFrom(
                          backgroundColor: noche ? const Color(0x1FFFFFFF) : const Color(0xC7FFFFFF),
                          foregroundColor: noche ? pal.tinta : czTintaFija,
                        ),
                        icon: const Icon(Icons.chevron_left_rounded, size: 28),
                      ),
                      const SizedBox(width: 10),
                      LogoCashea(tamano: 30, color: noche ? czAmarillo : czTintaFija),
                      const SizedBox(width: 9),
                      Text('Cashea', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: noche ? pal.tinta : czTintaFija)),
                    ],
                  ),
                ),
                if (_e.errorInicio != null)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: h, vertical: 30),
                      child: _ErrorCz(texto: _e.errorInicio!, alReintentar: _e.abrir),
                    ),
                  )
                else ...[
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(h, 2, h, 0),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (esRespuestaOffline(_e.datos))
                            BannerDatosOffline(
                              guardadoEn: fechaRespuestaOffline(_e.datos),
                              alReintentar: _e.abrir,
                              margen: const EdgeInsets.only(top: 4, bottom: 8),
                            ),
                          _TarjetaDeuda(e: _e, animar: !_contado && !_sinAnimar),
                          _AvisoAzul(deuda: _e.datos == null ? null : _e.deuda),
                          _Filtros(e: _e, alQuitarBusqueda: _quitarBusqueda),
                        ],
                      ),
                    ),
                  ),
                  SliverPersistentHeader(
                    key: _llavePestanas,
                    pinned: true,
                    delegate: _CabeceraPestanas(
                      Container(
                        decoration: BoxDecoration(color: czFondo, border: Border(bottom: BorderSide(color: czLinea))),
                        padding: EdgeInsets.fromLTRB(h, 8, h, 8),
                        child: TabBar(
                          controller: _tabs,
                          onTap: (i) => _irA(PestanaCashea.values[i]),
                          indicator: BoxDecoration(color: czTinta, borderRadius: BorderRadius.circular(12)),
                          indicatorSize: TabBarIndicatorSize.tab,
                          dividerColor: Colors.transparent,
                          labelColor: czSobreTinta,
                          unselectedLabelColor: czGris,
                          labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                          unselectedLabelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                          splashBorderRadius: BorderRadius.circular(12),
                          labelPadding: EdgeInsets.zero,
                          tabs: const [
                            Tab(height: 40, text: 'Resumen'),
                            Tab(height: 40, text: 'Semanas'),
                            Tab(height: 40, text: 'Facturas'),
                            Tab(height: 40, text: 'Pagos'),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(h, 14, h, 56 + MediaQuery.paddingOf(context).bottom),
                    sliver: SliverList(delegate: SliverChildListDelegate(_contenido())),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _contenido() => switch (_e.pestana) {
        PestanaCashea.resumen => _resumen(),
        PestanaCashea.semanas => _semanas(),
        PestanaCashea.facturas => _facturas(),
        PestanaCashea.pagos => _pagos(),
      };

  /// Con algo ya pintado y otra carga en camino, lo de antes se ve más claro hasta que llega.
  Widget _velado(bool cargando, Widget hijo) => AnimatedOpacity(opacity: cargando ? 0.5 : 1, duration: const Duration(milliseconds: 160), child: hijo);

  // ── Resumen ──

  List<Widget> _resumen() {
    final e = _e;
    if (e.datos == null) {
      return [e.errorDatos != null ? _ErrorCz(texto: e.errorDatos!, alReintentar: e.cargarDatos) : const _Esqueleto(cuantas: 2)];
    }
    final v = e.ventas;
    final ind = aMapa(v['indicadores']);
    final c = e.cuenta;
    final ubi = e.tiendaDeDatos;
    final porUbicacion = aListaDeMapas(v['por_ubicacion']);
    final cvc = aMapa(v['contado_vs_cashea']);
    final contado = aMapa(cvc['contado']);
    final cashea = aMapa(cvc['cashea']);
    final totalSede = aNum(contado['monto']) + aNum(cashea['monto']);
    final facturas = aInt(ind['facturas']);

    final tarjetas = <Widget>[
      if (e.periodo == 'dia' && e.diasSemana.isNotEmpty)
        _DiasDeLaSemana(dias: e.diasSemana, abierto: e.ref, hoy: e.hoy, alAbrir: e.abrirDia, alVerSemana: e.verSemanaEntera),
      // Lo vendido.
      _Tarjeta(
        titulo: 'Lo vendido con Cashea',
        sub: facturas > 0
            ? '${czPlural(facturas, 'factura', 'facturas')} en ${ubi.isNotEmpty ? ubi : czPlural(aInt(ind['ubicaciones']), 'tienda', 'tiendas')}'
            : null,
        hijos: facturas > 0
            ? _vendido(ind)
            : [
                _Vacio(
                  titulo: 'No hubo ventas con Cashea',
                  texto: e.q.isNotEmpty ? 'Nada coincide con «${e.q}» en este periodo.' : 'en este periodo${ubi.isNotEmpty ? ' en $ubi' : ''}.',
                ),
              ],
      ),
      _Tarjeta(
        titulo: 'Semana a semana',
        sub: 'Lo financiado por Cashea en las últimas 8 semanas',
        hijos: [
          const SizedBox(height: 12),
          _GraficaSemanas(
            filas: [for (final f in aListaDeMapas(v['tendencia'])) (lunes: aTexto(f['lunes']), v: aNum(f['financiado']))],
            lunesHoy: czLunesDe(e.hoy),
            etiquetaDe: e.etiquetaDe,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            children: [
              _Clave(color: czTinta, texto: 'Semana cerrada'),
              const _Clave(color: czAmMarca, texto: 'Semana en curso'),
            ],
          ),
        ],
      ),
      // Con una sola tienda elegida, la barra sería ella misma; con varias, dice cuánto puso cada una.
      if (porUbicacion.length > 1 || (porUbicacion.length == 1 && e.elegidas.length != 1))
        _Tarjeta(
          titulo: 'Por tienda',
          sub: 'Lo financiado por Cashea en cada una',
          hijos: [const SizedBox(height: 14), _BarrasTiendas(filas: porUbicacion, animar: !_contado && !_sinAnimar)],
        ),
      if (totalSede > czCero) _contadoYCashea(contado, cashea, totalSede, ubi),
      _pagado(c),
    ];
    return [
      _velado(e.cargandoDatos, Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: tarjetas)),
      const SizedBox(height: 2),
      Row(
        children: [
          Expanded(child: _BotonClaro(texto: 'Reporte PDF', icono: Icons.picture_as_pdf_outlined, bajando: _bajando?.startsWith('Cashea_reporte') ?? false, alTocar: _bajando == null ? _reportePdf : null)),
          const SizedBox(width: 10),
          Expanded(child: _BotonClaro(texto: 'Excel', icono: Icons.table_chart_outlined, bajando: _bajando?.endsWith('.xlsx') ?? false, alTocar: _bajando == null ? _excel : null)),
        ],
      ),
      const _Nota('El reporte y el Excel salen con el periodo, las tiendas y la búsqueda que tengas elegidos.'),
    ];
  }

  List<Widget> _vendido(Map<String, dynamic> ind) {
    final inicial = aNum(ind['inicial']);
    final financiado = aNum(ind['financiado']);
    final pIni = czPct(inicial, aNum(ind['facturado']));
    final pFin = r2(100 - pIni);
    final conDev = aInt(ind['con_devolucion']);
    return [
      Padding(padding: const EdgeInsets.only(top: 12, bottom: 2), child: MontoCz(aNum(ind['facturado']), tamano: 34, color: czTinta)),
      Semantics(
        label: 'Inicial en tienda ${czPctTxt(pIni)}, financia Cashea ${czPctTxt(pFin)}',
        child: _BarraPartes(alto: 12, fondo: czPista, separacion: 2, partes: [(inicial, czTinta), (financiado, czAmMarca)], minimo: 4),
      ),
      const SizedBox(height: 10),
      _FilaLeyenda(color: czTinta, texto: 'Inicial en la tienda', valor: czUsd(inicial), pct: czPctTxt(pIni)),
      const SizedBox(height: 7),
      _FilaLeyenda(color: czAmMarca, texto: 'Financia Cashea', valor: czUsd(financiado), pct: czPctTxt(pFin)),
      const SizedBox(height: 14),
      _Datos([
        ('Ticket promedio', czUsd(ind['ticket'])),
        ('Cashea pone por factura', czUsd(ind['financia_por_ticket'])),
        ('Devoluciones', conDev > 0 ? '${czNumero(conDev, 0)} · ${czUsd(ind['devuelto'])}' : '0'),
      ]),
    ];
  }

  Widget _contadoYCashea(Map<String, dynamic> contado, Map<String, dynamic> cashea, double totalSede, String ubi) {
    final pc = czPct(aNum(cashea['monto']), totalSede);
    final financiado = aNum(cashea['financiado']);
    final inicial = aNum(cashea['inicial']);
    return _Tarjeta(
      titulo: 'Contado y Cashea',
      sub: 'Lo facturado en las tiendas de contado${ubi.isNotEmpty ? ' ($ubi)' : ''}',
      hijos: [
        const SizedBox(height: 12),
        Text.rich(TextSpan(
          style: TextStyle(fontSize: 15, color: czTinta2),
          children: [
            TextSpan(text: czPctTxt(pc), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: czTinta, letterSpacing: -0.5)),
            const TextSpan(text: ' de lo facturado fue con Cashea'),
          ],
        )),
        const SizedBox(height: 12),
        Semantics(
          label: '${czPctTxt(czPct(financiado, totalSede))} financiado por Cashea, ${czPctTxt(czPct(inicial, totalSede))} de inicial del cliente',
          // Lo de contado va del color de la pista: la barra se llena solo con lo de Cashea, como el medidor de la web.
          child: _BarraPartes(alto: 12, fondo: czPista, separacion: 2, partes: [(financiado, czTinta), (inicial, czAmMarca), (aNum(contado['monto']), czPista)], minimo: 6),
        ),
        const SizedBox(height: 10),
        _FilaLeyenda(color: czTinta, texto: 'Financiado Cashea · ${czPlural(aInt(cashea['facturas']), 'factura', 'facturas')}', valor: czUsd(financiado)),
        const SizedBox(height: 7),
        _FilaLeyenda(color: czAmMarca, texto: 'Inicial del cliente · ${czPlural(aInt(cashea['con_inicial']), 'factura', 'facturas')}', valor: czUsd(inicial)),
        const SizedBox(height: 7),
        _FilaLeyenda(color: czPista, borde: czVacio, texto: 'Contado · ${czPlural(aInt(contado['facturas']), 'factura', 'facturas')}', valor: czUsd(contado['monto'])),
        if (_e.q.isNotEmpty) const _Nota('Esta comparación no mira la búsqueda.'),
      ],
    );
  }

  Widget _pagado(Map<String, dynamic> c) {
    final hay = aInt(c['pagos']) > 0 || aNum(c['ajustes']) > czCero;
    final demora = c['demora'] == null ? null : aNum(c['demora']);
    final semana = _e.semana.isNotEmpty;
    return _Tarjeta(
      titulo: 'Lo que pagó Cashea',
      sub: '${_e.estimado ? 'Estimado, aplicado' : 'Aplicado'} a las semanas ${semana ? 'elegida' : 'del periodo'}',
      hijos: hay
          ? [
              Padding(padding: const EdgeInsets.only(top: 12, bottom: 2), child: MontoCz(aNum(c['pagado']), tamano: 34, color: czTinta)),
              if (aNum(c['bs']) > czCero) Text('${czBs(c['bs'])} en transferencias', style: TextStyle(fontSize: 13, color: czGris)),
              const SizedBox(height: 14),
              _Datos([
                ('Pagos', czNumero(aInt(c['pagos']), 0)),
                ('Demora media', demora == null ? '—' : czPlural(demora.round(), 'día', 'días')),
              ]),
              _Nota(aNum(c['ajustes']) > czCero
                  ? 'Además, ajustes por ${czUsd(c['ajustes'])}. La demora cuenta del domingo de cada semana al día del pago.'
                  : 'La demora cuenta del domingo de cada semana al día del pago.'),
            ]
          : [
              _Vacio(titulo: 'Todavía no hay pagos', texto: 'Cashea no ha pagado nada de ${semana ? 'esa semana' : 'las semanas de este periodo'}.'),
            ],
    );
  }

  // ── Semanas ──

  List<Widget> _semanas() {
    final e = _e;
    if (e.datos == null) {
      return [e.errorDatos != null ? _ErrorCz(texto: e.errorDatos!, alReintentar: e.cargarDatos) : const _Esqueleto(cuantas: 3, filas: true)];
    }
    final todas = e.semanas;
    final sem = todas.reversed.toList();
    var f = 0.0, p = 0.0, a = 0.0, s = 0.0;
    for (final x in todas) {
      f += aNum(x['financiado']);
      p += aNum(x['pagado']);
      a += aNum(x['ajustes']);
      s += aNum(x['saldo']);
    }
    return [
      _CabezaLista(titulo: czPlural(sem.length, 'semana', 'semanas'), lado: 'De la más nueva a la más vieja'),
      if (sem.isEmpty)
        const _Vacio(titulo: 'No hay semanas con ventas ni pagos', texto: 'en este periodo.')
      else ...[
        _velado(
          e.cargandoDatos,
          Column(children: [for (final x in sem) _FilaSemana(s: x, alTocar: () => _abrirSemana(x))]),
        ),
        Container(
          margin: const EdgeInsets.only(top: 2),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(color: czSuelo, borderRadius: BorderRadius.circular(16)),
          child: Column(
            children: [
              Row(children: [Expanded(child: _Pie('Financiado', czUsd(f))), Expanded(child: _Pie('Pagado', czUsd(p)))]),
              const SizedBox(height: 8),
              Row(children: [Expanded(child: _Pie('Ajustes', czUsd(a))), Expanded(child: _Pie('Saldo del periodo', czUsd(s)))]),
            ],
          ),
        ),
      ],
      _Nota('${e.estimado ? 'Lo financiado es exacto; pagado y saldo son estimados por lo que ${e.tiendasDeDatos > 1 ? 'cada tienda' : 'la tienda'} financió cada semana.' : 'Las semanas son del grupo: no cambian con la búsqueda.'}'
          ' Toca una para ver sus facturas, sus pagos y su estado de cuenta.'),
    ];
  }

  Future<void> _abrirSemana(Map<String, dynamic> s) {
    final estado = aMapa(s['estado']);
    final hist = txt(estado, 'clave') == 'historico';
    final lunes = txt(s, 'lunes');
    return _hoja(
      titulo: 'Semana del ${txt(s, 'etiqueta')}',
      hijos: (hoja) => [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [_EstadoSemana(estado), Text('Se cobra del ${txt(s, 'cobro')}', style: TextStyle(fontSize: 13, color: czGris, fontWeight: FontWeight.w600))],
        ),
        Padding(padding: const EdgeInsets.only(top: 6, bottom: 4), child: MontoCz(aNum(hist ? s['historico'] : s['saldo']), tamano: 38, color: czTinta)),
        Text(hist ? 'Ventas de antes del módulo: se ven, pero no se cobran.' : 'Lo que queda por cobrar de esta semana', style: TextStyle(fontSize: 13, color: czGris)),
        const SizedBox(height: 6),
        _Filas([
          ('Facturas', czNumero(aInt(s['facturas']), 0)),
          ('Financiado por Cashea', czUsd(s['financiado'])),
          ('Pagado', czUsd(s['pagado'])),
          ('Ajustes', czUsd(s['ajustes'])),
          if (aNum(s['historico']) > czCero && !hist) ('Ventas de antes del módulo', czUsd(s['historico'])),
          ('Saldo', czUsd(s['saldo'])),
        ]),
        const SizedBox(height: 16),
        _BotonAmarillo(
          texto: 'Ver sus facturas',
          alTocar: () {
            Navigator.of(hoja).pop();
            _e.verSemana(lunes, PestanaCashea.facturas);
            _alinear();
          },
        ),
        const SizedBox(height: 10),
        _BotonClaro(
          texto: 'Ver sus pagos',
          alTocar: () {
            Navigator.of(hoja).pop();
            _e.verSemana(lunes, PestanaCashea.pagos);
            _alinear();
          },
        ),
        const SizedBox(height: 10),
        _BotonClaro(
          texto: 'Estado de cuenta en PDF',
          icono: Icons.picture_as_pdf_outlined,
          alTocar: () {
            Navigator.of(hoja).pop();
            _pdfSemana(lunes);
          },
        ),
      ],
    );
  }

  // ── Facturas ──

  List<Widget> _facturas() {
    final e = _e;
    final buscar = Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: _buscar,
        maxLength: 80,
        textInputAction: TextInputAction.search,
        onChanged: _alEscribir,
        onSubmitted: (t) {
          _demora?.cancel();
          _e.buscar(t);
        },
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: czTinta),
        decoration: campoCz(
          pista: 'Factura, cliente, C.I., teléfono u orden',
          prefijo: Icon(Icons.search_rounded, color: czGris),
          sufijo: _buscar.text.isEmpty ? null : IconButton(tooltip: 'Borrar la búsqueda', onPressed: _quitarBusqueda, icon: Icon(Icons.close_rounded, color: czTinta2)),
        ),
      ),
    );
    final hijos = <Widget>[buscar];
    if (e.errorFac != null && !e.cargandoFac) {
      hijos.add(_ErrorCz(texto: e.errorFac!, alReintentar: e.cargarFacturas));
      return hijos;
    }
    if (e.facSucia && e.facturas.isEmpty) {
      hijos.add(const _Esqueleto(cuantas: 4, filas: true));
      return hijos;
    }
    final lado = e.semana.isNotEmpty ? 'Semana del ${e.etiquetaDe(e.semana)}' : txt(e.periodoInfo, 'titulo');
    hijos.add(_CabezaLista(titulo: czPlural(e.facTotal, 'factura', 'facturas'), lado: lado));
    if (e.facturas.isEmpty) {
      hijos.add(_Vacio(
        titulo: e.q.isNotEmpty ? 'Nada coincide con «${e.q}»' : 'No hay facturas con Cashea',
        texto: e.q.isNotEmpty ? 'Prueba con otro dato: factura, cliente, C.I., teléfono u orden.' : 'en este periodo.',
      ));
      return hijos;
    }
    hijos.add(_velado(
      e.cargandoFac,
      Column(children: [for (final f in e.facturas) _FilaFactura(f: f, hoy: e.hoy, alTocar: () => _abrirFactura(f))]),
    ));
    if (e.facturas.length < e.facTotal) {
      final faltan = e.facTotal - e.facturas.length;
      hijos.add(Padding(
        padding: const EdgeInsets.only(top: 2),
        child: _BotonClaro(
          texto: e.cargandoMasFac ? 'Cargando…' : 'Ver ${czNumero(math.min(e.facPorPagina, faltan), 0)} más · quedan ${czNumero(faltan, 0)}',
          alTocar: e.cargandoMasFac ? null : () => e.cargarFacturas(mas: true),
        ),
      ));
    }
    return hijos;
  }

  Future<void> _abrirFactura(Map<String, dynamic> f) {
    final fecha = txt(f, 'fecha');
    final tel = txt(f, 'telefono');
    final historico = aBool(f['historico']);
    return _hoja(
      titulo: 'Factura ${txt(f, 'factura')}',
      hijos: (hoja) => [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('${czFechaCorta(fecha, _e.hoy)} · ${czHora(fecha)}', style: TextStyle(fontSize: 13, color: czGris, fontWeight: FontWeight.w600)),
            if (historico) _Etiqueta('Antes del módulo', fondo: czSuelo, letra: czTinta2),
          ],
        ),
        Padding(padding: const EdgeInsets.only(top: 6, bottom: 4), child: MontoCz(aNum(f['cashea']), tamano: 38, color: czTinta)),
        Text('Lo que financia Cashea: el ${aInt(f['porcentaje'])} % de la factura', style: TextStyle(fontSize: 13, color: czGris)),
        const SizedBox(height: 6),
        _Filas([
          ('Cliente', txt(f, 'cliente').isEmpty ? '—' : txt(f, 'cliente')),
          if (txt(f, 'documento').isNotEmpty) ('C.I. / RIF', txt(f, 'documento')),
          if (tel.isNotEmpty) ('Teléfono', tel),
          ('Tienda', txt(f, 'ubicacion')),
          ('Total de la factura', czUsd(f['total'])),
          ('Inicial en la tienda', '${czUsd(f['inicial'])} · ${czPctTxt(czPctInicial(f))}'),
          ('Orden Cashea', txt(f, 'orden').isEmpty ? '—' : txt(f, 'orden')),
          ('Semana', txt(f, 'semana')),
          if (aNum(f['devuelto']) > czCero) ('Devuelto', czUsd(f['devuelto'])),
        ], alTocar: {
          if (tel.isNotEmpty) 'Teléfono': () => abrirEnlace(hoja, 'tel:${tel.replaceAll(RegExp(r'[^\d+]'), '')}'),
        }),
        if (historico) const _Nota('Es una venta de antes del módulo: se ve, pero no suma a lo que debe Cashea.'),
      ],
    );
  }

  // ── Pagos ──

  List<Widget> _pagos() {
    final e = _e;
    final hijos = <Widget>[
      if (e.puedePagar) ...[
        _BotonAmarillo(texto: 'Registrar pago de Cashea', icono: Icons.add_rounded, alto: 52, alTocar: () => abrirPagoCashea(context, e)),
        const SizedBox(height: 14),
      ],
    ];
    if (e.errorPag != null && !e.cargandoPag) {
      hijos.add(_ErrorCz(texto: e.errorPag!, alReintentar: e.cargarPagos));
      return hijos;
    }
    if (e.pagSucia && e.pagos.isEmpty) {
      hijos.add(const _Esqueleto(cuantas: 3, filas: true));
      return hijos;
    }
    final nA = e.pagos.where((p) => txt(p, 'tipo') == 'ajuste').length;
    final nP = e.pagos.length - nA;
    final semana = e.semana.isNotEmpty;
    hijos.add(_CabezaLista(
      titulo: '${czPlural(nP, 'pago', 'pagos')}${nA > 0 ? ' y ${czPlural(nA, 'ajuste', 'ajustes')}' : ''}',
      lado: semana ? 'Semana del ${e.etiquetaDe(e.semana)}' : 'Semanas del periodo',
    ));
    if (e.pagos.isEmpty) {
      hijos.add(_Vacio(
        titulo: 'Cashea no ha pagado nada',
        texto: 'de ${semana ? 'esa semana' : 'las semanas de este periodo'}.${e.puedePagar ? ' Cuando pague, anótalo aquí con su soporte.' : ''}',
      ));
    } else {
      hijos.add(_velado(e.cargandoPag, Column(children: [for (final p in e.pagos) _FilaPago(p: p, hoy: e.hoy)])));
    }
    hijos.add(_Nota('Los pagos y los ajustes no se borran: se anulan con su motivo y quedan aquí, tachados.'
        '${e.puedePagar ? ' Los ajustes y las anulaciones se hacen en el módulo Cashea del sistema.' : ''}'));
    return hijos;
  }

  // ── La hoja de abajo (el «atrás» del teléfono la cierra) ──

  Future<void> _hoja({required String titulo, required List<Widget> Function(BuildContext hoja) hijos}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: czTarjeta,
      constraints: const BoxConstraints(maxWidth: 640),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (hoja) => HojaCz(titulo: titulo, hijos: hijos(hoja)),
    );
  }
}

/// El cielo de arriba: de día el amarillo de Cashea que se va a blanco; de noche, un resplandor amarillo apagado que se
/// funde con el fondo. También lo usa el «Cobro por Cashea» (`cobro_cashea.dart`).
class CieloCz extends StatelessWidget {
  const CieloCz({super.key});

  @override
  Widget build(BuildContext context) {
    final noche = pal.nocturno;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: noche
              ? [const Color(0xFF3D3700), Color.lerp(const Color(0xFF3D3700), pal.fondo, 0.6)!, pal.fondo]
              : const [czAmarillo, Color(0xFFFFF066), Color(0xFFFFF9C8), Colors.white],
          stops: noche ? const [0, 0.45, 1] : const [0, 0.34, 0.66, 1],
        ),
      ),
    );
  }
}

class _CabeceraPestanas extends SliverPersistentHeaderDelegate {
  _CabeceraPestanas(this.hijo);

  final Widget hijo;

  @override
  double get minExtent => _altoPestanas;

  @override
  double get maxExtent => _altoPestanas;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => SizedBox.expand(child: hijo);

  @override
  bool shouldRebuild(covariant _CabeceraPestanas old) => true;
}

// ── Lo que debe Cashea: la tarjeta negra ──

class _TarjetaDeuda extends StatelessWidget {
  const _TarjetaDeuda({required this.e, required this.animar});

  final CasheaEstado e;
  final bool animar;

  @override
  Widget build(BuildContext context) {
    final d = e.datos == null ? null : e.deuda;
    final esperando = d == null && e.errorDatos == null;
    final total = aNum(d?['total']);
    final partes = [
      (aNum(d?['vencido']), const Color(0xFFFF7A59), 'Vencido'),
      (aNum(d?['por_cobrar']), czAmarillo, 'Se cobra esta semana'),
      (aNum(d?['en_curso']), const Color(0xFF9B9A90), 'Semana en curso'),
    ];
    final positivas = partes.where((p) => p.$1 > czCero).toList();
    final u = d == null ? null : (d['ultimo_pago'] is Map<String, dynamic> ? d['ultimo_pago'] as Map<String, dynamic> : null);
    final duracion = animar ? const Duration(milliseconds: 900) : Duration.zero;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: czNegro,
        borderRadius: BorderRadius.circular(26),
        border: pal.nocturno ? Border.all(color: const Color(0xFF2C2C29)) : null,
        boxShadow: pal.nocturno ? null : const [BoxShadow(color: Color(0xA6282200), blurRadius: 34, offset: Offset(0, 22), spreadRadius: -22)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            e.estimado ? 'Cashea le debe a ${e.tiendaDeDatos.isEmpty ? 'esta tienda' : e.tiendaDeDatos}' : 'Cashea le debe al grupo',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFFD8D7CE)),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 14),
            child: SizedBox(
              height: 50,
              child: Align(
                alignment: Alignment.centerLeft,
                child: esperando
                    ? const _Hueso(ancho: 0.62, alto: 40, oscuro: true)
                    : d == null
                        ? const Text('—', style: TextStyle(fontSize: 46, fontWeight: FontWeight.w800, color: Colors.white))
                        : TweenAnimationBuilder<double>(
                            tween: Tween<double>(begin: animar ? 0.0 : total, end: total),
                            duration: duracion,
                            curve: Curves.easeOutQuart,
                            builder: (context, v, _) => MontoCz(r2(v), tamano: 46, color: Colors.white),
                          ),
              ),
            ),
          ),
          Semantics(
            label: positivas.isEmpty ? (esperando ? 'Cargando' : 'Cashea no debe nada ahora') : positivas.map((p) => '${p.$3} ${czUsd(p.$1)}').join(', '),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 10,
                child: TweenAnimationBuilder<double>(
                  // Una llave nueva cuando llegan los datos: la barra se descubre entonces, no mientras se espera.
                  key: ValueKey(d != null),
                  tween: Tween<double>(begin: animar && positivas.isNotEmpty ? 0.0 : 1.0, end: 1.0),
                  duration: animar ? const Duration(milliseconds: 700) : Duration.zero,
                  curve: Curves.easeOutQuint,
                  builder: (context, k, hijo) => ColoredBox(
                    color: const Color(0xFF2C2C29),
                    child: ClipRect(child: Align(alignment: Alignment.centerLeft, widthFactor: k, child: hijo)),
                  ),
                  child: _BarraPartes(alto: 10, fondo: const Color(0xFF2C2C29), separacion: 3, partes: [for (final p in positivas) (p.$1, p.$2)], minimo: 6),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (esperando) ...[
            for (final a in const [0.8, 0.7, 0.75])
              Padding(padding: const EdgeInsets.only(bottom: 11), child: _Hueso(ancho: a, alto: 14, oscuro: true)),
          ] else if (d != null) ...[
            _FilaDeuda(
              color: partes[0].$2,
              titulo: 'Vencido',
              valor: partes[0].$1,
              detalle: partes[0].$1 > czCero
                  ? '${czPlural(aInt(d['vencido_semanas']), 'semana', 'semanas')}'
                      '${aInt(d['vencido_dias_max']) > 0 ? ' · la más vieja, hace ${czPlural(aInt(d['vencido_dias_max']), 'día', 'días')}' : ''}'
                  : 'Nada vencido',
            ),
            _FilaDeuda(color: partes[1].$2, titulo: 'Se cobra esta semana', valor: partes[1].$1, detalle: 'Lo vendido del ${txt(d, 'por_cobrar_etiqueta')}'),
            _FilaDeuda(color: partes[2].$2, titulo: 'Semana en curso', valor: partes[2].$1, detalle: '${txt(d, 'en_curso_etiqueta')} · se cobra la próxima'),
          ],
          Container(
            margin: const EdgeInsets.only(top: 3),
            padding: const EdgeInsets.only(top: 12),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFF2C2C29)))),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    d == null
                        ? (esperando ? 'Último pago' : 'No se pudo cargar lo que debe Cashea.')
                        : u == null
                            ? 'Cashea todavía no ha hecho ningún pago.'
                            : 'Último pago · ${czFechaCorta(txt(u, 'fecha'), e.hoy)}${u['bs'] != null ? ' · ${czBs(u['bs'])}' : ''}',
                    style: const TextStyle(fontSize: 13, color: Color(0xFFC9C8BF)),
                  ),
                ),
                if (u != null) ...[
                  const SizedBox(width: 10),
                  Text(czUsd(u['usd']), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white, fontFeatures: _tabular)),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              e.estimado
                  ? 'Estimado: lo financiado es exacto y lo pagado sale de lo que ${e.tiendasDeDatos > 1 ? 'cada tienda' : 'esta tienda'} financió cada semana, porque Cashea paga todo junto.'
                  : 'Es la deuda de todo el grupo: Cashea paga todo junto, así que no cambia con el periodo.',
              style: const TextStyle(fontSize: 12, color: Color(0xFF8D8C83), height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilaDeuda extends StatelessWidget {
  const _FilaDeuda({required this.color, required this.titulo, required this.valor, required this.detalle});

  final Color color;
  final String titulo;
  final double valor;
  final String detalle;

  @override
  Widget build(BuildContext context) {
    final cero = valor <= czCero;
    final apagado = cero ? const Color(0xFF8D8C83) : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(width: 10, height: 10, margin: const EdgeInsets.only(top: 5, right: 10), decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(child: Text(titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: apagado ?? const Color(0xFFF3F2EB)))),
                    Text(czUsd(valor), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: apagado ?? Colors.white, fontFeatures: _tabular)),
                  ],
                ),
                const SizedBox(height: 1),
                Text(detalle, style: const TextStyle(fontSize: 12.5, color: Color(0xFFAEADA3))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// El aviso azul: lo que hay que saber para leer lo de arriba, y qué toca cobrar ahora.
class _AvisoAzul extends StatelessWidget {
  const _AvisoAzul({required this.deuda});

  final Map<String, dynamic>? deuda;

  @override
  Widget build(BuildContext context) {
    const base = 'Lo vendido en una semana (de lunes a domingo), Cashea lo paga la semana siguiente';
    final d = deuda;
    final texto = d == null
        ? '$base.'
        : aNum(d['por_cobrar']) > czCero
            ? '$base: esta semana toca cobrar ${czUsd(d['por_cobrar'])}, lo vendido del ${txt(d, 'por_cobrar_etiqueta')}.'
            : '$base: lo de esta semana (${txt(d, 'en_curso_etiqueta')}) se cobra la próxima.';
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: czAzulVelo, borderRadius: BorderRadius.circular(16)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: Icon(Icons.info_rounded, size: 20, color: czAzul)),
          const SizedBox(width: 10),
          Expanded(child: Text(texto, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: czAzul, height: 1.42))),
        ],
      ),
    );
  }
}

// ── Periodo y tienda ──

class _Filtros extends StatelessWidget {
  const _Filtros({required this.e, required this.alQuitarBusqueda});

  final CasheaEstado e;
  final VoidCallback alQuitarBusqueda;

  Future<void> _fecha(BuildContext context, bool esDesde) async {
    final hoy = czDia(e.hoy) ?? DateTime.now();
    final actual = czDia(esDesde ? e.desde : e.hasta) ?? hoy;
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: hoy,
      initialDate: actual.isAfter(hoy) ? hoy : actual,
      helpText: esDesde ? 'Desde' : 'Hasta',
    );
    if (d == null) return;
    final iso = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final desde = esDesde ? iso : (e.desde.isEmpty ? e.hoy : e.desde);
    final hasta = esDesde ? (e.hasta.isEmpty ? e.hoy : e.hasta) : iso;
    e.ponerRango(desde, hasta);
  }

  @override
  Widget build(BuildContext context) {
    final p = e.periodoInfo;
    final titulo = txt(p, 'titulo');
    final activos = <Widget>[
      if (e.semana.isNotEmpty) _ChipActivo(texto: 'Semana del ${e.etiquetaDe(e.semana)}', quitar: 'Quitar la semana', alQuitar: e.quitarSemana),
      if (e.q.isNotEmpty) _ChipActivo(texto: '«${e.q}»', quitar: 'Quitar la búsqueda', alQuitar: alQuitarBusqueda),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Segmentado(valor: e.periodo, opciones: czPeriodos, alElegir: e.ponerPeriodo),
          const SizedBox(height: 10),
          Row(
            children: [
              if (e.seMueve)
                IconButton.outlined(
                  tooltip: 'Periodo anterior',
                  onPressed: e.anterior == null ? null : () => e.mover(-1),
                  style: _estiloFlecha(),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    children: [
                      Text(titulo.isEmpty ? ' ' : titulo,
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.35, color: czTinta)),
                      Text(txt(p, 'rango').isEmpty ? ' ' : txt(p, 'rango'),
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: czGris, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
              if (e.seMueve)
                IconButton.outlined(
                  tooltip: 'Periodo siguiente',
                  onPressed: e.puedeSiguiente ? () => e.mover(1) : null,
                  style: _estiloFlecha(),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
            ],
          ),
          if (e.periodo == 'rango') ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _BotonFecha(etiqueta: 'Desde', valor: e.desde, alTocar: () => _fecha(context, true))),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text('al', style: TextStyle(fontSize: 13, color: czGris, fontWeight: FontWeight.w600))),
                Expanded(child: _BotonFecha(etiqueta: 'Hasta', valor: e.hasta, alTocar: () => _fecha(context, false))),
              ],
            ),
          ],
          if (e.ubicaciones.length > 1) ...[
            const SizedBox(height: 10),
            _SelectorTienda(e: e),
          ],
          if (activos.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: activos),
          ],
        ],
      ),
    );
  }

  ButtonStyle _estiloFlecha() => IconButton.styleFrom(
        foregroundColor: czTinta,
        backgroundColor: czTarjeta,
        disabledForegroundColor: czGris.withAlpha(0x66),
        side: BorderSide(color: czLinea, width: 1.5),
      );
}

/// Día, Semana, Mes, Año, Rango y Todo: la píldora elegida en amarillo. Son seis en un teléfono de 360: cada una ocupa según su
/// nombre, porque a partes iguales «Semana» no cabe.
class _Segmentado extends StatelessWidget {
  const _Segmentado({required this.valor, required this.opciones, required this.alElegir});

  final String valor;
  final List<(String, String)> opciones;
  final ValueChanged<String> alElegir;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: czSuelo, borderRadius: BorderRadius.circular(999), border: Border.all(color: czLinea)),
      child: Row(
        children: [
          for (final o in opciones)
            Expanded(
              flex: o.$2.length + 3,
              child: Semantics(
                button: true,
                selected: o.$1 == valor,
                child: Material(
                  color: o.$1 == valor ? czAmarillo : Colors.transparent,
                  shape: const StadiumBorder(),
                  elevation: o.$1 == valor ? 1 : 0,
                  shadowColor: const Color(0x2E3C3200),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: () => alElegir(o.$1),
                    child: SizedBox(
                      height: 40,
                      child: Center(
                        child: Text(
                          o.$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: o.$1 == valor ? czTintaFija : czTinta2),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BotonFecha extends StatelessWidget {
  const _BotonFecha({required this.etiqueta, required this.valor, required this.alTocar});

  final String etiqueta;
  final String valor;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: alTocar,
      icon: Icon(Icons.calendar_today_rounded, size: 17, color: czTinta2),
      label: Text(valor.isEmpty ? etiqueta : czFechaLarga(valor), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: czTinta)),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        backgroundColor: czTarjeta,
        side: BorderSide(color: czLinea, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}

/// Las tiendas de lo que se ve, una o varias (como el Select2 múltiple de la web, 11 nov 2026). Tocarlo abre la hoja
/// con las casillas; lo marcado se pide al tocar «Ver», no en cada casilla: la hoja tapa la página, y recargar debajo
/// de ella por cada toque sería pedir para nadie.
class _SelectorTienda extends StatelessWidget {
  const _SelectorTienda({required this.e});

  final CasheaEstado e;

  @override
  Widget build(BuildContext context) {
    final n = e.elegidas.length;
    final nombre = e.nombreUbicacion;
    final texto = n == 0 ? 'Todas las tiendas' : (nombre.isEmpty ? 'Una tienda' : nombre);
    return Semantics(
      label: 'Tiendas',
      child: Material(
        color: czTarjeta,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: czLinea, width: 1.5)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('cz-tiendas'),
          onTap: () => _HojaTiendas.abrir(context, e),
          child: SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsets.only(left: 12, right: 10),
              child: Row(
                children: [
                  Icon(Icons.storefront_outlined, size: 20, color: czTinta2),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(texto,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: czTinta)),
                  ),
                  // Cuántas van marcadas, cuando son varias: el nombre puede no caber, la cuenta sí.
                  if (n > 1) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: czAmarillo, borderRadius: BorderRadius.circular(999)),
                      child: Text('$n', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: czTintaFija)),
                    ),
                  ],
                  const SizedBox(width: 4),
                  Icon(Icons.expand_more_rounded, color: czTinta2),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// La hoja de las tiendas: «Todas las tiendas» arriba (la deuda del grupo) y una casilla por tienda. Marcar todas no es lo
/// mismo que «Todas»: con ellas marcadas la deuda es la suma estimada de cada una, como en la web, así que se dejan
/// distintas. Cerrarla sin «Ver» no cambia nada.
class _HojaTiendas extends StatefulWidget {
  const _HojaTiendas({required this.e});

  final CasheaEstado e;

  static Future<void> abrir(BuildContext context, CasheaEstado e) async {
    final r = await showModalBottomSheet<List<int>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: czTarjeta,
      constraints: const BoxConstraints(maxWidth: 640),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => _HojaTiendas(e: e),
    );
    if (r != null) e.ponerUbicaciones(r);
  }

  @override
  State<_HojaTiendas> createState() => _HojaTiendasEstado();
}

class _HojaTiendasEstado extends State<_HojaTiendas> {
  late final Set<int> _marcadas = {...widget.e.elegidas};

  void _alternar(int id) => setState(() => _marcadas.contains(id) ? _marcadas.remove(id) : _marcadas.add(id));

  @override
  Widget build(BuildContext context) {
    final e = widget.e;
    final n = _marcadas.length;
    final abajo = MediaQuery.paddingOf(context).bottom;
    return HojaCz(
      titulo: 'Tiendas',
      hijos: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text('Marca una o varias. Con varias, la deuda es la de todas juntas y lo pagado se estima por lo que financió cada una.',
              style: TextStyle(fontSize: 14, color: czGris, height: 1.4)),
        ),
        _FilaTienda(
          nombre: 'Todas las tiendas',
          sub: 'La deuda del grupo',
          marcada: n == 0,
          redonda: true,
          alTocar: () => setState(_marcadas.clear),
        ),
        Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Divider(height: 1, color: czLinea)),
        for (final u in e.ubicaciones) _FilaTienda(nombre: u.nombre, marcada: _marcadas.contains(u.id), alTocar: () => _alternar(u.id)),
      ],
      pie: Container(
        padding: EdgeInsets.fromLTRB(16, 10, 16, 12 + abajo),
        decoration: BoxDecoration(color: czTarjeta, border: Border(top: BorderSide(color: czLinea))),
        child: FilledButton(
          key: const ValueKey('cz-tiendas-ver'),
          // Solo las que siguen en la lista: una que ya no está no se puede desmarcar, así que no se arrastra.
          onPressed: () => Navigator.of(context).pop([for (final u in e.ubicaciones) if (_marcadas.contains(u.id)) u.id]),
          style: FilledButton.styleFrom(
            backgroundColor: czTinta,
            foregroundColor: czSobreTinta,
            minimumSize: const Size.fromHeight(50),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
            textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
          ),
          child: Text(n == 0 ? 'Ver todas las tiendas' : (n == 1 ? 'Ver esta tienda' : 'Ver estas $n tiendas')),
        ),
      ),
    );
  }
}

/// Una fila de la hoja de tiendas: la casilla a la izquierda y el nombre. «Todas» lleva un círculo (es una opción, no
/// una casilla que se suma a las demás).
class _FilaTienda extends StatelessWidget {
  const _FilaTienda({required this.nombre, required this.marcada, required this.alTocar, this.sub, this.redonda = false});

  final String nombre;
  final String? sub;
  final bool marcada;
  final bool redonda;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final forma = redonda ? const CircleBorder() : RoundedRectangleBorder(borderRadius: BorderRadius.circular(7));
    return Semantics(
      checked: marcada,
      inMutuallyExclusiveGroup: redonda,
      child: InkWell(
        onTap: alTocar,
        borderRadius: BorderRadius.circular(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  curve: Curves.easeOut,
                  width: 26,
                  height: 26,
                  decoration: ShapeDecoration(
                    color: marcada ? czAmarillo : Colors.transparent,
                    shape: forma.copyWith(side: BorderSide(color: marcada ? czAmMarca : czGris, width: 2)),
                  ),
                  child: marcada ? const Icon(Icons.check_rounded, size: 18, color: czTintaFija) : null,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(nombre, style: TextStyle(fontSize: 16, fontWeight: marcada ? FontWeight.w700 : FontWeight.w600, color: czTinta)),
                      if (sub != null) Text(sub!, style: TextStyle(fontSize: 13, color: czGris)),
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
}

/// Lo que acota además del periodo: la semana elegida y la búsqueda. Cada uno se quita con su ✕.
class _ChipActivo extends StatelessWidget {
  const _ChipActivo({required this.texto, required this.quitar, required this.alQuitar});

  final String texto;
  final String quitar;
  final VoidCallback alQuitar;

  @override
  Widget build(BuildContext context) {
    return InputChip(
      label: Text(texto),
      labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: czSobreTinta),
      backgroundColor: czTinta,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      deleteIcon: Icon(Icons.close_rounded, size: 16, color: czSobreTinta),
      deleteButtonTooltipMessage: quitar,
      onDeleted: alQuitar,
    );
  }
}

// ── Piezas ──

class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.titulo, this.sub, required this.hijos});

  final String titulo;
  final String? sub;
  final List<Widget> hijos;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: czTarjeta,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: czLinea),
        boxShadow: pal.nocturno
            ? null
            : const [
                BoxShadow(color: Color(0x0A11110A), blurRadius: 2, offset: Offset(0, 1)),
                BoxShadow(color: Color(0x4D11110A), blurRadius: 24, offset: Offset(0, 10), spreadRadius: -20),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(header: true, child: Text(titulo, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, letterSpacing: -0.25, color: czTinta))),
          if (sub != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub!, style: TextStyle(fontSize: 13, color: czGris))),
          ...hijos,
        ],
      ),
    );
  }
}

const _diasCortos = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];

/// «La semana día a día» (periodo Día), como en la web: los siete días con lo financiado y las facturas de cada uno. Tocar uno
/// lo abre y «Ver la semana entera» pasa a Semana. Los que aún no llegan, apagados; hoy lleva su punto.
class _DiasDeLaSemana extends StatefulWidget {
  const _DiasDeLaSemana({required this.dias, required this.abierto, required this.hoy, required this.alAbrir, required this.alVerSemana});

  final List<Map<String, dynamic>> dias;
  final String abierto;
  final String hoy;
  final ValueChanged<String> alAbrir;
  final ValueChanged<String> alVerSemana;

  @override
  State<_DiasDeLaSemana> createState() => _DiasDeLaSemanaState();
}

class _DiasDeLaSemanaState extends State<_DiasDeLaSemana> {
  static const _ancho = 104.0;
  static const _hueco = 8.0;

  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _aLaVista(animar: false);
  }

  @override
  void didUpdateWidget(_DiasDeLaSemana antes) {
    super.didUpdateWidget(antes);
    if (antes.abierto != widget.abierto) _aLaVista(animar: true);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// El día abierto queda a la vista: las flechas pueden llevarlo a un extremo de la tira.
  void _aLaVista({required bool animar}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final i = widget.dias.indexWhere((d) => aTexto(d['fecha']) == widget.abierto);
      if (i < 0) return;
      final p = _scroll.position;
      final meta = (i * (_ancho + _hueco) - (p.viewportDimension - _ancho) / 2).clamp(0.0, p.maxScrollExtent);
      if (animar && !MediaQuery.disableAnimationsOf(context)) {
        _scroll.animateTo(meta, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
      } else {
        _scroll.jumpTo(meta);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final dias = widget.dias;
    final lunes = aTexto(dias.first['fecha']);
    final total = dias.fold<double>(0, (a, d) => a + aNum(d['financiado']));
    final mayor = dias.fold<double>(0, (a, d) => math.max(a, aNum(d['financiado'])));
    return _Tarjeta(
      titulo: 'La semana día a día',
      sub: 'Lo financiado por Cashea del ${czEtiquetaSemana(lunes)}',
      hijos: [
        const SizedBox(height: 12),
        SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < dias.length; i++)
                Padding(
                  padding: EdgeInsets.only(right: i == dias.length - 1 ? 0 : _hueco),
                  child: _Dia(
                    ancho: _ancho,
                    dia: dias[i],
                    mayor: mayor,
                    abierto: aTexto(dias[i]['fecha']) == widget.abierto,
                    esHoy: aTexto(dias[i]['fecha']) == widget.hoy,
                    alTocar: aBool(dias[i]['futuro']) ? null : () => widget.alAbrir(aTexto(dias[i]['fecha'])),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _BotonClaro(texto: 'Ver la semana entera · ${czUsd(total)}', alTocar: () => widget.alVerSemana(lunes)),
      ],
    );
  }
}

class _Dia extends StatefulWidget {
  const _Dia({required this.ancho, required this.dia, required this.mayor, required this.abierto, required this.esHoy, required this.alTocar});

  final double ancho;
  final Map<String, dynamic> dia;
  final double mayor;
  final bool abierto;
  final bool esHoy;
  final VoidCallback? alTocar;

  @override
  State<_Dia> createState() => _DiaState();
}

class _DiaState extends State<_Dia> {
  bool _pulsado = false;

  @override
  Widget build(BuildContext context) {
    final d = widget.dia;
    final fecha = czDia(aTexto(d['fecha']));
    final nombre = fecha == null ? '' : '${_diasCortos[fecha.weekday - 1]} ${fecha.day}';
    final futuro = aBool(d['futuro']);
    final financiado = aNum(d['financiado']);
    final facturas = czPlural(aInt(d['facturas']), 'factura', 'facturas');
    final on = widget.abierto;
    // Sobre el amarillo la tinta es siempre la oscura, también de noche.
    final tinta = on ? czTintaFija : czTinta;
    final alto = widget.mayor > czCero ? math.max(3.0, financiado / widget.mayor * 44) : 3.0;
    final radio = BorderRadius.circular(16);
    return Semantics(
      button: true,
      selected: on,
      enabled: !futuro,
      excludeSemantics: true,
      onTap: widget.alTocar,
      label: '$nombre${widget.esHoy ? ' (hoy)' : ''}${futuro ? ': aún no llega' : ': ${czUsd(financiado)}, $facturas'}',
      child: Opacity(
        opacity: futuro ? 0.5 : 1,
        child: AnimatedScale(
          scale: _pulsado ? 0.97 : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: widget.ancho,
            decoration: BoxDecoration(color: on ? czAmarillo : czTarjeta, borderRadius: radio, border: Border.all(color: on ? czAmMarca : czLinea)),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: radio,
                onTap: widget.alTocar,
                onHighlightChanged: (v) => setState(() => _pulsado = v),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: tinta))),
                          if (widget.esHoy) Container(width: 7, height: 7, decoration: BoxDecoration(color: tinta, shape: BoxShape.circle)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        height: 46,
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: Container(
                            width: 14,
                            height: alto,
                            decoration: BoxDecoration(
                              color: futuro ? czLinea : tinta,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(4), bottom: Radius.circular(2)),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(futuro ? '—' : czUsd(financiado),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: -0.15, color: tinta)),
                      const SizedBox(height: 4),
                      Text(futuro ? 'aún no llega' : facturas,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: on ? czTintaFija.withAlpha(0xB3) : czGris)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Una barra partida en trozos proporcionales, cada uno con su color.
class _BarraPartes extends StatelessWidget {
  const _BarraPartes({required this.alto, required this.fondo, required this.separacion, required this.partes, required this.minimo});

  final double alto;
  final Color fondo;
  final double separacion;
  final List<(double, Color)> partes;
  final double minimo;

  @override
  Widget build(BuildContext context) {
    final validas = partes.where((p) => p.$1 > czCero).toList();
    final suma = validas.fold<double>(0, (a, p) => a + p.$1);
    return ClipRRect(
      borderRadius: BorderRadius.circular(alto / 2),
      child: Container(
        height: alto,
        color: fondo,
        child: suma <= czCero
            ? null
            : LayoutBuilder(
                builder: (context, caja) {
                  final libre = caja.maxWidth - separacion * (validas.length - 1);
                  return Row(
                    children: [
                      for (var i = 0; i < validas.length; i++) ...[
                        if (i > 0) SizedBox(width: separacion),
                        Container(
                          width: math.min(libre, math.max(minimo, libre * validas[i].$1 / suma)),
                          decoration: BoxDecoration(color: validas[i].$2, borderRadius: BorderRadius.circular(3)),
                        ),
                      ],
                    ],
                  );
                },
              ),
      ),
    );
  }
}

class _FilaLeyenda extends StatelessWidget {
  const _FilaLeyenda({required this.color, required this.texto, required this.valor, this.pct, this.borde});

  final Color color;
  final String texto;
  final String valor;
  final String? pct;
  final Color? borde;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3), border: borde == null ? null : Border.all(color: borde!)),
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(texto, style: TextStyle(fontSize: 13.5, color: czTinta2))),
        Text(valor, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: czTinta, fontFeatures: _tabular)),
        if (pct != null)
          SizedBox(
            width: 50,
            child: Text(pct!, textAlign: TextAlign.right, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: czGris, fontFeatures: _tabular)),
          ),
      ],
    );
  }
}

/// Los cuadritos grises de cifras sueltas (ticket promedio, pagos, demora).
class _Datos extends StatelessWidget {
  const _Datos(this.datos);

  final List<(String, String)> datos;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < datos.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 9),
                decoration: BoxDecoration(color: czSuelo, borderRadius: BorderRadius.circular(14)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(datos[i].$1, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: czGris, height: 1.25)),
                    const SizedBox(height: 3),
                    Text(datos[i].$2, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: czTinta, letterSpacing: -0.15, fontFeatures: _tabular)),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Clave extends StatelessWidget {
  const _Clave({required this.color, required this.texto});

  final Color color;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(texto, style: TextStyle(fontSize: 12, color: czTinta2, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

class _Nota extends StatelessWidget {
  const _Nota(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 12, 2, 0),
      child: Text(texto, style: TextStyle(fontSize: 12.5, color: czGris, height: 1.45)),
    );
  }
}

class _Vacio extends StatelessWidget {
  const _Vacio({required this.titulo, required this.texto});

  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 14, bottom: 2),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: czSuelo, borderRadius: BorderRadius.circular(16)),
      child: Column(
        children: [
          Text(titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: czTinta)),
          const SizedBox(height: 2),
          Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: czTinta2)),
        ],
      ),
    );
  }
}

class _ErrorCz extends StatelessWidget {
  const _ErrorCz({required this.texto, required this.alReintentar});

  final String texto;
  final Future<void> Function() alReintentar;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
      decoration: BoxDecoration(color: czRojoVelo, borderRadius: BorderRadius.circular(18)),
      child: Semantics(
        liveRegion: true,
        child: Column(
          children: [
            Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: czRojo, height: 1.4)),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: alReintentar,
              style: FilledButton.styleFrom(backgroundColor: czTinta, foregroundColor: czSobreTinta, minimumSize: const Size(140, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15))),
              child: const Text('Reintentar', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Un hueso del esqueleto, quieto (sin ruedas girando ni brillos que nunca terminan).
class _Hueso extends StatelessWidget {
  const _Hueso({required this.ancho, required this.alto, this.oscuro = false});

  final double ancho;
  final double alto;
  final bool oscuro;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      widthFactor: ancho,
      alignment: Alignment.centerLeft,
      child: Container(height: alto, decoration: BoxDecoration(color: oscuro ? const Color(0xFF262624) : czLinea, borderRadius: BorderRadius.circular(8))),
    );
  }
}

class _Esqueleto extends StatelessWidget {
  const _Esqueleto({required this.cuantas, this.filas = false});

  final int cuantas;
  final bool filas;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Column(
        children: [
          for (var i = 0; i < cuantas; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: czTarjeta, borderRadius: BorderRadius.circular(filas ? 20 : 22), border: Border.all(color: czLinea)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _Hueso(ancho: 0.6, alto: 16),
                  const SizedBox(height: 10),
                  _Hueso(ancho: filas ? 0.85 : 0.7, alto: filas ? 12 : 32),
                  if (!filas) ...[const SizedBox(height: 14), const _Hueso(ancho: 1, alto: 12)],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _BotonAmarillo extends StatelessWidget {
  const _BotonAmarillo({required this.texto, required this.alTocar, this.icono, this.alto = 48});

  final String texto;
  final VoidCallback? alTocar;
  final IconData? icono;
  final double alto;

  @override
  Widget build(BuildContext context) {
    final estilo = FilledButton.styleFrom(
      backgroundColor: czAmarillo,
      foregroundColor: czTintaFija,
      minimumSize: Size.fromHeight(alto),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15), side: const BorderSide(color: Color(0x1F786400))),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
    );
    return icono == null
        ? FilledButton(onPressed: alTocar, style: estilo, child: Text(texto))
        : FilledButton.icon(onPressed: alTocar, style: estilo, icon: Icon(icono, size: 21), label: Text(texto));
  }
}

class _BotonClaro extends StatelessWidget {
  const _BotonClaro({required this.texto, required this.alTocar, this.icono, this.bajando = false});

  final String texto;
  final VoidCallback? alTocar;
  final IconData? icono;
  final bool bajando;

  @override
  Widget build(BuildContext context) {
    final estilo = OutlinedButton.styleFrom(
      foregroundColor: czTinta,
      backgroundColor: czSuelo,
      minimumSize: const Size.fromHeight(48),
      side: BorderSide(color: czLinea),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
    );
    final etiqueta = Text(bajando ? 'Bajando…' : texto, maxLines: 1, overflow: TextOverflow.ellipsis);
    if (bajando) {
      return OutlinedButton.icon(
        onPressed: null,
        style: estilo,
        icon: SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2.2, color: czTinta2)),
        label: etiqueta,
      );
    }
    return icono == null
        ? OutlinedButton(onPressed: alTocar, style: estilo, child: etiqueta)
        : OutlinedButton.icon(onPressed: alTocar, style: estilo, icon: Icon(icono, size: 19), label: etiqueta);
  }
}

class _CabezaLista extends StatelessWidget {
  const _CabezaLista({required this.titulo, required this.lado});

  final String titulo;
  final String lado;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 2, 2, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Flexible(child: Text(titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: czTinta))),
          const SizedBox(width: 10),
          Expanded(child: Text(lado, textAlign: TextAlign.right, style: TextStyle(fontSize: 12.5, color: czGris))),
        ],
      ),
    );
  }
}

class _Pie extends StatelessWidget {
  const _Pie(this.etiqueta, this.valor);

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(etiqueta, style: TextStyle(fontSize: 13, color: czTinta2)),
        Text(valor, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: czTinta, fontFeatures: _tabular)),
      ],
    );
  }
}

/// Una pastilla de dato (`.cz-et`).
class _Etiqueta extends StatelessWidget {
  const _Etiqueta(this.texto, {required this.fondo, required this.letra});

  final String texto;
  final Color fondo;
  final Color letra;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(999)),
      child: Text(texto, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: letra, height: 1.2)),
    );
  }
}

/// El estado de una semana: en curso gris, por cobrar amarilla, vencida roja (con sus días), pagada verde.
class _EstadoSemana extends StatelessWidget {
  const _EstadoSemana(this.estado);

  final Map<String, dynamic> estado;

  @override
  Widget build(BuildContext context) {
    final clave = txt(estado, 'clave');
    final dias = aInt(estado['dias']);
    final texto = clave == 'vencida' && dias > 0 ? 'Vencida · ${czPlural(dias, 'día', 'días')}' : txt(estado, 'texto');
    final (fondo, letra) = switch (clave) {
      'por_cobrar' => (czAmarillo, czTintaFija),
      'vencida' => (czRojoVelo, czRojo),
      'pagada' => (czVerdeVelo, czVerde),
      'historico' => (czSuelo, czGris),
      _ => (czPista, czTinta2),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(999)),
      child: Text(texto, maxLines: 1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: letra, height: 1.3)),
    );
  }
}

class _FilaSemana extends StatelessWidget {
  const _FilaSemana({required this.s, required this.alTocar});

  final Map<String, dynamic> s;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final estado = aMapa(s['estado']);
    final hist = txt(estado, 'clave') == 'historico';
    final vencida = txt(estado, 'clave') == 'vencida';
    final fin = aNum(s['financiado']);
    final apl = aNum(s['pagado']) + aNum(s['ajustes']);
    final p = fin > czCero ? math.min(100.0, apl / fin * 100) : (apl > czCero ? 100.0 : 0.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        button: true,
        label: 'Semana del ${txt(s, 'etiqueta')}: ${txt(estado, 'texto')}, saldo ${czUsd(s['saldo'])}',
        excludeSemantics: true,
        child: Material(
          color: czTarjeta,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: czLinea)),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: alTocar,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(txt(s, 'etiqueta'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: -0.15, color: czTinta))),
                      const SizedBox(width: 10),
                      _EstadoSemana(estado),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(hist ? 'Ventas de antes del módulo' : 'Saldo', style: TextStyle(fontSize: 12.5, color: czGris, fontWeight: FontWeight.w600)),
                            Text(czUsd(hist ? s['historico'] : s['saldo']),
                                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.6, height: 1.15, color: vencida ? czRojo : czTinta, fontFeatures: _tabular)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text('${czPlural(aInt(s['facturas']), 'factura', 'facturas')}\nse cobra del ${txt(s, 'cobro')}',
                            textAlign: TextAlign.right, style: TextStyle(fontSize: 12.5, color: czGris, fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ),
                  if (!hist) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 8),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          height: 8,
                          color: czPista,
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(widthFactor: p / 100, child: Container(decoration: BoxDecoration(color: czTinta, borderRadius: BorderRadius.circular(4)))),
                        ),
                      ),
                    ),
                    Text(
                      'Financiado ${czUsd(fin)} · pagado ${czUsd(s['pagado'])}${aNum(s['ajustes']) > czCero ? ' · ajustes ${czUsd(s['ajustes'])}' : ''}',
                      style: TextStyle(fontSize: 12.5, color: czTinta2),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FilaFactura extends StatelessWidget {
  const _FilaFactura({required this.f, required this.hoy, required this.alTocar});

  final Map<String, dynamic> f;
  final String hoy;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final fecha = txt(f, 'fecha');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: czTarjeta,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: czLinea)),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(
                      child: Text(txt(f, 'cliente').isEmpty ? 'Sin cliente' : txt(f, 'cliente'),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: czTinta)),
                    ),
                    const SizedBox(width: 10),
                    Text(czUsd(f['cashea']), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: czTinta, fontFeatures: _tabular)),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${txt(f, 'factura')} · ${txt(f, 'ubicacion')} · ${czFechaCorta(fecha, hoy)} ${czHora(fecha)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: czGris),
                ),
                const SizedBox(height: 9),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _Etiqueta('Cashea ${aInt(f['porcentaje'])} %', fondo: czAmVelo, letra: czAmTexto),
                    if (czPctInicial(f) > 0) _Etiqueta('Inicial ${czPctTxt(czPctInicial(f))}', fondo: czSuelo, letra: czTinta2),
                    if (aBool(f['historico'])) _Etiqueta('Antes del módulo', fondo: czSuelo, letra: czTinta2),
                    if (aNum(f['devuelto']) > czCero) _Etiqueta('Devuelto ${czUsd(f['devuelto'])}', fondo: czRojoVelo, letra: czRojo),
                    _Etiqueta('Total ${czUsd(f['total'])}', fondo: czSuelo, letra: czTinta2),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FilaPago extends StatelessWidget {
  const _FilaPago({required this.p, required this.hoy});

  final Map<String, dynamic> p;
  final String hoy;

  @override
  Widget build(BuildContext context) {
    final anulado = p['anulado'] is Map<String, dynamic> ? p['anulado'] as Map<String, dynamic> : null;
    final ajuste = txt(p, 'tipo') == 'ajuste';
    // Con una tienda elegida cada pago trae su parte: es lo que se enseña, y el monto real queda dicho al lado.
    final parte = p['estimado'] is Map<String, dynamic> ? p['estimado'] as Map<String, dynamic> : null;
    final (fondo, letra, nombre) = anulado != null
        ? (czSuelo, czGris, ajuste ? 'Ajuste anulado' : 'Pago anulado')
        : ajuste
            ? (czAmVelo, czAmTexto, 'Ajuste')
            : (czVerdeVelo, czVerde, 'Pago');
    final det = <String>[
      czFechaCorta(txt(p, 'fecha'), hoy),
      if (txt(p, 'referencia').isNotEmpty) 'Ref. ${txt(p, 'referencia')}',
      if (p['monto_bs'] != null) '${czBs(p['monto_bs'])}${p['tasa'] != null && aNum(p['tasa']) > 0 ? ' a ${czTasa(p['tasa'])}' : ''}',
      if (parte != null) 'Estimado, de ${czUsd(p['monto_usd'])}',
    ];
    final soporte = txt(p, 'soporte_url');
    final sem = aListaDeMapas(p['semanas']);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(15, 14, 15, 12),
      decoration: BoxDecoration(color: czTarjeta, borderRadius: BorderRadius.circular(20), border: Border.all(color: czLinea)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Etiqueta(nombre, fondo: fondo, letra: letra),
              const Spacer(),
              Text(
                czUsd(parte != null ? parte['usd'] : p['monto_usd']),
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  color: anulado != null ? czGris : czTinta,
                  decoration: anulado != null ? TextDecoration.lineThrough : null,
                  decorationColor: czGris,
                  fontFeatures: _tabular,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(det.join(' · '), style: TextStyle(fontSize: 13, color: czTinta2)),
          if (ajuste && txt(p, 'motivo').isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text('Motivo: ${txt(p, 'motivo')}', style: TextStyle(fontSize: 13, color: czTinta2))),
          if (txt(p, 'nota').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Nota: ${txt(p, 'nota')}', style: TextStyle(fontSize: 13, color: czTinta2))),
          if (sem.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final s in sem) _Etiqueta('${txt(s, 'etiqueta')} · ${czUsd(parte != null ? s['estimado'] : s['monto'])}', fondo: czSuelo, letra: czTinta2)],
              ),
            ),
          if (txt(p, 'registro').isNotEmpty || soporte.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  if (txt(p, 'registro').isNotEmpty) Expanded(child: Text('Lo anotó ${txt(p, 'registro')}', style: TextStyle(fontSize: 12.5, color: czGris))) else const Spacer(),
                  if (soporte.isNotEmpty)
                    TextButton.icon(
                      onPressed: () => abrirEnlace(context, soporte),
                      style: TextButton.styleFrom(foregroundColor: czTinta, minimumSize: const Size(48, 40), textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                      icon: const Icon(Icons.receipt_long_outlined, size: 17),
                      label: const Text('Ver soporte'),
                    ),
                ],
              ),
            ),
          if (anulado != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
              decoration: BoxDecoration(color: czSuelo, borderRadius: BorderRadius.circular(12)),
              child: Text(
                'Anulado el ${czFechaCorta(txt(anulado, 'fecha'), hoy)}'
                '${txt(anulado, 'por').isNotEmpty ? ' por ${txt(anulado, 'por')}' : ''}'
                '${txt(anulado, 'motivo').isNotEmpty ? ': ${txt(anulado, 'motivo')}' : ''}',
                style: TextStyle(fontSize: 12.5, color: czTinta2),
              ),
            ),
        ],
      ),
    );
  }
}

/// Las tiendas con lo financiado en cada una: barras negras con el valor a la derecha. Más de ocho: las siete primeras
/// y el resto junto («Otras N tiendas»), para que la lista no se coma la pantalla.
class _BarrasTiendas extends StatelessWidget {
  const _BarrasTiendas({required this.filas, required this.animar});

  final List<Map<String, dynamic>> filas;
  final bool animar;

  @override
  Widget build(BuildContext context) {
    var lista = [for (final f in filas) (txt(f, 'ubicacion'), aNum(f['financiado']))];
    if (lista.length > 8) {
      final resto = lista.sublist(7);
      lista = [...lista.sublist(0, 7), ('Otras ${resto.length} tiendas', resto.fold<double>(0, (a, f) => a + f.$2))];
    }
    final max = lista.fold<double>(czCero, (a, f) => math.max(a, f.$2));
    return Column(
      children: [
        for (final f in lista)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(f.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: czTinta))),
                    const SizedBox(width: 10),
                    Text(czUsd(f.$2), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: czTinta, fontFeatures: _tabular)),
                  ],
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    height: 8,
                    color: czPista,
                    alignment: Alignment.centerLeft,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: animar ? 0.0 : 1.0, end: 1.0),
                      duration: animar ? const Duration(milliseconds: 600) : Duration.zero,
                      curve: Curves.easeOutQuint,
                      builder: (context, k, _) => FractionallySizedBox(
                        widthFactor: math.max(0.005, f.$2 / max) * k,
                        child: Container(decoration: BoxDecoration(color: czTinta, borderRadius: BorderRadius.circular(4))),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// La gráfica de las semanas: columnas finas en tinta que nacen de una línea, la de la semana en curso en amarillo, el
/// valor solo en la más alta y en la última, y el resto al tocarla. Las cifras de cada semana están también en «Semanas».
class _GraficaSemanas extends StatefulWidget {
  const _GraficaSemanas({required this.filas, required this.lunesHoy, required this.etiquetaDe});

  final List<({String lunes, double v})> filas;
  final String lunesHoy;
  final String Function(String lunes) etiquetaDe;

  @override
  State<_GraficaSemanas> createState() => _GraficaSemanasState();
}

class _GraficaSemanasState extends State<_GraficaSemanas> {
  int _sel = -1;

  static const _alto = 176.0;

  @override
  void didUpdateWidget(covariant _GraficaSemanas old) {
    super.didUpdateWidget(old);
    if (old.filas.length != widget.filas.length) _sel = -1;
  }

  @override
  Widget build(BuildContext context) {
    final filas = widget.filas;
    final total = filas.fold<double>(0, (a, f) => a + f.v);
    final etiqueta = 'Lo financiado en las últimas 8 semanas: '
        '${filas.map((f) => 'semana del ${czFechaCorta(f.lunes, widget.lunesHoy)}, ${czUsd(f.v)}').join('; ')}'
        '${total > czCero ? '' : '. Ninguna semana tuvo ventas con Cashea.'}';
    return Semantics(
      label: etiqueta,
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, caja) {
            final g = _Geometria(caja.maxWidth, _alto, filas);
            final sel = _sel >= 0 && _sel < filas.length ? _sel : -1;
            return GestureDetector(
              key: const Key('cz_grafica'),
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) {
                final i = g.indiceEn(d.localPosition.dx);
                setState(() => _sel = i == _sel ? -1 : i);
              },
              child: SizedBox(
                height: _alto,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _PintorGrafica(
                          g: g,
                          sel: sel,
                          lunesHoy: widget.lunesHoy,
                          tinta: czTinta,
                          gris: czGris,
                          linea: czLinea,
                          vacio: czVacio,
                        ),
                      ),
                    ),
                    if (sel >= 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: math.min(_alto - 40, _alto - g.arribaDe(sel) + 8),
                        child: Align(
                          alignment: Alignment(-1 + 2 * (g.centro(sel) / caja.maxWidth), 0),
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
                            decoration: BoxDecoration(
                              color: czTinta,
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 18, offset: Offset(0, 8), spreadRadius: -8)],
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(czUsd(filas[sel].v), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: czSobreTinta, fontFeatures: _tabular)),
                                Text(
                                  'Semana del ${widget.etiquetaDe(filas[sel].lunes)}${filas[sel].lunes == widget.lunesHoy ? ' · en curso' : ''}',
                                  style: TextStyle(fontSize: 12, color: czSobreTinta, height: 1.3),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Dónde cae cada columna: lo comparten el pintor y el toque.
class _Geometria {
  _Geometria(this.ancho, this.alto, this.filas) {
    n = math.max(1, filas.length);
    hueco = (ancho - izq - der) / n;
    columna = math.min(24.0, hueco * 0.56);
    var mx = 0.0;
    for (var i = 0; i < filas.length; i++) {
      if (filas[i].v > mx) {
        mx = filas[i].v;
        iMax = i;
      }
    }
    tope = czEscalaBonita(mx);
  }

  static const arriba = 22.0;
  static const abajo = 24.0;
  static const izq = 40.0;
  static const der = 2.0;

  final double ancho;
  final double alto;
  final List<({String lunes, double v})> filas;
  late final int n;
  late final double hueco;
  late final double columna;
  late final double tope;
  int iMax = -1;

  double get base => alto - abajo;
  double y(double v) => base - (v / tope) * (alto - arriba - abajo);
  double centro(int i) => izq + hueco * i + hueco / 2;
  double arribaDe(int i) => filas[i].v > czCero ? y(filas[i].v) : base - 2;

  int indiceEn(double x) => math.min(n - 1, math.max(0, ((x - izq) / hueco).floor()));
}

class _PintorGrafica extends CustomPainter {
  _PintorGrafica({required this.g, required this.sel, required this.lunesHoy, required this.tinta, required this.gris, required this.linea, required this.vacio});

  final _Geometria g;
  final int sel;
  final String lunesHoy;
  final Color tinta;
  final Color gris;
  final Color linea;
  final Color vacio;

  void _texto(Canvas canvas, String t, Offset o, TextStyle s, {TextAlign alinear = TextAlign.center}) {
    final tp = TextPainter(text: TextSpan(text: t, style: s), textDirection: TextDirection.ltr)..layout();
    final dx = switch (alinear) {
      TextAlign.right => o.dx - tp.width,
      TextAlign.center => o.dx - tp.width / 2,
      _ => o.dx,
    };
    tp.paint(canvas, Offset(dx, o.dy - tp.height));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rejilla = Paint()
      ..color = linea
      ..strokeWidth = 1;
    final eje = TextStyle(fontSize: 10.5, color: gris, fontWeight: FontWeight.w600, fontFeatures: _tabular);
    for (final t in [0.0, g.tope / 2, g.tope]) {
      final y = g.y(t);
      canvas.drawLine(Offset(_Geometria.izq, y), Offset(size.width - _Geometria.der, y), rejilla);
      _texto(canvas, czCompacto(t), Offset(_Geometria.izq - 6, y + 6.5), eje, alinear: TextAlign.right);
    }
    var mesAnt = -1;
    final ultima = g.filas.isEmpty ? 0.0 : g.filas.last.v;
    for (var i = 0; i < g.filas.length; i++) {
      final f = g.filas[i];
      final cx = g.centro(i);
      final x = cx - g.columna / 2;
      final hoy = f.lunes == lunesHoy;
      final tenue = sel != -1 && sel != i;
      if (f.v > czCero) {
        final top = g.y(f.v);
        final r = math.min(4.0, g.base - top);
        final color = hoy ? czAmMarca : tinta;
        canvas.drawRRect(
          RRect.fromLTRBAndCorners(x, top, x + g.columna, g.base, topLeft: Radius.circular(r), topRight: Radius.circular(r)),
          Paint()..color = tenue ? color.withAlpha(0x59) : color,
        );
        // Pegadas, las dos etiquetas se pisarían: entonces solo la última, que es la semana que se está viendo.
        final conEtiqueta = i == g.filas.length - 1 || (i == g.iMax && (g.filas.length - 1 - g.iMax > 1 || ultima <= czCero));
        if (conEtiqueta) _texto(canvas, czCompacto(f.v), Offset(cx, top - 6), TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: tinta, fontFeatures: _tabular));
      } else {
        canvas.drawRRect(RRect.fromLTRBR(x, g.base - 2, x + g.columna, g.base, const Radius.circular(1)), Paint()..color = vacio);
      }
      final d = czDia(f.lunes);
      if (d != null) {
        final mes = d.month - 1;
        _texto(canvas, '${d.day}${mes != mesAnt ? ' ${czMeses[mes]}' : ''}', Offset(cx, size.height - 2), eje);
        mesAnt = mes;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PintorGrafica old) => true;
}

/// La lista de datos de una hoja (`dl`): la etiqueta a la izquierda y el valor a la derecha. Un valor en [alTocar] se
/// puede tocar (el teléfono, para llamar).
class _Filas extends StatelessWidget {
  const _Filas(this.filas, {this.alTocar = const {}});

  final List<(String, String)> filas;
  final Map<String, VoidCallback> alTocar;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < filas.length; i++)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: BoxDecoration(border: i == filas.length - 1 ? null : Border(bottom: BorderSide(color: czLinea))),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(child: Text(filas[i].$1, style: TextStyle(fontSize: 14, color: czGris, fontWeight: FontWeight.w600))),
                const SizedBox(width: 14),
                Expanded(
                  child: alTocar[filas[i].$1] == null
                      ? Text(filas[i].$2, textAlign: TextAlign.right, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: czTinta, fontFeatures: _tabular))
                      : Align(
                          alignment: Alignment.centerRight,
                          child: InkWell(
                            onTap: alTocar[filas[i].$1],
                            child: Text(
                              filas[i].$2,
                              textAlign: TextAlign.right,
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: czAzul, decoration: TextDecoration.underline, decorationColor: czAzul),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// La hoja de abajo de la página: el título con su ✕ y lo de dentro, que se desplaza si no cabe.
class HojaCz extends StatelessWidget {
  const HojaCz({super.key, required this.titulo, required this.hijos, this.pie});

  final String titulo;
  final List<Widget> hijos;
  final Widget? pie;

  @override
  Widget build(BuildContext context) {
    final abajo = MediaQuery.paddingOf(context).bottom;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.92),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 10, 8),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(titulo, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.35, color: czTinta)),
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'Cerrar',
                  onPressed: () => Navigator.of(context).maybePop(),
                  style: IconButton.styleFrom(backgroundColor: czSuelo, foregroundColor: czTinta),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(16, 2, 16, pie == null ? 18 + abajo : 18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: hijos),
            ),
          ),
          if (pie != null) pie!,
        ],
      ),
    );
  }
}

/// La caja de un campo, con la estética de la página (bordes de 14 y la tinta al enfocar).
InputDecoration campoCz({String? pista, Widget? prefijo, Widget? sufijo, bool mal = false}) {
  OutlineInputBorder borde(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c, width: 1.5));
  return InputDecoration(
    hintText: pista,
    hintStyle: TextStyle(color: czGris, fontWeight: FontWeight.w500),
    prefixIcon: prefijo,
    suffixIcon: sufijo,
    counterText: '',
    filled: true,
    fillColor: czTarjeta,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
    enabledBorder: borde(mal ? czRojo : czLinea),
    focusedBorder: borde(mal ? czRojo : czTinta),
    border: borde(czLinea),
  );
}
