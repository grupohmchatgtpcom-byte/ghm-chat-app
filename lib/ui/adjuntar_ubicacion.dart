import 'dart:async';

import 'package:flutter/material.dart';

import '../api/ubicador.dart';
import '../modelos/ubicacion.dart';
import 'adjuntar.dart';
import 'apariencia.dart';
import 'mapa_ubicacion.dart';

/// Lo de «Ubicación» mientras la hoja está abierta: el permiso, dónde estoy, dónde quedó el centro del mapa y su
/// dirección.
class UbicacionControl extends ChangeNotifier {
  UbicacionControl({required this.ubicador, required this.geo});

  final Ubicador ubicador;
  final Geocodificador geo;

  /// Maturín, mientras no se sabe dónde se está (o sin permiso).
  static const latInicial = 9.7457;
  static const lngInicial = -63.1832;

  final mapa = ControlMapaUbicacion();

  /// Null mientras se pregunta.
  PermisoUbicacion? permiso;

  /// Donde estoy (el GPS); null mientras se busca.
  Posicion? yo;
  bool buscandome = false;

  /// El centro del mapa.
  double lat = latInicial;
  double lng = lngInicial;

  /// La persona movió el mapa: se manda «la ubicación seleccionada», no la mía.
  bool movido = false;

  /// La del punto que se manda (la mía o la del centro). Vacía mientras se busca o si no se pudo.
  String direccion = '';
  bool buscandoDireccion = false;

  bool _empezado = false;
  bool _cerrado = false;
  int _vuelta = 0;
  Timer? _espera;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  Future<void> empezar() async {
    if (_empezado) return;
    _empezado = true;
    await _buscarme(pedir: true);
  }

  Future<void> _buscarme({required bool pedir}) async {
    permiso = await ubicador.permiso(pedir: pedir);
    _avisar();
    if (permiso != PermisoUbicacion.concedido || _cerrado) return;
    buscandome = true;
    _avisar();
    // La última que guarda Android, al instante; y luego la buena del GPS.
    final rapida = await ubicador.ultimaConocida();
    if (rapida != null && !_cerrado) _ponerYo(rapida);
    final buena = await ubicador.actual();
    buscandome = false;
    if (buena != null && !_cerrado) {
      _ponerYo(buena);
    } else {
      _avisar();
    }
  }

  void _ponerYo(Posicion p) {
    yo = p;
    mapa.ponerYo(p);
    if (!movido) {
      lat = p.lat;
      lng = p.lng;
      mapa.irA(p.lat, p.lng, zoom: 16, animar: false);
      _buscarDireccion();
    }
    _avisar();
  }

  /// El mapa se soltó en otro sitio.
  void alMoverCentro(double la, double lo, bool porUsuario) {
    if (!porUsuario) return;
    lat = la;
    lng = lo;
    movido = true;
    _buscarDireccion();
    _avisar();
  }

  /// El botón de «mi ubicación»: el mapa vuelve a donde estoy (pide el permiso si hace falta).
  Future<void> irAMi() async {
    if (permiso != PermisoUbicacion.concedido) {
      if (permiso == PermisoUbicacion.denegadoSiempre) {
        await ubicador.abrirAjustes();
      } else if (permiso == PermisoUbicacion.gpsApagado) {
        await ubicador.abrirAjustesDelGps();
      }
      await _buscarme(pedir: true);
    }
    final p = yo;
    if (p == null) return;
    movido = false;
    lat = p.lat;
    lng = p.lng;
    mapa.irA(p.lat, p.lng, zoom: 16);
    _buscarDireccion();
    _avisar();
  }

  void _buscarDireccion() {
    _espera?.cancel();
    final v = ++_vuelta;
    direccion = '';
    buscandoDireccion = true;
    // Mientras se arrastra el mapa no se pregunta por cada sitio: al quedarse quieto un momento.
    _espera = Timer(const Duration(milliseconds: 350), () async {
      final d = await geo.direccion(lat, lng);
      if (_cerrado || v != _vuelta) return;
      direccion = d;
      buscandoDireccion = false;
      _avisar();
    });
  }

