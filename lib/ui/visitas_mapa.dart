import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../config.dart';
import 'abrir_archivo.dart';
import 'apariencia.dart';
import 'flujo_caja_ui.dart';
import 'mapa_ubicacion.dart';

/// Distancia aproximada en metros entre dos coordenadas GPS.
int distanciaMetrosGps(double lat1, double lng1, double lat2, double lng2) {
  final dx = (lng2 - lng1) * math.cos(((lat1 + lat2) / 2) * math.pi / 180);
  final dy = lat2 - lat1;
  return (math.sqrt(dx * dx + dy * dy) * 111320).round();
}

/// Previsualización interactiva de OpenFreeMap para el detalle de visita.
///
/// Los botones `+` y `−` siempre acercan o alejan manteniendo el foco fijo en la
/// coordenada exacta (`latExacto, lngExacto`) sin desplazar el punto hacia el punto
/// medio ni perderlo al acercar.
class MapaVisitaOpenFreeMap extends StatefulWidget {
  const MapaVisitaOpenFreeMap({
    super.key,
    this.visitLat,
    this.visitLng,
    this.enRango,
    this.distanciaM,
    this.clientLat,
    this.clientLng,
    this.zona = '',
    this.mapsUrl,
  });

  final double? visitLat;
  final double? visitLng;
  final bool? enRango;
  final int? distanciaM;
  final double? clientLat;
  final double? clientLng;
  final String zona;
  final String? mapsUrl;

  @override
  State<MapaVisitaOpenFreeMap> createState() => MapaVisitaOpenFreeMapState();
}

class MapaVisitaOpenFreeMapState extends State<MapaVisitaOpenFreeMap> {
  static const double zoomInicial = 15.5;
  static const double zoomMin = 3.0;
  static const double zoomMax = 19.0;

  WebViewController? _web;
  bool _listo = false;
  bool _cargado = false;
  bool? _noche;
  final _pendiente = <String>[];

  late double _zoom;
  late (double, double) _centroActual;

  bool get tieneVisita => widget.visitLat != null && widget.visitLng != null;
  bool get tieneCliente => widget.clientLat != null && widget.clientLng != null;

  double get latExacto => tieneVisita ? widget.visitLat! : widget.clientLat!;
  double get lngExacto => tieneVisita ? widget.visitLng! : widget.clientLng!;

  bool get mostrarAmbos =>
      tieneVisita &&
      tieneCliente &&
      distanciaMetrosGps(widget.visitLat!, widget.visitLng!, widget.clientLat!, widget.clientLng!) > 25;

  @visibleForTesting
  double get zoomActual => _zoom;

  @visibleForTesting
  (double, double) get centroObjetivo => _centroActual;

  @override
  void initState() {
    super.initState();
    _zoom = zoomInicial;
    _centroActual = (latExacto, lngExacto);
    try {
      _web = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(ColoresDeMapa.de(pal.nocturno).fondo)
        ..addJavaScriptChannel('Mapa', onMessageReceived: (m) => _alMensaje(m.message));
      unawaited(_cargar());
    } catch (_) {
      // En pruebas de widget o entornos sin WebView se usa el respaldo vectorial `FondoDeMapa`.
      _web = null;
    }
  }

  Future<void> _cargar() async {
    try {
      final html = await paginaDelMapa();
      if (!mounted) return;
      await _web?.loadHtmlString(html, baseUrl: '$servidor/');
    } catch (_) {
      if (mounted) setState(() => _web = null);
    }
  }

  void _alMensaje(String crudo) {
    Map<String, dynamic> m;
    try {
      final d = jsonDecode(crudo);
      if (d is! Map) return;
      m = Map<String, dynamic>.from(d);
    } catch (_) {
      return;
    }
    switch (m['tipo']) {
      case 'lista':
        _arrancar();
      case 'sinmapa':
        if (mounted) setState(() => _web = null);
      case 'cargado':
        if (mounted) setState(() => _cargado = true);
      case 'centro':
        final z = m['zoom'];
        if (z is num && mounted) {
          _zoom = z.toDouble().clamp(zoomMin, zoomMax);
        }
    }
  }

