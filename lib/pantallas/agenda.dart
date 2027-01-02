import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../api/agenda_offline.dart';
import '../api/api.dart';
import '../api/notebook_offline.dart';
import '../estado/app_estado.dart';
import '../estado/chats_estado.dart';
import '../modelos/util.dart';
import '../ui/ficha_comun.dart' show BannerDatosOffline, avisoCorto;
import 'notebook_agenda.dart';

/// Dispara en segundo plano el refresco/sondeo del chat cuando se guarda o completa una entrada vinculada a Planificación diaria.
void _refrescarChatSiEsPlanificacion(BuildContext context, EntradaAgenda? entrada, {EntradaAgenda? previa}) {
  final aplica = (entrada?.esDePlanificacionDiaria ?? false) || (previa?.esDePlanificacionDiaria ?? false);
  if (!aplica || (entrada?.pendienteSync ?? false)) return;
  ChatsEstado? chats;
  try {
    chats = Provider.of<ChatsEstado?>(context, listen: false);
  } catch (_) {}
  if (chats != null) {
    unawaited(chats.sondear());
  } else {
    ChatsEstado.sondearActivo();
  }
}

/// Convierte una hora canónica 24h (`HH:mm`) a formato legible 12h con AM/PM (`9:00 AM`, `2:30 PM`).
String formatearHora12hAgenda(String hm) {
  final limpio = hm.trim();
  if (!limpio.contains(':')) return limpio;
  final p = limpio.split(':');
  final h = int.tryParse(p[0]);
  final m = int.tryParse(p[1]);
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return limpio;
  final sufijo = h >= 12 ? 'PM' : 'AM';
  final h12 = h % 12 == 0 ? 12 : (h % 12);
  return '$h12:${m.toString().padLeft(2, '0')} $sufijo';
}

/// Sugiere para HOY el próximo bloque de 15 minutos respecto a [ahora]; para otras fechas mantiene `09:00`.
String sugerirHoraInicialAgenda({required String fecha, DateTime? ahora}) {
  final n = ahora ?? DateTime.now();
  final hoy = _fmtYmd(n);
  if (fecha.trim() != hoy) return '09:00';
  final totalMin = n.hour * 60 + n.minute;
  final proxMin = ((totalMin ~/ 15) + 1) * 15;
  if (proxMin >= 24 * 60) return '23:59';
  final hh = (proxMin ~/ 60).toString().padLeft(2, '0');
  final mm = (proxMin % 60).toString().padLeft(2, '0');
  return '$hh:$mm';
}

/// Indica si una actividad única (`repeticion == 'ninguna'`) con alertas activas para HOY tiene una hora que ya pasó.
bool horaAgendaYaPasoHoy({
  required String fecha,
  required String horaInicio,
  required String repeticion,
  required Iterable<int> alertas,
  String tipo = 'evento',
  DateTime? ahora,
}) {
  if (tipo == 'nota' || repeticion != 'ninguna' || alertas.isEmpty) return false;
  final f = fecha.trim();
  final hm = horaInicio.trim();
  if (f.isEmpty || !hm.contains(':')) return false;
  final n = ahora ?? DateTime.now();
  if (f != _fmtYmd(n)) return false;
  final p = hm.split(':');
  final hh = int.tryParse(p[0]);
  final mm = p.length > 1 ? int.tryParse(p[1]) : null;
  if (hh == null || mm == null) return false;
  final elegida = DateTime(n.year, n.month, n.day, hh, mm);
  return !elegida.isAfter(n);
}

const _mesesLargos = <String>[
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];

const _diasLargos = <String>[
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];

const _diasCortosDom = <String>['dom', 'lun', 'mar', 'mié', 'jue', 'vie', 'sáb'];

String _fmtYmd(DateTime d) =>
    '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

DateTime _parseYmd(String ymd) {
  final partes = ymd.split('-');
  if (partes.length == 3) {
    final y = int.tryParse(partes[0]) ?? DateTime.now().year;
    final m = int.tryParse(partes[1]) ?? 1;
    final d = int.tryParse(partes[2]) ?? 1;
    return DateTime(y, m, d, 12);
  }
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day, 12);
}

String _sumarDias(String ymd, int delta) => _fmtYmd(_parseYmd(ymd).add(Duration(days: delta)));

String _fechaHumana(String? ymd) {
  if (ymd == null || ymd.isEmpty) return 'Sin fecha fija';
  final d = _parseYmd(ymd);
  final sem = _diasLargos[d.weekday - 1];
  return '${sem[0].toUpperCase()}${sem.substring(1)} ${d.day} de ${_mesesLargos[d.month - 1]}';
}

String _etiquetaTipoAgenda(String tipo) => switch (tipo) {
      'recordatorio' => '🔔 Alerta',
      'tarea' => '✓ Control diario',
      'nota' => '📝 Nota',
      _ => '📅 Evento',
    };

/// Botón de acceso rápido a «Mi agenda» para la esquina superior derecha de `Mi panel`.
class BotonAgendaMiPanel extends StatelessWidget {
  const BotonAgendaMiPanel({
    super.key,
    required this.pendientesRemoto,
    required this.alAbrir,
  });

  final int? pendientesRemoto;
  final VoidCallback alAbrir;

