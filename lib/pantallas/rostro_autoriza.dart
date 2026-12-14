import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../asistencia/motor_rostros.dart';
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart';
import '../ui/marco_rostro.dart';

// Quien autoriza una devolución en almacén, reconocido por su rostro (9 nov 2026, Marcos: «un motor igual al de las
// asistencias que le abra la cámara, le analice el rostro, le tome la foto y ponga el nombre del colaborador y la
// foto»). Es `public/js/rostro_autoriza.js` de la web, en la app:
//
// - El motor es el NUESTRO, el de «Tomar asistencia» en la app (`MotorFaceApi`: la cámara dentro de la pantalla y el
//   mismo face-api del sistema), con la receta del registro del padrón. Otro motor daría números que no casan con nadie.
// - Se toman `_capturas` seguidas del rostro (`AutorizaAlmacen::CAPTURAS`), la primera cuando la cara se queda quieta y
//   las otras cada `_pausa`, como la web; con la foto de la primera, se mandan a `…/devoluciones/{id}/rostro`, que la
//   busca en TODO el padrón de Biometría y devuelve el nombre, el cargo, la foto y el token que pide «Verificar». La
//   comparación la hace el servidor: es quien da el token, y quien autoriza no tiene por qué poder bajar el padrón.
// - Como el terminal de asistencia, cada captura lleva también su espejo (`otraOrientacion`): el padrón mezcla
//   enrolamientos tal cual y en espejo. Si el servidor no reconoce el rostro tal cual, se prueba una vez en espejo.
// - Si no la reconoce, se dice por qué y se espera a «Probar otra vez»: el servidor frena tras 8 fallos, y repetir solo
//   los gastaría en segundos.

/// Quien autorizó, reconocido: el token que pide «Verificar» (vale 20 minutos, para esa devolución y ese usuario), su
/// nombre, su cargo y su foto.
class QuienAutoriza {
  const QuienAutoriza({required this.token, required this.nombre, this.cargo = '', this.fotoUrl = '', this.foto});

  final String token;
  final String nombre;
  final String cargo;

  /// La foto que guardó el servidor (la que queda en el historial).
  final String fotoUrl;

  /// La misma foto, en memoria: se ve sin esperar a bajarla.
  final Uint8List? foto;
}

/// Las pruebas ponen aquí su motor: el de verdad abre un WebView con la cámara.
@visibleForTesting
MotorDeRostros Function(Api api)? motorDeRostrosDePrueba;

/// Abre la cámara para identificar a quien autoriza la devolución [devolucionId]. Null si se cancela.
Future<QuienAutoriza?> identificarQuienAutoriza(
  BuildContext context, {
  required Api api,
  int devolucionId = 0,
  String? rutaRostro,
  String? titulo,
  String? subtitulo,
  Map<String, dynamic>? motor,
}) {
  return Navigator.of(context).push<QuienAutoriza>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => RostroAutorizaPantalla(
      api: api,
      devolucionId: devolucionId,
      rutaRostro: rutaRostro,
      titulo: titulo,
      subtitulo: subtitulo,
      motor: motor,
    ),
  ));
}

const _verde = Color(0xFF16A34A);
const _ambar = Color(0xFFD97706);
const _rojo = Color(0xFFB42318);
const _pizarra = Color(0xFF334155);

class RostroAutorizaPantalla extends StatefulWidget {
  const RostroAutorizaPantalla({
    super.key,
    required this.api,
    this.devolucionId = 0,
    this.rutaRostro,
    this.titulo,
    this.subtitulo,
    this.motor,
    this.tomarFoto,
  });

  final Api api;
  final int devolucionId;
  final String? rutaRostro;
  final String? titulo;
  final String? subtitulo;

  /// face-api del servidor, si lo manda; si no, el de la app ([motorFaceApiDelSistema]).
  final Map<String, dynamic>? motor;

  /// La cámara del teléfono, si la de la pantalla no arrancó; las pruebas ponen una foto.
  final Future<Uint8List?> Function()? tomarFoto;

  @override
  State<RostroAutorizaPantalla> createState() => _RostroAutorizaPantallaState();
}

