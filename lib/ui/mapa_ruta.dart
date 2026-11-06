import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../config.dart';
import '../modelos/fichas.dart';
import 'apariencia.dart';

/// El azul del mapa: lo que se ve mientras carga.
const _fondoDelMapa = Color(0xFF1E2A3C);

/// Lo que se le pide al mapa desde afuera. Lo que llegue antes de que cargue la página se hace al cargar.
class ControlDelMapa {
  _MapaDeRutaState? _mapa;

  void moverCarro(Map<String, dynamic> carro) => _mapa?._js('moverCarro(${jsonEncode(carro)})');
  void navegar(bool si) => _mapa?._js('navegar($si)');
  void centrar() => _mapa?._js('centrar()');

  /// Lo que tapa la hoja, en puntos.
  void abajo(double px) => _mapa?._js('mapaAbajo(${px.round()})');
}

/// El mapa de una ruta: `public/mapa_ruta.html` del servidor, el mismo de la web, dentro de un WebView. Así sus colores y
/// su dibujo se cambian sin publicar la app. La página no lleva datos ni sesión: [datos] se le pasa desde aquí.
/// Sin WebView (las pruebas, un teléfono sin él) sale solo el fondo: la lista de abajo tiene todo lo que hace falta.
class MapaDeRuta extends StatefulWidget {
  const MapaDeRuta({super.key, required this.datos, this.control, this.alTocar, this.alGuiar, this.alDesviarse, this.alSoltar});

  final Map<String, dynamic> datos;
  final ControlDelMapa? control;

  /// Se tocó una parada en el mapa.
  final void Function(int parada)? alTocar;

  /// Navegando: la indicación que toca, `{texto, calle, icono, metros, total, luego, paso}`.
  final void Function(Map<String, dynamic> guia)? alGuiar;

  /// Navegando: se salió del camino.
  final void Function(double lat, double lng)? alDesviarse;

  /// Navegando: movió el mapa con el dedo y dejó de seguirse al carro.
  final VoidCallback? alSoltar;

  @override
  State<MapaDeRuta> createState() => _MapaDeRutaState();
}

class _MapaDeRutaState extends State<MapaDeRuta> {
  WebViewController? _web;
  bool _listo = false;
  String _pintado = '';
  final _pendiente = <String>[];

  @override
  void initState() {
    super.initState();
    widget.control?._mapa = this;
    try {
      _web = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(_fondoDelMapa)
        ..addJavaScriptChannel('AlTocarParada', onMessageReceived: (m) => widget.alTocar?.call(int.tryParse(m.message) ?? 0))
        ..addJavaScriptChannel('AlGuiar', onMessageReceived: (m) {
          final g = jsonDecode(m.message);
          if (g is Map<String, dynamic>) widget.alGuiar?.call(g);
        })
        ..addJavaScriptChannel('AlSoltarMapa', onMessageReceived: (_) => widget.alSoltar?.call())
        ..addJavaScriptChannel('AlDesviarse', onMessageReceived: (m) {
          final p = m.message.split(',');
          if (p.length == 2) widget.alDesviarse?.call(double.tryParse(p[0]) ?? 0, double.tryParse(p[1]) ?? 0);
        })
        ..setNavigationDelegate(NavigationDelegate(onPageFinished: (_) {
          _listo = true;
          _pintar();
          _pendiente.forEach(_js);
          _pendiente.clear();
        }))
        // Con la versión en la dirección: el WebView guarda el html varias horas, y cada app estrena el suyo. El js lo pide el html
        // con la hora, así que lo del mapa sigue cambiando sin publicar la app.
        ..loadRequest(Uri.parse(urlDelSitio('/mapa_ruta.html?v=$buildApp')));
    } catch (_) {
      _web = null;
    }
  }

  @override
  void didUpdateWidget(MapaDeRuta antes) {
    super.didUpdateWidget(antes);
    widget.control?._mapa = this;
    _pintar();
  }

  @override
  void dispose() {
    if (widget.control?._mapa == this) widget.control?._mapa = null;
    super.dispose();
  }

