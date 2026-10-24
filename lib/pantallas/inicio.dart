import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/actualizador.dart';
import '../api/avisos_push.dart';
import '../api/novedades.dart';
import '../asistencia/cola_asistencia.dart';
import '../config.dart';
import '../estado/app_estado.dart';
import '../estado/chats_estado.dart';
import '../modelos/conversacion.dart';
import '../ui/abrir_archivo.dart';
import '../ui/tarjeta_version.dart';
import '../ui/tema.dart';
import 'chats.dart';
import 'conversacion.dart';
import 'mi_panel.dart';
import 'nuevo_mensaje.dart';
import 'perfil.dart';

/// Una pestaña de la barra de abajo. [enlace]: no es una pestaña, abre esa página del sistema en el navegador (como
/// «Sistema» de la PWA, que abre el ERP en otra pestaña).
class _Pestana {
  const _Pestana(this.icono, this.iconoActivo, this.texto, {this.enlace});

  final IconData icono;
  final IconData iconoActivo;
  final String texto;
  final String? enlace;
}

/// La app ya dentro, con la barra de pestañas de la PWA abajo (22 oct 2026): Chats, Contactos, Dashboard (Mi panel),
/// Sistema y Perfil. La pestaña elegida lleva su icono sobre una pastilla azul clara y el texto en azul; Chats, la
/// suma de lo no leído. «Atrás» desde otra pestaña vuelve a Chats antes de salir de la app.
class InicioPantalla extends StatefulWidget {
  const InicioPantalla({super.key});

  @override
  State<InicioPantalla> createState() => _InicioPantallaState();
}

class _InicioPantallaState extends State<InicioPantalla> with WidgetsBindingObserver {
  int _actual = 0;

