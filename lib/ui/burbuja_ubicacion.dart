import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../api/hora_servidor.dart';
import '../api/rastreo_ruta.dart';
import '../api/ubicacion_en_vivo.dart';
import '../estado/conversacion_estado.dart';
import '../modelos/mensaje.dart';
import '../modelos/ubicacion.dart';
import '../pantallas/ubicacion.dart';
import 'apariencia.dart';
import 'mapa_ubicacion.dart';

/// La burbuja de una ubicación (14 nov 2026, como Telegram): la vista previa del mapa con el pin, y debajo la dirección y
/// las coordenadas. En tiempo real: «Ubicación en tiempo real», «actualizada hace 2 min» y un anillo con lo que le queda;
/// si es mía y sigue, «Detener»; terminada, «La ubicación en tiempo real terminó», en gris. Tocar el mapa abre la
/// pantalla del mapa con «Cómo llegar». La vista previa es una foto real del mapa ([FotosDeMapa]); mientras tanto, sin
/// red o en las pruebas, el mapa dibujado.
///
/// Todo lo que va con la hora (si terminó, el anillo, «actualizada hace…» y si sale «Detener») se mide con la del servidor
/// ([HoraServidor]): el `hasta` y el `actualizada` son suyos, y el reloj del teléfono puede ir unos minutos corrido.
class BurbujaUbicacion extends StatefulWidget {
  const BurbujaUbicacion({super.key, required this.mensaje, required this.datos, this.api});

  final Mensaje mensaje;
  final DatosUbicacion datos;
  final Api? api;

  static const ancho = 240;
  static const alto = 140;

  @override
  State<BurbujaUbicacion> createState() => _BurbujaUbicacionState();
}

class _BurbujaUbicacionState extends State<BurbujaUbicacion> {
  File? _foto;
  String _pedida = '';
  Timer? _tic;
  bool _deteniendo = false;

  @override
  void initState() {
    super.initState();
    CompartirUbicacion.instancia.addListener(_alCambiar);
    HoraServidor.cambios.addListener(_alCambiarLaHora);
    _programar();
  }

  @override
  void didUpdateWidget(BurbujaUbicacion antes) {
    super.didUpdateWidget(antes);
    _programar();
  }

