import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../asistencia/motor_rostros.dart';
import '../asistencia/terminal_estado.dart';
import '../estado/app_estado.dart';
import '../ui/tema.dart';

/// «Tomar asistencia» (0.7.3): el terminal de la web, nativo. Devuelve el último aviso (para el chat) o null.
Future<String?> abrirTerminalAsistencia(BuildContext context, {required Api api, int conv = 0}) {
  final app = context.read<AppEstado>();
  final estado = TerminalAsistencia(
    api: api,
    local: app.local ?? AlmacenEnMemoria(),
    motor: MotorFaceApi(api),
    operador: app.arranque?.usuarioId ?? 0,
    conv: conv,
  );
  return Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => TerminalAsistenciaPantalla(estado: estado)));
}

const _verde = Color(0xFF15803D);
const _ambar = Color(0xFF93540A);
const _rojo = Color(0xFFB42318);
const _fondoCamara = Color(0xFF0B0C0E);

/// La cámara abierta, quién es, qué marca le toca y registrarla (0.7.6). Con o sin señal: sin ella la marca se guarda
/// con la hora del servidor y sube sola (`TerminalAsistencia`).
///
/// La cámara va DENTRO de la pantalla, como el terminal web: el motor busca la cara en vivo, dice lo que pasa
/// («Acércate», «No te muevas», «Analizando») y toma la foto solo cuando la cara se queda quieta. Si la cámara no
/// arranca ahí (sin permiso, o el teléfono no la da al WebView), queda la cámara del teléfono.
class TerminalAsistenciaPantalla extends StatefulWidget {
  const TerminalAsistenciaPantalla({super.key, required this.estado, this.tomarFoto});

  final TerminalAsistencia estado;

  /// La cámara del teléfono, si la de la pantalla no arrancó; las pruebas ponen una foto.
  final Future<Uint8List?> Function()? tomarFoto;

  @override
  State<TerminalAsistenciaPantalla> createState() => _TerminalAsistenciaPantallaState();
}

class _TerminalAsistenciaPantallaState extends State<TerminalAsistenciaPantalla> with WidgetsBindingObserver {
  final _picker = ImagePicker();
  Timer? _reintento;
  bool _ocupado = false;
  String? _ultimo;

  /// Lo que hace la pantalla con una foto ya tomada («Verificando qué marca le toca…»); manda sobre el aviso del motor.
  String? _etapa;

  /// La hoja de Entrada / Salida está abierta: se espera a la persona, no se está cargando nada (sin el círculo).
  bool _eligiendo = false;

  /// El aviso de la última acción: texto y color.
  (String, Color)? _aviso;

  TerminalAsistencia get _e => widget.estado;
  MotorDeRostros get _m => _e.motor;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _e.addListener(_alCambiar);
    _m.addListener(_alCambiar);
    _m.alCapturar = (d, foto) => unawaited(_procesar(d, foto));
    unawaited(_e.cargar());
    // Mientras haya marcas esperando, se reintenta solo cada minuto y medio.
    _reintento = Timer.periodic(const Duration(seconds: 90), (_) async {
      if (_e.enCola == 0 || !mounted) return;
      final r = await _e.subirCola();
      if (r != null && mounted) setState(() => _aviso = (r, r.startsWith('No se pudo') ? _rojo : _verde));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reintento?.cancel();
    _m.alCapturar = null;
    unawaited(_m.apagarCamara());
    _e.removeListener(_alCambiar);
    _m.removeListener(_alCambiar);
    super.dispose();
  }

  /// La cámara se suelta al irse la app al fondo (otra app podría necesitarla) y se vuelve a abrir al volver.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      unawaited(_m.apagarCamara());
    } else if (state == AppLifecycleState.resumed && _m.listo && !_ocupado) {
      unawaited(_m.encenderCamara());
    }
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  void _etapaYaviso(String? etapa, [(String, Color)? aviso]) {
    if (!mounted) return;
    setState(() {
      _etapa = etapa;
      if (aviso != null) _aviso = aviso;
    });
  }

  /// Vuelve a buscar caras después de un rato (para leer el aviso de lo que pasó).
  Future<void> _seguir([Duration espera = const Duration(milliseconds: 2500)]) async {
    await Future<void>.delayed(espera);
    if (!mounted) return;
    setState(() => _etapa = null);
    await _m.reanudar();
  }