  /// Las tarjetas de las versiones (`ui/tarjeta_version.dart`): cuándo se preguntó por última vez y si hay una abierta.
  DateTime? _consultada;
  bool _tarjetaAbierta = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AvisosPush.instancia.conversacionPedida.addListener(_abrirPedida);
    WidgetsBinding.instance.addPostFrameCallback((_) => _abrirPedida());
    // Al rato de abrir, como Xuper: lo nuevo si se acaba de actualizar y luego, ¿hay versión nueva? (fase 8).
    Future<void>.delayed(const Duration(seconds: 3), _alAbrir);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Al volver a la app, otra vez, sin preguntarle al servidor más de una vez cada media hora.
    final c = _consultada;
    if (state == AppLifecycleState.resumed && c != null && DateTime.now().difference(c) >= Actualizador.entreConsultas) {
      _buscarVersion();
    }
    if (state == AppLifecycleState.resumed) unawaited(_subirAsistencia());
  }

  /// Las marcas de asistencia tomadas sin señal suben solas al abrir la app y al volver a ella (0.7.3), aunque nadie
  /// abra «Tomar asistencia»; su mensaje sale en el grupo al subir.
  Future<void> _subirAsistencia() async {
    if (!mounted) return;
    final app = context.read<AppEstado>();
    final yo = app.arranque?.usuarioId ?? 0;
    if (yo <= 0) return;
    try {
      await ColaAsistencia().subir(app.api, yo);
    } catch (_) {
      // Sin la carpeta (o sin señal) se queda todo donde está: la próxima vez.
    }
  }

  Future<void> _alAbrir() async {
    if (!mounted) return;
    final app = context.read<AppEstado>();
    final local = app.local;
    final nuevas = local == null ? const <EntradaNovedades>[] : await Novedades.pendientes(local);
    if (nuevas.isNotEmpty && mounted && !_tarjetaAbierta) {
      _tarjetaAbierta = true;
      await mostrarNovedades(context, nuevas);
      _tarjetaAbierta = false;
    }
    await _buscarVersion();
    await _subirAsistencia();
  }

  Future<void> _buscarVersion() async {
    if (!mounted || _tarjetaAbierta) return;
    final app = context.read<AppEstado>();
    final a = Actualizador(app.api, local: app.local);
    _consultada = DateTime.now();
    final v = await a.paraOfrecer();
    if (v == null || !mounted || _tarjetaAbierta) return;
    _tarjetaAbierta = true;
    await mostrarActualizacion(context, a, v);
    _tarjetaAbierta = false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AvisosPush.instancia.conversacionPedida.removeListener(_abrirPedida);
    super.dispose();
  }

  /// Se tocó el aviso de un chat: se abre ese (si la lista todavía no lo tiene, se pide de nuevo).
  Future<void> _abrirPedida() async {
    final id = AvisosPush.instancia.conversacionPedida.value;
    if (id == null || !mounted) return;
    AvisosPush.instancia.conversacionPedida.value = null;
    final chats = context.read<ChatsEstado>();
    var c = chats.conversaciones.where((x) => x.id == id).firstOrNull;
    if (c == null) {
      await chats.cargar();
      if (!mounted) return;
      c = chats.conversaciones.where((x) => x.id == id).firstOrNull;
    }
    if (c == null) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    setState(() => _actual = 0);
    _abrir(c);
  }

  static const _pestanas = [
    _Pestana(Icons.chat_bubble_outline_rounded, Icons.chat_bubble_rounded, 'Chats'),
    _Pestana(Icons.people_alt_outlined, Icons.people_alt_rounded, 'Contactos'),
    _Pestana(Icons.settings_outlined, Icons.settings_rounded, 'Dashboard'),
    _Pestana(Icons.grid_view_outlined, Icons.grid_view_rounded, 'Sistema', enlace: '$servidor/home'),
    _Pestana(Icons.account_circle_outlined, Icons.account_circle_rounded, 'Perfil'),
  ];

  /// Mi panel se pide al abrir su pestaña por primera vez, no al arrancar, y se pone al día cada vez que se vuelve a
  /// ella ([_vecesPanel]).
  final _visitadas = <int>{0};
  int _vecesPanel = 0;

  void _elegir(int i) {
    final enlace = _pestanas[i].enlace;
    if (enlace != null) {
      abrirEnlace(context, enlace);
      return;
    }
    setState(() {
      if (i == 2 && _actual != 2) _vecesPanel++;
      _visitadas.add(i);
      _actual = i;
    });
  }

  void _abrir(Conversacion c) {
    final chats = context.read<ChatsEstado>();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ConversacionPantalla(conversacion: c, chats: chats)));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppEstado>();
    final chats = context.watch<ChatsEstado>();
    final sinLeer = chats.conversaciones.where((c) => !c.archivado && !c.silenciado).fold(0, (a, c) => a + c.noLeidos);
    return PopScope(
      canPop: _actual == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _actual != 0) setState(() => _actual = 0);
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: IndexedStack(
          index: _actual,
          children: [
            const ChatsPantalla(),
            NuevoMensajePantalla(
              chats: chats,
              miId: app.arranque?.usuarioId ?? 0,
              puedeCrearPrivado: app.arranque?.crearPrivado ?? false,
              alAbrir: _abrir,
              comoPestana: true,
            ),
            if (_visitadas.contains(2)) MiPanelPantalla(vez: _vecesPanel) else const SizedBox.shrink(),
            // «Sistema» abre el navegador: su sitio en la pila no se ve nunca.
            const SizedBox.shrink(),
            const PerfilPantalla(),
          ],
        ),
        bottomNavigationBar: _BarraPestanas(
          pestanas: _pestanas,
          actual: _actual,
          sinLeer: sinLeer,
          alElegir: _elegir,
        ),
      ),
    );
  }
}

class _BarraPestanas extends StatelessWidget {
  const _BarraPestanas({required this.pestanas, required this.actual, required this.sinLeer, required this.alElegir});

  final List<_Pestana> pestanas;
  final int actual;
  final int sinLeer;
  final ValueChanged<int> alElegir;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: borde))),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: [
              for (var i = 0; i < pestanas.length; i++)
                Expanded(
                  child: InkWell(
                    onTap: () => alElegir(i),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              width: 56,
                              height: 30,
                              decoration: BoxDecoration(
                                color: i == actual ? const Color(0xFFDBEAFE) : Colors.transparent,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Icon(i == actual ? pestanas[i].iconoActivo : pestanas[i].icono, size: 23, color: i == actual ? azulPrimario : gris),
                            ),
                            if (i == 0 && sinLeer > 0)
                              Positioned(
                                right: 4,
                                top: -3,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5),
                                  constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEF4444),
                                    borderRadius: BorderRadius.circular(9),
                                    border: Border.all(color: Colors.white, width: 1.5),
                                  ),
                                  child: Text(sinLeer > 99 ? '99+' : '$sinLeer',
                                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(pestanas[i].texto,
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: i == actual ? azulPrimario : gris)),
                      ],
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