  @override
  Widget build(BuildContext context) {
    final uid = context.select<AppEstado, int>((a) => a.arranque?.usuarioId ?? 0);
    return ValueListenableBuilder<int>(
      valueListenable: AgendaOffline.instancia.cambios,
      builder: (context, _, __) {
        final mem = AgendaOffline.instancia.pendientesHoyEnMemoria(uid);
        final conteo = mem ?? pendientesRemoto ?? 0;
        final oscuro = Theme.of(context).brightness == Brightness.dark;
        return Center(
          child: Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Semantics(
              button: true,
              label: conteo > 0 ? 'Abrir Mi agenda, $conteo pendientes hoy' : 'Abrir Mi agenda',
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: const ValueKey('mi_panel_btn_agenda'),
                      onTap: alAbrir,
                      borderRadius: BorderRadius.circular(13),
                      child: Ink(
                        height: 38,
                        padding: const EdgeInsets.fromLTRB(9, 0, 12, 0),
                        decoration: BoxDecoration(
                          color: oscuro ? const Color(0xFF1E2430) : Colors.white,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: oscuro ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                          ),
                          boxShadow: oscuro
                              ? null
                              : const [
                                  BoxShadow(
                                    color: Color(0x0D0F172A),
                                    blurRadius: 8,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: oscuro ? const Color(0x336366F1) : const Color(0xFFEEF2FF),
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: Icon(
                                Icons.calendar_today_rounded,
                                size: 13.5,
                                color: oscuro ? const Color(0xFF818CF8) : const Color(0xFF4F46E5),
                              ),
                            ),
                            const SizedBox(width: 7),
                            Text(
                              'Agenda',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.2,
                                color: oscuro ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (conteo > 0)
                    Positioned(
                      top: -5,
                      right: -5,
                      child: IgnorePointer(
                        child: Container(
                          height: 20,
                          constraints: const BoxConstraints(minWidth: 20),
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEF4444),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: oscuro ? const Color(0xFF0F172A) : Colors.white,
                              width: 2,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x47EF4444),
                                blurRadius: 5,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Center(
                            widthFactor: 1,
                            child: Text(
                              conteo > 99 ? '99+' : '$conteo',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                height: 1.0,
                                fontWeight: FontWeight.w900,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Pantalla principal de «Mi agenda» digital: control diario, alertas nativas offline, notas y temas de color.
class AgendaPantalla extends StatefulWidget {
  const AgendaPantalla({super.key, this.entradaInicialId});

  final int? entradaInicialId;

  @override
  State<AgendaPantalla> createState() => _AgendaPantallaState();
}

class _AgendaPantallaState extends State<AgendaPantalla> {
  String _vista = 'inicio';
  String _subVistaCal = 'hoy';
  String _seccionInicio = 'pendientes';
  String _temaClave = 'arena';
  int _alertaDefectoMin = 15;
  late String _hoy = AgendaOffline.hoyIso();
  late String _fechaActiva = _hoy;
  String _filtroDia = 'todo';
  bool _buscando = false;
  final TextEditingController _buscarCtrl = TextEditingController();
  int _anioVista = DateTime.now().year;

  List<EntradaAgenda> _entradas = const [];
  List<CuadernoNotebook> _cuadernos = const [];
  List<ParticipanteAgenda> _companeros = const [];
  bool _notebookInmersivo = false;
  Map<String, dynamic> _conteoDiasAnio = const {};
  bool _cargando = false;
  bool _modoOffline = false;
  String _guardadoOfflineEn = '';
  bool _abrioEntradaInicial = false;
  Timer? _relojTimer;

  int get _uid => context.read<AppEstado>().arranque?.usuarioId ?? 0;

  @override
  void initState() {
    super.initState();
    _relojTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && _vista == 'hoy') setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _iniciar());
  }

  @override
  void dispose() {
    _relojTimer?.cancel();
    _buscarCtrl.dispose();
    super.dispose();
  }

  Future<void> _iniciar() async {
    if (!mounted) return;
    final uid = _uid;
    await AgendaOffline.instancia.preparar();
    final localPkg = await AgendaOffline.instancia.leerPaquete(uid);
    if (!mounted) return;
    _aplicarPaquete(localPkg, aplicarVistaInicial: true);
    _intentarAbrirEntradaInicial();
    await _refrescar();
    _intentarAbrirEntradaInicial();
  }

  void _intentarAbrirEntradaInicial() {
    if (_abrioEntradaInicial || !mounted) return;
    final idBuscado = widget.entradaInicialId ?? 0;
    if (idBuscado <= 0) return;
    final encontrada = _entradas.where((e) => e.id == idBuscado).firstOrNull;
    if (encontrada == null) return;
    _abrioEntradaInicial = true;
    if ((encontrada.fecha ?? '').isNotEmpty) {
      setState(() => _fechaActiva = encontrada.fecha!);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_abrirDetalle(encontrada));
    });
  }

  void _aplicarPaquete(Map<String, dynamic> pkg, {bool aplicarVistaInicial = false}) {
    final prefs = aMapa(pkg['preferencias']);
    final tema = aTexto(prefs['tema']);
    final vistaIni = aTexto(prefs['vista_inicial']);
    setState(() {
      if (aTexto(pkg['hoy']).isNotEmpty) _hoy = aTexto(pkg['hoy']);
      if (tema.isNotEmpty) _temaClave = tema;
      if (prefs['alerta_defecto_min'] != null) _alertaDefectoMin = aInt(prefs['alerta_defecto_min']);
      if (aplicarVistaInicial && const ['hoy', 'semana', 'anio'].contains(vistaIni)) {
        _subVistaCal = vistaIni;
      }
      _entradas = aListaDeMapas(pkg['entradas']).map(EntradaAgenda.fromJson).toList();
      _cuadernos = aListaDeMapas(pkg['cuadernos']).map(CuadernoNotebook.fromJson).toList();
      _companeros = aListaDeMapas(pkg['companeros']).map(ParticipanteAgenda.fromJson).toList();
      _conteoDiasAnio = aMapa(pkg['conteo_dias_anio']);
      _guardadoOfflineEn = aTexto(pkg['guardado_en']);
    });
  }

  Future<void> _refrescar({int? anio}) async {
    if (_cargando || !mounted) return;
    final app = context.read<AppEstado>();
    final uid = app.arranque?.usuarioId ?? 0;
    if (uid <= 0) return;
    setState(() => _cargando = true);
    try {
      final fresco = await AgendaOffline.instancia.sincronizarDesdeServidor(
        app.api,
        uid,
        anio: anio ?? _anioVista,
        local: app.local,
      );
      if (!mounted) return;
      _modoOffline = false;
      _aplicarPaquete(fresco);
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.sinRed) {
        setState(() => _modoOffline = true);
      } else {
        avisoCorto(context, e.mensaje, mal: true);
      }
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  bool _coincideBusqueda(EntradaAgenda e) {
    final q = _buscarCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return true;
    final parts = e.participantes.map((p) => p.nombre).join(' ');
    return '${e.titulo} ${e.descripcion} ${e.ubicacion} $parts'.toLowerCase().contains(q);
  }

  List<EntradaAgenda> _entradasDeDia(String ymd) {
    final lista = _entradas
        .where((e) =>
            e.aplicaEnFecha(ymd) &&
            _coincideBusqueda(e) &&
            !(e.tipo == 'nota' && (e.horaInicio ?? '').isEmpty && (e.fecha ?? '').isEmpty))
        .toList();
    lista.sort((a, b) => (a.horaInicio ?? '99:99').compareTo(b.horaInicio ?? '99:99'));
    return lista;
  }

  Future<void> _cambiarVista(String nueva) async {
    HapticFeedback.selectionClick();
    setState(() {
      _vista = nueva;
      if (nueva != 'notebook') _notebookInmersivo = false;
      if (const ['hoy', 'semana', 'anio'].contains(nueva)) {
        _subVistaCal = nueva;
      }
    });
    final app = context.read<AppEstado>();
    unawaited(AgendaOffline.instancia.guardarPreferencias(
      app.api,
      _uid,
      vistaInicial: nueva,
      local: app.local,
    ));
  }

  Future<void> _cambiarTema(String nuevaClave) async {
    HapticFeedback.selectionClick();
    setState(() => _temaClave = nuevaClave);
    final app = context.read<AppEstado>();
    await AgendaOffline.instancia.guardarPreferencias(
      app.api,
      _uid,
      tema: nuevaClave,
      local: app.local,
    );
  }

  Future<void> _alternarCompletada(EntradaAgenda e, {String? subtareaId}) async {
    HapticFeedback.lightImpact();
    final app = context.read<AppEstado>();
    try {
      final act = await AgendaOffline.instancia.alternarCompletada(
        app.api,
        _uid,
        e.id,
        subtareaId: subtareaId,
        local: app.local,
      );
      final pkg = await AgendaOffline.instancia.leerPaquete(_uid);
      if (mounted) {
        _aplicarPaquete(pkg);
        _refrescarChatSiEsPlanificacion(context, act, previa: e);
      }
    } on ApiError catch (err) {
      if (mounted) avisoCorto(context, err.mensaje, mal: true);
    }
  }

  Future<void> _abrirDetalle(EntradaAgenda inicial) async {
    final brilloOscuro = Theme.of(context).brightness == Brightness.dark;
    final tema = TemaAgenda.deClave(_temaClave, brilloOscuroSistema: brilloOscuro);
    final accion = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _HojaDetalleAgenda(
        tema: tema,
        entradaInicial: inicial,
        uid: _uid,
      ),
    );
    if (!mounted) return;
    final pkg = await AgendaOffline.instancia.leerPaquete(_uid);
    if (!mounted) return;
    _aplicarPaquete(pkg);
    if (accion == 'editar') {
      final actualizada = _entradas.where((x) => x.id == inicial.id).firstOrNull ?? inicial;
      await _abrirEditor(entrada: actualizada);
    }
  }

  Future<void> _abrirEditor({EntradaAgenda? entrada, String? fechaInicial, String? tipoInicial}) async {
    final brilloOscuro = Theme.of(context).brightness == Brightness.dark;
    final tema = TemaAgenda.deClave(_temaClave, brilloOscuroSistema: brilloOscuro);
    final cambio = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _HojaEditarAgenda(
        tema: tema,
        companeros: _companeros,
        entrada: entrada,
        fechaDefecto: fechaInicial ?? _fechaActiva,
        tipoDefecto: tipoInicial ?? (_vista == 'notas' ? 'nota' : 'evento'),
        alertaDefectoMin: _alertaDefectoMin,
      ),
    );
    if (cambio == true && mounted) {
      final pkg = await AgendaOffline.instancia.leerPaquete(_uid);
      _aplicarPaquete(pkg);
    }
  }

  Future<void> _abrirSelectorTemas(TemaAgenda actual) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: actual.superficie,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: actual.borde,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              Text(
                'Tema de tu agenda',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: actual.tinta),
              ),
              const SizedBox(height: 4),
              Text(
                'Personaliza los colores de tu agenda en todos tus dispositivos.',
                style: TextStyle(fontSize: 13, color: actual.tinta2),
              ),
              const SizedBox(height: 14),
              for (final op in TemaAgenda.todos)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InkWell(
                    key: ValueKey('agenda_tema_${op.clave}'),
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _cambiarTema(op.clave);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: op.clave == _temaClave ? actual.acentoSuave : Colors.transparent,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: op.clave == _temaClave ? actual.acento : actual.borde,
                          width: op.clave == _temaClave ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: [op.fondo, op.acento],
                                stops: const [0.5, 0.5],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              border: Border.all(color: Colors.black12),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              op.nombre,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: actual.tinta,
                              ),
                            ),
                          ),
                          if (op.clave == _temaClave)
                            Icon(Icons.check_circle_rounded, color: actual.acento, size: 20),
                        ],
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

  String _saludo() {
    final h = DateTime.now().hour;
    final pref = h < 12 ? 'Buenos días' : (h < 19 ? 'Buenas tardes' : 'Buenas noches');
    final nom = (context.read<AppEstado>().arranque?.nombre ?? '').split(' ').first.trim();
    return nom.isEmpty ? pref : '$pref, $nom';
  }

  @override
  Widget build(BuildContext context) {
    final brilloOscuro = Theme.of(context).brightness == Brightness.dark;
    final t = TemaAgenda.deClave(_temaClave, brilloOscuroSistema: brilloOscuro);
    final dtHoy = _parseYmd(_hoy);

    final enEstudioNb = _vista == 'notebook' && _notebookInmersivo;

    return Scaffold(
      backgroundColor: enEstudioNb ? const Color(0xFF12131A) : t.fondo,
      appBar: enEstudioNb
          ? null
          : AppBar(
              backgroundColor: t.fondo,
              foregroundColor: t.tinta,
              elevation: 0,
              scrolledUnderElevation: 0,
              titleSpacing: 4,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _saludo(),
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: t.tinta),
                  ),
                  Text(
                    'Hoy · ${dtHoy.day} de ${_mesesLargos[dtHoy.month - 1]}',
                    style: TextStyle(fontSize: 12, color: t.tinta2, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  key: const ValueKey('agenda_btn_buscar'),
                  tooltip: 'Buscar en la agenda',
                  onPressed: () => setState(() {
                    _buscando = !_buscando;
                    if (!_buscando) _buscarCtrl.clear();
                  }),
                  icon: Icon(_buscando ? Icons.close_rounded : Icons.search_rounded),
                ),
                IconButton(
                  key: const ValueKey('agenda_btn_tema'),
                  tooltip: 'Cambiar tema de colores',
                  onPressed: () => _abrirSelectorTemas(t),
                  icon: const Icon(Icons.palette_outlined),
                ),
                const SizedBox(width: 4),
              ],
              bottom: _cargando
                  ? PreferredSize(
                      preferredSize: const Size.fromHeight(2),
                      child: LinearProgressIndicator(minHeight: 2, color: t.acento),
                    )
                  : null,
            ),
      extendBody: !enEstudioNb,
      bottomNavigationBar: enEstudioNb
          ? null
          : _DockInferiorAgenda(
              tema: t,
              vistaActual: _vista,
              alElegirDock: (dock) {
                if (dock == 'calendario') {
                  _cambiarVista(_subVistaCal);
                } else {
                  _cambiarVista(dock);
                }
              },
              alNuevo: () => _abrirEditor(),
            ),
      body: _vista == 'notebook'
          ? SafeArea(
              bottom: enEstudioNb,
              top: enEstudioNb,
              child: NotebookVistaAgenda(
                tema: t,
                uid: _uid,
                alCambiarAbierto: (abierto) {
                  if (_notebookInmersivo != abierto && mounted) {
                    setState(() => _notebookInmersivo = abierto);
                  }
                },
              ),
            )
          : RefreshIndicator(
              color: t.acento,
              onRefresh: _refrescar,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 108),
                children: [
                  if (_modoOffline)
                    BannerDatosOffline(
                      guardadoEn: _guardadoOfflineEn,
                      alReintentar: _refrescar,
                    ),
                  if (_buscando)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: t.superficie,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: t.borde),
                      ),
                      child: TextField(
                        controller: _buscarCtrl,
                        autofocus: true,
                        style: TextStyle(color: t.tinta, fontSize: 15),
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          icon: Icon(Icons.search_rounded, color: t.tinta2, size: 20),
                          hintText: 'Buscar tarea, alerta, nota o compañero…',
                          hintStyle: TextStyle(color: t.tinta2),
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                  if (_vista == 'inicio')
                    _cuerpoInicio(t)
                  else if (_vista == 'notas')
                    _cuerpoNotas(t)
                  else ...[
                    _BarraSubCalendario(
                      tema: t,
                      vistaActual: _vista,
                      mostrarIrAHoy: _fechaActiva != _hoy,
                      alElegir: _cambiarVista,
                      alIrAHoy: () => setState(() => _fechaActiva = _hoy),
                    ),
                    const SizedBox(height: 14),
                    if (_vista == 'hoy')
                      _cuerpoHoy(t)
                    else if (_vista == 'semana')
                      _cuerpoSemana(t)
                    else
                      _cuerpoAnio(t),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _tiraSieteDias(TemaAgenda t) {
    final dt = _parseYmd(_fechaActiva);
    final offsetDom = dt.weekday % 7;
    final inicioSem = _sumarDias(_fechaActiva, -offsetDom);
    final dias7 = [for (var i = 0; i < 7; i++) _sumarDias(inicioSem, i)];
    return Row(
      children: [
        for (var i = 0; i < dias7.length; i++) ...[
          if (i > 0) const SizedBox(width: 5),
          Expanded(
            child: _PastillaDiaTira(
              ymd: dias7[i],
              activo: dias7[i] == _fechaActiva,
              tieneItems: _entradasDeDia(dias7[i]).isNotEmpty,
              tema: t,
              alTocar: () {
                HapticFeedback.selectionClick();
                setState(() => _fechaActiva = dias7[i]);
              },
            ),
          ),
        ],
      ],
    );
  }

  Widget _cuerpoInicio(TemaAgenda t) {
    final delDia = _entradasDeDia(_fechaActiva);
    final pendDia = delDia.where((e) => !e.completada).toList();
    final realDia = delDia.where((e) => e.completada).toList();

    final todasActivas = _entradas
        .where((e) => _coincideBusqueda(e) && !(e.tipo == 'nota' && (e.horaInicio ?? '').isEmpty && (e.fecha ?? '').isEmpty))
        .toList();
    final pendGlobal = todasActivas.where((e) => !e.completada).toList();
    final realGlobal = todasActivas.where((e) => e.completada).toList();
    final notasTodas = _entradas.where((e) => (e.tipo == 'nota' || e.fijada) && _coincideBusqueda(e)).toList();

    final listaVisible = switch (_seccionInicio) {
      'pendientes' => pendDia.isNotEmpty ? pendDia : pendGlobal.take(10).toList(),
      'realizadas' => realDia.isNotEmpty ? realDia : realGlobal.take(10).toList(),
      _ => delDia,
    };

    final totalHoy = delDia.length;
    final pct = totalHoy > 0 ? ((realDia.length * 100) / totalHoy).round() : 0;
    final prox = pendDia.where((x) => (x.horaInicio ?? '').isNotEmpty).firstOrNull ?? pendDia.firstOrNull;
    final esHoy = _fechaActiva == _hoy;

    final colorPendBg = t.esOscuro ? const Color(0xFFB45309) : const Color(0xFFF5B963);
    final colorPendInk = t.esOscuro ? const Color(0xFFFFFBEB) : const Color(0xFF261804);
    final colorRealBg = t.esOscuro ? const Color(0xFF1E3A2F) : const Color(0xFFCFE8DC);
    final colorRealInk = t.esOscuro ? const Color(0xFFECFDF5) : const Color(0xFF12291D);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Tarjeta Hero superior (resumen + crear nueva)
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: t.esOscuro ? const Color(0xFF1F2532) : t.acentoSuave.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: t.borde),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: t.superficie,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '🗓️ ${esHoy ? 'Control de hoy' : _fechaHumana(_fechaActiva)}',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: t.tinta),
                          ),
                        ),
                        const SizedBox(height: 9),
                        Text(
                          pendDia.isEmpty
                              ? (totalHoy > 0 ? '¡Todo listo por hoy!' : 'Tu día está despejado')
                              : 'Tienes ${pendDia.length} pendiente${pendDia.length == 1 ? '' : 's'}',
                          style: TextStyle(
                            fontSize: 22,
                            height: 1.12,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.6,
                            color: t.tinta,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          prox != null
                              ? 'Próximo: ${(prox.horaInicio ?? '').isNotEmpty ? '${formatearHora12hAgenda(prox.horaInicio!)} · ' : ''}${prox.titulo}'
                              : 'Organiza tus tareas, alertas sonoras y notas personales.',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.tinta2),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: t.superficie,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: t.borde),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          totalHoy > 0 ? '$pct%' : '✓',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                            height: 1.0,
                            color: t.acento,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${realDia.length}/$totalHoy',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: t.tinta2,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const ValueKey('agenda_btn_crear_hero'),
                    onPressed: () => _abrirEditor(fechaInicial: _fechaActiva),
                    style: FilledButton.styleFrom(
                      backgroundColor: t.pastillaActiva,
                      foregroundColor: t.pastillaActivaTinta,
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 15),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 19),
                    label: const Text('Crear nueva', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                  ),
                  OutlinedButton(
                    onPressed: () => _abrirEditor(fechaInicial: _fechaActiva, tipoInicial: 'recordatorio'),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: t.superficie,
                      foregroundColor: t.tinta,
                      side: BorderSide(color: t.borde),
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text('🔔 Alerta', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                  ),
                  OutlinedButton(
                    onPressed: () => _abrirEditor(fechaInicial: '', tipoInicial: 'nota'),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: t.superficie,
                      foregroundColor: t.tinta,
                      side: BorderSide(color: t.borde),
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text('📝 Nota', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                  ),
                  OutlinedButton(
                    key: const ValueKey('agenda_btn_ir_notebook'),
                    onPressed: () => _cambiarVista('notebook'),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: t.superficie,
                      foregroundColor: t.tinta,
                      side: BorderSide(color: t.borde),
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text('📓 Notebook', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // 2. Tira táctil de 7 días
        _tiraSieteDias(t),
        const SizedBox(height: 14),
        // 3. Bento de Resumen (Pendientes izquierda · Realizadas + Notas derecha)
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Tu resumen',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: -0.3, color: t.tinta),
              ),
            ),
            TextButton(
              onPressed: () => _cambiarVista('hoy'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              ),
              child: Text('Ver calendario ›', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: t.acento)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 53,
                child: Material(
                  color: colorPendBg,
                  borderRadius: BorderRadius.circular(22),
                  child: InkWell(
                    key: const ValueKey('agenda_bento_pendientes'),
                    borderRadius: BorderRadius.circular(22),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _seccionInicio = 'pendientes');
                    },
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 174),
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: _seccionInicio == 'pendientes' ? t.tinta : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: t.esOscuro ? 0.18 : 0.48),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '⏳ Por hacer',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: colorPendInk),
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${pendDia.length}',
                                style: TextStyle(
                                  fontSize: 34,
                                  height: 1.0,
                                  fontWeight: FontWeight.w900,
                                  color: colorPendInk,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Pendientes',
                                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: colorPendInk),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${pendGlobal.length} en total',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: colorPendInk.withValues(alpha: 0.82)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 47,
                child: Column(
                  children: [
                    Expanded(
                      child: Material(
                        color: colorRealBg,
                        borderRadius: BorderRadius.circular(22),
                        child: InkWell(
                          key: const ValueKey('agenda_bento_realizadas'),
                          borderRadius: BorderRadius.circular(22),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _seccionInicio = 'realizadas');
                          },
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(
                                color: _seccionInicio == 'realizadas' ? t.tinta : Colors.transparent,
                                width: 2,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: t.esOscuro ? 0.16 : 0.52),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '✓ Listas',
                                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: colorRealInk),
                                  ),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${realDia.length}',
                                      style: TextStyle(
                                        fontSize: 26,
                                        height: 1.05,
                                        fontWeight: FontWeight.w900,
                                        color: colorRealInk,
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                    Text(
                                      'Realizadas',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: colorRealInk),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Material(
                      color: t.acentoSuave,
                      borderRadius: BorderRadius.circular(18),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => _cambiarVista('notas'),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '📌 Notas',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: t.tinta),
                                    ),
                                    Text(
                                      '${notasTodas.length} guardada${notasTodas.length == 1 ? '' : 's'}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: t.tinta2),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(Icons.chevron_right_rounded, size: 18, color: t.tinta),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Material(
          color: t.superficie,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            key: const ValueKey('agenda_bento_notebook'),
            borderRadius: BorderRadius.circular(18),
            onTap: () => _cambiarVista('notebook'),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: t.borde),
              ),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: t.acentoSuave,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text('📓', style: TextStyle(fontSize: 19)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Notebook Digital',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: t.tinta),
                        ),
                        Text(
                          '${_cuadernos.length} cuaderno${_cuadernos.length == 1 ? '' : 's'} · Hojas de colores, stickers y resaltador',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: t.tinta2),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: t.tinta2),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final sec in [
                ('pendientes', 'Pendientes (${pendDia.isNotEmpty ? pendDia.length : pendGlobal.length})'),
                ('realizadas', 'Realizadas (${realDia.isNotEmpty ? realDia.length : realGlobal.length})'),
                ('todas', 'Todo el día (${delDia.length})'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(sec.$2),
                    selected: _seccionInicio == sec.$1,
                    selectedColor: t.acentoSuave,
                    backgroundColor: t.superficie,
                    side: BorderSide(color: _seccionInicio == sec.$1 ? t.acento : t.borde),
                    labelStyle: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: _seccionInicio == sec.$1 ? (t.esOscuro ? t.tinta : t.acento) : t.tinta2,
                    ),
                    onSelected: (_) => setState(() => _seccionInicio = sec.$1),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (listaVisible.isEmpty)
          _EstadoVacioAgenda(
            tema: t,
            icono: _seccionInicio == 'realizadas' ? Icons.task_alt_rounded : Icons.wb_sunny_outlined,
            titulo: _seccionInicio == 'realizadas'
                ? 'Aún no hay tareas marcadas como realizadas'
                : 'No tienes pendientes en esta vista',
            subtitulo: _seccionInicio == 'realizadas'
                ? 'Marca cualquier actividad con el círculo ✓ y aparecerá aquí.'
                : 'Toca «+ Crear nueva» para programar una reunión, control diario o alerta.',
            textoBoton: '+ Crear nueva',
            alTocar: () => _abrirEditor(fechaInicial: _fechaActiva),
          )
        else
          for (final item in listaVisible)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _TarjetaEntradaAgenda(
                entrada: item,
                alTocar: () => _abrirDetalle(item),
                alCompletar: () => _alternarCompletada(item),
                alCompletarSubtarea: (stId) => _alternarCompletada(item, subtareaId: stId),
              ),
            ),
      ],
    );
  }

  Widget _cuerpoHoy(TemaAgenda t) {
    final dt = _parseYmd(_fechaActiva);
    // Domingo como inicio visual de la tira de 7 días (como la referencia visual).
    final offsetDom = dt.weekday % 7;
    final inicioSem = _sumarDias(_fechaActiva, -offsetDom);
    final dias7 = [for (var i = 0; i < 7; i++) _sumarDias(inicioSem, i)];

    var delDia = _entradasDeDia(_fechaActiva);
    final totalDia = delDia.length;
    final hechasDia = delDia.where((e) => e.completada).length;

    if (_filtroDia == 'pendientes') {
      delDia = delDia.where((e) => !e.completada).toList();
    } else if (_filtroDia == 'alertas') {
      delDia = delDia.where((e) => e.alertas.isNotEmpty).toList();
    } else if (_filtroDia == 'compartidos') {
      delDia = delDia.where((e) => e.compartida).toList();
    }

    final notasFijas = _entradas
        .where((e) => (e.tipo == 'nota' || e.fijada) && e.fijada && _coincideBusqueda(e))
        .take(4)
        .toList();

    final ahora = DateTime.now();
    final horaViva = '${'${ahora.hour}'.padLeft(2, '0')}:${'${ahora.minute}'.padLeft(2, '0')}';

    final bloqueFecha = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: t.superficie,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: t.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_diasLargos[dt.weekday - 1][0].toUpperCase()}${_diasLargos[dt.weekday - 1].substring(1)}${_fechaActiva == _hoy ? ' · Hoy' : ''}',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: t.tinta2),
          ),
          const SizedBox(height: 6),
          IntrinsicHeight(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${dt.day}'.padLeft(2, '0'),
                        style: TextStyle(
                          fontSize: 50,
                          height: 0.96,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -1.8,
                          color: t.tinta,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_mesesLargos[dt.month - 1].toUpperCase()} ${dt.year}',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: t.tinta,
                        ),
                      ),
                    ],
                  ),
                ),
                VerticalDivider(color: t.borde, thickness: 1.2, width: 24),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      horaViva,
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        color: t.tinta,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      totalDia == 0 ? 'Día despejado' : '$hechasDia de $totalDia listas',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.tinta2),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: t.borde),
          const SizedBox(height: 12),
          Row(
            children: [
              for (var i = 0; i < dias7.length; i++) ...[
                if (i > 0) const SizedBox(width: 5),
                Expanded(
                  child: _PastillaDiaTira(
                    ymd: dias7[i],
                    activo: dias7[i] == _fechaActiva,
                    tieneItems: _entradasDeDia(dias7[i]).isNotEmpty,
                    tema: t,
                    alTocar: () {
                      HapticFeedback.selectionClick();
                      setState(() => _fechaActiva = dias7[i]);
                    },
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                    minimumSize: const Size(44, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => setState(() => _fechaActiva = _sumarDias(_fechaActiva, -7)),
                  child: Text(
                    '‹ Ant.',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: t.tinta2, fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              Flexible(
                child: TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    minimumSize: const Size(44, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => setState(() => _fechaActiva = _fechaActiva == _hoy ? _sumarDias(_hoy, 1) : _hoy),
                  child: Text(
                    _fechaActiva == _hoy ? 'Mañana ›' : 'Ir a hoy',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: t.acento, fontSize: 12.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              Flexible(
                child: TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                    minimumSize: const Size(44, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => setState(() => _fechaActiva = _sumarDias(_fechaActiva, 7)),
                  child: Text(
                    'Sig. ›',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: t.tinta2, fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
          if (notasFijas.isNotEmpty) ...[
            Divider(height: 14, color: t.borde),
            Text(
              '📌 NOTAS FIJADAS',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: t.tinta2, letterSpacing: 0.4),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final nf in notasFijas)
                  ActionChip(
                    backgroundColor: t.fondo,
                    side: BorderSide(color: t.borde),
                    label: Text(
                      nf.titulo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: t.tinta),
                    ),
                    onPressed: () => _abrirDetalle(nf),
                  ),
              ],
            ),
          ],
        ],
      ),
    );

    final bloqueLista = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final f in [
                ('todo', 'Todo ($totalDia)'),
                ('pendientes', 'Pendientes'),
                ('alertas', '🔔 Con alerta'),
                ('compartidos', '👥 Compartidos'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(f.$2),
                    selected: _filtroDia == f.$1,
                    selectedColor: t.acentoSuave,
                    backgroundColor: t.superficie,
                    side: BorderSide(color: _filtroDia == f.$1 ? t.acento : t.borde),
                    labelStyle: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: _filtroDia == f.$1 ? (t.esOscuro ? t.tinta : t.acento) : t.tinta2,
                    ),
                    onSelected: (_) => setState(() => _filtroDia = f.$1),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (delDia.isEmpty)
          _EstadoVacioAgenda(
            tema: t,
            icono: Icons.wb_sunny_outlined,
            titulo: 'Sin actividades para este filtro',
            subtitulo: 'Registra una reunión, tu control del día o una alarma que suene incluso sin internet.',
            textoBoton: '+ Agregar a este día',
            alTocar: () => _abrirEditor(fechaInicial: _fechaActiva),
          )
        else
          for (final item in delDia)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _TarjetaEntradaAgenda(
                entrada: item,
                alTocar: () => _abrirDetalle(item),
                alCompletar: () => _alternarCompletada(item),
                alCompletarSubtarea: (stId) => _alternarCompletada(item, subtareaId: stId),
              ),
            ),
      ],
    );

    return LayoutBuilder(
      builder: (context, caja) {
        if (caja.maxWidth >= 720) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 320, child: bloqueFecha),
              const SizedBox(width: 20),
              Expanded(child: bloqueLista),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bloqueFecha,
            const SizedBox(height: 16),
            bloqueLista,
          ],
        );
      },
    );
  }

  Widget _cuerpoSemana(TemaAgenda t) {
    final dtBase = _parseYmd(_fechaActiva);
    const cicloTonos = ['grafito', 'terracota', 'lavanda', 'oceano', 'salvia', 'ambar', 'terracota'];
    final dias = [for (var i = 0; i < 7; i++) _sumarDias(_fechaActiva, i)];

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              onPressed: () => setState(() => _fechaActiva = _sumarDias(_fechaActiva, -7)),
              icon: Icon(Icons.chevron_left_rounded, color: t.tinta),
            ),
            Text(
              '${_mesesLargos[dtBase.month - 1].toUpperCase()} ${dtBase.year}',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: 0.6, color: t.tinta),
            ),
            IconButton(
              onPressed: () => setState(() => _fechaActiva = _sumarDias(_fechaActiva, 7)),
              icon: Icon(Icons.chevron_right_rounded, color: t.tinta),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (var idx = 0; idx < dias.length; idx++) ...[
          () {
            final ymd = dias[idx];
            final d = _parseYmd(ymd);
            final items = _entradasDeDia(ymd);
            final manana = items.where((x) => (x.horaInicio ?? '').isEmpty || x.horaInicio!.compareTo('12:00') < 0).toList();
            final tarde = items.where((x) => (x.horaInicio ?? '').isNotEmpty && x.horaInicio!.compareTo('12:00') >= 0 && x.horaInicio!.compareTo('18:00') < 0).toList();
            final cierre = items.where((x) => (x.horaInicio ?? '').isNotEmpty && x.horaInicio!.compareTo('18:00') >= 0).toList();
            final tono = TonoTarjetaAgenda.deClave(items.isNotEmpty ? items.first.color : cicloTonos[idx % cicloTonos.length]);

            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: tono.fondo,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onTap: () => setState(() {
                      _fechaActiva = ymd;
                      _vista = 'hoy';
                    }),
                    child: SizedBox(
                      width: 60,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _diasCortosDom[d.weekday % 7].toUpperCase(),
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: tono.subtinta),
                          ),
                          Text(
                            '${d.day}'.padLeft(2, '0'),
                            style: TextStyle(
                              fontSize: 27,
                              height: 1.05,
                              fontWeight: FontWeight.w900,
                              color: tono.tinta,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          Text(
                            _mesesLargos[d.month - 1].substring(0, 3).toUpperCase(),
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: tono.subtinta),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _ColumnaFranjaSemana(etiqueta: '08:00', lista: manana, tono: tono, alAbrir: _abrirDetalle)),
                        const SizedBox(width: 6),
                        Expanded(child: _ColumnaFranjaSemana(etiqueta: '12:00', lista: tarde, tono: tono, alAbrir: _abrirDetalle)),
                        const SizedBox(width: 6),
                        Expanded(child: _ColumnaFranjaSemana(etiqueta: '18:00', lista: cierre, tono: tono, alAbrir: _abrirDetalle)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: () => _abrirEditor(fechaInicial: ymd),
                    borderRadius: BorderRadius.circular(99),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: tono.tinta, width: 1.5),
                      ),
                      child: Icon(Icons.add_rounded, size: 18, color: tono.tinta),
                    ),
                  ),
                ],
              ),
            );
          }(),
        ],
      ],
    );
  }

  Widget _cuerpoAnio(TemaAgenda t) {
    const tonosMes = [
      'salvia',
      'lavanda',
      'terracota',
      'grafito',
      'oceano',
      'salvia',
      'ambar',
      'oceano',
      'terracota',
      'lavanda',
      'grafito',
      'terracota',
    ];
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              onPressed: () {
                setState(() => _anioVista--);
                _refrescar(anio: _anioVista);
              },
              icon: Icon(Icons.chevron_left_rounded, color: t.tinta),
            ),
            Text(
              '$_anioVista',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: t.tinta),
            ),
            IconButton(
              onPressed: () {
                setState(() => _anioVista++);
                _refrescar(anio: _anioVista);
              },
              icon: Icon(Icons.chevron_right_rounded, color: t.tinta),
            ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, caja) {
            final cols = caja.maxWidth >= 820 ? 3 : 2;
            final ancho = (caja.maxWidth - 12 * (cols - 1)) / cols;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (var m = 1; m <= 12; m++)
                  SizedBox(
                    width: ancho,
                    child: _TarjetaMiniMes(
                      anio: _anioVista,
                      mes: m,
                      hoyYmd: _hoy,
                      tono: TonoTarjetaAgenda.deClave(tonosMes[m - 1]),
                      tieneDia: (ymd) => aInt(_conteoDiasAnio[ymd]) > 0 || _entradasDeDia(ymd).isNotEmpty,
                      alElegirDia: (ymd) => setState(() {
                        _fechaActiva = ymd;
                        _vista = 'hoy';
                      }),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _cuerpoNotas(TemaAgenda t) {
    final notas = _entradas
        .where((e) => (e.tipo == 'nota' || e.fijada) && _coincideBusqueda(e))
        .toList()
      ..sort((a, b) {
        final cmpFija = (b.fijada ? 1 : 0).compareTo(a.fijada ? 1 : 0);
        if (cmpFija != 0) return cmpFija;
        return b.id.compareTo(a.id);
      });

    if (notas.isEmpty) {
      return _EstadoVacioAgenda(
        tema: t,
        icono: Icons.sticky_note_2_outlined,
        titulo: 'Tu bloc de notas está listo',
        subtitulo: 'Guarda ideas, acuerdos, teléfonos o listas fijadas sin depender de una hora.',
        textoBoton: '+ Crear primera nota',
        alTocar: () => _abrirEditor(tipoInicial: 'nota', fechaInicial: ''),
      );
    }

    return Column(
      children: [
        for (final n in notas)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: t.superficie,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: t.borde),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              onTap: () => _abrirDetalle(n),
              leading: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: TonoTarjetaAgenda.deClave(n.color).fondo,
                ),
              ),
              title: Text(
                '${n.fijada ? '📌 ' : ''}${n.titulo}',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: t.tinta),
              ),
              subtitle: n.descripcion.isEmpty
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        n.descripcion,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, color: t.tinta2, height: 1.35),
                      ),
                    ),
              trailing: n.pendienteSync
                  ? Icon(Icons.cloud_upload_outlined, size: 18, color: t.acento)
                  : Icon(Icons.chevron_right_rounded, color: t.tinta2),
            ),
          ),
      ],
    );
  }
}