  /// Una foto con rostro (la tomó el motor solo, o la cámara del teléfono): quién es, qué toca, confirmar y marcar.
  Future<void> _procesar(List<List<double>> descriptores, Uint8List foto) async {
    if (_ocupado) return;
    _ocupado = true;
    try {
      _etapaYaviso('Reconociendo…');
      var r = _e.reconocer(descriptores);
      if (r.persona == null && r.cercana != null) {
        // La misma foto en espejo, si el motor la da: el padrón se enroló tal cual (`biometria.js`) pero el
        // terminal web reconoce en espejo, y hay enrolamientos de las dos épocas.
        _etapaYaviso('Comparando con la otra orientación…');
        final mas = await _m.otraOrientacion();
        if (mas.isNotEmpty) r = _e.reconocer([...descriptores, ...mas]);
      }
      if (r.persona == null) {
        _etapaYaviso(null, (r.motivo ?? 'No se reconoció.', _rojo));
        await _seguir(const Duration(seconds: 4));
        return;
      }
      _etapaYaviso('Verificando qué marca le toca a ${r.persona!.nombre}…', null);
      final EstadoDelDia dia;
      try {
        dia = await _e.estadoDe(r.persona!);
      } on ApiError catch (e) {
        _etapaYaviso(null, ('No se pudo saber qué marca le toca a ${r.persona!.nombre}: ${e.mensaje}', _rojo));
        await _seguir();
        return;
      }
      if (!mounted) return;
      setState(() {
        _etapa = '${r.persona!.nombreCompleto}: elige la marca';
        _aviso = null;
        _eligiendo = true;
      });
      final String? tipo;
      try {
        tipo = await _confirmar(r, dia, foto);
      } finally {
        if (mounted) setState(() => _eligiendo = false);
      }
      if (tipo == null || !mounted) {
        await _seguir(Duration.zero);
        return;
      }
      _etapaYaviso('Registrando…');
      final res = await _e.marcar(r, tipo, foto);
      _ultimo = res.mensaje;
      _etapaYaviso(null, (res.mensaje, !res.ok ? _rojo : (res.encolada || res.pendiente ? _ambar : _verde)));
      await _seguir(const Duration(seconds: 3));
    } finally {
      _ocupado = false;
    }
  }

  /// «Tomar ahora»: si el reconocimiento todavía se prepara, se dice (antes el botón no hacía nada).
  void _tomarAhora() {
    if (!_m.listo) {
      setState(() => _aviso = ('Todavía se está preparando el reconocimiento: espera a que arriba diga «Listo».', _ambar));
      return;
    }
    setState(() => _aviso = null);
    unawaited(_m.tomarAhora());
  }

  /// La cámara del teléfono, si la de la pantalla no arrancó (o no toma la foto).
  Future<void> _conLaCamaraDelTelefono() async {
    if (!_m.listo) {
      setState(() => _aviso = ('Todavía se está preparando el reconocimiento: espera a que arriba diga «Listo».', _ambar));
      return;
    }
    final foto = widget.tomarFoto != null
        ? await widget.tomarFoto!()
        : await (await _picker.pickImage(source: ImageSource.camera, preferredCameraDevice: CameraDevice.front, maxWidth: 960, maxHeight: 960, imageQuality: 85))
            ?.readAsBytes();
    if (foto == null || !mounted) return;
    _etapaYaviso('Analizando el rostro…');
    final List<List<double>> d;
    try {
      d = await _m.analizar(foto);
    } catch (e) {
      _etapaYaviso(null, ('$e', _rojo));
      return;
    }
    if (d.isEmpty) {
      _etapaYaviso(null, ('No se detectó ningún rostro. Intenta con mejor luz o acércate.', _rojo));
      return;
    }
    await _procesar(d, foto);
  }