  void _arrancar() {
    if (!mounted) return;
    _noche = pal.nocturno;
    final quieto = MediaQuery.disableAnimationsOf(context);
    final o = <String, Object?>{
      'lat': latExacto,
      'lng': lngExacto,
      'zoom': zoomInicial,
      'noche': _noche!,
      'quieto': quieto,
      'modo': 'ver',
    };
    _listo = true;
    _web?.runJavaScript('iniciar(${jsonEncode(o)})');
    if (tieneVisita) {
      final estado = widget.enRango == true ? 'ok' : (widget.enRango == false ? 'mal' : '');
      final lbl = mostrarAmbos ? 'Visita' : '';
      _web?.runJavaScript('ponerVisita(${widget.visitLat}, ${widget.visitLng}, ${jsonEncode(estado)}, ${jsonEncode(lbl)})');
    }
    if (mostrarAmbos || (!tieneVisita && tieneCliente)) {
      _web?.runJavaScript('ponerClienteVisita(${widget.clientLat}, ${widget.clientLng}, "Cliente")');
    }
    if (mostrarAmbos) {
      final color = widget.enRango == false ? '#b91c1c' : '#1d4ed8';
      _web?.runJavaScript(
        'trazarLineaVisita(${widget.clientLat}, ${widget.clientLng}, ${widget.visitLat}, ${widget.visitLng}, ${jsonEncode(color)})',
      );
      _web?.runJavaScript(
        'encuadrarPuntos(${widget.clientLat}, ${widget.clientLng}, ${widget.visitLat}, ${widget.visitLng}, 0)',
      );
    }
    for (final s in _pendiente) {
      _web?.runJavaScript(s);
    }
    _pendiente.clear();
  }

  void _js(String codigo) {
    if (_listo) {
      _web?.runJavaScript(codigo);
    } else if (_web != null) {
      _pendiente.add(codigo);
    }
  }

  void acercar() {
    HapticFeedback.selectionClick();
    setState(() {
      _zoom = (_zoom + 1.0).clamp(zoomMin, zoomMax);
      _centroActual = (latExacto, lngExacto);
    });
    _js('irA($latExacto, $lngExacto, $_zoom, true)');
  }

  void alejar() {
    HapticFeedback.selectionClick();
    setState(() {
      _zoom = (_zoom - 1.0).clamp(zoomMin, zoomMax);
      _centroActual = (latExacto, lngExacto);
    });
    _js('irA($latExacto, $lngExacto, $_zoom, true)');
  }

