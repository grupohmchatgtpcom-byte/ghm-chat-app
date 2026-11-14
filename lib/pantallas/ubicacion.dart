import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api.dart';
import '../api/hora_servidor.dart';
import '../api/ubicacion_en_vivo.dart';
import '../api/ubicador.dart';
import '../estado/conversacion_estado.dart';
import '../modelos/mensaje.dart';
import '../modelos/ubicacion.dart';
import '../ui/apariencia.dart';
import '../ui/burbuja_ubicacion.dart';
import '../ui/mapa_ubicacion.dart';

/// Una ubicación mandada, a pantalla completa (14 nov 2026, como Telegram): el mapa que se mueve con su pin, donde estoy
/// yo (si la app tiene el permiso), y abajo la dirección, a cuánto queda y «Cómo llegar» (la app de mapas del teléfono).
/// En tiempo real el pin se mueve con cada movimiento que llega al chat ([estado]); si terminó, el anillo y «actualizada
/// hace…» se miden con la hora del servidor ([HoraServidor]), como en la burbuja.
class UbicacionPantalla extends StatefulWidget {
  const UbicacionPantalla({super.key, required this.mensaje, this.estado, this.api});

  final Mensaje mensaje;

  /// El chat abierto: de él salen los movimientos de una ubicación en tiempo real.
  final ConversacionEstado? estado;
  final Api? api;

  @override
  State<UbicacionPantalla> createState() => _UbicacionPantallaState();
}

class _UbicacionPantallaState extends State<UbicacionPantalla> {
  final _mapa = ControlMapaUbicacion();
  late final DatosUbicacion _inicial = DatosUbicacion.deMensaje(widget.mensaje) ?? const DatosUbicacion(lat: 0, lng: 0);
  Posicion? _yo;
  (double, double)? _puesto;
  Timer? _tic;

  @override
  void initState() {
    super.initState();
    widget.estado?.addListener(_alCambiar);
    CompartirUbicacion.instancia.addListener(_alCambiar);
    HoraServidor.cambios.addListener(_alCambiar);
    if (_inicial.vivo) _tic = Timer.periodic(const Duration(seconds: 15), (_) => _alCambiar());
    unawaited(_buscarme());
  }