  /// Quién es y qué marca toca, para confirmar (el modal del terminal web).
  Future<String?> _confirmar(Reconocimiento r, EstadoDelDia dia, Uint8List foto) {
    final p = r.persona!;
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (h) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.memory(foto, width: 84, height: 84, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(width: 84, height: 84)),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.nombreCompleto, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: tinta)),
                        Text('Cédula: ${p.cedula.isEmpty ? '—' : p.cedula}', style: const TextStyle(fontSize: 13, color: gris)),
                        if (p.cargo.isNotEmpty) Text(p.cargo, style: const TextStyle(fontSize: 13, color: gris)),
                        const SizedBox(height: 4),
                        Text(
                          r.confiable ? '✓ Reconocimiento confiable' : '⚠ Verifica la identidad a la vista (dist. ${r.distancia.toStringAsFixed(3)})',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: r.confiable ? _verde : _ambar),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (dia.sinRed)
                _Banda(
                  'Sin conexión: la marca se guarda en este teléfono con la hora del servidor y subirá sola.'
                  '${dia.seguro ? '' : ' No se pudo confirmar si ya había marcado hoy; si ya lo hizo, el sistema lo avisará al subir.'}'
                  ' El horario se revisa con la hora de la marca.',
                  _ambar,
                ),
              if (dia.fueraDeHorario)
                _Banda(
                  dia.conPermiso
                      ? 'Registro fuera de horario: se guardará bajo tu autorización.'
                      : '${dia.mensajeHorario.isEmpty ? 'Fuera de horario.' : dia.mensajeHorario} Este registro quedará pendiente de autorización.',
                  dia.conPermiso ? azulFuerte : _ambar,
                ),
              const SizedBox(height: 14),
              if (dia.siguiente == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Text('✔ Ya completó su jornada hoy.', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: gris)),
                )
              else
                FilledButton.icon(
                  onPressed: () => Navigator.of(h).pop(dia.siguiente),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54), backgroundColor: _colorDe(dia.siguiente!)),
                  icon: Icon(_iconoDe(dia.siguiente!)),
                  label: Text(_e.nombreDeTipo(dia.siguiente!), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                ),
              TextButton(onPressed: () => Navigator.of(h).pop(), child: const Text('Cancelar')),
            ],
          ),
        ),
      ),
    );
  }

  static Color _colorDe(String tipo) => switch (tipo) {
        'entrada' => _verde,
        'salida' => const Color(0xFFD97706),
        'reingreso' => azulFuerte,
        _ => _rojo,
      };

  static IconData _iconoDe(String tipo) => switch (tipo) {
        'entrada' => Icons.login_rounded,
        'salida' => Icons.logout_rounded,
        'reingreso' => Icons.replay_rounded,
        _ => Icons.flag_rounded,
      };

  Future<void> _subirAhora() async {
    setState(() => _aviso = ('Subiendo las marcas guardadas…', gris));
    final r = await _e.subirCola();
    if (mounted) setState(() => _aviso = r == null ? ('Sigue sin conexión: subirán solas cuando vuelva.', _ambar) : (r, r.startsWith('No se pudo') ? _rojo : _verde));
  }

  /// Con qué calcula el reconocimiento: con la tarjeta gráfica tarda segundos; sin ella, bastante más.
  String get _conQue => switch (_m.calculo) {
        'webgl' => ' · tarjeta gráfica',
        'wasm' => ' · WebAssembly',
        'cpu' => ' · procesador (lento)',
        _ => '',
      };

  /// Lo que el motor midió (qué teléfono, qué tarjeta gráfica, cuánto tardó cada red), para mandarlo tal cual.
  Future<void> _detalles() async {
    final d = _m.diagnostico;
    final texto = [for (final e in d.entries) '${e.key}: ${e.value}'].join('\n');
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (h) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Detalles técnicos del reconocimiento', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: tinta)),
              const SizedBox(height: 4),
              const Text('Qué motor usa este teléfono y cuánto tardó cada paso del último análisis.', style: TextStyle(fontSize: 13, color: gris, height: 1.35)),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: SelectableText(texto.isEmpty ? 'Todavía no hay datos.' : texto,
                      style: const TextStyle(fontSize: 12.5, fontFamily: 'monospace', color: tinta2, height: 1.45)),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: texto.isEmpty
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(text: texto));
                        if (h.mounted) Navigator.of(h).pop();
                      },
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                icon: const Icon(Icons.copy_rounded),
                label: const Text('Copiar para enviarlo'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// El color y el icono del aviso que va sobre la cámara.
  (Color, IconData) get _estiloFase => switch (_etapa != null ? 'pantalla' : _m.fase) {
        'pantalla' || 'analizando' => (azulPrimario, Icons.hourglass_top_rounded),
        'preparando' => (const Color(0xFF334155), Icons.hourglass_top_rounded),
        'detectado' => (const Color(0xFF16A34A), Icons.center_focus_strong_rounded),
        'lejos' => (const Color(0xFFD97706), Icons.zoom_in_rounded),
        'sin_camara' => (_rojo, Icons.no_photography_outlined),
        'pausa' => (const Color(0xFF16A34A), Icons.check_circle_rounded),
        _ => (const Color(0xFF334155), Icons.face_rounded),
      };

  @override
  Widget build(BuildContext context) {
    final m = _m;
    final listo = !_e.cargando && _e.error == null && m.listo;
    final fallo = _e.error ?? m.error;
    final (estadoTexto, estadoColor) = _e.cargando
        ? ('Cargando los rostros…', gris)
        : fallo != null
            ? (fallo, _rojo)
            : !m.listo
                ? (m.progreso < 1 ? 'Bajando el reconocimiento (${(m.progreso * 100).round()} %)…' : m.aviso, gris)
                : _e.sinRed
                    ? ('Sin conexión · ${_e.padron.length} personas guardadas$_conQue', _ambar)
                    : ('Listo · ${_e.padron.length} personas$_conQue', _verde);
    final sinCamara = m.fase == 'sin_camara';
    final (colorFase, iconoFase) = _estiloFase;
    return Scaffold(
      backgroundColor: superficie,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        foregroundColor: tinta,
        title: const Text('Tomar asistencia'),
        leading: BackButton(onPressed: () => Navigator.of(context).pop(_ultimo)),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(
                children: [
                  Icon(listo ? Icons.check_circle_rounded : (fallo != null ? Icons.error_outline_rounded : Icons.hourglass_top_rounded), size: 18, color: estadoColor),
                  const SizedBox(width: 8),
                  Expanded(child: Text(estadoTexto, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: estadoColor))),
                ],
              ),
            ),
            if (_e.enCola > 0)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                decoration: BoxDecoration(color: const Color(0xFFFFF4E0), borderRadius: BorderRadius.circular(12)),
                child: Row(
                  children: [
                    const Icon(Icons.cloud_upload_outlined, color: _ambar),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${_e.enCola} ${_e.enCola == 1 ? 'marca tomada sin conexión' : 'marcas tomadas sin conexión'} · subirán solas cuando vuelva el internet.',
                        style: const TextStyle(fontSize: 13, color: _ambar, fontWeight: FontWeight.w600),
                      ),
                    ),
                    TextButton(onPressed: _subirAhora, child: const Text('Subir')),
                  ],
                ),
              ),
            // La cámara con su recuadro (dentro del WebView del motor) y, encima, lo que está pasando.
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: _fondoCamara),
                      m.vista(),
                      // Mientras se prepara: el marco de escaneo, el paso en que va y su barra (antes, el triángulo de
                      // «reproducir» que Android pinta en un video vacío).
                      if (!listo && fallo == null) _Preparando(texto: estadoTexto, avance: m.progreso < 1 ? m.progreso * 0.2 : m.avance),
                      // Ya lista: dónde poner la cara, tenue, mientras busca.
                      if (listo && _etapa == null && (m.fase == 'buscando' || m.fase == 'lejos')) const IgnorePointer(child: Center(child: _MarcoCara(animado: false))),
                      if (listo)
                        Positioned(
                          left: 12,
                          right: 12,
                          bottom: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(color: colorFase.withValues(alpha: 0.92), borderRadius: BorderRadius.circular(14)),
                            child: Row(
                              children: [
                                if (_eligiendo)
                                  const Icon(Icons.touch_app_rounded, color: Colors.white, size: 20)
                                else if (_etapa != null || m.fase == 'analizando')
                                  const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                                else
                                  Icon(iconoFase, color: Colors.white, size: 20),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(_etapa ?? m.aviso,
                                      style: const TextStyle(fontSize: 14.5, color: Colors.white, fontWeight: FontWeight.w700, height: 1.3)),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (_aviso != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _Banda(_aviso!.$1, _aviso!.$2)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: fallo != null && !_e.cargando
                  ? OutlinedButton.icon(
                      onPressed: () => _e.cargar(),
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Reintentar'),
                    )
                  : sinCamara
                      ? FilledButton.icon(
                          onPressed: listo && !_ocupado ? _conLaCamaraDelTelefono : null,
                          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56), backgroundColor: azulGhm),
                          icon: const Icon(Icons.photo_camera_rounded),
                          label: const Text('Tomar la foto con la cámara del teléfono', style: TextStyle(fontWeight: FontWeight.w800)),
                        )
                      : Row(
                          children: [
                            OutlinedButton.icon(
                              onPressed: listo && !_ocupado ? () => _m.voltear() : null,
                              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
                              icon: const Icon(Icons.cameraswitch_rounded),
                              label: const Text('Voltear'),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: !_e.cargando && !_ocupado && _etapa == null ? _tomarAhora : null,
                                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: azulGhm),
                                icon: const Icon(Icons.photo_camera_rounded),
                                label: const Text('Tomar ahora', style: TextStyle(fontWeight: FontWeight.w800)),
                              ),
                            ),
                          ],
                        ),
            ),
            if (fallo == null && listo)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    if (!sinCamara)
                      TextButton.icon(
                        onPressed: _ocupado ? null : _conLaCamaraDelTelefono,
                        icon: const Icon(Icons.photo_camera_outlined, size: 18),
                        label: const Text('¿No toma la foto? Usa la cámara del teléfono'),
                      ),
                    if (m.diagnostico.isNotEmpty)
                      TextButton.icon(
                        onPressed: _detalles,
                        icon: const Icon(Icons.info_outline_rounded, size: 18),
                        label: const Text('Detalles técnicos'),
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

class _Banda extends StatelessWidget {
  const _Banda(this.texto, this.color);

  final String texto;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12), border: Border.all(color: color.withValues(alpha: 0.25))),
      child: Text(texto, style: TextStyle(fontSize: 13.5, color: color, fontWeight: FontWeight.w600, height: 1.35)),
    );
  }
}