  @override
  void dispose() {
    CompartirUbicacion.instancia.removeListener(_alCambiar);
    HoraServidor.cambios.removeListener(_alCambiarLaHora);
    _tic?.cancel();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted && widget.mensaje.esMio && widget.datos.vivo) setState(() {});
  }

  /// La hora del servidor se puso al día (al volver a la app, si se movió el reloj del teléfono): si terminó, el anillo y
  /// «Detener» se miden otra vez.
  void _alCambiarLaHora() {
    if (mounted && widget.datos.vivo) setState(_programar);
  }

  /// En tiempo real, «actualizada hace…» y el anillo se ponen al día cada 15 s mientras siga.
  void _programar() {
    final vivo = _datos.vivo && !_datos.terminadaEn(HoraServidor.ahora());
    if (vivo && _tic == null) {
      _tic = Timer.periodic(const Duration(seconds: 15), (_) {
        if (!mounted) return;
        setState(() {});
        if (_datos.terminadaEn(HoraServidor.ahora())) {
          _tic?.cancel();
          _tic = null;
        }
      });
    } else if (!vivo) {
      _tic?.cancel();
      _tic = null;
    }
  }

  /// La de este mensaje; si es mía en tiempo real, la última que contestó el servidor a este teléfono (antes que el
  /// sondeo).
  DatosUbicacion get _datos {
    final d = widget.datos;
    if (!widget.mensaje.esMio || !d.vivo) return d;
    final c = CompartirUbicacion.instancia.contenidoDe(widget.mensaje.id);
    final x = c == null ? null : DatosUbicacion.deJson(c);
    if (x == null) return d;
    final nueva = (x.actualizada ?? DateTime(2000)).isAfter(d.actualizada ?? DateTime(2000)) || (x.detenida && !d.detenida);
    return nueva ? x : d;
  }

  /// De qué mensaje es la foto que se enseña, y cuándo se pidió la última.
  int _fotoDe = 0;
  DateTime? _pedidaEn;

  void _pedirFoto(DatosUbicacion d, bool noche, {required bool enCurso}) {
    final k = '${d.lat.toStringAsFixed(5)},${d.lng.toStringAsFixed(5)},$noche';
    if (k == _pedida) return;
    if (_fotoDe != widget.mensaje.id) {
      // Otra burbuja en este sitio de la lista: su foto no vale.
      _fotoDe = widget.mensaje.id;
      _foto = null;
      _pedidaEn = null;
    }
    // En tiempo real el punto cambia a cada paso: una foto nueva como mucho cada minuto, y mientras tanto la de antes
    // (sin volver al mapa dibujado en cada paso).
    final antes = _pedidaEn;
    if (enCurso && _foto != null && antes != null && DateTime.now().difference(antes) < const Duration(minutes: 1)) return;
    _pedida = k;
    _pedidaEn = DateTime.now();
    final fotos = FotosDeMapa.instancia;
    final ya = fotos.yaHecha(lat: d.lat, lng: d.lng, noche: noche, ancho: BurbujaUbicacion.ancho, alto: BurbujaUbicacion.alto);
    if (ya != null) {
      _foto = ya;
      return;
    }
    fotos.foto(lat: d.lat, lng: d.lng, noche: noche, ancho: BurbujaUbicacion.ancho, alto: BurbujaUbicacion.alto).then((f) {
      if (!mounted || _pedida != k) return;
      // Sin foto (sin red, el anti-bots, el servidor caído): se vuelve a pedir en el próximo dibujo, como los avatares, que
      // no se rinden (14 nov 2026). [FotosDeMapa] descansa dos minutos tras dos fallos, así que no se insiste en cada cuadro.
      if (f == null) {
        _pedida = '';
      } else {
        setState(() => _foto = f);
      }
    });
  }

  void _abrir() {
    final estado = context.read<ConversacionEstado?>();
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => UbicacionPantalla(mensaje: widget.mensaje, estado: estado, api: widget.api),
    ));
  }

  Future<void> _detener() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Dejar de compartir tu ubicación?'),
        content: const Text('Los del chat dejarán de ver por dónde vas.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Seguir compartiendo')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Detener')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _deteniendo = true);
    final estado = context.read<ConversacionEstado?>();
    final error = estado != null
        ? await estado.detenerUbicacion(widget.mensaje)
        : (await CompartirUbicacion.instancia.detener(widget.mensaje.id, api: widget.api)).error;
    if (!mounted) return;
    setState(() => _deteniendo = false);
    if (error != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.mensaje;
    final d = _datos;
    final noche = pal.nocturno;
    final ahora = HoraServidor.ahora();
    final terminada = d.terminadaEn(ahora);
    _pedirFoto(d, noche, enCurso: d.vivo && !terminada);
    final foto = _foto;
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    Widget mapa = Stack(
      fit: StackFit.expand,
      children: [
        FondoDeMapa(noche: noche, semilla: semillaDe(d.lat, d.lng)),
        if (foto != null)
          Image.file(
            foto,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (context, e, s) => const SizedBox.shrink(),
            frameBuilder: (context, hijo, cuadro, sincrono) => sincrono || quieto
                ? hijo
                : AnimatedOpacity(opacity: cuadro == null ? 0 : 1, duration: const Duration(milliseconds: 200), child: hijo),
          ),
        const PinDeMapa(),
        // El crédito de los mapas (OpenStreetMap), chiquito.
        Positioned(
          left: 5,
          bottom: 3,
          child: Text('© OpenStreetMap', style: TextStyle(fontFamily: 'Inter', fontSize: 8.5, color: noche ? const Color(0xB3FFFFFF) : const Color(0x99000000))),
        ),
      ],
    );
    // Terminada, el mapa en gris, como Telegram.
    if (terminada) mapa = ColorFiltered(colorFilter: const ColorFilter.mode(Color(0xFF808080), BlendMode.saturation), child: mapa);
    // Fallida o en la cola, tocar el mapa es «toca para reintentar», el toque de la burbuja entera (14 nov 2026: abría el
    // mapa del provisional).
    final abre = m.estado != EstadoEnvio.fallido && m.estado != EstadoEnvio.enCola;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: abre,
          label: !abre ? null : (d.vivo ? 'Ver la ubicación en tiempo real en el mapa' : 'Ver la ubicación en el mapa'),
          child: GestureDetector(
            onTap: abre ? _abrir : null,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: SizedBox(width: BurbujaUbicacion.ancho.toDouble(), height: BurbujaUbicacion.alto.toDouble(), child: mapa),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(7, 6, 7, 0),
          child: SizedBox(width: BurbujaUbicacion.ancho - 14, child: d.vivo ? _enVivo(m, d, ahora, terminada) : _fijo(d)),
        ),
      ],
    );
  }

  Widget _fijo(DatosUbicacion d) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(d.direccion.isNotEmpty ? d.direccion : 'Ubicación',
            maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: pal.texto, height: 1.25)),
        const SizedBox(height: 1),
        Text(d.coordenadas, style: TextStyle(fontSize: 12.5, color: pal.gris)),
      ],
    );
  }

  Widget _enVivo(Mensaje m, DatosUbicacion d, DateTime ahora, bool terminada) {
    final hasta = d.hasta;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Ubicación en tiempo real', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: terminada ? pal.gris : pal.texto)),
                  const SizedBox(height: 1),
                  Text(terminada ? 'La ubicación en tiempo real terminó' : actualizadaDe(m, d, ahora),
                      style: TextStyle(fontSize: 12.5, color: pal.gris)),
                ],
              ),
            ),
            if (!terminada && hasta != null) ...[
              const SizedBox(width: 8),
              AnilloRestante(fraccion: d.restanteEn(ahora, m.fecha), texto: textoRestante(hasta.difference(ahora)), color: pal.tgAzul),
            ],
          ],
        ),
        if (m.esMio && !terminada && !m.esProvisional)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _deteniendo ? null : _detener,
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6), foregroundColor: pal.oscuro(const Color(0xFFD32F2F))),
              icon: _deteniendo
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.stop_circle_outlined, size: 20),
              label: const Text('Detener'),
            ),
          ),
      ],
    );
  }
}