class _BarraSubCalendario extends StatelessWidget {
  const _BarraSubCalendario({
    required this.tema,
    required this.vistaActual,
    required this.mostrarIrAHoy,
    required this.alElegir,
    required this.alIrAHoy,
  });

  final TemaAgenda tema;
  final String vistaActual;
  final bool mostrarIrAHoy;
  final void Function(String) alElegir;
  final VoidCallback alIrAHoy;

  @override
  Widget build(BuildContext context) {
    const opciones = [
      ('hoy', 'Día'),
      ('semana', 'Semana'),
      ('anio', 'Año'),
    ];
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: tema.superficie,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: tema.borde),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final op in opciones)
                InkWell(
                  key: ValueKey('agenda_modo_${op.$1}'),
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => alElegir(op.$1),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: vistaActual == op.$1 ? tema.pastillaActiva : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      op.$2,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: vistaActual == op.$1 ? tema.pastillaActivaTinta : tema.tinta2,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (mostrarIrAHoy)
          TextButton(
            onPressed: alIrAHoy,
            child: Text('Ir a hoy', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: tema.acento)),
          ),
      ],
    );
  }
}

class _DockInferiorAgenda extends StatelessWidget {
  const _DockInferiorAgenda({
    required this.tema,
    required this.vistaActual,
    required this.alElegirDock,
    required this.alNuevo,
  });

