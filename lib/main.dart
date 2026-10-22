import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'api/almacen_local.dart';
import 'estado/app_estado.dart';
import 'estado/chats_estado.dart';
import 'pantallas/inicio.dart';
import 'pantallas/vincular.dart';
import 'ui/tema.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(ChatGhmApp(estado: AppEstado(local: AlmacenEnArchivos())..iniciar()));
}

/// La app. Recibe el estado ya creado para que las pruebas le pasen uno sin
/// el almacén seguro de Android.
class ChatGhmApp extends StatefulWidget {
  const ChatGhmApp({super.key, required this.estado});

  final AppEstado estado;

  @override
  State<ChatGhmApp> createState() => _ChatGhmAppState();
}

class _ChatGhmAppState extends State<ChatGhmApp> {
  final _navegador = GlobalKey<NavigatorState>();
  Fase? _faseAnterior;

  @override
  void initState() {
    super.initState();
    widget.estado.addListener(_alCambiarFase);
  }

  @override
  void dispose() {
    widget.estado.removeListener(_alCambiarFase);
    super.dispose();
  }

  /// Si se pierde la sesión con un chat abierto, se cierra todo lo que haya
  /// encima: si no, el chat se quedaría tapando la pantalla de vincular.
  void _alCambiarFase() {
    final fase = widget.estado.fase;
    if (fase != _faseAnterior && fase != Fase.lista) {
      _navegador.currentState?.popUntil((r) => r.isFirst);
    }
    _faseAnterior = fase;
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: widget.estado,
      child: MaterialApp(
        navigatorKey: _navegador,
        title: 'GHM Chat',
        debugShowCheckedModeBanner: false,
        theme: temaGhm(),
        locale: const Locale('es'),
        supportedLocales: const [Locale('es')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const Raiz(),
      ),
    );
  }
}

/// Qué se ve según la fase de la sesión.
class Raiz extends StatelessWidget {
  const Raiz({super.key});

  @override
  Widget build(BuildContext context) {
    final estado = context.watch<AppEstado>();
    switch (estado.fase) {
      case Fase.cargando:
        return const _Cargando();
      case Fase.sinSesion:
        return const VincularPantalla();
      case Fase.sinRed:
        return _SinRed(alReintentar: estado.reintentar);
      case Fase.lista:
        return ChangeNotifierProvider(
          create: (_) => ChatsEstado(
            estado.api,
            tiempoReal: estado.arranque?.tiempoReal,
            local: estado.local,
            miId: estado.arranque?.usuarioId ?? 0,
          )..cargar(),
          child: const InicioPantalla(),
        );
    }
  }
}

/// La pantalla de inicio, la misma de la PWA (`chat-splash`): el azul de la marca en degradado, el logo con dos
/// anillos que se abren, «GHM Chat», «GRUPO HM VENEZUELA» y tres puntos que laten abajo.
class _Cargando extends StatefulWidget {
  const _Cargando();

  @override
  State<_Cargando> createState() => _CargandoState();
}

class _CargandoState extends State<_Cargando> with TickerProviderStateMixin {
  late final AnimationController _anillos = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900))..repeat();
  late final AnimationController _puntos = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();

  @override
  void dispose() {
    _anillos.dispose();
    _puntos.dispose();
    super.dispose();
  }

  Widget _anillo(double desfase) => AnimatedBuilder(
        animation: _anillos,
        builder: (context, _) {
          final t = (_anillos.value + desfase) % 1;
          return Opacity(
            opacity: (0.6 * (1 - t)).clamp(0.0, 1.0),
            child: Transform.scale(
              scale: 1 + 0.6 * t,
              child: Container(
                width: 136,
                height: 136,
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)),
              ),
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final abajo = MediaQuery.of(context).padding.bottom;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(-0.4, -0.6),
            radius: 1.3,
            colors: [Color(0xFF0B3D91), azulGhm, Color(0xFF001A46)],
            stops: [0, 0.55, 1],
          ),
        ),
        child: Stack(
          children: [
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 136,
                    height: 136,
                    child: Stack(
                      alignment: Alignment.center,
                      clipBehavior: Clip.none,
                      children: [
                        _anillo(0),
                        _anillo(0.5),
                        DecoratedBox(
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: [BoxShadow(color: Color(0x73000000), blurRadius: 30, offset: Offset(0, 16))],
                          ),
                          child: Image.asset('assets/logo.png', width: 136, height: 136),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  const Text('GHM Chat', style: TextStyle(color: Colors.white, fontSize: 27, fontWeight: FontWeight.w800, letterSpacing: 0.4)),
                  const SizedBox(height: 6),
                  const Text('GRUPO HM VENEZUELA', style: TextStyle(color: Color(0xFFB7C8EA), fontSize: 12, letterSpacing: 2.6)),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 54 + abajo,
              child: AnimatedBuilder(
                animation: _puntos,
                builder: (context, _) => Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < 3; i++)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.3 + 0.7 * (1 - (((_puntos.value - i * 0.17) % 1) - 0.5).abs() * 2).clamp(0.0, 1.0)),
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SinRed extends StatelessWidget {
  const _SinRed({required this.alReintentar});

  final Future<void> Function() alReintentar;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wifi_off_rounded, size: 56, color: gris2),
              const SizedBox(height: 12),
              const Text('No hay conexión con el sistema.', textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: tinta)),
              const SizedBox(height: 4),
              const Text('Si tienes señal, puede que el servidor esté verificando la conexión: reintenta en un momento.',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: gris)),
              const SizedBox(height: 16),
              FilledButton(onPressed: alReintentar, child: const Text('Reintentar')),
            ],
          ),
        ),
      ),
    );
  }
}