  void centrar() {
    HapticFeedback.selectionClick();
    setState(() {
      _zoom = zoomInicial;
      _centroActual = (latExacto, lngExacto);
    });
    if (mostrarAmbos) {
      _js('encuadrarPuntos(${widget.clientLat}, ${widget.clientLng}, ${widget.visitLat}, ${widget.visitLng}, 240)');
    } else {
      _js('irA($latExacto, $lngExacto, $zoomInicial, true)');
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_listo && _noche != pal.nocturno) {
      _noche = pal.nocturno;
      _web?.setBackgroundColor(ColoresDeMapa.de(_noche!).fondo);
      _js('ponerNoche($_noche)');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final badgeText = !tieneVisita
        ? 'Ubicación registrada del cliente'
        : widget.enRango == true
            ? 'En sitio${widget.distanciaM != null ? ' · ${widget.distanciaM} m' : ''}'
            : widget.enRango == false
                ? 'Fuera de rango${widget.distanciaM != null ? ' · ${widget.distanciaM} m' : ''}'
                : 'Punto GPS de la visita';
    final Color badgeBg = !tieneVisita
        ? p.fill
        : widget.enRango == true
            ? p.greenSoft
            : widget.enRango == false
                ? p.redSoft
                : p.tintSoft;
    final Color badgeFg = !tieneVisita
        ? p.label2
        : widget.enRango == true
            ? p.greenInk
            : widget.enRango == false
                ? p.redInk
                : p.tint;
    final mapsHref = (widget.mapsUrl ?? '').isNotEmpty
        ? widget.mapsUrl!
        : 'https://maps.google.com/?q=$latExacto,$lngExacto';
    final semilla = ((latExacto * 1000).round() ^ (lngExacto * 1000).round()).abs();

    return Container(
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.sep.withValues(alpha: p.oscuro ? 0.5 : 0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 210,
            child: Stack(
              fit: StackFit.expand,
              children: [
                FondoDeMapa(noche: pal.nocturno, semilla: semilla),
                if (!_cargado)
                  Center(
                    child: _RespaldoPinMapa(
                      tieneVisita: tieneVisita,
                      mostrarAmbos: mostrarAmbos,
                      enRango: widget.enRango,
                      p: p,
                    ),
                  ),
                if (_web != null)
                  AnimatedOpacity(
                    opacity: _cargado ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: WebViewWidget(
                      controller: _web!,
                      gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{
                        Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
                      },
                    ),
                  ),
                Positioned(
                  top: 10,
                  left: 10,
                  right: 60,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: p.card.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: badgeBg),
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 8, offset: const Offset(0, 2))],
                      ),
                      child: Text(
                        badgeText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: badgeFg,
                          fontFeatures: fcTabular,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _BotonCtrlMapa(
                        key: const Key('visitas_mapa_zoom_in'),
                        icono: Icons.add_rounded,
                        etiqueta: 'Acercar mapa',
                        onTap: acercar,
                        p: p,
                      ),
                      const SizedBox(height: 6),
                      _BotonCtrlMapa(
                        key: const Key('visitas_mapa_zoom_out'),
                        icono: Icons.remove_rounded,
                        etiqueta: 'Alejar mapa',
                        onTap: alejar,
                        p: p,
                      ),
                      const SizedBox(height: 6),
                      _BotonCtrlMapa(
                        key: const Key('visitas_mapa_centrar'),
                        icono: Icons.my_location_rounded,
                        etiqueta: 'Centrar ubicación',
                        onTap: centrar,
                        p: p,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: p.card,
              border: Border(top: BorderSide(color: p.sep.withValues(alpha: 0.35))),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${latExacto.toStringAsFixed(5)}, ${lngExacto.toStringAsFixed(5)}${widget.zona.isNotEmpty ? ' · ${widget.zona}' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: p.label,
                          fontFeatures: fcTabular,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'OpenFreeMap · © OpenStreetMap',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: p.label3),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FcToque(
                  alTocar: () => abrirEnlace(context, mapsHref),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 36),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: p.tintSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Abrir en Maps',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.tint),
                        ),
                        const SizedBox(width: 4),
                        Icon(Icons.open_in_new_rounded, size: 14, color: p.tint),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BotonCtrlMapa extends StatelessWidget {
  const _BotonCtrlMapa({
    super.key,
    required this.icono,
    required this.etiqueta,
    required this.onTap,
    required this.p,
  });

  final IconData icono;
  final String etiqueta;
  final VoidCallback onTap;
  final FcPaleta p;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: etiqueta,
      child: Tooltip(
        message: etiqueta,
        child: FcToque(
          alTocar: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: p.card.withValues(alpha: 0.96),
                  shape: BoxShape.circle,
                  border: Border.all(color: p.sep.withValues(alpha: 0.45)),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.14), blurRadius: 8, offset: const Offset(0, 2))],
                ),
                child: Icon(icono, size: 19, color: p.label),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RespaldoPinMapa extends StatelessWidget {
  const _RespaldoPinMapa({
    required this.tieneVisita,
    required this.mostrarAmbos,
    required this.enRango,
    required this.p,
  });

  final bool tieneVisita;
  final bool mostrarAmbos;
  final bool? enRango;
  final FcPaleta p;

  @override
  Widget build(BuildContext context) {
    final pinColor = !tieneVisita
        ? p.label
        : enRango == true
            ? p.greenInk
            : enRango == false
                ? p.redInk
                : p.tint;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (mostrarAmbos || !tieneVisita)
          Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: p.sep.withValues(alpha: 0.45)),
            ),
            child: Text(
              tieneVisita ? 'Visita' : 'Cliente',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: p.label),
            ),
          ),
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: pinColor,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2.5),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.28), blurRadius: 8, offset: const Offset(0, 3))],
          ),
          child: const Center(
            child: SizedBox(
              width: 8,
              height: 8,
              child: DecoratedBox(decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
            ),
          ),
        ),
      ],
    );
  }
}
