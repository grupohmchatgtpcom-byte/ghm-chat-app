import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../api/avisos_push.dart';
import '../api/bandeja_avisos.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import '../ui/rutas_comun.dart';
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

class _LlamadaRutaPantallaState extends State<LlamadaRutaPantalla> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _ondas = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
  Map<String, dynamic>? _r;
  bool _ocupado = false;
  bool _ondasListas = false;

  /// Ya se está cerrando: un segundo motivo no la cierra dos veces.
  bool _colgada = false;
  StreamSubscription<RutaRetirada>? _retiradas;

  @override
  void initState() {
    super.initState();
    LlamadaRutaPantalla.abierta = true;
    WidgetsBinding.instance.addObserver(this);
    // Le cambiaron el chofer a esta ruta con la app delante (`ruta_retirada`): la llamada sobra.
    _retiradas = AvisosPush.instancia.rutasRetiradas.listen((r) {
      if (r.ruta == widget.rutaId && mounted) _colgar(r.texto, mal: false);
    });
    _cargar();
  }

  /// Con la app en el fondo el aviso de que se la pasaron a otro no llega a la pantalla: al volver se vuelve a leer.
  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (estado == AppLifecycleState.resumed && !_ocupado && !_colgada) _cargar();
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
    WidgetsBinding.instance.removeObserver(this);
    _retiradas?.cancel();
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
    } on ApiError catch (e) {
      // Sin señal la llamada sigue: el texto se queda en «Ruta nueva» y «Atender» dirá lo que pase.
      if (mounted && _yaNoEsSuya(e)) _colgar(e.mensaje);
    }
  }

  /// Le cambiaron el chofer (12 nov 2026, `App\Entregas\CambioDeChofer`): la ruta es de otro y ya no la ve (un 403), o ya
  /// no existe (un 404). Atender no serviría de nada.
  bool _yaNoEsSuya(ApiError e) => !e.sinRed && (e.status == 403 || e.status == 404);

  /// Se cierra diciendo por qué. Al cerrarse calla el timbre (`dispose`).
  void _colgar(String texto, {bool mal = true}) {
    if (_colgada) return;
    _colgada = true;
    final esta = ModalRoute.of(context);
    // Si ya se está yendo, no hay nada que cerrar.
    if (esta == null || !esta.isActive) return;
    avisoCorto(context, texto, mal: mal);
    if (esta.isCurrent) {
      Navigator.of(context).maybePop();
    } else {
      Navigator.of(context).removeRoute(esta);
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
      if (_yaNoEsSuya(e)) {
        _colgar(e.mensaje);
        return;
      }
      setState(() => _ocupado = false);
      avisoCorto(context, e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje, mal: true);
      if (!e.sinRed) unawaited(_cargar());
    }
  }

  /// Una línea por dato, como la web: a quién va (lo primero que mira el chofer), con qué factura, cuántas entregas y de
  /// dónde sale, y quién la asignó. Un servidor de antes del 12 nov 2026 solo trae las entregas y la salida.
  List<Widget> _detalle() {
    final r = _r;
    if (r == null) return const [];
    final n = aListaDeMapas(r['lista']).length;
    final salida = txt(aMapa(r['salida']), 'nombre');
    final clientes = textosDe(r['clientes']);
    const suave = TextStyle(color: Color(0xFFD5E0F5), fontSize: 16.5, height: 1.35);
    return [
      for (final c in clientes.take(2))
        Text(c, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700, height: 1.3)),
      if (clientes.length > 2) Text('y ${pluralDe(clientes.length - 2, 'cliente', 'clientes')} más', textAlign: TextAlign.center, style: suave),
      if (documentosDeRuta(r).isNotEmpty) Text(documentosDeRuta(r), textAlign: TextAlign.center, style: suave),
      Text('${pluralDe(n, 'entrega', 'entregas')}${salida.isEmpty ? '' : ' · sale de $salida'}', textAlign: TextAlign.center, style: suave),
      if (txt(r, 'asigno').isNotEmpty) Text('Asignó ${txt(r, 'asigno')}', textAlign: TextAlign.center, style: suave),
    ];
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
              // Lo de en medio se desplaza si no cabe (un teléfono pequeño, la letra grande): los botones no se mueven.
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Ruta nueva',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w800, height: 1.1, letterSpacing: -.5),
                      ),
                      const SizedBox(height: 10),
                      ..._detalle(),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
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