  @override
  void dispose() {
    widget.estado?.removeListener(_alCambiar);
    CompartirUbicacion.instancia.removeListener(_alCambiar);
    HoraServidor.cambios.removeListener(_alCambiar);
    _tic?.cancel();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  /// Solo si ya se dio el permiso: ver un punto no es motivo para pedirlo.
  Future<void> _buscarme() async {
    final u = Ubicador.instancia;
    if (await u.permiso(pedir: false) != PermisoUbicacion.concedido) return;
    final p = await u.ultimaConocida() ?? await u.actual();
    if (p == null || !mounted) return;
    setState(() => _yo = p);
    _mapa.ponerYo(p);
  }

  /// El mensaje como está ahora en el chat (o el que se abrió, si ya no está).
  Mensaje get _mensaje => widget.estado?.mensajes.where((x) => x.id == widget.mensaje.id).firstOrNull ?? widget.mensaje;

  /// La más nueva: la del mensaje en el chat (los movimientos del timbre y las ediciones del sondeo) o, si es mía, la que
  /// contestó el servidor al detenerla (que no cambia `actualizada`), como en la burbuja.
  DatosUbicacion get _datos {
    final m = _mensaje;
    var d = DatosUbicacion.deMensaje(m) ?? _inicial;
    if (m.esMio && d.vivo) {
      final c = CompartirUbicacion.instancia.contenidoDe(m.id);
      final x = c == null ? null : DatosUbicacion.deJson(c);
      if (x != null && ((x.actualizada ?? DateTime(2000)).isAfter(d.actualizada ?? DateTime(2000)) || (x.detenida && !d.detenida))) d = x;
    }
    return d;
  }

  Future<void> _comoLlegar(DatosUbicacion d) async {
    final mensajero = ScaffoldMessenger.of(context);
    var ok = false;
    try {
      ok = await launchUrl(Uri.parse(d.enlaceComoLlegar), mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!ok) mensajero.showSnackBar(const SnackBar(content: Text('No hay en el teléfono una app que abra el mapa.')));
  }

  /// «a 350 m de ti», «a 2,3 km de ti».
  String? _distancia(DatosUbicacion d) {
    final yo = _yo;
    if (yo == null) return null;
    final m = yo.metrosHasta(Posicion(lat: d.lat, lng: d.lng));
    if (m < 1000) return 'a ${m.round()} m de ti';
    return 'a ${(m / 1000).toStringAsFixed(1).replaceAll('.', ',')} km de ti';
  }

  @override
  Widget build(BuildContext context) {
    final d = _datos;
    if (_puesto != (d.lat, d.lng)) {
      final primera = _puesto == null;
      _puesto = (d.lat, d.lng);
      if (!primera) {
        // Se movió (tiempo real): el pin va a su sitio y el mapa lo sigue.
        _mapa.ponerPunto(d.lat, d.lng);
        _mapa.irA(d.lat, d.lng);
      }
    }
    final ahora = HoraServidor.ahora();
    final terminada = d.terminadaEn(ahora);
    final distancia = _distancia(d);
    final arriba = MediaQuery.paddingOf(context).top;
    final abajo = MediaQuery.paddingOf(context).bottom;
    final titulo = d.vivo ? 'Ubicación en tiempo real' : (d.direccion.isNotEmpty ? d.direccion : 'Ubicación');
    // Uno que todavía no llegó (o que no salió) se mide con el reloj del teléfono, como en la burbuja ([actualizadaDe]).
    final linea = d.vivo ? (terminada ? 'La ubicación en tiempo real terminó' : actualizadaDe(_mensaje, d, ahora)) : d.coordenadas;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: pal.nocturno ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: ColoresDeMapa.de(pal.nocturno).fondo,
        body: Stack(
          children: [
            // El crédito de OpenStreetMap, arriba a la derecha a la altura de «Volver»: abajo lo taparía la tarjeta.
            Positioned.fill(child: MapaUbicacion(lat: _inicial.lat, lng: _inicial.lng, zoom: 16, modo: ModoMapa.ver, control: _mapa, margenArriba: arriba + 8)),
            Positioned(
              top: arriba + 8,
              left: 8,
              child: _BotonRedondo(icono: Icons.arrow_back_rounded, etiqueta: 'Volver', alTocar: () => Navigator.of(context).maybePop()),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 0, 12, 12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _BotonRedondo(icono: Icons.location_on_rounded, etiqueta: 'Ir al punto', alTocar: () => _mapa.irA(d.lat, d.lng, zoom: 16)),
                        if (_yo != null) ...[
                          const SizedBox(height: 10),
                          _BotonRedondo(icono: Icons.my_location_rounded, etiqueta: 'Mi ubicación', alTocar: () => _mapa.irA(_yo!.lat, _yo!.lng, zoom: 16)),
                        ],
                      ],
                    ),
                  ),
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.fromLTRB(16, 16, 16, 12 + abajo),
                    decoration: BoxDecoration(
                      color: pal.tarjeta,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                      boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 16, offset: Offset(0, -4))],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(color: terminada ? pal.gris2 : PinDeMapa.rojo, shape: BoxShape.circle),
                              child: Icon(d.vivo ? Icons.share_location_rounded : Icons.location_on_rounded, color: Colors.white),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(titulo, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: pal.tinta)),
                                  const SizedBox(height: 2),
                                  Text([linea, if (distancia != null) distancia].join(' · '), style: TextStyle(fontSize: 13.5, color: pal.gris)),
                                ],
                              ),
                            ),
                            if (d.vivo && !terminada && d.hasta != null)
                              AnilloRestante(
                                fraccion: d.restanteEn(ahora, widget.mensaje.fecha),
                                texto: textoRestante(d.hasta!.difference(ahora)),
                                color: pal.tgAzul,
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: FilledButton.icon(
                            onPressed: () => _comoLlegar(d),
                            icon: const Icon(Icons.directions_rounded),
                            label: const Text('Cómo llegar'),
                          ),
                        ),
                      ],
                    ),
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

class _BotonRedondo extends StatelessWidget {
  const _BotonRedondo({required this.icono, required this.etiqueta, required this.alTocar});

  final IconData icono;
  final String etiqueta;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: pal.tarjeta,
      shape: const CircleBorder(),
      elevation: 3,
      shadowColor: const Color(0x55000000),
      child: IconButton(tooltip: etiqueta, onPressed: alTocar, icon: Icon(icono, color: pal.tinta)),
    );
  }
}
