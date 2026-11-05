import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../modelos/fichas.dart';

/// El azul del mapa: lo que se ve mientras carga.
const _fondoDelMapa = Color(0xFF1E2A3C);

/// El mapa de una ruta: `public/mapa_ruta.html` del servidor, el mismo de la web, dentro de un WebView. Así sus colores y
/// su dibujo se cambian sin publicar la app. La página no lleva datos ni sesión: [datos] se le pasa desde aquí.
/// Sin WebView (las pruebas, un teléfono sin él) sale solo el fondo: la lista de abajo tiene todo lo que hace falta.
class MapaDeRuta extends StatefulWidget {
  const MapaDeRuta({super.key, required this.datos, this.alTocar});

  final Map<String, dynamic> datos;

  /// Se tocó una parada en el mapa.
  final void Function(int parada)? alTocar;

  @override
  State<MapaDeRuta> createState() => _MapaDeRutaState();
}

class _MapaDeRutaState extends State<MapaDeRuta> {
  WebViewController? _web;
  bool _listo = false;
  String _pintado = '';

  @override
  void initState() {
    super.initState();
    try {
      _web = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(_fondoDelMapa)
        ..addJavaScriptChannel('AlTocarParada', onMessageReceived: (m) => widget.alTocar?.call(int.tryParse(m.message) ?? 0))
        ..setNavigationDelegate(NavigationDelegate(onPageFinished: (_) {
          _listo = true;
          _pintar();
        }))
        ..loadRequest(Uri.parse(urlDelSitio('/mapa_ruta.html')));
    } catch (_) {
      _web = null;
    }
  }

  @override
  void didUpdateWidget(MapaDeRuta antes) {
    super.didUpdateWidget(antes);
    _pintar();
  }

  void _pintar() {
    final web = _web;
    if (web == null || !_listo) return;
    final datos = jsonEncode(widget.datos);
    if (datos == _pintado) return;
    _pintado = datos;
    web.runJavaScript('pintar($datos)');
  }

  @override
  Widget build(BuildContext context) {
    final web = _web;
    return web == null ? const ColoredBox(color: _fondoDelMapa) : WebViewWidget(controller: web);
  }
}