  /// Lo que se manda con «Enviar…»: el centro elegido o donde estoy. Null si todavía no hay nada que mandar.
  AdjuntarUbicacion? get puntoParaEnviar {
    if (movido) return AdjuntarUbicacion(lat: lat, lng: lng, direccion: direccion);
    final p = yo;
    if (p == null) return null;
    return AdjuntarUbicacion(lat: p.lat, lng: p.lng, precision: p.precision > 0 ? p.precision : null, direccion: direccion);
  }

  @override
  void dispose() {
    _cerrado = true;
    _espera?.cancel();
    super.dispose();
  }
}

/// La pestaña Ubicación, como la de Telegram: el mapa con el pin rojo fijo en el centro (se mueve el mapa, no el pin) y
/// el botón de «mi ubicación»; debajo, «Enviar mi ubicación actual» (o «la seleccionada», con su dirección, al mover el
/// mapa) y «Ubicación en tiempo real…», que pregunta por cuánto: 15 minutos, 1 hora u 8 horas. Mientras el servidor no la
/// conozca ([enVivo] falso), la de tiempo real sale apagada.
class PestanaUbicacion extends StatefulWidget {
  const PestanaUbicacion({super.key, required this.control, required this.scroll, required this.terminar, required this.enVivo, required this.destino});

  final UbicacionControl control;
  final ScrollController scroll;
  final void Function(Adjuntado) terminar;
  final bool enVivo;
  final String destino;

  @override
  State<PestanaUbicacion> createState() => _PestanaUbicacionState();
}

class _PestanaUbicacionState extends State<PestanaUbicacion> {
  UbicacionControl get c => widget.control;

  static const _azul = Color(0xFF3D8EF0);
  static const _verde = Color(0xFF34B556);

  @override
  void initState() {
    super.initState();
    unawaited(c.empezar());
  }

  void _enviar() {
    final p = c.puntoParaEnviar;
    if (p != null) widget.terminar(p);
  }

  Future<void> _enVivo() async {
    if (c.permiso != PermisoUbicacion.concedido) {
      await c.irAMi();
      if (c.permiso != PermisoUbicacion.concedido) return;
    }
    if (!mounted) return;
    final minutos = await elegirDuracionEnVivo(context, widget.destino);
    if (minutos == null || !mounted) return;
    var p = c.yo;
    if (p == null) {
      avisoAdjuntar(context, 'Buscando tu ubicación…');
      p = await c.ubicador.actual();
    }
    if (!mounted) return;
    if (p == null) {
      avisoAdjuntar(context, 'No se pudo saber dónde estás. Revisa que el GPS esté encendido.');
      return;
    }
    widget.terminar(AdjuntarUbicacion(lat: p.lat, lng: p.lng, precision: p.precision > 0 ? p.precision : null, minutos: minutos));
  }

  String get _tituloEnviar => c.movido || c.permiso != PermisoUbicacion.concedido ? 'Enviar la ubicación seleccionada' : 'Enviar mi ubicación actual';

  String get _lineaEnviar {
    if (c.movido) {
      if (c.direccion.isNotEmpty) return c.direccion;
      if (c.buscandoDireccion) return 'Buscando la dirección…';
      return DatosUbicacion(lat: c.lat, lng: c.lng).coordenadas;
    }
    switch (c.permiso) {
      case null:
        return 'Cargando…';
      case PermisoUbicacion.concedido:
        final yo = c.yo;
        if (yo == null) return 'Cargando…';
        if (c.direccion.isNotEmpty) return c.direccion;
        return yo.precision > 0 ? 'Precisión: ${yo.precision.round()} m' : DatosUbicacion(lat: yo.lat, lng: yo.lng).coordenadas;
      case PermisoUbicacion.denegado:
      case PermisoUbicacion.denegadoSiempre:
      case PermisoUbicacion.gpsApagado:
        return 'Mueve el mapa hasta el lugar';
    }
  }

