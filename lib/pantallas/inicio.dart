import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../api/accesos_directos.dart';
import '../api/actualizador.dart';
import '../api/agenda_offline.dart';
import '../api/avisos_push.dart';
import '../api/compartir_entrante.dart';
import '../api/novedades.dart';
import '../api/red_telefono.dart';
import '../api/sincronizador_offline.dart';
import '../asistencia/cola_asistencia.dart';
import '../config.dart';
import '../estado/app_estado.dart';
import '../estado/campana_estado.dart';
import '../estado/chats_estado.dart';
import '../modelos/conversacion.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/avatar.dart';
import '../ui/tarjeta_version.dart';
import '../ui/tema.dart';
import '../ui/transiciones.dart';
import 'chats.dart';
import 'agenda.dart';
import 'compartir_con.dart';
import 'conversacion.dart';
import 'llamada_ruta.dart';
import 'mi_panel.dart';
import 'nuevo_mensaje.dart';
import 'perfil.dart';

/// Una pestaña de la barra de abajo. [enlace]: no es una pestaña, abre esa página del sistema en el navegador (como
/// «Sistema» de la PWA, que abre el ERP en otra pestaña).
class _Pestana {
  const _Pestana(this.icono, this.iconoActivo, this.texto, {this.enlace, this.perfil = false});

  final IconData icono;
  final IconData iconoActivo;
  final String texto;
  final String? enlace;

  /// «Perfil»: con la foto propia en vez del icono, si la hay (`IconoDePerfil`).
  final bool perfil;
}

