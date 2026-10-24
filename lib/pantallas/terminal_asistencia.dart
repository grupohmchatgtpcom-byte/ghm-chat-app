import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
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

/// La foto, quién es, qué marca le toca y registrarla. Con o sin señal: sin ella la marca se guarda con la hora del
/// servidor y sube sola (`TerminalAsistencia`).
class TerminalAsistenciaPantalla extends StatefulWidget {
  const TerminalAsistenciaPantalla({super.key, required this.estado, this.tomarFoto});

  final TerminalAsistencia estado;

  /// La cámara; las pruebas ponen una foto.
  final Future<Uint8List?> Function()? tomarFoto;

  @override
  State<TerminalAsistenciaPantalla> createState() => _TerminalAsistenciaPantallaState();
}

class _TerminalAsistenciaPantallaState extends State<TerminalAsistenciaPantalla> {
  final _picker = ImagePicker();
  Timer? _reintento;
  bool _ocupado = false;

  /// La ruedita del botón: mientras se analiza o se registra, no mientras se elige la marca.
  bool _girando = false;
  String? _ultimo;

  /// El aviso de la última acción: texto y color.
  (String, Color)? _aviso;

  TerminalAsistencia get _e => widget.estado;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _e.motor.addListener(_alCambiar);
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
    _reintento?.cancel();
    _e.removeListener(_alCambiar);
    _e.motor.removeListener(_alCambiar);
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  Future<Uint8List?> _camara() async {
    final x = await _picker.pickImage(source: ImageSource.camera, preferredCameraDevice: CameraDevice.front, maxWidth: 960, maxHeight: 960, imageQuality: 85);
    return x?.readAsBytes();
  }

  Future<void> _tomar() async {
    if (_ocupado) return;
    setState(() {
      _ocupado = true;
      _girando = true;
      _aviso = null;
    });
    try {
      final foto = await (widget.tomarFoto ?? _camara)();
      if (foto == null || !mounted) return;
      setState(() => _aviso = ('Analizando el rostro…', gris));
      final List<List<double>> descriptores;
      try {
        descriptores = await _e.motor.analizar(foto);
      } catch (e) {
        if (mounted) setState(() => _aviso = ('$e', _rojo));
        return;
      }
      final r = _e.reconocer(descriptores);
      if (r.persona == null) {
        if (mounted) setState(() => _aviso = (r.motivo ?? 'No se reconoció.', _rojo));
        return;
      }
      setState(() => _aviso = ('Verificando qué marca le toca…', gris));
      final EstadoDelDia dia;
      try {
        dia = await _e.estadoDe(r.persona!);
      } on ApiError catch (e) {
        if (mounted) setState(() => _aviso = ('No se pudo saber qué marca le toca a ${r.persona!.nombre}: ${e.mensaje}', _rojo));
        return;
      }
      if (!mounted) return;
      setState(() {
        _aviso = null;
        _girando = false;
      });
      final tipo = await _confirmar(r, dia, foto);
      if (tipo == null || !mounted) return;
      setState(() {
        _aviso = ('Registrando…', gris);
        _girando = true;
      });
      final res = await _e.marcar(r, tipo, foto);
      _ultimo = res.mensaje;
      if (mounted) setState(() => _aviso = (res.mensaje, !res.ok ? _rojo : (res.encolada || res.pendiente ? _ambar : _verde)));
    } finally {
      if (mounted) {
        setState(() {
          _ocupado = false;
          _girando = false;
        });
      }
    }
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
                  ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.memory(foto, width: 84, height: 84, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(width: 84, height: 84))),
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

  @override
  Widget build(BuildContext context) {
    final m = _e.motor;
    final listo = !_e.cargando && _e.error == null && m.listo;
    final (estadoTexto, estadoColor) = _e.cargando
        ? ('Cargando los rostros…', gris)
        : _e.error != null
            ? (_e.error!, _rojo)
            : m.error != null
                ? (m.error!, _rojo)
                : !m.listo
                    ? (m.progreso < 1 ? 'Bajando el reconocimiento (${(m.progreso * 100).round()} %)…' : 'Preparando el reconocimiento…', gris)
                    : _e.sinRed
                        ? ('Sin conexión · ${_e.padron.length} personas guardadas', _ambar)
                        : ('Listo · ${_e.padron.length} personas', _verde);
    return Scaffold(
        backgroundColor: superficie,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          foregroundColor: tinta,
          title: const Text('Tomar asistencia'),
          leading: BackButton(onPressed: () => Navigator.of(context).pop(_ultimo)),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          children: [
            Row(
              children: [
                Icon(listo ? Icons.check_circle_rounded : (_e.error != null || m.error != null ? Icons.error_outline_rounded : Icons.hourglass_top_rounded),
                    size: 18, color: estadoColor),
                const SizedBox(width: 8),
                Expanded(child: Text(estadoTexto, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: estadoColor))),
              ],
            ),
            if (_e.enCola > 0)
              Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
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
            const SizedBox(height: 28),
            Center(
              child: Container(
                width: 132,
                height: 132,
                decoration: BoxDecoration(color: azulGhm.withValues(alpha: 0.08), shape: BoxShape.circle),
                child: const Icon(Icons.face_retouching_natural_rounded, size: 64, color: azulGhm),
              ),
            ),
            const SizedBox(height: 18),
            const Text('Mira a la cámara, con buena luz y sin nadie más en la foto.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: gris)),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: listo && !_ocupado ? _tomar : null,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(60), backgroundColor: azulGhm),
              icon: _girando
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                  : const Icon(Icons.photo_camera_rounded, size: 26),
              label: const Text('Tomar la foto', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            ),
            if (_aviso != null) _Banda(_aviso!.$1, _aviso!.$2),
            if (_e.error != null && !_e.cargando)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: OutlinedButton.icon(onPressed: () => _e.cargar(), icon: const Icon(Icons.refresh_rounded), label: const Text('Reintentar')),
              ),
            // El motor del reconocimiento: invisible, pero tiene que estar en la pantalla para correr.
            Align(alignment: Alignment.centerLeft, child: m.vista()),
          ],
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
