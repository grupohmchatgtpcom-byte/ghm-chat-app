import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'api/almacen_local.dart';
import 'estado/app_estado.dart';
import 'estado/chats_estado.dart';
import 'pantallas/chats.dart';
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
          child: const ChatsPantalla(),
        );
    }
  }
}

class _Cargando extends StatelessWidget {
  const _Cargando();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: azulGhm,
      body: Center(child: Icon(Icons.chat_bubble_rounded, size: 72, color: Colors.white)),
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
              const Icon(Icons.wifi_off, size: 56, color: Colors.black38),
              const SizedBox(height: 12),
              const Text('No hay conexión con el sistema.', textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
              const SizedBox(height: 16),
              FilledButton(onPressed: alReintentar, child: const Text('Reintentar')),
            ],
          ),
        ),
      ),
    );
  }
}