/// La app ya dentro, con las pestañas abajo: Chats, Contactos, Dashboard (Mi panel), Sistema y Perfil. Desde el
/// 24 oct 2026 la barra es la de Telegram: una pastilla blanca que flota sobre la lista (la lista pasa por debajo), la
/// pestaña elegida con su fondo azul claro y Chats con la suma de lo no leído. «Atrás» desde otra pestaña vuelve a
/// Chats antes de salir de la app.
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

  /// La campana de notificaciones de la cabecera de Chats (0.9.7, 28 oct 2026). Vive aquí, con la cuenta: al cambiar
  /// de cuenta esta pantalla se rehace y la campana es la de la otra persona.
  late final CampanaEstado _campana;

  @override
  void initState() {
    super.initState();
    _campana = CampanaEstado(context.read<AppEstado>().api)..arrancar();
    WidgetsBinding.instance.addObserver(this);
    AvisosPush.instancia.conversacionPedida.addListener(_abrirPedida);
    AvisosPush.instancia.rutaPedida.addListener(_abrirLlamadaDeRuta);
    AvisosPush.instancia.agendaPedida.addListener(_abrirAgendaDesdeAlarma);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _abrirPedida();
      _abrirLlamadaDeRuta();
      _abrirAgendaDesdeAlarma();
    });
    // El acceso directo de un chat que abrió la app (y los que se toquen con ella abierta) piden ese chat igual.
    AccesosDirectos.escuchar();
    // Lo que otra app comparte con GHM Chat (18 nov 2026) y los chats recientes como atajos de compartir de Android.
    CompartirEntrante.instancia.actual.addListener(_alCompartir);
    unawaited(CompartirEntrante.instancia.escuchar());
    WidgetsBinding.instance.addPostFrameCallback((_) => _alCompartir());
    _chatsDeAtajos = context.read<ChatsEstado>()..addListener(_alCambiarChats);
    RedTelefono.instancia.iniciarEscucha();
    RedTelefono.instancia.enWifiActual.addListener(_alCambiarWifi);
    RedTelefono.instancia.conectadoActual.addListener(_alCambiarConexion);
    SincronizadorOffline.instancia.programarHorarios(
      api: context.read<AppEstado>().api,
      local: context.read<AppEstado>().local,
      leerArranque: () => mounted ? context.read<AppEstado>().arranque : null,
      leerChats: () => mounted ? context.read<ChatsEstado>() : null,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _avisoDeCuenta());
    // Revisa si estamos dentro del turno automático (12:00 p. m. o 1:00 a. m.); fuera de esas horas no lanza barra sola.
    Future<void>.delayed(const Duration(milliseconds: 1200), _sincronizarOfflineWifi);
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
    if (state == AppLifecycleState.resumed) {
      unawaited(_subirPendientesOffline());
      unawaited(_sincronizarOfflineWifi());
    }
  }

  /// Las marcas de asistencia, cobros, conteos, check-ins, pedidos y visitas tomadas sin señal suben solas al abrir la app,
  /// al volver a ella o al reconectarse la red.
  Future<void> _subirPendientesOffline() async {
    if (!mounted) return;
    final app = context.read<AppEstado>();
    final chats = context.read<ChatsEstado>();
    final yo = app.arranque?.usuarioId ?? 0;
    if (yo <= 0) return;
    try {
      await ColaAsistencia().subir(app.api, yo);
    } catch (_) {}
    try {
      await chats.vaciarCola();
    } catch (_) {}
    try {
      await AgendaOffline.instancia.sincronizarColaPendiente(app.api, yo, local: app.local);
    } catch (_) {}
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
    await _subirPendientesOffline();
    unawaited(_sincronizarOfflineWifi());
  }

  void _alCambiarWifi() {
    if (RedTelefono.instancia.enWifiActual.value && mounted) {
      unawaited(_sincronizarOfflineWifi());
    }
  }

  void _alCambiarConexion() {
    if (RedTelefono.instancia.conectadoActual.value == true && mounted) {
      unawaited(_subirPendientesOffline());
    }
  }

  Future<void> _sincronizarOfflineWifi() async {
    if (!mounted) return;
    final app = context.read<AppEstado>();
    final chats = context.read<ChatsEstado>();
    await SincronizadorOffline.instancia.intentarAutomatico(
      api: app.api,
      local: app.local,
      arranque: app.arranque,
      chats: chats,
    );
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
    AvisosPush.instancia.rutaPedida.removeListener(_abrirLlamadaDeRuta);
    AvisosPush.instancia.agendaPedida.removeListener(_abrirAgendaDesdeAlarma);
    CompartirEntrante.instancia.actual.removeListener(_alCompartir);
    RedTelefono.instancia.enWifiActual.removeListener(_alCambiarWifi);
    RedTelefono.instancia.conectadoActual.removeListener(_alCambiarConexion);
    SincronizadorOffline.instancia.cancelarHorarios();
    _chatsDeAtajos?.removeListener(_alCambiarChats);
    _atajos.cerrar();
    _campana.dispose();
    super.dispose();
  }

  // ── Compartir desde otra app (18 nov 2026) ──────────────────────────────

  /// Los chats recientes publicados como atajos del «Compartir» de Android, al día con la lista.
  final _atajos = AtajosDeCompartir();
  ChatsEstado? _chatsDeAtajos;

  /// El último envío que ya se llevó a su chat: cada archivo copiado vuelve a avisar, y se abre una sola vez.
  int _loteVisto = 0;

  void _alCambiarChats() {
    final chats = _chatsDeAtajos;
    if (!mounted || chats == null) return;
    // Dentro de la cuenta de otro, no: los atajos son del teléfono, del dueño (como los avisos y los accesos directos).
    if (context.read<AppEstado>().enOtraCuenta) return;
    _atajos.alCambiar(chats.conversaciones);
  }

  /// Se compartió algo con GHM Chat: con el atajo de un chat (los recientes del «Compartir» de Android) va directo a él;
  /// si no, a «Compartir con…» a elegirlo. Lo que trae se manda desde el chat ([ConversacionPantalla.compartido]).
  Future<void> _alCompartir() async {
    final c = CompartirEntrante.instancia.actual.value;
    if (c == null || c.lote == _loteVisto || !mounted) return;
    final app = context.read<AppEstado>();
    if (app.enOtraCuenta) {
      // Como un aviso: es del teléfono del Admin. Se vuelve a su cuenta y la pantalla nueva lo abre (sigue pendiente).
      await app.volverAMiCuenta();
      return;
    }
    _loteVisto = c.lote;
    if (c.listo && c.vacio) {
      unawaited(CompartirEntrante.instancia.olvidar(c.lote));
      return;
    }
    final chats = context.read<ChatsEstado>();
    Navigator.of(context).popUntil((r) => r.isFirst);
    setState(() => _actual = 0);
    Conversacion? destino;
    final delAtajo = c.convDelAtajo;
    if (delAtajo > 0) {
      destino = chats.conversaciones.where((x) => x.id == delAtajo).firstOrNull;
      if (destino == null) {
        await chats.cargar();
        if (!mounted) return;
        destino = chats.conversaciones.where((x) => x.id == delAtajo).firstOrNull;
      }
    }
    destino ??= await Navigator.of(context).push<Conversacion>(
      MaterialPageRoute(builder: (_) => CompartirConPantalla(chats: chats, lote: c.lote)),
    );
    if (!mounted) return;
    if (destino == null) {
      // «Cancelar» o atrás: no se manda nada y lo que se estuviera copiando se deja.
      unawaited(CompartirEntrante.instancia.cancelar(c.lote));
      return;
    }
    final conv = destino;
    unawaited(Navigator.of(context).push(
      RutaChat<void>(builder: (_) => ConversacionPantalla(conversacion: conv, chats: chats, compartido: c.lote)),
    ));
  }

  /// Se volvió sola a la cuenta propia (la otra se cerró o caducó): se dice por qué.
  void _avisoDeCuenta() {
    if (!mounted) return;
    final app = context.read<AppEstado>();
    final aviso = app.avisoCuenta;
    if (aviso == null) return;
    app.avisoCuentaVisto();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Volviste a tu cuenta. $aviso')));
  }

  /// Llegó una ruta nueva: la llamada, encima de lo que se esté haciendo.
  void _abrirLlamadaDeRuta() {
    final id = AvisosPush.instancia.rutaPedida.value;
    if (id == null || !mounted) return;
    AvisosPush.instancia.rutaPedida.value = null;
    if (LlamadaRutaPantalla.abierta) return;
    final api = context.read<AppEstado>().api;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LlamadaRutaPantalla(api: api, rutaId: id)));
  }

  void _abrirAgendaDesdeAlarma() {
    final id = AvisosPush.instancia.agendaPedida.value;
    if (id == null || !mounted) return;
    AvisosPush.instancia.agendaPedida.value = null;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AgendaPantalla(entradaInicialId: id > 1 ? id : null),
      ),
    );
  }

  /// Se tocó el aviso de un chat: se abre ese (si la lista todavía no lo tiene, se pide de nuevo).
  Future<void> _abrirPedida() async {
    final id = AvisosPush.instancia.conversacionPedida.value;
    if (id == null || !mounted) return;
    // Los avisos (y los accesos directos) son del teléfono del Admin: dentro de otra cuenta, primero se vuelve a la
    // suya. La pantalla de inicio se rehace con la cuenta y la nueva abre el chat, que sigue pedido.
    final app = context.read<AppEstado>();
    if (app.enOtraCuenta) {
      await app.volverAMiCuenta();
      return;
    }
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

  List<_Pestana> _pestanasDe(AppEstado app) {
    final ocultarSistema = app.esVendedorTecno || app.ocultarSistema;
    return [
      const _Pestana(Icons.chat_bubble_outline_rounded, Icons.chat_bubble_rounded, 'Chats'),
      const _Pestana(Icons.people_alt_outlined, Icons.people_alt_rounded, 'Contactos'),
      const _Pestana(Icons.settings_outlined, Icons.settings_rounded, 'Dashboard'),
      if (!ocultarSistema) _Pestana(Icons.grid_view_outlined, Icons.grid_view_rounded, 'Sistema', enlace: '$servidor/home'),
      const _Pestana(Icons.account_circle_outlined, Icons.account_circle_rounded, 'Perfil', perfil: true),
    ];
  }

  /// Mi panel se pide al abrir su pestaña por primera vez, no al arrancar, y se pone al día cada vez que se vuelve a
  /// ella ([_vecesPanel]).
  final _visitadas = <int>{0};
  int _vecesContactos = 0;
  int _vecesPanel = 0;

  void _elegir(int i, List<_Pestana> pestanas) {
    final enlace = pestanas[i].enlace;
    if (enlace != null) {
      abrirEnlace(context, enlace);
      return;
    }
    setState(() {
      if (i == 1 && _actual != 1) _vecesContactos++;
      if (i == 2 && _actual != 2) _vecesPanel++;
      _visitadas.add(i);
      _actual = i;
    });
  }

  void _abrir(Conversacion c) {
    final chats = context.read<ChatsEstado>();
    Navigator.of(context).push(RutaChat<void>(builder: (_) => ConversacionPantalla(conversacion: c, chats: chats)));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppEstado>();
    final chats = context.watch<ChatsEstado>();
    final ocultarSistema = app.esVendedorTecno || app.ocultarSistema;
    final pestanas = _pestanasDe(app);
    final actualSeguro = _actual.clamp(0, pestanas.length - 1);
    final sinLeer = chats.conversaciones.where((c) => !c.archivado && !c.silenciado).fold(0, (a, c) => a + c.noLeidos);
    // Lo que ocupa la barra flotante: las demás pestañas se quedan encima de ella; la de Chats pasa por debajo.
    final altoBarra = _BarraPestanas.alto + MediaQuery.paddingOf(context).bottom;
    Widget sobreLaBarra(Widget hijo) => Builder(
          builder: (innerCtx) => MediaQuery.removePadding(
            context: innerCtx,
            removeBottom: true,
            child: Padding(padding: EdgeInsets.only(bottom: altoBarra), child: hijo),
          ),
        );
    return PopScope(
      canPop: actualSeguro == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && actualSeguro != 0) setState(() => _actual = 0);
      },
      // Iconos oscuros arriba y abajo: la entrada negra los deja blancos y, sin esto, se quedan así sobre el blanco.
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: (pal.nocturno ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: pal.barra,
          systemNavigationBarIconBrightness: pal.nocturno ? Brightness.light : Brightness.dark,
        ),
        child: TemaDelChat(
        child: Scaffold(
        backgroundColor: pal.fondo,
        extendBody: true,
        body: Column(
          children: [
            const _BarraDescargaOffline(),
            Expanded(
              child: ListenableBuilder(
                listenable: SincronizadorOffline.instancia,
                builder: (bodyContext, _) {
                  final mq = MediaQuery.of(bodyContext);
                  final padAbajo = mq.viewInsets.bottom > 0
                      ? mq.padding.bottom
                      : (mq.padding.bottom < altoBarra ? altoBarra : mq.padding.bottom);
                  return MediaQuery(
                    data: mq.copyWith(
                      padding: mq.padding.copyWith(
                        top: SincronizadorOffline.instancia.descargando ? 0 : mq.padding.top,
                        bottom: padAbajo,
                      ),
                    ),
                    child: IndexedStack(
                      index: actualSeguro,
                      children: [
                        ChatsPantalla(campana: _campana),
                        sobreLaBarra(NuevoMensajePantalla(
                          chats: chats,
                          miId: app.arranque?.usuarioId ?? 0,
                          puedeCrearPrivado: app.arranque?.crearPrivado ?? false,
                          alAbrir: _abrir,
                          comoPestana: true,
                          vez: _vecesContactos,
                        )),
                        if (_visitadas.contains(2))
                          sobreLaBarra(MiPanelPantalla(vez: _vecesPanel))
                        else
                          const SizedBox.shrink(),
                        // «Sistema» abre el navegador: su sitio en la pila no se ve nunca.
                        if (!ocultarSistema) const SizedBox.shrink(),
                        sobreLaBarra(const PerfilPantalla()),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        bottomNavigationBar: _BarraPestanas(
          pestanas: pestanas,
          actual: actualSeguro,
          sinLeer: sinLeer,
          alElegir: (i) => _elegir(i, pestanas),
          miId: app.arranque?.usuarioId ?? 0,
          fotoPropia: app.arranque?.foto ?? '',
        ),
      ),
      ),
      ),
    );
  }
}

/// Barra superior compacta estilo copia de seguridad de WhatsApp mientras se descarga material sin conexión.
/// Sigue viva en segundo plano mediante `DescargaOfflineService` aunque se minimice la app o se apague la pantalla.
class _BarraDescargaOffline extends StatelessWidget {
  const _BarraDescargaOffline();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SincronizadorOffline.instancia,
      builder: (context, _) {
        final sync = SincronizadorOffline.instancia;
        if (!sync.descargando) return const SizedBox.shrink();
        final p = sync.progreso;
        final pct = p == null ? null : (p.clamp(0.0, 1.0) * 100).floor().clamp(0, 99);
        final topPad = MediaQuery.paddingOf(context).top;
        return Material(
          key: const ValueKey('barra_descarga_offline_whatsapp'),
          color: pal.nocturno ? const Color(0xFF0F291E) : const Color(0xFFECFDF5),
          child: Padding(
            padding: EdgeInsets.fromLTRB(14, topPad + 6, 8, 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.cloud_download_rounded,
                      size: 18,
                      color: pal.nocturno ? const Color(0xFF34D399) : const Color(0xFF059669),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        sync.etapaActual.isEmpty ? 'Descargando material sin conexión…' : sync.etapaActual,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: pal.nocturno ? const Color(0xFFD1FAE5) : const Color(0xFF065F46),
                        ),
                      ),
                    ),
                    if (pct != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Text(
                          '$pct%',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: pal.nocturno ? const Color(0xFF6EE7B7) : const Color(0xFF047857),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    SizedBox(
                      width: 30,
                      height: 28,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        tooltip: 'Detener descarga',
                        icon: Icon(
                          Icons.close_rounded,
                          size: 17,
                          color: pal.nocturno ? const Color(0xFFA7F3D0) : const Color(0xFF047857),
                        ),
                        onPressed: () => sync.detener(),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    minHeight: 3,
                    value: p,
                    backgroundColor: pal.nocturno ? const Color(0xFF064E3B) : const Color(0xFFA7F3D0),
                    color: pal.nocturno ? const Color(0xFF34D399) : const Color(0xFF059669),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}


/// La barra de Telegram: una pastilla blanca con sombra que flota a 10 puntos del borde, y la pestaña elegida con un
/// fondo azul claro que se desliza de una a otra.
class _BarraPestanas extends StatelessWidget {
  const _BarraPestanas({
    required this.pestanas,
    required this.actual,
    required this.sinLeer,
    required this.alElegir,
    this.miId = 0,
    this.fotoPropia = '',
  });

  final List<_Pestana> pestanas;
  final int actual;
  final int sinLeer;
  final ValueChanged<int> alElegir;

  /// Para la foto de la pestaña «Perfil».
  final int miId;
  final String fotoPropia;

  /// Lo que ocupa sin contar la barra de Android: la pastilla (62) y su margen de abajo (10).
  static const double alto = 72;

  @override
  Widget build(BuildContext context) {
    final sistema = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(14, 0, 14, 10 + sistema),
      child: Container(
        height: 62,
        decoration: BoxDecoration(
          color: pal.tarjeta,
          borderRadius: BorderRadius.circular(31),
          boxShadow: const [
            BoxShadow(color: Color(0x1F000000), blurRadius: 24, offset: Offset(0, 6)),
            BoxShadow(color: Color(0x0A000000), blurRadius: 2, offset: Offset(0, 1)),
          ],
        ),
        padding: const EdgeInsets.all(5),
        child: LayoutBuilder(
          builder: (context, caja) {
            final ancho = caja.maxWidth / pestanas.length;
            return Stack(
              children: [
                // El fondo de la elegida, que se desliza con una curva de movimiento.
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 320),
                  curve: tgMovimiento,
                  left: ancho * actual,
                  top: 0,
                  bottom: 0,
                  width: ancho,
                  child: DecoratedBox(decoration: BoxDecoration(color: pal.seleccion, borderRadius: BorderRadius.circular(26))),
                ),
                Row(
                  children: [
                    for (var i = 0; i < pestanas.length; i++)
                      Expanded(
                        child: Semantics(
                          button: true,
                          selected: i == actual,
                          label: pestanas[i].texto,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => alElegir(i),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    AnimatedSwitcher(
                                      duration: const Duration(milliseconds: 180),
                                      child: pestanas[i].perfil
                                          ? IconoDePerfil(
                                              key: ValueKey(i == actual),
                                              miId: miId,
                                              propia: fotoPropia,
                                              activa: i == actual,
                                              icono: i == actual ? pestanas[i].iconoActivo : pestanas[i].icono,
                                              color: i == actual ? pal.tgAzulTexto : pal.tgIconoGris,
                                            )
                                          : Icon(
                                              i == actual ? pestanas[i].iconoActivo : pestanas[i].icono,
                                              key: ValueKey(i == actual),
                                              size: 24,
                                              color: i == actual ? pal.tgAzulTexto : pal.tgIconoGris,
                                            ),
                                    ),
                                    if (i == 0 && sinLeer > 0)
                                      Positioned(
                                        left: 14,
                                        top: -5,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 5),
                                          constraints: const BoxConstraints(minWidth: 19, minHeight: 19),
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: pal.tgAzul,
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(color: pal.tarjeta, width: 1.5),
                                          ),
                                          child: Text(sinLeer > 999 ? '999+' : '$sinLeer',
                                              style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700, height: 1.1)),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  pestanas[i].texto,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: i == actual ? FontWeight.w600 : FontWeight.w500,
                                    color: i == actual ? pal.tgAzulTexto : pal.tgIconoGris,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