/// La preparación del reconocimiento, sobre la caja de la cámara: el marco de escaneo con su línea que baja, el paso en
/// que va y una barra fina. Oscuro y quieto: es lo primero que se ve y no debe distraer.
class _Preparando extends StatelessWidget {
  const _Preparando({required this.texto, required this.avance});

  final String texto;
  final double? avance;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: _fondoCamara,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _MarcoCara(animado: true),
              const SizedBox(height: 26),
              Text(texto, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14.5, color: Colors.white, fontWeight: FontWeight.w600, height: 1.35)),
              const SizedBox(height: 14),
              SizedBox(
                width: 168,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: (avance ?? 0).clamp(0.0, 1.0)),
                    duration: const Duration(milliseconds: 380),
                    curve: const Cubic(0.23, 1, 0.32, 1),
                    builder: (_, v, __) => LinearProgressIndicator(
                      value: avance == null ? null : v,
                      minHeight: 3,
                      color: Colors.white,
                      backgroundColor: Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// El marco de la cara: cuatro esquinas redondeadas y, si [animado], una línea suave que baja y sube (sin animación si
/// el teléfono pide menos movimiento).
class _MarcoCara extends StatefulWidget {
  const _MarcoCara({required this.animado});

  final bool animado;

  @override
  State<_MarcoCara> createState() => _MarcoCaraState();
}

class _MarcoCaraState extends State<_MarcoCara> with SingleTickerProviderStateMixin {
  late final AnimationController _linea = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.animado && !quieto) {
      if (!_linea.isAnimating) _linea.repeat(reverse: true);
    } else {
      _linea.stop();
    }
  }

  @override
  void dispose() {
    _linea.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 168,
      height: 212,
      child: AnimatedBuilder(
        animation: _linea,
        builder: (_, __) => CustomPaint(
          painter: _PintorMarco(
            linea: widget.animado ? Curves.easeInOut.transform(_linea.value) : null,
            opacidad: widget.animado ? 0.9 : 0.45,
          ),
        ),
      ),
    );
  }
}