class _RostroAutorizaPantallaState extends State<RostroAutorizaPantalla> with WidgetsBindingObserver {
  /// `AutorizaAlmacen::CAPTURAS` y la pausa entre una y otra de `rostro_autoriza.js`.
  static const _capturas = 3;
  static const _pausa = Duration(milliseconds: 300);

  late final MotorDeRostros _m = motorDeRostrosDePrueba?.call(widget.api) ?? MotorFaceApi(widget.api);
  final _lista = <List<double>>[];

  /// El espejo de cada captura (null si el motor no lo dio), en el mismo orden.
  final _espejos = <List<double>?>[];
  Uint8List? _foto;

  /// Lo que hace la pantalla («Analizando la foto…», «Reconociendo…»); manda sobre el aviso del motor.
  String? _etapa;
  bool _enviando = false;

  /// Calculando el espejo de la última captura: la siguiente espera.
  bool _espejando = false;

  /// Por qué no se reconoció: hasta «Probar otra vez» no se toman más capturas.
  String? _fallo;

  /// Lo de una vuelta vieja no debe tocar la nueva (una captura que llega después de «Probar otra vez»).
  int _vuelta = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _m.addListener(_alCambiar);
    _m.alCapturar = _alCapturar;
    unawaited(_preparar());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _m.alCapturar = null;
    _m.removeListener(_alCambiar);
    unawaited(_m.apagarCamara());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      unawaited(_m.apagarCamara());
    } else if (state == AppLifecycleState.resumed && _m.listo && !_enviando) {
      unawaited(_m.encenderCamara());
    }
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  Future<void> _preparar() async {
    try {
      await _m.preparar(widget.motor ?? motorFaceApiDelSistema);
    } catch (_) {
      // El motivo lo dice el motor (`error`).
    }
    if (mounted) setState(() {});
  }

  /// Una foto con rostro que tomó el motor: se suma y, si faltan, la siguiente enseguida.
  void _alCapturar(List<List<double>> descriptores, Uint8List foto) {
    if (!mounted || _enviando || _fallo != null || descriptores.isEmpty) return;
    unawaited(_sumar(descriptores.first, foto, seguir: true));
  }

  /// Suma una captura y su espejo; con las que hacen falta, al servidor. Con [seguir], la siguiente enseguida (la de la
  /// pantalla); con la cámara del teléfono, la siguiente la toma la persona.
  Future<void> _sumar(List<double> descriptor, Uint8List foto, {required bool seguir}) async {
    final mia = _vuelta;
    HapticFeedback.selectionClick();
    setState(() {
      _lista.add(descriptor);
      _foto ??= foto;
      _etapa = null;
      _espejando = true;
    });
    // El espejo de ESTA captura, antes de tomar la siguiente: el motor solo guarda la última.
    List<double>? espejo;
    try {
      final e = await _m.otraOrientacion();
      if (e.isNotEmpty) espejo = e.first;
    } catch (_) {}
    if (!mounted || mia != _vuelta || _fallo != null || _enviando) return;
    setState(() {
      _espejos.add(espejo);
      _espejando = false;
    });
    if (_lista.length >= _capturas) {
      unawaited(_enviar());
      return;
    }
    if (!seguir) return;
    await Future<void>.delayed(_pausa);
    if (mounted && mia == _vuelta && !_enviando && _fallo == null) unawaited(_m.tomarAhora());
  }

  /// Al servidor: las capturas y la foto. Si la reconoce, de vuelta a la hoja con quien autoriza. Con [espejo], las
  /// mismas capturas en espejo.
  Future<void> _enviar({bool espejo = false}) async {
    final foto = _foto;
    if (foto == null || (_enviando && !espejo)) return;
    final lista = espejo ? [for (final e in _espejos) e!] : List.of(_lista);
    setState(() {
      _enviando = true;
      _etapa = espejo ? 'Probando con la otra orientación…' : 'Reconociendo…';
    });
    unawaited(_m.pausar());
    try {
      final r = exigirExito(await widget.api.enviarConBytes(
        widget.rutaRostro ?? '/mi-panel/proceso/devoluciones/${widget.devolucionId}/rostro',
        campos: {'descriptores': jsonEncode(lista)},
        campo: 'foto',
        datos: foto,
        nombre: 'rostro.jpg',
      ));
      final token = txt(r, 'token');
      if (token.isEmpty) throw ApiError(200, 'El servidor no devolvió la identificación. Prueba otra vez.');
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      unawaited(_m.apagarCamara());
      Navigator.of(context).pop(QuienAutoriza(token: token, nombre: txt(r, 'nombre'), cargo: txt(r, 'cargo'), fotoUrl: txt(r, 'foto'), foto: foto));
    } on ApiError catch (e) {
      if (!mounted) return;
      // Como el terminal de asistencia: si tal cual no se parece a nadie, la misma cara en espejo, una sola vez.
      final enEspejo = !espejo &&
          e.status == 200 &&
          e.mensaje.startsWith('No se reconoce') &&
          _espejos.length == _capturas &&
          _espejos.every((x) => x != null);
      if (enEspejo) {
        await _enviar(espejo: true);
        return;
      }
      setState(() {
        _enviando = false;
        _etapa = null;
        _fallo = e.sinRed ? '${e.avisoCorto}: no se pudo comprobar el rostro. Prueba otra vez.' : e.mensaje;
      });
    }
  }

  void _otraVez() {
    setState(() {
      _vuelta++;
      _lista.clear();
      _espejos.clear();
      _espejando = false;
      _foto = null;
      _fallo = null;
      _etapa = null;
    });
    unawaited(_m.reanudar());
  }

  void _tomarAhora() {
    if (!_m.listo || _enviando) return;
    unawaited(_m.tomarAhora());
  }

  /// La cámara del teléfono, si la de la pantalla no arrancó: una foto por captura, hasta tener las que hacen falta.
  Future<void> _conLaDelTelefono() async {
    if (!_m.listo || _enviando || _etapa != null || _espejando) return;
    final prueba = widget.tomarFoto;
    final Uint8List? foto;
    if (prueba != null) {
      foto = await prueba();
    } else {
      final x = await tomarFotoEnLaApp(context, frontal: true, lado: 960, calidad: 85);
      foto = await x?.readAsBytes();
    }
    if (foto == null || !mounted) return;
    final mia = _vuelta;
    setState(() => _etapa = 'Analizando la foto…');
    try {
      final d = await _m.analizar(foto);
      if (!mounted || mia != _vuelta) return;
      if (d.isEmpty) {
        setState(() => _etapa = null);
        avisoCorto(context, 'No se ve el rostro en esa foto: de frente, sin gorra y con luz.', mal: true);
        return;
      }
      await _sumar(d.first, foto, seguir: false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _etapa = null);
      avisoCorto(context, '$e', mal: true);
    }
  }

  /// El texto y el color del aviso que va sobre la cámara.
  (String, Color, IconData?) get _estado {
    if (_fallo != null) return (_fallo!, _rojo, Icons.error_outline_rounded);
    if (_etapa != null) return (_etapa!, pal.azulPrimario, null);
    if (_m.fase == 'sin_camara') return (_m.aviso, _rojo, Icons.no_photography_outlined);
    if (_lista.isNotEmpty) return ('Quieto… ${_lista.length} de $_capturas', _verde, null);
    return switch (_m.fase) {
      'analizando' => (_m.aviso, pal.azulPrimario, null),
      'detectado' || 'pausa' => (_m.aviso, _verde, Icons.center_focus_strong_rounded),
      'lejos' => (_m.aviso, _ambar, Icons.zoom_in_rounded),
      _ => (_m.aviso, _pizarra, Icons.face_rounded),
    };
  }

  @override
  Widget build(BuildContext context) {
    final m = _m;
    final error = m.error;
    final listo = m.listo && error == null;
    final sinCamara = m.fase == 'sin_camara';
    final preparando = m.progreso < 1 ? 'Bajando el reconocimiento (${(m.progreso * 100).round()} %)…' : m.aviso;
    final (texto, color, icono) = _estado;
    final ocupado = _enviando || _etapa != null || _espejando;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: Text(widget.titulo ?? 'Quién autoriza en almacén'), backgroundColor: pal.pantalla(pal.superficie)),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text(
                (widget.subtitulo != null && widget.subtitulo!.trim().isNotEmpty)
                    ? widget.subtitulo!.trim()
                    : 'La persona de almacén que autoriza la devolución: de frente a la cámara, sin gorra ni lentes oscuros, y quieta hasta que termine.',
                style: TextStyle(fontSize: 13.5, color: pal.gris, height: 1.35),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: fondoCamaraRostro),
                      m.vista(),
                      if (!m.listo && error == null) PreparandoRostro(texto: preparando, avance: m.progreso < 1 ? m.progreso * 0.2 : m.avance),
                      if (error != null)
                        ColoredBox(
                          color: fondoCamaraRostro,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(error, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14.5, color: Colors.white, height: 1.4)),
                            ),
                          ),
                        ),
                      if (listo && !ocupado && _lista.isEmpty && _fallo == null && (m.fase == 'buscando' || m.fase == 'lejos'))
                        const IgnorePointer(child: Center(child: MarcoCara(animado: false))),
                      if (listo)
                        Positioned(
                          left: 12,
                          right: 12,
                          bottom: 12,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            curve: const Cubic(0.23, 1, 0.32, 1),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(color: color.withValues(alpha: 0.92), borderRadius: BorderRadius.circular(14)),
                            child: Row(
                              children: [
                                if (icono == null)
                                  const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                                else
                                  Icon(icono, color: Colors.white, size: 20),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(texto, style: const TextStyle(fontSize: 14.5, color: Colors.white, fontWeight: FontWeight.w700, height: 1.3)),
                                ),
                                const SizedBox(width: 8),
                                _Puntos(hechas: _lista.length, total: _capturas),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: error != null
                  ? OutlinedButton.icon(
                      onPressed: _preparar,
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Reintentar'),
                    )
                  : _fallo != null
                      ? FilledButton.icon(
                          key: const ValueKey('rostro-otra-vez'),
                          onPressed: _otraVez,
                          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Probar otra vez', style: TextStyle(fontWeight: FontWeight.w800)),
                        )
                      : sinCamara
                          ? FilledButton.icon(
                              onPressed: listo && !ocupado ? _conLaDelTelefono : null,
                              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                              icon: const Icon(Icons.photo_camera_rounded),
                              label: Text(
                                _lista.isEmpty ? 'Tomar la foto con la cámara del teléfono' : 'Tomar otra foto (${_lista.length} de $_capturas)',
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                            )
                          : Row(
                              children: [
                                OutlinedButton.icon(
                                  onPressed: listo && !ocupado && _lista.isEmpty ? () => _m.voltear() : null,
                                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
                                  icon: const Icon(Icons.cameraswitch_rounded),
                                  label: const Text('Voltear'),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: FilledButton.icon(
                                    onPressed: listo && !ocupado && _lista.isEmpty ? _tomarAhora : null,
                                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                                    icon: const Icon(Icons.photo_camera_rounded),
                                    label: const Text('Tomar ahora', style: TextStyle(fontWeight: FontWeight.w800)),
                                  ),
                                ),
                              ],
                            ),
            ),
            if (listo && !sinCamara && _fallo == null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Center(
                  child: TextButton.icon(
                    onPressed: ocupado || _lista.isNotEmpty ? null : _conLaDelTelefono,
                    icon: const Icon(Icons.photo_camera_outlined, size: 18),
                    label: const Text('¿No toma la foto? Usa la cámara del teléfono'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Cuántas capturas van: un punto por cada una, lleno al tomarla.
class _Puntos extends StatelessWidget {
  const _Puntos({required this.hechas, required this.total});

  final int hechas;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$hechas de $total capturas',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < total; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: const Cubic(0.23, 1, 0.32, 1),
              margin: EdgeInsets.only(left: i == 0 ? 0 : 5),
              width: 8,
              height: 8,
              decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: i < hechas ? 1 : 0.35)),
            ),
        ],
      ),
    );
  }
}