  Widget? _aviso() {
    final (texto, boton) = switch (c.permiso) {
      PermisoUbicacion.denegado => ('Sin permiso de ubicación: elige el lugar moviendo el mapa.', 'Dar permiso'),
      PermisoUbicacion.denegadoSiempre => ('El permiso de ubicación está negado en los ajustes del teléfono.', 'Abrir ajustes'),
      PermisoUbicacion.gpsApagado => ('El GPS del teléfono está apagado.', 'Encender'),
      _ => ('', ''),
    };
    if (texto.isEmpty) return null;
    // Flota arriba del mapa: así, a media altura, se ven el aviso, el mapa y las dos filas.
    return Container(
      margin: const EdgeInsets.all(8),
      padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 18, color: pal.oscuro(const Color(0xFFB45309))),
          const SizedBox(width: 8),
          Expanded(child: Text(texto, style: TextStyle(fontSize: 13, color: pal.tinta2, height: 1.3))),
          TextButton(onPressed: c.irAMi, child: Text(boton)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final puede = c.puntoParaEnviar != null;
        final aviso = _aviso();
        // Como Telegram: a media altura se ven el mapa y las dos filas enteras.
        const filas = 2 * 64.0 + 8 + 12;
        final altoMapa = (altoUtilAMediaHoja(context) - filas).clamp(150.0, 320.0);
        return ListView(
          controller: widget.scroll,
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            SizedBox(
              height: altoMapa,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: MapaUbicacion(
                      key: const ValueKey('mapa_elegir'),
                      lat: c.lat,
                      lng: c.lng,
                      zoom: c.yo != null ? 16 : 12,
                      control: c.mapa,
                      alMoverCentro: c.alMoverCentro,
                    ),
                  ),
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: Material(
                      color: pal.tarjeta,
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: IconButton(
                        tooltip: 'Mi ubicación',
                        onPressed: c.irAMi,
                        icon: c.buscandome && c.yo == null
                            ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: pal.tgAzul))
                            : Icon(Icons.my_location_rounded, color: !c.movido && c.yo != null ? pal.tgAzul : pal.gris),
                      ),
                    ),
                  ),
                  if (aviso != null) Positioned(left: 0, right: 0, top: 0, child: aviso),
                ],
              ),
            ),
            TarjetaAdjuntar(
              children: [
                FilaAdjuntar(
                  key: const ValueKey('ubicacion_enviar'),
                  icono: Icons.location_on_rounded,
                  color: _azul,
                  titulo: _tituloEnviar,
                  subtitulo: _lineaEnviar,
                  colorTitulo: pal.tgAzulTexto,
                  alTocar: puede ? _enviar : null,
                ),
                FilaAdjuntar(
                  key: const ValueKey('ubicacion_vivo'),
                  icono: Icons.share_location_rounded,
                  color: _verde,
                  titulo: 'Ubicación en tiempo real…',
                  // Sin la capacidad del servidor: en una línea, que llega con la próxima actualización del sistema.
                  subtitulo: widget.enVivo ? 'Actualizada mientras te mueves' : 'Llega con la próxima actualización',
                  colorTitulo: const Color(0xFF2E9E4C),
                  alTocar: widget.enVivo ? _enVivo : null,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Por cuánto se comparte en tiempo real, como Telegram: 15 minutos, 1 hora u 8 horas. Null si se cancela.
Future<int?> elegirDuracionEnVivo(BuildContext context, String destino) {
  var elegida = 60;
  return showDialog<int>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, ponerEstado) => AlertDialog(
        title: const Text('Compartir ubicación en tiempo real'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              destino.isEmpty ? 'Elige por cuánto tiempo verán por dónde vas.' : 'Elige por cuánto tiempo verán en $destino por dónde vas.',
              style: TextStyle(fontSize: 14, color: pal.gris, height: 1.35),
            ),
            const SizedBox(height: 8),
            RadioGroup<int>(
              groupValue: elegida,
              onChanged: (v) => ponerEstado(() => elegida = v ?? elegida),
              child: Column(
                children: [
                  for (final (m, t) in const [(15, '15 minutos'), (60, '1 hora'), (480, '8 horas')])
                    RadioListTile<int>(value: m, title: Text(t), contentPadding: EdgeInsets.zero, dense: true),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, elegida), child: const Text('Compartir')),
        ],
      ),
    ),
  );
}