  void _js(String codigo) {
    final web = _web;
    if (web == null) return;
    if (!_listo) {
      _pendiente.add(codigo);
      return;
    }
    web.runJavaScript(codigo);
  }

  void _pintar() {
    if (_web == null || !_listo) return;
    final datos = jsonEncode(widget.datos);
    if (datos == _pintado) return;
    _pintado = datos;
    _js('pintar($datos)');
  }

  @override
  Widget build(BuildContext context) {
    final web = _web;
    return web == null ? const ColoredBox(color: _fondoDelMapa) : WebViewWidget(controller: web);
  }
}

/// La hoja encima del mapa, como en una app de viajes: el mapa ocupa todo y la ficha se baja con el dedo hasta dejar solo el
/// mapa. El botón de abajo se va con ella.
class HojaSobreMapa extends StatefulWidget {
  const HojaSobreMapa({super.key, required this.mapa, required this.hijos, required this.hoja, required this.alAsentar, this.pie, this.encima});

  static const baja = .12;
  static const media = .56;
  static const alta = .9;

  final Widget mapa;
  final List<Widget> hijos;
  final DraggableScrollableController hoja;

  /// Lo que tapa la hoja al quedarse en una altura, en puntos.
  final void Function(double px) alAsentar;
  final Widget? pie;

  /// Lo que flota sobre el mapa.
  final Widget? encima;

  @override
  State<HojaSobreMapa> createState() => _HojaSobreMapaState();
}

class _HojaSobreMapaState extends State<HojaSobreMapa> {
  bool _soloMapa = false;
  double _altura = 0;
  double _asentada = -1;

  @override
  void initState() {
    super.initState();
    widget.hoja.addListener(_alMover);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.alAsentar(_altura * HojaSobreMapa.media);
    });
  }

  @override
  void dispose() {
    widget.hoja.removeListener(_alMover);
    super.dispose();
  }

  void _alMover() {
    if (!widget.hoja.isAttached) return;
    final t = widget.hoja.size;
    final solo = t < .2;
    if (solo != _soloMapa) setState(() => _soloMapa = solo);
    for (final s in const [HojaSobreMapa.baja, HojaSobreMapa.media, HojaSobreMapa.alta]) {
      if ((t - s).abs() < .004 && s != _asentada) {
        _asentada = s;
        widget.alAsentar(s * _altura);
      }
    }
  }

  void _alternar() {
    widget.hoja.animateTo(_soloMapa ? HojaSobreMapa.media : HojaSobreMapa.baja, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final pie = widget.pie;
    final encima = widget.encima;
    return LayoutBuilder(builder: (context, caja) {
      _altura = caja.maxHeight;
      return Stack(
        children: [
          Positioned.fill(child: widget.mapa),
          DraggableScrollableSheet(
            controller: widget.hoja,
            initialChildSize: HojaSobreMapa.media,
            minChildSize: HojaSobreMapa.baja,
            maxChildSize: HojaSobreMapa.alta,
            snap: true,
            snapSizes: const [HojaSobreMapa.media],
            builder: (context, lista) => Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: pal.pantalla(pal.superficie),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 18, offset: Offset(0, -6))],
              ),
              child: ListView(
                controller: lista,
                padding: EdgeInsets.fromLTRB(14, 0, 14, pie == null ? 20 : 104),
                children: [
                  GestureDetector(
                    key: const ValueKey('hoja_asa'),
                    behavior: HitTestBehavior.opaque,
                    onTap: _alternar,
                    child: SizedBox(
                      height: 30,
                      child: Center(
                        child: Container(width: 44, height: 5, decoration: BoxDecoration(color: pal.gris2, borderRadius: BorderRadius.circular(3))),
                      ),
                    ),
                  ),
                  ...widget.hijos,
                ],
              ),
            ),
          ),
          if (pie != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: AnimatedSlide(offset: _soloMapa ? const Offset(0, 1.2) : Offset.zero, duration: const Duration(milliseconds: 200), child: pie),
            ),
          if (encima != null) encima,
        ],
      );
    });
  }
}
