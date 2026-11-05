import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../api/avisos_push.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import 'mi_ruta.dart';

const _verde = Color(0xFF15803D);

/// El fondo de la llamada y del aviso de la ruta: el color del tema, oscurecido para que el blanco se lea sobre cualquiera.
Color fondoDeRuta() => Color.lerp(pal.azulPrimario, Colors.black, .58)!;

/// La ruta nueva, como una llamada (`chat/partials/pf_ruta_js.blade.php`). El timbre y la vibración son del aviso
/// (`BandejaAvisos`), que sigue sonando hasta atender. No hay forma de rechazarla: «Ahora no» solo la calla, y la ruta
/// queda esperando en el proceso.
class LlamadaRutaPantalla extends StatefulWidget {
  const LlamadaRutaPantalla({super.key, required this.api, required this.rutaId});

  final Api api;
  final int rutaId;

  /// Hay una llamada en pantalla: el aviso y la app pueden pedirla los dos a la vez.
  static bool abierta = false;

  @override
  State<LlamadaRutaPantalla> createState() => _LlamadaRutaPantallaState();
}

class _LlamadaRutaPantallaState extends State<LlamadaRutaPantalla> with SingleTickerProviderStateMixin {
  late final AnimationController _ondas = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
  Map<String, dynamic>? _r;
  bool _ocupado = false;
  bool _ondasListas = false;

  @override
  void initState() {
    super.initState();
    LlamadaRutaPantalla.abierta = true;
    _cargar();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ondasListas) return;
    _ondasListas = true;
    if (!MediaQuery.disableAnimationsOf(context)) _ondas.repeat();
  }

  @override
  void dispose() {
    LlamadaRutaPantalla.abierta = false;
    _ondas.dispose();
    unawaited(AvisosPush.instancia.colgarRuta(widget.rutaId));
    super.dispose();
  }

  /// Si ya no está por atender (se atendió en otro sitio), esta llamada sobra.
  Future<void> _cargar() async {
    try {
      final r = aMapa(exigirExito(await widget.api.get('/mi-panel/rutas/${widget.rutaId}'))['ruta']);
      if (!mounted) return;
      if (txt(r, 'estado') != 'cerrada') {
        _abrirRuta();
        return;
      }
      setState(() => _r = r);
    } on ApiError {
      // Sin señal la llamada sigue: el texto se queda en «Ruta nueva» y «Atender» dirá lo que pase.
    }
  }

  void _abrirRuta() {
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => MiRutaPantalla(api: widget.api, rutaId: widget.rutaId)));
  }

  Future<void> _atender() async {
    setState(() => _ocupado = true);
    unawaited(AvisosPush.instancia.colgarRuta(widget.rutaId, desbloquear: true));
    try {
      exigirExito(await widget.api.post('/mi-panel/rutas/${widget.rutaId}/aceptar'));
      if (mounted) _abrirRuta();
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _ocupado = false);
      avisoCorto(context, e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje, mal: true);
      if (!e.sinRed) unawaited(_cargar());
    }
  }

  String get _detalle {
    final r = _r;
    if (r == null) return '';
    final n = aListaDeMapas(r['lista']).length;
    final salida = txt(aMapa(r['salida']), 'nombre');
    return '$n ${n == 1 ? 'entrega' : 'entregas'}${salida.isEmpty ? '' : ' · sale de $salida'}';
  }

  Widget _onda(double t) {
    return Transform.scale(
      scale: .72 + .78 * Curves.easeOut.transform(t),
      child: Opacity(
        opacity: (1 - t).clamp(0.0, 1.0),
        child: Container(width: 140, height: 140, decoration: const BoxDecoration(color: Color(0x2EFFFFFF), shape: BoxShape.circle)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fondo = fondoDeRuta();
    return Scaffold(
      backgroundColor: fondo,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 40, 24, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 210,
                child: AnimatedBuilder(
                  animation: _ondas,
                  builder: (context, hijo) => Stack(
                    alignment: Alignment.center,
                    children: [_onda(_ondas.value), _onda((_ondas.value + .33) % 1), hijo!],
                  ),
                  child: Container(
                    width: 100,
                    height: 100,
                    decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                    child: Icon(Icons.local_shipping_rounded, size: 50, color: fondo),
                  ),
                ),
              ),
              const Text(
                'Ruta nueva',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w800, height: 1.1, letterSpacing: -.5),
              ),
              const SizedBox(height: 10),
              Text(_detalle, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFD5E0F5), fontSize: 16.5, height: 1.35)),
              const Spacer(),
              FilledButton(
                key: const ValueKey('ll_atender'),
                onPressed: _ocupado ? null : _atender,
                style: FilledButton.styleFrom(
                  backgroundColor: _verde,
                  disabledBackgroundColor: _verde.withValues(alpha: .7),
                  foregroundColor: Colors.white,
                  disabledForegroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(68),
                  shape: const StadiumBorder(),
                  elevation: 6,
                ),
                child: Text(_ocupado ? 'Atendiendo…' : 'Atender', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const ValueKey('ll_luego'),
                onPressed: _ocupado ? null : () => Navigator.of(context).maybePop(),
                style: TextButton.styleFrom(foregroundColor: const Color(0xFFD5E0F5), minimumSize: const Size.fromHeight(44)),
                child: const Text('Ahora no', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