  final TemaAgenda tema;
  final String vistaActual;
  final void Function(String) alElegirDock;
  final VoidCallback alNuevo;

  @override
  Widget build(BuildContext context) {
    final activo = const ['hoy', 'semana', 'anio'].contains(vistaActual) ? 'calendario' : vistaActual;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        child: Align(
          heightFactor: 1,
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 436),
            child: Container(
              height: 60,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF14161F),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                boxShadow: const [
                  BoxShadow(color: Color(0x470F172A), blurRadius: 24, offset: Offset(0, 10)),
                ],
              ),
              child: Row(
                children: [
                  for (final item in const [
                    ('inicio', 'agenda_dock_inicio', Icons.home_rounded, 'Inicio'),
                    ('calendario', 'agenda_dock_calendario', Icons.calendar_month_rounded, 'Agenda'),
                    ('notas', 'agenda_modo_notas', Icons.sticky_note_2_outlined, 'Notas'),
                    ('notebook', 'agenda_dock_notebook', Icons.menu_book_rounded, 'Notebook'),
                  ])
                    Expanded(
                      child: GestureDetector(
                        key: ValueKey(item.$2),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => alElegirDock(item.$1),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          curve: Curves.easeOutCubic,
                          height: 50,
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                          decoration: BoxDecoration(
                            color: activo == item.$1 ? Colors.white : Colors.transparent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                item.$3,
                                size: 18,
                                color: activo == item.$1 ? const Color(0xFF0F172A) : const Color(0xFFCBD5E1),
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  item.$4,
                                  maxLines: 1,
                                  softWrap: false,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    height: 1.05,
                                    letterSpacing: -0.15,
                                    fontWeight: FontWeight.w800,
                                    color: activo == item.$1 ? const Color(0xFF0F172A) : const Color(0xFFCBD5E1),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(width: 5),
                  SizedBox(
                    width: 46,
                    height: 46,
                    child: Material(
                      color: tema.acento,
                      shape: const CircleBorder(),
                      child: InkWell(
                        key: const ValueKey('agenda_fab_nueva'),
                        customBorder: const CircleBorder(),
                        onTap: alNuevo,
                        child: Icon(Icons.add_rounded, color: tema.acentoTinta, size: 24),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Hoja de lectura limpia (estilo Apple Reminders / Calendar): muestra la actividad con claridad y permite
/// marcarla realizada o tachar su checklist antes de decidir si quieres editarla.
class _HojaDetalleAgenda extends StatefulWidget {
  const _HojaDetalleAgenda({
    required this.tema,
    required this.entradaInicial,
    required this.uid,
  });

  final TemaAgenda tema;
  final EntradaAgenda entradaInicial;
  final int uid;

  @override
  State<_HojaDetalleAgenda> createState() => _HojaDetalleAgendaState();
}

class _HojaDetalleAgendaState extends State<_HojaDetalleAgenda> {
  late EntradaAgenda _entrada = widget.entradaInicial;
  bool _procesando = false;

  Future<void> _alternarCompleta({String? subtareaId}) async {
    if (_procesando) return;
    HapticFeedback.lightImpact();
    final app = context.read<AppEstado>();
    setState(() => _procesando = true);
    try {
      final act = await AgendaOffline.instancia.alternarCompletada(
        app.api,
        widget.uid,
        _entrada.id,
        subtareaId: subtareaId,
        local: app.local,
      );
      if (mounted && act != null) {
        final previa = _entrada;
        setState(() => _entrada = act);
        _refrescarChatSiEsPlanificacion(context, act, previa: previa);
      }
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _procesando = false);
    }
  }

  Future<void> _alternarFijada() async {
    if (_procesando) return;
    HapticFeedback.selectionClick();
    final app = context.read<AppEstado>();
    setState(() => _procesando = true);
    try {
      final act = await AgendaOffline.instancia.alternarFijada(
        app.api,
        widget.uid,
        _entrada.id,
        local: app.local,
      );
      if (mounted && act != null) setState(() => _entrada = act);
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _procesando = false);
    }
  }

  Future<void> _eliminar() async {
    if (_procesando) return;
    final app = context.read<AppEstado>();
    setState(() => _procesando = true);
    try {
      await AgendaOffline.instancia.eliminarEntrada(app.api, widget.uid, _entrada.id, local: app.local);
      if (!mounted) return;
      avisoCorto(context, _entrada.esMia ? 'Eliminado de tu agenda.' : 'Saliste del evento.');
      Navigator.of(context).pop('eliminado');
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _procesando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tema;
    final tono = TonoTarjetaAgenda.deClave(_entrada.color);
    final e = _entrada;
    final hechasSt = e.subtareas.where((s) => s.hecho).length;
    final horaTxt = (e.horaInicio ?? '').isNotEmpty
        ? ((e.horaFin ?? '').isNotEmpty
            ? '${formatearHora12hAgenda(e.horaInicio!)} – ${formatearHora12hAgenda(e.horaFin!)}'
            : formatearHora12hAgenda(e.horaInicio!))
        : '';

    return Container(
      decoration: BoxDecoration(
        color: t.superficie,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(color: t.borde, borderRadius: BorderRadius.circular(99)),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                        decoration: BoxDecoration(color: tono.fondo, borderRadius: BorderRadius.circular(999)),
                        child: Text(
                          _etiquetaTipoAgenda(e.tipo),
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: tono.tinta),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                        decoration: BoxDecoration(
                          color: e.completada ? const Color(0xFFDCFCE7) : t.fondo,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: e.completada ? const Color(0xFF86EFAC) : t.borde),
                        ),
                        child: Text(
                          e.completada ? '✓ Realizada' : '⏳ Pendiente',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: e.completada ? const Color(0xFF166534) : t.tinta2,
                          ),
                        ),
                      ),
                      if (e.fijada)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(color: t.acentoSuave, borderRadius: BorderRadius.circular(999)),
                          child: Text(
                            '📌 Fijada',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.esOscuro ? t.tinta : t.acento),
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: t.tinta2),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              e.titulo,
              style: TextStyle(
                fontSize: 22,
                height: 1.2,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.4,
                color: t.tinta,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                if ((e.fecha ?? '').isNotEmpty)
                  _ChipDetalleMeta(tema: t, texto: '🗓️ ${_fechaHumana(e.fecha)}'),
                if (horaTxt.isNotEmpty)
                  _ChipDetalleMeta(tema: t, texto: '⏰ $horaTxt'),
                if (e.ubicacion.isNotEmpty)
                  _ChipDetalleMeta(tema: t, texto: '📍 ${e.ubicacion}'),
                if (e.alertas.isNotEmpty)
                  _ChipDetalleMeta(
                    tema: t,
                    texto: '🔔 ${e.alertas.map((m) => m == 0 ? 'A la hora' : '$m min antes').join(', ')}',
                  ),
                if (e.repeticion != 'ninguna')
                  _ChipDetalleMeta(tema: t, texto: '↻ ${e.repeticion}'),
                for (final et in e.etiquetas)
                  _ChipDetalleMeta(
                    tema: t,
                    texto: '${et.toLowerCase().contains('planificaci') ? '📋' : '🏷️'} $et',
                  ),
                if (e.pendienteSync)
                  _ChipDetalleMeta(tema: t, texto: '⏳ Pendiente de sincronizar'),
              ],
            ),
            if (e.descripcion.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: t.fondo,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: t.borde),
                ),
                child: SelectableText(
                  e.descripcion,
                  style: TextStyle(fontSize: 14.5, height: 1.5, color: t.tinta),
                ),
              ),
            ],
            if (e.subtareas.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                decoration: BoxDecoration(
                  color: t.fondo,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: t.borde),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('LISTA DE CONTROL', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: t.tinta2)),
                        Text('$hechasSt de ${e.subtareas.length}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: t.tinta2)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (final st in e.subtareas)
                      InkWell(
                        onTap: () => _alternarCompleta(subtareaId: st.id),
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            children: [
                              Icon(
                                st.hecho ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                                size: 20,
                                color: st.hecho ? const Color(0xFF15803D) : t.acento,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  st.texto,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: st.hecho ? t.tinta2 : t.tinta,
                                    decoration: st.hecho ? TextDecoration.lineThrough : null,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            if (e.participantes.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text('PARTICIPANTES', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: t.tinta2)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in e.participantes)
                    _ChipDetalleMeta(tema: t, texto: '👤 ${p.nombre}'),
                ],
              ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                key: const ValueKey('agenda_det_completar'),
                onPressed: _procesando ? null : () => _alternarCompleta(),
                style: FilledButton.styleFrom(
                  backgroundColor: e.completada ? t.pastillaActiva : const Color(0xFF15803D),
                  foregroundColor: e.completada ? t.pastillaActivaTinta : Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: Icon(e.completada ? Icons.replay_rounded : Icons.check_circle_outline_rounded, size: 20),
                label: Text(
                  e.completada ? 'Volver a pendientes' : 'Marcar como realizada',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                if (e.esMia) ...[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _procesando ? null : _alternarFijada,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 42),
                        side: BorderSide(color: t.borde),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text(
                        e.fijada ? 'Desfijar' : '📌 Fijar',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: t.tinta),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('agenda_det_editar'),
                      onPressed: _procesando ? null : () => Navigator.of(context).pop('editar'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 42),
                        side: BorderSide(color: t.borde),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text(
                        '✏️ Editar',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: t.tinta),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: OutlinedButton(
                    onPressed: _procesando ? null : _eliminar,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 42),
                      side: const BorderSide(color: Color(0x40B91C1C)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text(
                      e.esMia ? '🗑️ Eliminar' : 'Salir',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFFB91C1C)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ChipDetalleMeta extends StatelessWidget {
  const _ChipDetalleMeta({required this.tema, required this.texto});

  final TemaAgenda tema;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: tema.fondo,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: tema.borde),
      ),
      child: Text(
        texto,
        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tema.tinta),
      ),
    );
  }
}

class _PastillaDiaTira extends StatelessWidget {
  const _PastillaDiaTira({
    required this.ymd,
    required this.activo,
    required this.tieneItems,
    required this.tema,
    required this.alTocar,
  });

  final String ymd;
  final bool activo;
  final bool tieneItems;
  final TemaAgenda tema;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final d = _parseYmd(ymd);
    final nom = _diasCortosDom[d.weekday % 7];
    return GestureDetector(
      onTap: alTocar,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: activo ? tema.pastillaActiva : tema.fondo,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: activo ? tema.pastillaActiva : tema.borde),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${nom[0].toUpperCase()}${nom.substring(1)}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: activo ? tema.pastillaActivaTinta.withValues(alpha: 0.8) : tema.tinta2,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${d.day}',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: activo ? tema.pastillaActivaTinta : tema.tinta,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 3),
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tieneItems ? tema.acento : Colors.transparent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TarjetaEntradaAgenda extends StatelessWidget {
  const _TarjetaEntradaAgenda({
    required this.entrada,
    required this.alTocar,
    required this.alCompletar,
    required this.alCompletarSubtarea,
  });

  final EntradaAgenda entrada;
  final VoidCallback alTocar;
  final VoidCallback alCompletar;
  final void Function(String subtareaId) alCompletarSubtarea;

  @override
  Widget build(BuildContext context) {
    final tono = TonoTarjetaAgenda.deClave(entrada.color);
    final horaTxt = (entrada.horaInicio ?? '').isNotEmpty
        ? ((entrada.horaFin ?? '').isNotEmpty
            ? '${formatearHora12hAgenda(entrada.horaInicio!)} – ${formatearHora12hAgenda(entrada.horaFin!)}'
            : formatearHora12hAgenda(entrada.horaInicio!))
        : (entrada.tipo == 'nota' ? 'Nota' : 'Todo el día');

    return Opacity(
      opacity: entrada.completada ? 0.65 : 1,
      child: Material(
        color: tono.fondo,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: alTocar,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(15, 15, 15, 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: alCompletar,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 10, bottom: 4),
                        child: Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: entrada.completada ? tono.tinta : Colors.transparent,
                            border: Border.all(color: tono.tinta, width: 2),
                          ),
                          child: entrada.completada
                              ? Icon(Icons.check_rounded, size: 16, color: tono.fondo)
                              : null,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        '${entrada.fijada ? '📌 ' : ''}${entrada.titulo}',
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                          height: 1.24,
                          color: tono.tinta,
                          decoration: entrada.completada ? TextDecoration.lineThrough : null,
                          decorationColor: tono.tinta,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: tono.pastilla,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        horaTxt,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: tono.tinta,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                if (entrada.descripcion.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 36, top: 5),
                    child: Text(
                      entrada.descripcion,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, color: tono.subtinta, height: 1.35),
                    ),
                  ),
                if (entrada.subtareas.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 36, top: 8),
                    child: Column(
                      children: [
                        for (final st in entrada.subtareas)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: InkWell(
                              onTap: () => alCompletarSubtarea(st.id),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                decoration: BoxDecoration(
                                  color: tono.pastilla,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      st.hecho ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                                      size: 16,
                                      color: tono.tinta,
                                    ),
                                    const SizedBox(width: 7),
                                    Expanded(
                                      child: Text(
                                        st.texto,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: tono.tinta,
                                          decoration: st.hecho ? TextDecoration.lineThrough : null,
                                          decorationColor: tono.tinta,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                if (entrada.ubicacion.isNotEmpty ||
                    entrada.alertas.isNotEmpty ||
                    entrada.repeticion != 'ninguna' ||
                    entrada.etiquetas.isNotEmpty ||
                    entrada.participantes.isNotEmpty ||
                    entrada.pendienteSync ||
                    !entrada.esMia)
                  Padding(
                    padding: const EdgeInsets.only(left: 36, top: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 5,
                            children: [
                              for (final et in entrada.etiquetas)
                                _PastillaMetaTarjeta(
                                  texto: '${et.toLowerCase().contains('planificaci') ? '📋' : '🏷️'} $et',
                                  tono: tono,
                                ),
                              if (entrada.ubicacion.isNotEmpty)
                                _PastillaMetaTarjeta(texto: '📍 ${entrada.ubicacion}', tono: tono),
                              if (entrada.alertas.isNotEmpty)
                                _PastillaMetaTarjeta(
                                  texto: '🔔 ${entrada.alertas.length} alerta${entrada.alertas.length > 1 ? 's' : ''}',
                                  tono: tono,
                                ),
                              if (entrada.repeticion != 'ninguna')
                                _PastillaMetaTarjeta(texto: '↻ ${entrada.repeticion}', tono: tono),
                              if (!entrada.esMia && entrada.creadorNombre.isNotEmpty)
                                _PastillaMetaTarjeta(texto: 'De ${entrada.creadorNombre}', tono: tono),
                              if (entrada.pendienteSync)
                                _PastillaMetaTarjeta(texto: '⏳ Guardado sin red', tono: tono),
                            ],
                          ),
                        ),
                        if (entrada.participantes.isNotEmpty)
                          SizedBox(
                            height: 26,
                            width: (entrada.participantes.take(4).length * 20 + 8).toDouble(),
                            child: Stack(
                              children: [
                                for (var i = 0; i < entrada.participantes.take(4).length; i++)
                                  Positioned(
                                    left: (i * 18).toDouble(),
                                    child: Container(
                                      width: 26,
                                      height: 26,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.92),
                                        shape: BoxShape.circle,
                                        border: Border.all(color: tono.fondo, width: 2),
                                      ),
                                      child: Text(
                                        entrada.participantes[i].iniciales,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w900,
                                          color: Color(0xFF18181B),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PastillaMetaTarjeta extends StatelessWidget {
  const _PastillaMetaTarjeta({required this.texto, required this.tono});

  final String texto;
  final TonoTarjetaAgenda tono;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tono.pastilla,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        texto,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: tono.tinta),
      ),
    );
  }
}

class _ColumnaFranjaSemana extends StatelessWidget {
  const _ColumnaFranjaSemana({
    required this.etiqueta,
    required this.lista,
    required this.tono,
    required this.alAbrir,
  });

  final String etiqueta;
  final List<EntradaAgenda> lista;
  final TonoTarjetaAgenda tono;
  final void Function(EntradaAgenda) alAbrir;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          etiqueta,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            color: tono.subtinta,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 4),
        if (lista.isEmpty)
          Text('Libre', style: TextStyle(fontSize: 11, color: tono.subtinta.withValues(alpha: 0.7)))
        else
          for (final x in lista.take(2))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: GestureDetector(
                onTap: () => alAbrir(x),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  decoration: BoxDecoration(
                    color: tono.pastilla,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    x.titulo,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: tono.tinta),
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

class _TarjetaMiniMes extends StatelessWidget {
  const _TarjetaMiniMes({
    required this.anio,
    required this.mes,
    required this.hoyYmd,
    required this.tono,
    required this.tieneDia,
    required this.alElegirDia,
  });

  final int anio;
  final int mes;
  final String hoyYmd;
  final TonoTarjetaAgenda tono;
  final bool Function(String ymd) tieneDia;
  final void Function(String ymd) alElegirDia;

  @override
  Widget build(BuildContext context) {
    final primer = DateTime(anio, mes, 1);
    final blancos = primer.weekday % 7;
    final diasMes = DateTime(anio, mes + 1, 0).day;
    final cab = const ['D', 'L', 'M', 'M', 'J', 'V', 'S'];

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
      decoration: BoxDecoration(
        color: tono.fondo,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Text(
            '${_mesesLargos[mes - 1][0].toUpperCase()}${_mesesLargos[mes - 1].substring(1)}',
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: tono.tinta),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (final l in cab)
                Expanded(
                  child: Center(
                    child: Text(l, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: tono.subtinta)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: blancos + diasMes,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 2,
              crossAxisSpacing: 2,
              childAspectRatio: 1.05,
            ),
            itemBuilder: (context, idx) {
              if (idx < blancos) return const SizedBox.shrink();
              final dia = idx - blancos + 1;
              final ymd = '$anio-${'$mes'.padLeft(2, '0')}-${'$dia'.padLeft(2, '0')}';
              final esHoy = ymd == hoyYmd;
              final ocupado = tieneDia(ymd);
              return GestureDetector(
                onTap: () => alElegirDia(ymd),
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: esHoy ? Colors.white : (ocupado ? tono.pastilla : Colors.transparent),
                  ),
                  child: Text(
                    '$dia',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: (esHoy || ocupado) ? FontWeight.w900 : FontWeight.w600,
                      color: esHoy ? const Color(0xFF18181B) : tono.tinta,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _EstadoVacioAgenda extends StatelessWidget {
  const _EstadoVacioAgenda({
    required this.tema,
    required this.icono,
    required this.titulo,
    required this.subtitulo,
    required this.textoBoton,
    required this.alTocar,
  });

  final TemaAgenda tema;
  final IconData icono;
  final String titulo;
  final String subtitulo;
  final String textoBoton;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 30),
      decoration: BoxDecoration(
        color: tema.superficie,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tema.borde),
      ),
      child: Column(
        children: [
          Icon(icono, size: 36, color: tema.acento),
          const SizedBox(height: 10),
          Text(
            titulo,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: tema.tinta),
          ),
          const SizedBox(height: 4),
          Text(
            subtitulo,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, color: tema.tinta2, height: 1.35),
          ),
          const SizedBox(height: 14),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: tema.acento,
              foregroundColor: tema.acentoTinta,
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: alTocar,
            child: Text(textoBoton, style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }
}

class _HojaEditarAgenda extends StatefulWidget {
  const _HojaEditarAgenda({
    required this.tema,
    required this.companeros,
    this.entrada,
    required this.fechaDefecto,
    required this.tipoDefecto,
    required this.alertaDefectoMin,
  });

  final TemaAgenda tema;
  final List<ParticipanteAgenda> companeros;
  final EntradaAgenda? entrada;
  final String fechaDefecto;
  final String tipoDefecto;
  final int alertaDefectoMin;

  @override
  State<_HojaEditarAgenda> createState() => _HojaEditarAgendaState();
}

class _HojaEditarAgendaState extends State<_HojaEditarAgenda> {
  late String _tipo = widget.entrada?.tipo ?? widget.tipoDefecto;
  late String _color = widget.entrada?.color ?? 'terracota';
  late String _fecha = widget.entrada?.fecha ?? (_tipo == 'nota' ? '' : widget.fechaDefecto);
  late String _horaInicio =
      widget.entrada?.horaInicio ?? (_tipo == 'nota' ? '' : sugerirHoraInicialAgenda(fecha: _fecha));
  late String _horaFin = widget.entrada?.horaFin ?? '';
  late String _repeticion = widget.entrada?.repeticion ?? 'ninguna';
  late bool _fijada = widget.entrada?.fijada ?? (_tipo == 'nota');
  bool _alertasEditadasManual = false;
  bool _probandoAlarma = false;
  Timer? _timerUiPrueba;
  late final Set<int> _alertas = {
    ...(widget.entrada != null
        ? widget.entrada!.alertas
        : (_tipo == 'nota'
            ? const <int>[]
            : (_tipo == 'recordatorio' ? const <int>[0] : <int>[widget.alertaDefectoMin]))),
  };
  late final List<SubtareaAgenda> _subtareas = [
    for (final s in widget.entrada?.subtareas ?? const <SubtareaAgenda>[])
      SubtareaAgenda(id: s.id, texto: s.texto, hecho: s.hecho),
  ];
  late final Set<int> _participantesIds = {
    for (final p in widget.entrada?.participantes ?? const <ParticipanteAgenda>[]) p.id,
  };

  late final TextEditingController _tituloCtrl = TextEditingController(text: widget.entrada?.titulo ?? '');
  late final TextEditingController _descCtrl = TextEditingController(text: widget.entrada?.descripcion ?? '');
  late final TextEditingController _ubicCtrl = TextEditingController(text: widget.entrada?.ubicacion ?? '');
  final TextEditingController _nuevaStCtrl = TextEditingController();
  final TextEditingController _buscarCompCtrl = TextEditingController();
  bool _guardando = false;

  @override
  void dispose() {
    _timerUiPrueba?.cancel();
    if (_probandoAlarma) {
      unawaited(AlarmasAgenda.detenerPrueba());
    }
    _tituloCtrl.dispose();
    _descCtrl.dispose();
    _ubicCtrl.dispose();
    _nuevaStCtrl.dispose();
    _buscarCompCtrl.dispose();
    super.dispose();
  }

  Future<void> _probarAlarma() async {
    HapticFeedback.selectionClick();
    if (_probandoAlarma) {
      _timerUiPrueba?.cancel();
      await AlarmasAgenda.detenerPrueba();
      if (mounted) setState(() => _probandoAlarma = false);
      return;
    }
    setState(() => _probandoAlarma = true);
    await AlarmasAgenda.probarTimbre(duracion: const Duration(seconds: 4));
    if (!mounted) return;
    avisoCorto(context, '🔔 Sonando prueba de alarma…');
    _timerUiPrueba?.cancel();
    _timerUiPrueba = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _probandoAlarma = false);
    });
  }

  Future<void> _elegirFecha() async {
    final base = _fecha.isNotEmpty ? _parseYmd(_fecha) : DateTime.now();
    final elegida = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (elegida != null && mounted) {
      final nuevaFecha = _fmtYmd(elegida);
      setState(() {
        final eraOtraFecha = _fecha != AgendaOffline.hoyIso();
        _fecha = nuevaFecha;
        if (widget.entrada == null &&
            eraOtraFecha &&
            nuevaFecha == AgendaOffline.hoyIso() &&
            _horaInicio == '09:00' &&
            horaAgendaYaPasoHoy(
              fecha: _fecha,
              horaInicio: _horaInicio,
              repeticion: _repeticion,
              alertas: const [0],
              tipo: _tipo,
            )) {
          _horaInicio = sugerirHoraInicialAgenda(fecha: nuevaFecha);
        }
      });
    }
  }

  Future<void> _elegirHora(bool esInicio) async {
    final actual = esInicio ? _horaInicio : _horaFin;
    TimeOfDay ini = const TimeOfDay(hour: 9, minute: 0);
    if (actual.contains(':')) {
      final p = actual.split(':');
      ini = TimeOfDay(hour: int.tryParse(p[0]) ?? 9, minute: int.tryParse(p[1]) ?? 0);
    }
    final res = await showTimePicker(
      context: context,
      initialTime: ini,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: false),
        child: child!,
      ),
    );
    if (res != null && mounted) {
      final hm = '${'${res.hour}'.padLeft(2, '0')}:${'${res.minute}'.padLeft(2, '0')}';
      setState(() {
        if (esInicio) {
          _horaInicio = hm;
        } else {
          _horaFin = hm;
        }
      });
    }
  }

  bool _esPmDeHm(String hm) {
    if (!hm.contains(':')) return false;
    final h = int.tryParse(hm.split(':').first) ?? 9;
    return h >= 12;
  }

  void _cambiarAmPmInicio(bool aPm) {
    final actual = _horaInicio.contains(':') ? _horaInicio : '09:00';
    final partes = actual.split(':');
    final h = (int.tryParse(partes[0]) ?? 9).clamp(0, 23);
    final m = (int.tryParse(partes[1]) ?? 0).clamp(0, 59);
    final h12 = h % 12;
    final nuevoH = aPm ? (h12 + 12) : h12;
    setState(() {
      _horaInicio = '${nuevoH.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
    });
  }

  void _agregarSubtarea() {
    final txt = _nuevaStCtrl.text.trim();
    if (txt.isEmpty) return;
    setState(() {
      _subtareas.add(SubtareaAgenda(id: 'st_${DateTime.now().microsecondsSinceEpoch}', texto: txt));
      _nuevaStCtrl.clear();
    });
  }

  Future<void> _guardar() async {
    final titulo = _tituloCtrl.text.trim();
    if (titulo.isEmpty) {
      avisoCorto(context, 'Escribe un título para tu agenda.', mal: true);
      return;
    }
    if (horaAgendaYaPasoHoy(
      fecha: _fecha,
      horaInicio: _horaInicio,
      repeticion: _repeticion,
      alertas: _alertas,
      tipo: _tipo,
    )) {
      final horaLegible = formatearHora12hAgenda(_horaInicio);
      final decision = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: widget.tema.superficie,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(
            'La hora elegida ya pasó hoy',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: widget.tema.tinta),
          ),
          content: Text(
            'Elegiste $horaLegible de hoy, así que la alarma ya no sonará. ¿Deseas pasarla a mañana a las $horaLegible para que sí te avise?',
            style: TextStyle(fontSize: 14, height: 1.4, color: widget.tema.tinta2),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: Text('Cancelar', style: TextStyle(color: widget.tema.tinta2, fontWeight: FontWeight.w700)),
            ),
            TextButton(
              key: const ValueKey('agenda_dlg_guardar_hoy'),
              onPressed: () => Navigator.of(ctx).pop('hoy'),
              child: Text('Guardar hoy', style: TextStyle(color: widget.tema.tinta, fontWeight: FontWeight.w700)),
            ),
            FilledButton(
              key: const ValueKey('agenda_dlg_pasar_manana'),
              style: FilledButton.styleFrom(
                backgroundColor: widget.tema.acento,
                foregroundColor: widget.tema.acentoTinta,
              ),
              onPressed: () => Navigator.of(ctx).pop('manana'),
              child: const Text('Pasar a mañana', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      );
      if (decision == null || !mounted) return;
      if (decision == 'manana') {
        setState(() => _fecha = _sumarDias(_fecha, 1));
      }
    }
    setState(() => _guardando = true);
    if (_tipo != 'nota' && _alertas.isNotEmpty) {
      await AlarmasAgenda.solicitarPermisos();
    }
    if (!mounted) return;
    final app = context.read<AppEstado>();
    final uid = app.arranque?.usuarioId ?? 0;
    try {
      final entrada = await AgendaOffline.instancia.guardarEntrada(
        app.api,
        uid,
        {
          if (widget.entrada != null) 'id': widget.entrada!.id,
          if (widget.entrada?.clienteUuid != null && widget.entrada!.clienteUuid!.isNotEmpty)
            'cliente_uuid': widget.entrada!.clienteUuid,
          if (widget.entrada != null && widget.entrada!.etiquetas.isNotEmpty)
            'etiquetas': widget.entrada!.etiquetas,
          'tipo': _tipo,
          'titulo': titulo,
          'descripcion': _descCtrl.text.trim(),
          'ubicacion': _ubicCtrl.text.trim(),
          'fecha': _fecha.isEmpty ? null : _fecha,
          'hora_inicio': _horaInicio.isEmpty ? null : _horaInicio,
          'hora_fin': _horaFin.isEmpty ? null : _horaFin,
          'color': _color,
          'fijada': _fijada,
          'completada': widget.entrada?.completada ?? false,
          'repeticion': _tipo == 'nota' ? 'ninguna' : _repeticion,
          'alertas': _tipo == 'nota' ? const <int>[] : _alertas.toList(),
          'subtareas': [for (final s in _subtareas) s.toJson()],
          'participantes': _tipo == 'nota' ? const <int>[] : _participantesIds.toList(),
        },
        local: app.local,
      );
      if (!mounted) return;
      _refrescarChatSiEsPlanificacion(context, entrada, previa: widget.entrada);
      avisoCorto(
        context,
        entrada.pendienteSync
            ? 'Guardado sin conexión (alarma programada en tu teléfono).'
            : 'Guardado en tu agenda.',
      );
      Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _eliminar() async {
    final ent = widget.entrada;
    if (ent == null) return;
    final app = context.read<AppEstado>();
    final uid = app.arranque?.usuarioId ?? 0;
    setState(() => _guardando = true);
    try {
      await AgendaOffline.instancia.eliminarEntrada(app.api, uid, ent.id, local: app.local);
      if (!mounted) return;
      avisoCorto(context, ent.esMia ? 'Eliminado de tu agenda.' : 'Saliste del evento.');
      Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tema;
    final soloLecturaRaiz = widget.entrada != null && !widget.entrada!.esMia;
    final qComp = _buscarCompCtrl.text.trim().toLowerCase();
    final sugeridos = qComp.isEmpty
        ? const <ParticipanteAgenda>[]
        : widget.companeros
            .where((c) => !_participantesIds.contains(c.id) && c.nombre.toLowerCase().contains(qComp))
            .take(6)
            .toList();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.90),
        child: Container(
          decoration: BoxDecoration(
            color: t.superficie,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(color: t.borde, borderRadius: BorderRadius.circular(99)),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      widget.entrada == null ? 'Nueva actividad' : 'Editar actividad',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: t.tinta),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: Text('Cancelar', style: TextStyle(color: t.tinta2, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tp in const [
                    ('evento', '📅 Evento'),
                    ('recordatorio', '🔔 Alerta'),
                    ('tarea', '✓ Control diario'),
                    ('nota', '📝 Nota'),
                  ])
                    ChoiceChip(
                      key: ValueKey('agenda_tipo_${tp.$1}'),
                      label: Text(tp.$2),
                      selected: _tipo == tp.$1,
                      selectedColor: t.pastillaActiva,
                      backgroundColor: t.fondo,
                      labelStyle: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: _tipo == tp.$1 ? t.pastillaActivaTinta : t.tinta,
                      ),
                      onSelected: soloLecturaRaiz
                          ? null
                          : (_) => setState(() {
                                _tipo = tp.$1;
                                if (_tipo != 'nota') {
                                  if (_fecha.isEmpty) {
                                    _fecha = widget.fechaDefecto.isNotEmpty
                                        ? widget.fechaDefecto
                                        : AgendaOffline.hoyIso();
                                  }
                                  if (_horaInicio.isEmpty) {
                                    _horaInicio = sugerirHoraInicialAgenda(fecha: _fecha);
                                  }
                                  if (widget.entrada == null && !_alertasEditadasManual) {
                                    _alertas
                                      ..clear()
                                      ..add(_tipo == 'recordatorio' ? 0 : widget.alertaDefectoMin);
                                  } else if (_tipo == 'recordatorio' && _alertas.isEmpty) {
                                    _alertas.add(0);
                                  }
                                }
                              }),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('agenda_campo_titulo'),
                controller: _tituloCtrl,
                enabled: !soloLecturaRaiz,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: t.tinta),
                decoration: InputDecoration(
                  labelText: 'Título',
                  hintText: 'Ej. Reunión comercial, revisar cierre, llamar a cliente…',
                  filled: true,
                  fillColor: t.fondo,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: t.borde)),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: soloLecturaRaiz ? null : _elegirFecha,
                      icon: const Icon(Icons.event_rounded, size: 18),
                      label: Text(_fecha.isEmpty ? 'Sin fecha' : _fecha),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('agenda_btn_hora_inicio'),
                      onPressed: soloLecturaRaiz ? null : () => _elegirHora(true),
                      icon: const Icon(Icons.schedule_rounded, size: 18),
                      label: Text(_horaInicio.isEmpty ? 'Hora' : formatearHora12hAgenda(_horaInicio)),
                    ),
                  ),
                  if (_tipo == 'evento') ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey('agenda_btn_hora_fin'),
                        onPressed: soloLecturaRaiz ? null : () => _elegirHora(false),
                        child: Text(_horaFin.isEmpty ? 'Fin' : formatearHora12hAgenda(_horaFin)),
                      ),
                    ),
                  ],
                ],
              ),
              if (!soloLecturaRaiz && _tipo != 'nota' && _horaInicio.isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text(
                      'Período del día:',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.tinta2),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      key: const ValueKey('agenda_btn_am'),
                      label: const Text('AM', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                      selected: !_esPmDeHm(_horaInicio),
                      onSelected: (_) => _cambiarAmPmInicio(false),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      key: const ValueKey('agenda_btn_pm'),
                      label: const Text('PM', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                      selected: _esPmDeHm(_horaInicio),
                      onSelected: (_) => _cambiarAmPmInicio(true),
                    ),
                  ],
                ),
              ],
              if (!soloLecturaRaiz &&
                  horaAgendaYaPasoHoy(
                    fecha: _fecha,
                    horaInicio: _horaInicio,
                    repeticion: _repeticion,
                    alertas: _alertas,
                    tipo: _tipo,
                  )) ...[
                const SizedBox(height: 10),
                Container(
                  key: const ValueKey('agenda_aviso_hora_pasada'),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: t.esOscuro ? const Color(0x33F59E0B) : const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: t.esOscuro ? const Color(0xFFF59E0B) : const Color(0xFFFCD34D),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 20,
                        color: t.esOscuro ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          'Las ${formatearHora12hAgenda(_horaInicio)} ya pasaron hoy: la alarma no sonará si queda en hoy.',
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.3,
                            fontWeight: FontWeight.w700,
                            color: t.esOscuro ? const Color(0xFFFEF3C7) : const Color(0xFF92400E),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        key: const ValueKey('agenda_btn_pasar_manana'),
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          setState(() => _fecha = _sumarDias(_fecha, 1));
                        },
                        style: TextButton.styleFrom(
                          backgroundColor: t.esOscuro ? const Color(0xFFF59E0B) : const Color(0xFFD97706),
                          foregroundColor: t.esOscuro ? const Color(0xFF111318) : Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          minimumSize: const Size(0, 34),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: const Text(
                          'Pasar a mañana',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Text('Color de tarjeta', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.tinta2)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 10,
                children: [
                  for (final col in TonoTarjetaAgenda.todos)
                    GestureDetector(
                      key: ValueKey('agenda_color_${col.clave}'),
                      onTap: soloLecturaRaiz ? null : () => setState(() => _color = col.clave),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: col.fondo,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _color == col.clave ? t.tinta : Colors.transparent,
                            width: 2.5,
                          ),
                        ),
                        child: _color == col.clave ? Icon(Icons.check_rounded, size: 18, color: col.tinta) : null,
                      ),
                    ),
                ],
              ),
              if (_tipo != 'nota') ...[
                const SizedBox(height: 12),
                Text('Alertas en el teléfono', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.tinta2)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final al in const [
                      (0, 'A la hora'),
                      (5, '5 min antes'),
                      (15, '15 min antes'),
                      (30, '30 min antes'),
                      (60, '1 h antes'),
                      (1440, '1 día antes'),
                    ])
                      FilterChip(
                        key: ValueKey('agenda_alerta_chip_${al.$1}'),
                        label: Text(al.$2),
                        selected: _alertas.contains(al.$1),
                        selectedColor: t.acentoSuave,
                        onSelected: soloLecturaRaiz
                            ? null
                            : (v) => setState(() {
                                  _alertasEditadasManual = true;
                                  if (v) {
                                    _alertas.add(al.$1);
                                  } else {
                                    _alertas.remove(al.$1);
                                  }
                                }),
                      ),
                    if (!soloLecturaRaiz)
                      ActionChip(
                        key: const ValueKey('agenda_btn_probar_alarma'),
                        backgroundColor: _probandoAlarma ? t.acentoSuave : t.fondo,
                        side: BorderSide(color: _probandoAlarma ? t.acento : t.borde),
                        label: Text(
                          _probandoAlarma ? '⏹️ Detener prueba' : '🔊 Probar alarma',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: _probandoAlarma ? (t.esOscuro ? t.tinta : t.acento) : t.tinta,
                          ),
                        ),
                        onPressed: _probarAlarma,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text('Repetición', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.tinta2)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final rp in const [
                      ('ninguna', 'No repetir'),
                      ('diaria', 'Diaria'),
                      ('habiles', 'Lun–Vie'),
                      ('semanal', 'Semanal'),
                      ('mensual', 'Mensual'),
                    ])
                      ChoiceChip(
                        label: Text(rp.$2),
                        selected: _repeticion == rp.$1,
                        onSelected: soloLecturaRaiz ? null : (_) => setState(() => _repeticion = rp.$1),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _ubicCtrl,
                  enabled: !soloLecturaRaiz,
                  style: TextStyle(color: t.tinta, fontSize: 14.5),
                  decoration: InputDecoration(
                    labelText: 'Lugar o enlace (opcional)',
                    prefixIcon: const Icon(Icons.place_outlined, size: 19),
                    filled: true,
                    fillColor: t.fondo,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('agenda_campo_descripcion'),
                controller: _descCtrl,
                enabled: !soloLecturaRaiz,
                minLines: 2,
                maxLines: 5,
                style: TextStyle(color: t.tinta, fontSize: 14.5),
                decoration: InputDecoration(
                  labelText: 'Notas o detalles',
                  filled: true,
                  fillColor: t.fondo,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 12),
              Text('Lista de control (opcional)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.tinta2)),
              const SizedBox(height: 6),
              for (var i = 0; i < _subtareas.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Checkbox(
                        value: _subtareas[i].hecho,
                        onChanged: soloLecturaRaiz ? null : (v) => setState(() => _subtareas[i].hecho = v ?? false),
                      ),
                      Expanded(child: Text(_subtareas[i].texto, style: TextStyle(color: t.tinta))),
                      if (!soloLecturaRaiz)
                        IconButton(
                          onPressed: () => setState(() => _subtareas.removeAt(i)),
                          icon: Icon(Icons.close_rounded, size: 18, color: t.tinta2),
                        ),
                    ],
                  ),
                ),
              if (!soloLecturaRaiz)
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _nuevaStCtrl,
                        onSubmitted: (_) => _agregarSubtarea(),
                        style: TextStyle(color: t.tinta, fontSize: 14),
                        decoration: InputDecoration(
                          hintText: 'Agregar punto al checklist…',
                          isDense: true,
                          filled: true,
                          fillColor: t.fondo,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: _agregarSubtarea,
                      style: IconButton.styleFrom(backgroundColor: t.acento, foregroundColor: t.acentoTinta),
                      icon: const Icon(Icons.add_rounded),
                    ),
                  ],
                ),
              if (_tipo != 'nota' && widget.companeros.isNotEmpty && !soloLecturaRaiz) ...[
                const SizedBox(height: 12),
                Text('Invitar compañeros (opcional)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.tinta2)),
                const SizedBox(height: 6),
                TextField(
                  controller: _buscarCompCtrl,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(color: t.tinta, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Buscar compañero por nombre…',
                    prefixIcon: const Icon(Icons.group_add_outlined, size: 19),
                    isDense: true,
                    filled: true,
                    fillColor: t.fondo,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                if (_participantesIds.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final pid in _participantesIds)
                        InputChip(
                          label: Text(
                            widget.companeros.where((c) => c.id == pid).firstOrNull?.nombre ?? 'Usuario #$pid',
                          ),
                          onDeleted: () => setState(() => _participantesIds.remove(pid)),
                        ),
                    ],
                  ),
                ],
                if (sugeridos.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final sug in sugeridos)
                        ActionChip(
                          label: Text('+ ${sug.nombre}'),
                          onPressed: () => setState(() {
                            _participantesIds.add(sug.id);
                            _buscarCompCtrl.clear();
                          }),
                        ),
                    ],
                  ),
                ],
              ],
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilterChip(
                    label: const Text('📌 Fijar'),
                    selected: _fijada,
                    onSelected: soloLecturaRaiz ? null : (v) => setState(() => _fijada = v),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.entrada != null)
                        TextButton(
                          onPressed: _guardando ? null : _eliminar,
                          child: Text(
                            soloLecturaRaiz ? 'Salir' : 'Eliminar',
                            style: const TextStyle(color: Color(0xFFB91C1C), fontWeight: FontWeight.w800),
                          ),
                        ),
                      if (!soloLecturaRaiz) ...[
                        const SizedBox(width: 6),
                        FilledButton(
                          key: const ValueKey('agenda_btn_guardar'),
                          onPressed: _guardando ? null : _guardar,
                          style: FilledButton.styleFrom(
                            backgroundColor: t.acento,
                            foregroundColor: t.acentoTinta,
                            minimumSize: const Size(104, 46),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          child: Text(_guardando ? 'Guardando…' : 'Guardar', style: const TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