class _PintorMarco extends CustomPainter {
  _PintorMarco({required this.linea, required this.opacidad});

  /// Dónde va la línea de escaneo (0 arriba, 1 abajo); null sin línea.
  final double? linea;
  final double opacidad;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, l = w * 0.22, r = w * 0.1;
    final p = Paint()
      ..color = Colors.white.withValues(alpha: opacidad)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    final esquinas = Path()
      ..moveTo(0, l)
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..lineTo(l, 0)
      ..moveTo(w - l, 0)
      ..lineTo(w - r, 0)
      ..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, l)
      ..moveTo(w, h - l)
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(w - l, h)
      ..moveTo(l, h)
      ..lineTo(r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..lineTo(0, h - l);
    canvas.drawPath(esquinas, p);
    final t = linea;
    if (t != null) {
      final y = 18 + (h - 36) * t;
      final brillo = Paint()
        ..shader = LinearGradient(colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.75), Colors.white.withValues(alpha: 0)])
            .createShader(Rect.fromLTWH(14, y - 1, w - 28, 2));
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(14, y - 1, w - 28, 2), const Radius.circular(2)), brillo);
    }
  }

  @override
  bool shouldRepaint(_PintorMarco viejo) => viejo.linea != linea || viejo.opacidad != opacidad;
}