/// «actualizada hace…» de una ubicación en tiempo real: su `actualizada` (del servidor) contra la hora del servidor
/// ([ahoraServidor]). Uno que todavía no llegó, o que no salió, no tiene la del servidor: su `fecha` es la del teléfono y se mide
/// con el reloj del teléfono (revisión del 14 nov 2026: antes decía «ahora mismo» para siempre, también ya fallido, y el mapa lo
/// medía con el reloj del teléfono contra la hora del servidor).
String actualizadaDe(Mensaje m, DatosUbicacion d, DateTime ahoraServidor) {
  final a = d.actualizada;
  if (a != null) return actualizadaHace(a, ahoraServidor);
  return m.esProvisional ? actualizadaHace(m.fecha, DateTime.now()) : actualizadaHace(m.fecha, ahoraServidor);
}

/// «actualizada ahora mismo», «actualizada hace 2 min», «actualizada hace 1 h».
String actualizadaHace(DateTime f, DateTime ahora) {
  final s = ahora.difference(f).inSeconds;
  if (s < 60) return 'actualizada ahora mismo';
  final m = s ~/ 60;
  if (m < 60) return 'actualizada hace $m min';
  return 'actualizada hace ${m ~/ 60} h';
}

/// Lo que le queda, dentro del anillo: «14» (minutos) o «7 h».
String textoRestante(Duration queda) {
  final m = math.max(1, (queda.inSeconds / 60).ceil());
  return m < 60 ? '$m' : '${(m / 60).ceil()} h';
}

bool _yaSePidio = false;

/// Al compartir la primera ubicación en tiempo real de la sesión (14 nov 2026): lo que le falte a Android para que siga
/// aunque se cierre la app, como en «Mi ruta» y con los mismos permisos (`RastreoDeRuta`). Sin «Permitir todo el tiempo», si
/// Android cierra la app o se reinicia el teléfono, el servicio no vuelve solo hasta abrirla; sin la batería, hay teléfonos
/// que lo cortan. Una vez por sesión, y solo si falta algo.
Future<void> pedirQueSigaConLaAppCerrada(BuildContext context) async {
  if (_yaSePidio) return;
  _yaSePidio = true;
  final p = await RastreoDeRuta.instancia.permisos();
  if (!context.mounted || (p.siempre && p.bateria)) return;
  final configurar = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Que siga aunque cierres la app'),
      content: Text([
        'Para que sigan viendo por dónde vas aunque cierres la app:',
        if (!p.siempre) '• En Ubicación, elige «Permitir todo el tiempo».',
        if (!p.bateria) '• Si te pregunta por la batería, acepta.',
      ].join('\n\n')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Ahora no')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Configurar')),
      ],
    ),
  );
  if (configurar != true) return;
  try {
    if (!p.siempre) await RastreoDeRuta.instancia.pedirSiempre();
    if (!p.bateria) await RastreoDeRuta.instancia.pedirBateria();
  } catch (_) {
    // Hay teléfonos sin esas pantallas: se comparte igual, con la app abierta o en el fondo.
  }
}

/// El anillo de lo que le queda a una ubicación en tiempo real, con el número dentro, como Telegram.
class AnilloRestante extends StatelessWidget {
  const AnilloRestante({super.key, required this.fraccion, required this.texto, required this.color});

  final double fraccion;
  final String texto;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Le quedan $texto${texto.endsWith('h') ? '' : ' minutos'}',
      excludeSemantics: true,
      child: SizedBox(
        width: 34,
        height: 34,
        child: CustomPaint(
          painter: _PintorAnillo(fraccion: fraccion, color: color, fondo: color.withValues(alpha: 0.18)),
          child: Center(
            child: Text(texto, style: TextStyle(fontFamily: 'Inter', fontSize: texto.length > 3 ? 9.5 : 11, fontWeight: FontWeight.w700, color: pal.oscuro(color))),
          ),
        ),
      ),
    );
  }
}

class _PintorAnillo extends CustomPainter {
  _PintorAnillo({required this.fraccion, required this.color, required this.fondo});

  final double fraccion;
  final Color color;
  final Color fondo;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(2, 2, size.width - 4, size.height - 4);
    canvas.drawArc(r, 0, math.pi * 2, false, Paint()
      ..color = fondo
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6);
    canvas.drawArc(r, -math.pi / 2, math.pi * 2 * fraccion.clamp(0.0, 1.0), false, Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_PintorAnillo viejo) => viejo.fraccion != fraccion || viejo.color != color;
}
