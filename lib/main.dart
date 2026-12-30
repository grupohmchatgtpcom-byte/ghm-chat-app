import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'api/almacen_local.dart';
import 'api/almacenamiento.dart';
import 'api/avisos_push.dart';
import 'api/bandeja_avisos.dart';
import 'api/descarga_segundo_plano.dart';
import 'api/fotos.dart';
import 'api/gestor_colas_offline.dart';
import 'api/telemetria.dart';
import 'api/ubicacion_en_vivo.dart';
import 'estado/app_estado.dart';
import 'estado/chats_estado.dart';
import 'pantallas/inicio.dart';
import 'pantallas/vincular.dart';
import 'reconocer/motor_huellas.dart';
import 'ui/apariencia.dart';
import 'ui/banda_de_cuenta.dart';
import 'ui/cambio_de_tema.dart';
import 'ui/mapa_ubicacion.dart';
import 'ui/tema.dart';

/// Punto de entrada nativo en segundo plano para `SincronizarColasJobService` (`JobScheduler` con `NETWORK_TYPE_ANY`)
/// cuando Android despierta el proceso tras recuperar señal con la pantalla apagada y sin `MainActivity` en memoria.
@pragma('vm:entry-point')
Future<void> sincronizarColasEnFondo() async {
  WidgetsFlutterBinding.ensureInitialized();
  const canalJob = MethodChannel('ghm.chat/job_colas');
  var reintentar = false;
  try {
    final res = await BandejaAvisos.sincronizarColasSinPantalla();
    reintentar = res.quedanPendientes;
  } catch (_) {
    reintentar = true;
  }
  try {
    await canalJob.invokeMethod<void>('listo', {'reintentar': reintentar});
  } catch (_) {}
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final estado = AppEstado(local: AlmacenEnArchivos())..iniciar();
  DescargaSegundoPlano.instancia.alSincronizarColas = () async {
    final uid = estado.arranque?.usuarioId ?? 0;
    if (estado.fase == Fase.lista && uid > 0) {
      await GestorColasOffline.instancia.sincronizarTodo(estado.api, uid, local: estado.local);
      final restantes = await GestorColasOffline.instancia.listarTodo(uid, local: estado.local);
      return restantes.any((x) => !x.tieneError);
    }
    final r = await BandejaAvisos.sincronizarColasSinPantalla(localPrueba: estado.local);
    return r.quedanPendientes;
  };
  TelemetriaApp.configurar(estado.api);
  TelemetriaApp.instalarManejadores();
  // Los avisos con la app cerrada los atiende un motor aparte, que tiene que estar dicho antes de arrancar.
  if (AvisosPush.configurado) FirebaseMessaging.onBackgroundMessage(avisoEnSegundoPlano);
  // Modo nocturno, tema, texto y esquinas: se aplican en cuanto se leen (repintando la app).
  // Y «Conservar multimedia»: lo bajado hace más de esos días se borra del teléfono (sigue en el servidor).
  Apariencia.instancia.cargar().then((_) => Almacenamiento.limpiarViejos(Apariencia.instancia.conservarDias));
  runApp(ChatGhmApp(estado: estado));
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
  int _generacion = 0;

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
  ///
  /// Igual al cambiar de cuenta: lo abierto era de la otra persona.
  void _alCambiarFase() {
    final fase = widget.estado.fase;
    final otraCuenta = widget.estado.generacion != _generacion;
    if ((fase != _faseAnterior && fase != Fase.lista) || otraCuenta) {
      _navegador.currentState?.popUntil((r) => r.isFirst);
    }
    _faseAnterior = fase;
    _generacion = widget.estado.generacion;
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: widget.estado,
      child: ListenableBuilder(
        // El tema de toda la app es el del modo (diurno o nocturno) y el tema elegido: ninguna pantalla queda blanca.
        listenable: Apariencia.instancia,
        builder: (context, _) => MaterialApp(
        navigatorKey: _navegador,
        title: 'GHM Chat',
        debugShowCheckedModeBanner: false,
        theme: Apariencia.instancia.temaMaterial,
        locale: const Locale('es'),
        supportedLocales: const [Locale('es')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        // El cambio de modo con el círculo que crece (ui/cambio_de_tema.dart): por encima de todo lo navegable.
        // Y, dentro de la cuenta de otro, la banda ámbar «Estás en la cuenta de…» por encima de todas las pantallas.
        // Y debajo de todas las pantallas, el WebView del motor de «📷 Reconocer» mientras existe (reconocer/motor_huellas.dart),
        // y el que hace las fotos del mapa de las burbujas de ubicación (ui/mapa_ubicacion.dart, 14 nov 2026).
        builder: (context, hijo) => CapaCambioDeTema(
          child: BandaDeCuenta(child: ConMotorDeHuellas(child: ConFotosDeMapa(child: hijo ?? const SizedBox.shrink()))),
        ),
        home: const Raiz(),
      ),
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
        // Una cuenta nueva (cambiar de cuenta) es otra lista de chats entera: la clave la rehace.
        return ChangeNotifierProvider(
          key: ValueKey('chats-${estado.generacion}'),
          create: (_) {
            // Las fotos de la gente (29 oct 2026): las guardadas al instante, con la propia, y el mapa del servidor ya,
            // sin esperar al primer sondeo.
            unawaited(FotosDeGente.instancia.arrancar(
              estado.api,
              local: estado.local,
              miId: estado.arranque?.usuarioId ?? 0,
              propia: estado.arranque?.foto ?? '',
            ));
            // La ubicación en tiempo real la mueve el servicio de Android, que sigue solo con la app cerrada (14 nov 2026): aquí se
            // lee qué está moviendo y, si Android no lo dejó encender tras reiniciar el teléfono, se enciende con la app a la vista.
            unawaited(CompartirUbicacion.instancia.retomar());
            return ChatsEstado(
              estado.api,
              tiempoReal: estado.arranque?.tiempoReal,
              local: estado.local,
              miId: estado.arranque?.usuarioId ?? 0,
              esAdmin: estado.arranque?.admin ?? false,
            )..cargar();
          },
          child: const InicioPantalla(),
        );
    }
  }
}

/// La pantalla de entrada (24 oct 2026): negra y quieta, para que la app nativa no se confunda con la web, que es azul.
/// El logo en gris y blanco entra una sola vez —un fundido y una escala mínima, con una curva de salida—, debajo el
/// nombre y, abajo, una línea fina que va y viene mientras carga. Con «menos movimiento» en el teléfono, sin animar.
class _Cargando extends StatefulWidget {
  const _Cargando();

  @override
  State<_Cargando> createState() => _CargandoState();
}

class _CargandoState extends State<_Cargando> with TickerProviderStateMixin {
  static const _fondo = Color(0xFF111113);
  static const _salida = Cubic(0.23, 1, 0.32, 1);

  late final AnimationController _entrada = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
  late final AnimationController _linea = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (quieto) {
      _entrada.value = 1;
      _linea.stop();
    } else {
      if (_entrada.value == 0 && !_entrada.isAnimating) _entrada.forward();
      if (!_linea.isAnimating) _linea.repeat();
    }
  }

  @override
  void dispose() {
    _entrada.dispose();
    _linea.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final abajo = MediaQuery.of(context).padding.bottom;
    final logo = CurvedAnimation(parent: _entrada, curve: _salida);
    final texto = CurvedAnimation(parent: _entrada, curve: const Interval(0.25, 1, curve: _salida));
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: _fondo),
      child: Scaffold(
        backgroundColor: _fondo,
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: RadialGradient(center: Alignment(0, -0.3), radius: 0.85, colors: [Color(0xFF1B1B1F), _fondo]),
          ),
          child: Stack(
            children: [
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedBuilder(
                      animation: logo,
                      builder: (_, hijo) => Opacity(
                        opacity: logo.value,
                        child: Transform.translate(offset: Offset(0, 8 * (1 - logo.value)), child: Transform.scale(scale: 0.96 + 0.04 * logo.value, child: hijo)),
                      ),
                      child: Image.asset('assets/logo_negro.png', width: 104, height: 104),
                    ),
                    const SizedBox(height: 26),
                    FadeTransition(
                      opacity: texto,
                      child: const Column(
                        children: [
                          Text('GHM Chat', style: TextStyle(color: Color(0xFFF4F4F5), fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: 0.2)),
                          SizedBox(height: 6),
                          Text('GRUPO HM VENEZUELA', style: TextStyle(color: Color(0xFF6E6E76), fontSize: 11, letterSpacing: 3.2)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 56 + abajo,
                child: Center(
                  child: SizedBox(
                    width: 72,
                    height: 2,
                    child: AnimatedBuilder(animation: _linea, builder: (_, __) => CustomPaint(painter: _LineaDeCarga(_linea.value))),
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

/// Una línea fina con un tramo claro que la recorre: el «cargando» sin ruido.
class _LineaDeCarga extends CustomPainter {
  _LineaDeCarga(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, r), Paint()..color = const Color(0xFF26262B));
    final ancho = size.width * 0.38;
    final x = (size.width + ancho) * Curves.easeInOut.transform(t) - ancho;
    final tramo = Rect.fromLTWH(x, 0, ancho, size.height).intersect(Offset.zero & size);
    if (tramo.width > 0) canvas.drawRRect(RRect.fromRectAndRadius(tramo, r), Paint()..color = const Color(0xFFB4B4BC));
  }

  @override
  bool shouldRepaint(_LineaDeCarga viejo) => viejo.t != t;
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
