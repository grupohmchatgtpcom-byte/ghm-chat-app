import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../estado/app_estado.dart';
import '../estado/checkin_equipos_estado.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/checkin_equipos_comun.dart';
import '../ui/ficha_cambio_negociacion.dart' show colorDeHex;
import '../ui/ficha_comun.dart';
import 'checkin_equipos_panel.dart';
import 'visor_imagenes.dart';

// «Checkin de equipos» del ⊞ (app 0.9.18, 4 nov 2026), como la pantalla del chat web (`chat/checkin_equipos.blade.php`): la
// persona, su equipo y la auditoría pregunta por pregunta, que pasa sola a la siguiente al completarse, lo no autorizado,
// revisar y enviar. La foto, con la cámara DE LA APP y al tamaño de la web (1280 px, calidad 40): son unas 30 por auditoría.

Color get _suelo => pal.pantalla(pal.superficie);
Color get _papel => pal.tarjeta;
Color get _tinta => pal.tinta;
Color get _suave => pal.oscuro(const Color(0xFF334155));
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));
Color get _acento => pal.oscuro(const Color(0xFF1D4ED8));
Color get _acentoVelo => pal.claro(const Color(0xFFDBEAFE));
Color get _rojo => pal.oscuro(const Color(0xFFB91C1C));
Color get _ambar => pal.oscuro(const Color(0xFFB45309));
Color get _verde => pal.oscuro(const Color(0xFF15803D));

// De fondo de un botón con letra blanca: fijos, para que se lean de día y de noche.
const _azulBoton = Color(0xFF1D4ED8);
const _verdeBoton = Color(0xFF15803D);

/// Lo que achica la web (`LADO_FOTO`, `CALIDAD_FOTO`).
const _ladoFoto = 1280;
const _calidadFoto = 40;

/// Abre la herramienta. Devuelve el aviso para el chat, o null si se cerró sin enviar. Con [equipo] entra directo a él.
Future<String?> abrirCheckinEquipos(BuildContext context, {required Api api, int conv = 0, int equipo = 0}) {
  final app = context.read<AppEstado?>();
  return Navigator.of(context).push<String>(MaterialPageRoute<String>(
    builder: (_) => CheckinEquiposPantalla(estado: CheckinEquiposEstado(api, conv: conv, equipoInicial: equipo, local: app?.local, miId: app?.arranque?.usuarioId ?? 0)),
  ));
}

class CheckinEquiposPantalla extends StatefulWidget {
  const CheckinEquiposPantalla({super.key, required this.estado});

  final CheckinEquiposEstado estado;

  @override
  State<CheckinEquiposPantalla> createState() => _CheckinEquiposPantallaState();
}

class _CheckinEquiposPantallaState extends State<CheckinEquiposPantalla> {
  CheckinEquiposEstado get _e => widget.estado;
  final _buscar = TextEditingController();
  final _nueva = TextEditingController();
  Timer? _avanza;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _e.abrir();
  }

  @override
  void dispose() {
    _avanza?.cancel();
    _e.removeListener(_alCambiar);
    _e.cerrar();
    _buscar.dispose();
    _nueva.dispose();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  bool get _conPie => _e.fase == FaseAuditoria.inicio || _e.enAuditoria;

  /// Por encima del botón de abajo, como en la web: tapado, no se leería qué falta.
  void _aviso(String t, {bool mal = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(t),
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(14, 0, 14, _conPie ? 84 : 14),
        backgroundColor: mal ? const Color(0xFF991B1B) : null,
      ));
  }

  /// Sale de verdad en vez de retroceder dentro de la herramienta.
  bool get _sale => _e.cargando || _e.error != null || _e.fase == FaseAuditoria.personas || (_e.fase == FaseAuditoria.inicio && _e.equipoInicial > 0);

  void _atras() {
    _avanza?.cancel();
    if (_e.enviando) return;
    if (_e.fase == FaseAuditoria.listo) {
      _terminar();
      return;
    }
    if (_sale || !_e.atras()) Navigator.of(context).maybePop();
  }

  void _terminar() => Navigator.of(context).pop('Auditoría ${aTexto(_e.hecho?['codigo'])} enviada.');

  void _siguiente() {
    FocusScope.of(context).unfocus();
    _avanza?.cancel();
    if (_e.fase == FaseAuditoria.revisar) {
      _enviar();
      return;
    }
    final f = _e.siguiente();
    if (f != null) {
      HapticFeedback.mediumImpact();
      _aviso(f, mal: true);
    }
  }

  Future<void> _enviar() async {
    final error = await _e.enviar();
    if (!mounted) return;
    if (error != null) {
      HapticFeedback.mediumImpact();
      _aviso(error, mal: true);
    } else {
      HapticFeedback.lightImpact();
    }
  }

  /// Completa, pasa sola: con un respiro para ver lo elegido, y más con la foto, para ver la miniatura.
  void _avanzarSiCompleta(PasoAuditoria p, {int ms = 260}) {
    if (!_e.completa(p)) return;
    _avanza?.cancel();
    _avanza = Timer(Duration(milliseconds: ms), () {
      if (mounted && identical(_e.paso, p)) _siguiente();
    });
  }

  Future<void> _elegirPersona(Map<String, dynamic> p) async {
    final fallo = await _e.elegirPersona(p);
    if (fallo != null && mounted) _aviso(fallo, mal: true);
  }

  Future<void> _elegirEquipo(Map<String, dynamic> q) async {
    final fallo = await _e.elegirEquipo(q);
    if (fallo != null && mounted) _aviso(fallo, mal: true);
  }

  Future<void> _continuar(PendienteAuditoria x) async {
    final fallo = await _e.continuar(x);
    if (fallo != null && mounted) _aviso(fallo, mal: true);
  }

  Future<void> _descartar(PendienteAuditoria x) async {
    final si = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Descartar este checkin?'),
        content: const Text('Se pierde lo que llevas, con sus fotos.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Conservarlo')),
          FilledButton(key: const ValueKey('eq_descartar_si'), onPressed: () => Navigator.of(d).pop(true), child: const Text('Descartar')),
        ],
      ),
    );
    if (si == true) await _e.descartar(x);
  }

  /// Una guardada en el servidor: las respuestas ya están, solo falta cerrarla en su detalle.
  Future<void> _abrirSinFinalizar(Map<String, dynamic> f) async {
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => AuditoriaEquipoPantalla(api: _e.api, id: aInt(f['id']))));
    if (mounted) await _e.refrescarInicio();
  }

  Future<void> _tomar(ImageSource fuente, Future<void> Function(File) poner, {VoidCallback? despues}) async {
    final x = await pedirFoto(context, fuente, lado: _ladoFoto, calidad: _calidadFoto);
    if (x == null || !mounted) return;
    await poner(File(x.path));
    if (mounted) despues?.call();
  }

  Future<void> _deCero() async {
    final si = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Empezar de cero?'),
        content: const Text('Se pierde lo que llevas de esta auditoría.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Seguir con ella')),
          FilledButton(key: const ValueKey('eq_de_cero_si'), onPressed: () => Navigator.of(d).pop(true), child: const Text('Empezar de cero')),
        ],
      ),
    );
    if (si == true) await _e.empezarDeCero();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _sale && !_e.enviando,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _atras();
      },
      child: Scaffold(
        backgroundColor: _suelo,
        body: SafeArea(
          child: Stack(
            children: [
              if (_e.cargando)
                const CargandoFicha()
              else if (_e.error != null)
                Column(children: [
                  Align(alignment: Alignment.centerLeft, child: IconButton(tooltip: 'Cerrar', onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.close_rounded))),
                  Expanded(child: CargandoFicha(error: _e.error, alReintentar: _e.abrir)),
                ])
              else
                Column(
                  children: [
                    _cabecera(),
                    if (_e.abriendoEquipo) const LinearProgressIndicator(minHeight: 2),
                    Expanded(child: _cuerpo()),
                    if (_conPie) _pie(),
                  ],
                ),
              if (_e.enviando) _ventanaEnvio(),
            ],
          ),
        ),
      ),
    );
  }

  // ── La cabecera y el pie ───────────────────────────────────

  Widget _cabecera() {
    final listo = _e.fase == FaseAuditoria.listo;
    final titulo = listo ? 'Auditoría enviada' : (_e.enAuditoria ? 'Auditoría' : 'Checkin de equipos');
    final q = _e.equipo;
    final subtitulo = q == null ? '' : '${aTexto(q['nombre'])}${_e.persona == null ? '' : ' · ${aTexto(_e.persona?['nombre'])}'}';
    final primero = _e.fase == FaseAuditoria.personas || (_e.fase == FaseAuditoria.inicio && _e.equipoInicial > 0);
    return Container(
      color: _papel,
      padding: const EdgeInsets.fromLTRB(4, 4, 12, 10),
      child: Column(
        children: [
          Row(
            children: [
              if (listo)
                const SizedBox(width: 14)
              else
                IconButton(tooltip: primero ? 'Cerrar' : 'Atrás', onPressed: _atras, icon: Icon(primero ? Icons.close_rounded : Icons.arrow_back_rounded, color: _tinta)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta)),
                    if (subtitulo.isNotEmpty) Text(subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: _gris)),
                  ],
                ),
              ),
              if (_e.enAuditoria) ...[const SizedBox(width: 8), _botonCuenta()],
            ],
          ),
          if (_e.enAuditoria) Padding(padding: const EdgeInsets.fromLTRB(12, 8, 0, 0), child: _avance()),
        ],
      ),
    );
  }

  Widget _botonCuenta() => Semantics(
        button: true,
        label: 'Ver todas las preguntas: ${_e.hechas} de ${_e.pasos.length} respondidas',
        child: Material(
          color: pal.claro(const Color(0xFFF1F5F9)),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            key: const ValueKey('eq_cuenta'),
            borderRadius: BorderRadius.circular(12),
            onTap: _indice,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.checklist_rounded, size: 16, color: _tinta),
                  const SizedBox(width: 6),
                  Text('${_e.hechas}/${_e.pasos.length}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                ],
              ),
            ),
          ),
        ),
      );

  /// El avance: un tramo por sección, largo según sus preguntas, que se llena con lo respondido.
  Widget _avance() => Row(
        children: [
          for (final (k, s) in _e.secciones.indexed) ...[
            if (k > 0) const SizedBox(width: 4),
            Expanded(
              flex: s.n,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: Container(
                  height: 5,
                  color: _linea,
                  alignment: Alignment.centerLeft,
                  child: AnimatedFractionallySizedBox(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.centerLeft,
                    widthFactor: s.n == 0 ? 0 : s.hechas / s.n,
                    child: ColoredBox(color: _tinta),
                  ),
                ),
              ),
            ),
          ],
        ],
      );

  Widget _pie() {
    final f = _e.fase;
    final p = _e.paso;
    final revisar = f == FaseAuditoria.revisar;
    final texto = switch (f) {
      FaseAuditoria.inicio => _e.medias != null ? 'Seguir donde ibas' : 'Empezar la auditoría',
      FaseAuditoria.noAutorizadas => _e.noAutorizados.isEmpty ? 'No encontré nada' : 'Siguiente',
      FaseAuditoria.revisar => 'Enviar auditoría',
      _ => 'Siguiente',
    };
    return Material(
      color: _papel,
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: SizedBox(
          height: 52,
          width: double.infinity,
          child: FilledButton(
            key: const ValueKey('eq_seguir'),
            onPressed: _e.enviando ? null : _siguiente,
            style: FilledButton.styleFrom(
              // Sin terminar se ve apagado, pero responde: decir qué falta es mejor que un botón muerto.
              backgroundColor: (revisar ? _verdeBoton : _azulBoton).withValues(alpha: p != null && !_e.completa(p) ? 0.5 : 1),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (revisar) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.check_rounded, size: 20)),
                Flexible(child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                if (!revisar && f != FaseAuditoria.inicio) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.chevron_right_rounded, size: 22)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _cuerpo() {
    final f = _e.fase;
    final p = _e.paso;
    return _Entra(
      key: ValueKey(f == FaseAuditoria.pregunta ? 'p${_e.i}' : f.name),
      atras: _e.haciaAtras,
      child: switch (f) {
        FaseAuditoria.personas => _personas(),
        FaseAuditoria.equipos => _equipos(),
        FaseAuditoria.inicio => _inicio(),
        FaseAuditoria.pregunta => p == null ? const SizedBox.shrink() : _pregunta(p),
        FaseAuditoria.noAutorizadas => _noAutorizados(),
        FaseAuditoria.revisar => _revisar(),
        FaseAuditoria.listo => _listo(),
      },
    );
  }

  // ── A quién y qué equipo ───────────────────────────────────

  Widget _h(String t, {String? sub}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t, style: TextStyle(fontSize: 22, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: _tinta)),
            if (sub != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(sub, style: TextStyle(fontSize: 14, color: _gris))),
          ],
        ),
      );

  Widget _vacio(String titulo, String texto) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
        child: Column(
          children: [
            Text(titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _tinta)),
            const SizedBox(height: 4),
            Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.35, color: _gris)),
          ],
        ),
      );

  Widget _fila({required Key key, required Widget inicio, required String titulo, required List<String> lineas, required Widget fin, required VoidCallback alTocar}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: _papel,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(16),
            onTap: _e.abriendoEquipo ? null : alTocar,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: _linea)),
              child: Row(
                children: [
                  inicio,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(titulo, style: TextStyle(fontSize: 16, height: 1.25, fontWeight: FontWeight.w800, color: _tinta)),
                        for (final l in lineas)
                          if (l.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(l, style: TextStyle(fontSize: 13, color: _gris))),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  fin,
                ],
              ),
            ),
          ),
        ),
      );

  Widget _tarjetaPendiente(PendienteAuditoria x) {
    final nombre = aTexto(x.persona['nombre']);
    final avance = x.total > 0 ? (x.hechas / x.total).clamp(0.0, 1.0) : 0.0;
    final cuenta = x.hechas > 0 ? '${x.total > 0 ? '${x.hechas} de ${x.total}' : '${x.hechas}'} respondidas' : 'Recién empezada';
    return Container(
      key: ValueKey('eq_pendiente_${x.equipoId}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(16), border: Border.all(color: _linea)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CaraColaborador(api: _e.api, foto: aTexto(x.persona['foto']), nombre: nombre),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(nombre, style: TextStyle(fontSize: 16, height: 1.25, fontWeight: FontWeight.w800, color: _tinta)),
                    Text('${aTexto(x.equipo['nombre'])} · ${aTexto(x.equipo['tipo_nombre'])}', style: TextStyle(fontSize: 13, color: _gris)),
                  ],
                ),
              ),
            ],
          ),
          if (x.total > 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: avance, minHeight: 6, color: const Color(0xFFB45309), backgroundColor: _linea)),
            ),
          Padding(padding: const EdgeInsets.only(top: 6, bottom: 10), child: Text('$cuenta · ${haceCuanto(x.cuando)}', style: TextStyle(fontSize: 13, color: _gris, fontFeatures: const [FontFeature.tabularFigures()]))),
          Row(
            children: [
              Expanded(
                child: SizedBox(height: 46, child: OutlinedButton(key: ValueKey('eq_descartar_${x.equipoId}'), onPressed: () => _descartar(x), child: const Text('Descartar'))),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 46,
                  child: FilledButton(
                    key: ValueKey('eq_continuar_${x.equipoId}'),
                    onPressed: _e.abriendoEquipo ? null : () => _continuar(x),
                    style: FilledButton.styleFrom(backgroundColor: _azulBoton, foregroundColor: Colors.white),
                    child: const Text('Continuar', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Lo que quedó sin terminar, encima de todo. Vacío si no hay nada.
  List<Widget> _sinTerminar() {
    final n = _e.pendientes.length + _e.sinFinalizar.length;
    if (n == 0) return const [];
    return [
      _h(n == 1 ? 'Tienes un checkin sin terminar' : 'Tienes $n checkins sin terminar', sub: 'Síguelo donde ibas o empieza uno nuevo más abajo.'),
      for (final x in _e.pendientes) _tarjetaPendiente(x),
      for (final f in _e.sinFinalizar)
        _fila(
          key: ValueKey('eq_sin_finalizar_${aInt(f['id'])}'),
          inicio: CaraColaborador(api: _e.api, foto: aTexto(f['cara']), nombre: aTexto(f['colaborador'])),
          titulo: aTexto(f['colaborador']),
          lineas: ['${aTexto(f['equipo'])} · ${aTexto(f['codigo'])}', 'Guardada sin finalizar · ${aTexto(f['fecha'])}'],
          fin: Icon(Icons.chevron_right_rounded, color: _gris),
          alTocar: () => _abrirSinFinalizar(f),
        ),
      const SizedBox(height: 12),
    ];
  }

  Widget _personas() {
    final arriba = _sinTerminar();
    final titulo = arriba.isEmpty
        ? _h('¿A quién le auditas el equipo?', sub: 'Solo salen quienes tienen uno asignado.')
        : _h('Comenzar uno nuevo', sub: '¿A quién le auditas el equipo? Solo salen quienes tienen uno asignado.');
    if (_e.personas.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
        children: [...arriba, titulo, _vacio('Nadie tiene un equipo asignado', 'Registra el equipo y su responsable en Checkins › Equipos.')],
      );
    }
    final lista = _e.personasCon(_buscar.text);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
      itemCount: lista.length + 1,
      itemBuilder: (_, k) {
        if (k == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...arriba,
              titulo,
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(
                  key: const ValueKey('eq_buscar'),
                  controller: _buscar,
                  autocorrect: false,
                  onChanged: (_) => setState(() {}),
                  decoration: _decoracion('Nombre, cargo o equipo', icono: Icons.search_rounded),
                ),
              ),
              if (lista.isEmpty) _vacio('Nadie coincide', 'Prueba con otro nombre.'),
            ],
          );
        }
        final p = lista[k - 1];
        final suyos = aListaDeMapas(p['equipos']);
        final tipos = suyos.map((q) => aTexto(q['tipo'])).toSet();
        return _fila(
          key: ValueKey('eq_persona_${aInt(p['id'])}'),
          inicio: CaraColaborador(api: _e.api, foto: aTexto(p['foto']), nombre: aTexto(p['nombre'])),
          titulo: aTexto(p['nombre']),
          lineas: [aTexto(p['cargo'])],
          fin: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final t in tipos) Padding(padding: const EdgeInsets.only(left: 2), child: Icon(iconoDeEquipo(t), size: 18, color: _suave)),
              if (suyos.length > 1) Padding(padding: const EdgeInsets.only(left: 4), child: Text('${suyos.length}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _suave))),
            ],
          ),
          alTocar: () => _elegirPersona(p),
        );
      },
    );
  }

  Widget _equipos() {
    final p = _e.persona;
    final suyos = aListaDeMapas(p?['equipos']);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
      children: [
        _h('¿Cuál equipo?', sub: '${aTexto(p?['nombre'])} tiene ${suyos.length} asignados.'),
        for (final q in suyos)
          _fila(
            key: ValueKey('eq_equipo_${aInt(q['id'])}'),
            inicio: FotoEquipo(foto: aTexto(q['foto']), tipo: aTexto(q['tipo'])),
            titulo: aTexto(q['nombre']),
            lineas: [
              [aTexto(q['tipo_nombre']), aTexto(q['codigo'])].where((t) => t.isNotEmpty).join(' · '),
              aTexto(q['ultima']).isEmpty ? 'Sin auditar' : 'Última auditoría: ${aTexto(q['ultima'])}',
            ],
            fin: Icon(Icons.chevron_right_rounded, color: _gris),
            alTocar: () => _elegirEquipo(q),
          ),
      ],
    );
  }

  Widget _inicio() {
    final q = _e.equipo ?? const <String, dynamic>{};
    final conFoto = _e.pasos.where((p) => p.exigeFoto).length;
    final datos = [
      ('Responsable', aTexto(_e.persona?['nombre'])),
      ('Código', aTexto(q['codigo'])),
      ('Serial', aTexto(q['serie'])),
      ('Línea', aTexto(q['linea'])),
    ].where((d) => d.$2.isNotEmpty).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(18), border: Border.all(color: _linea)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  FotoEquipo(foto: aTexto(q['foto']), tipo: aTexto(q['tipo']), lado: 72, radio: 18),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(aTexto(q['nombre']), style: TextStyle(fontSize: 20, height: 1.2, fontWeight: FontWeight.w800, color: _tinta)),
                        Padding(padding: const EdgeInsets.only(top: 2), child: Text(aTexto(q['tipo_nombre']), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: _gris))),
                      ],
                    ),
                  ),
                ],
              ),
              if (datos.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 14),
                  padding: const EdgeInsets.only(top: 14),
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: _linea))),
                  child: LayoutBuilder(
                    builder: (_, caja) => Wrap(
                      spacing: 14,
                      runSpacing: 10,
                      children: [
                        for (final d in datos)
                          SizedBox(
                            width: (caja.maxWidth - 14) / 2,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(d.$1, style: TextStyle(fontSize: 12.5, color: _gris)),
                                Text(d.$2, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (_e.medias != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: _acentoVelo, borderRadius: BorderRadius.circular(14)),
            child: Row(
              children: [
                Icon(Icons.checklist_rounded, size: 20, color: _acento),
                const SizedBox(width: 12),
                Expanded(
                  child: Text('Tienes esta auditoría a medias: ${_e.medias} de ${_e.pasos.length} respondidas.', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _acento)),
                ),
              ],
            ),
          ),
          Center(child: TextButton(key: const ValueKey('eq_de_cero'), onPressed: _deCero, child: const Text('Empezar de cero'))),
        ] else
          Text(
            '${_e.pasos.length} puntos por revisar${conFoto > 0 ? ', $conFoto con foto' : ''}. Todos llevan observación.\nLo que respondas se guarda en este teléfono.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, height: 1.4, color: _gris),
          ),
      ],
    );
  }

  // ── Una pregunta ───────────────────────────────────────────

  Widget _rotulo(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(t, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _suave)),
      );

  Widget _pregunta(PasoAuditoria p) {
    final enSeccion = _e.pasos.where((x) => x.seccion == p.seccion).toList();
    final frases = _e.frasesDe(p);
    final escrito = _e.obs[p.clave] ?? '';
    final escala = p.esSiNo ? const [(10, 'Sí'), (0, 'No')] : _e.escala;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
      children: [
        Text('${p.seccion} · ${enSeccion.indexOf(p) + 1} de ${enSeccion.length}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _gris)),
        const SizedBox(height: 4),
        Text(p.pregunta, style: TextStyle(fontSize: 22, height: 1.22, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: _tinta)),
        const SizedBox(height: 16),
        if (p.puntuable) ...[
          Row(
            children: [
              for (final (k, v) in escala.indexed) ...[
                if (k > 0) const SizedBox(width: 8),
                Expanded(
                  child: _BotonPuntos(
                    key: ValueKey('eq_p_${v.$1}'),
                    puntos: v.$1,
                    texto: v.$2,
                    elegido: _e.puntos[p.clave] == v.$1,
                    alTocar: () {
                      HapticFeedback.selectionClick();
                      _e.marcar(p, v.$1);
                    },
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
        ],
        if (p.exigeFoto) ...[
          _rotulo('La foto'),
          _foto(
            clave: p.clave,
            foto: _e.fotos[p.clave],
            titulo: p.pregunta,
            poner: (f) => _e.ponerFoto(p, f),
            quitar: () => _e.quitarFoto(p),
            despues: () => _avanzarSiCompleta(p, ms: 600),
          ),
          const SizedBox(height: 14),
        ],
        _rotulo('Observación'),
        if (frases.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in frases)
                  _Frase(
                    texto: f,
                    elegida: escrito == f,
                    alTocar: () {
                      HapticFeedback.selectionClick();
                      _e.escribir(p, f);
                      _avanzarSiCompleta(p);
                    },
                  ),
              ],
            ),
          )
        else
          Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('Marca cómo está y te damos frases para no escribir.', style: TextStyle(fontSize: 13.5, color: _gris))),
        _CampoObs(key: ValueKey('eq_obs_${p.clave}'), valor: escrito, alCambiar: (t) => _e.escribir(p, t)),
      ],
    );
  }

  Widget _foto({required String clave, required File? foto, required String titulo, required Future<void> Function(File) poner, required VoidCallback quitar, VoidCallback? despues}) {
    if (foto == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: _acentoVelo,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              key: ValueKey('eq_foto_$clave'),
              borderRadius: BorderRadius.circular(18),
              onTap: () => _tomar(ImageSource.camera, poner, despues: despues),
              child: SizedBox(
                height: 132,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.photo_camera_outlined, size: 32, color: _acento),
                    const SizedBox(height: 6),
                    Text('Tomar la foto', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _acento)),
                  ],
                ),
              ),
            ),
          ),
          Center(child: TextButton(onPressed: () => _tomar(ImageSource.gallery, poner, despues: despues), child: const Text('o elegir de la galería'))),
        ],
      );
    }
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(16), border: Border.all(color: _linea)),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => verImagenes(context, [FileImage(foto)], titulo: titulo),
            child: ClipRRect(borderRadius: BorderRadius.circular(11), child: Image.file(foto, width: 72, height: 72, fit: BoxFit.cover, cacheWidth: 216)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(onPressed: () => _tomar(ImageSource.camera, poner), icon: const Icon(Icons.photo_camera_outlined, size: 18), label: const Text('Repetir')),
                OutlinedButton(key: ValueKey('eq_quitar_$clave'), onPressed: quitar, child: const Text('Quitar')),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Lo no autorizado ───────────────────────────────────────

  void _agregar() {
    if (_e.agregarNoAutorizado(_nueva.text)) _nueva.clear();
  }

  Widget _noAutorizados() {
    final fem = _e.palabraFemenina;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
      children: [
        Text('Casi listo', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _gris)),
        const SizedBox(height: 4),
        Text('¿Encontraste ${_e.palabraMinuscula} no autorizad${fem ? 'a' : 'o'}s?', style: TextStyle(fontSize: 22, height: 1.22, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: _tinta)),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('eq_nueva'),
                controller: _nueva,
                maxLength: 120,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _agregar(),
                decoration: _decoracion(fem ? 'Nombre de la aplicación' : 'Nombre del programa'),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(height: 48, child: OutlinedButton(key: const ValueKey('eq_agregar'), onPressed: _agregar, child: const Text('Agregar'))),
          ],
        ),
        const SizedBox(height: 14),
        for (final n in _e.noAutorizados)
          Container(
            key: ValueKey('eq_noaut_${n.id}'),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.claro(const Color(0xFFFECACA)))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(n.nombre, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _tinta))),
                    IconButton(tooltip: 'Quitar ${n.nombre}', onPressed: () => _e.quitarNoAutorizado(n), icon: Icon(Icons.close_rounded, color: _suave)),
                  ],
                ),
                const SizedBox(height: 6),
                _foto(clave: 'n${n.id}', foto: n.foto, titulo: n.nombre, poner: (f) => _e.ponerFotoNoAutorizado(n, f), quitar: () => _e.quitarFotoNoAutorizado(n)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in frasesNoAutorizado) _Frase(texto: f, elegida: n.obs == f, alTocar: () => _e.escribirNoAutorizado(n, f)),
                  ],
                ),
                const SizedBox(height: 10),
                _CampoObs(key: ValueKey('eq_noaut_obs_${n.id}'), valor: n.obs, alCambiar: (t) => _e.escribirNoAutorizado(n, t)),
              ],
            ),
          ),
      ],
    );
  }

  // ── Revisar ────────────────────────────────────────────────

  Color get _colorPct => pal.oscuro(colorDeHex(colorDePct(_e.porcentaje), _acento));

  Widget _filaPregunta(int k, {required VoidCallback alTocar, bool primera = false}) {
    final p = _e.pasos[k];
    final ok = _e.completa(p);
    final pts = _e.puntosDe(p) ?? 0;
    final foto = _e.fotos[p.clave];
    return InkWell(
      key: ValueKey('eq_fila_$k'),
      onTap: alTocar,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(border: primera ? null : Border(top: BorderSide(color: _linea))),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(shape: BoxShape.circle, color: ok ? _verdeBoton : null, border: ok ? null : Border.all(color: pal.claro(const Color(0xFFCBD5E1)), width: 2)),
              child: ok ? const Icon(Icons.check_rounded, size: 14, color: Colors.white) : null,
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(p.pregunta, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _tinta))),
            if (foto != null) ...[
              const SizedBox(width: 10),
              ClipRRect(borderRadius: BorderRadius.circular(9), child: Image.file(foto, width: 44, height: 44, fit: BoxFit.cover, cacheWidth: 132)),
            ],
            if (ok) ...[
              const SizedBox(width: 10),
              Text('$pts', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pts == 0 ? _rojo : (pts <= 5 ? _ambar : _tinta), fontFeatures: const [FontFeature.tabularFigures()])),
            ],
          ],
        ),
      ),
    );
  }

  Widget _lista(List<Widget> filas) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(16), border: Border.all(color: _linea)),
        child: Material(type: MaterialType.transparency, child: Column(children: filas)),
      );

  Widget _grupo(String t) => Padding(padding: const EdgeInsets.fromLTRB(2, 0, 2, 8), child: Text(t, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _suave)));

  Widget _revisar() {
    final fotos = _e.totalFotos;
    final n = _e.noAutorizados.length;
    final pct = _e.porcentaje;
    final flojas = _e.flojas;
    final secciones = _e.secciones;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
      children: [
        _h('Revisa y envía', sub: '$fotos ${fotos == 1 ? 'foto' : 'fotos'}${n > 0 ? ' · $n no autorizad${n == 1 ? 'o' : 'os'}' : ''}'),
        Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(18), border: Border.all(color: _linea)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text('$pct %', style: TextStyle(fontSize: 44, height: 1, fontWeight: FontWeight.w900, letterSpacing: -1.2, color: _colorPct, fontFeatures: const [FontFeature.tabularFigures()])),
                  const SizedBox(width: 10),
                  Expanded(child: Text('${_e.puntaje} de ${_e.maximo} puntos', style: TextStyle(fontSize: 14, color: _gris))),
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(value: (pct / 100).clamp(0.0, 1.0), minHeight: 8, color: _colorPct, backgroundColor: _linea),
              ),
            ],
          ),
        ),
        if (flojas.isNotEmpty) ...[
          _grupo('Para revisar'),
          _lista([for (final (x, k) in flojas.indexed) _filaPregunta(k, primera: x == 0, alTocar: () => _e.irA(k))]),
        ],
        _grupo('Por sección'),
        _lista([
          for (final (x, s) in secciones.indexed)
            InkWell(
              key: ValueKey('eq_seccion_$x'),
              onTap: () => _e.irA(s.desde),
              child: Container(
                constraints: const BoxConstraints(minHeight: 52),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(border: x == 0 ? null : Border(top: BorderSide(color: _linea))),
                child: Row(
                  children: [
                    Expanded(child: Text(s.seccion, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _tinta))),
                    const SizedBox(width: 10),
                    Text('${s.puntos} de ${s.n * 10}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                  ],
                ),
              ),
            ),
        ]),
        _rotulo('Observación final · opcional'),
        _CampoObs(key: const ValueKey('eq_final'), valor: _e.observacionFinal, alCambiar: _e.escribirFinal, pista: 'Algo más que notaste en el equipo', max: 5000, lineas: 3),
      ],
    );
  }

  Future<void> _indice() async {
    final ir = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: _suelo,
      builder: (hoja) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        minChildSize: 0.4,
        maxChildSize: 0.95,
        builder: (_, scroll) {
          final hijos = <Widget>[
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Todas las preguntas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta)),
                  Text('${_e.hechas} de ${_e.pasos.length} respondidas', style: TextStyle(fontSize: 13, color: _gris)),
                ],
              ),
            ),
          ];
          for (final s in _e.secciones) {
            hijos.add(_grupo(s.seccion));
            hijos.add(_lista([for (var k = s.desde; k < s.desde + s.n; k++) _filaPregunta(k, primera: k == s.desde, alTocar: () => Navigator.of(hoja).pop(k))]));
          }
          return ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: hijos);
        },
      ),
    );
    if (ir != null) _e.irA(ir);
  }

  // ── Enviar y listo ─────────────────────────────────────────

  Widget _ventanaEnvio() {
    final pct = (_e.enviandoAvance * 100).round();
    return Positioned.fill(
      child: ColoredBox(
        color: const Color(0x800F172A),
        child: Center(
          child: Container(
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.all(20),
            constraints: const BoxConstraints(maxWidth: 380),
            decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(18), boxShadow: const [BoxShadow(color: Color(0x4D0F172A), blurRadius: 40, offset: Offset(0, 18))]),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(_e.enviandoTitulo, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _tinta)),
                Padding(padding: const EdgeInsets.only(top: 2, bottom: 14), child: Text(_e.enviandoTexto, style: TextStyle(fontSize: 14, color: _suave))),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(value: _e.enviandoAvance, minHeight: 8, color: _verdeBoton, backgroundColor: _linea),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(child: Text(_e.enviandoDetalle, style: TextStyle(fontSize: 13, color: _gris, fontFeatures: const [FontFeature.tabularFigures()]))),
                    Text('$pct %', style: TextStyle(fontSize: 13, color: _gris, fontFeatures: const [FontFeature.tabularFigures()])),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _listo() {
    final r = _e.hecho ?? const <String, dynamic>{};
    final pct = aInt(r['pct']);
    final color = pal.oscuro(colorDeHex(aTexto(r['color']), _verde));
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.86, end: 1),
              duration: const Duration(milliseconds: 420),
              curve: const Cubic(0.23, 1, 0.32, 1),
              builder: (_, t, hijo) => Opacity(opacity: ((t - 0.86) / 0.14).clamp(0.0, 1.0), child: Transform.scale(scale: t, child: hijo)),
              child: Text('$pct %', textAlign: TextAlign.center, style: TextStyle(fontSize: 60, height: 1, fontWeight: FontWeight.w900, letterSpacing: -1.8, color: color, fontFeatures: const [FontFeature.tabularFigures()])),
            ),
            const SizedBox(height: 10),
            Center(child: Pastilla(aTexto(r['estado']), fondo: const Color(0xFFF1F5F9), letra: const Color(0xFF475569), grande: true)),
            const SizedBox(height: 12),
            Text('${aTexto(r['codigo'])} · ${aTexto(_e.equipo?['nombre'])}', textAlign: TextAlign.center, style: TextStyle(fontSize: 21, height: 1.25, fontWeight: FontWeight.w800, color: _tinta)),
            const SizedBox(height: 6),
            Text('Queda por confirmar por Dirección.${_e.conv > 0 ? ' El resumen quedó en el chat.' : ''}', textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, height: 1.35, color: _suave)),
            const SizedBox(height: 22),
            SizedBox(
              height: 50,
              child: FilledButton(
                key: const ValueKey('eq_listo'),
                onPressed: _terminar,
                style: FilledButton.styleFrom(backgroundColor: _azulBoton, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                child: const Text('Listo', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 50,
              child: OutlinedButton(
                key: const ValueKey('eq_otro'),
                onPressed: () {
                  _buscar.clear();
                  _e.otraAuditoria();
                },
                style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                child: const Text('Auditar otro equipo', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

InputDecoration _decoracion(String pista, {IconData? icono}) => InputDecoration(
      hintText: pista,
      counterText: '',
      isDense: true,
      filled: true,
      fillColor: _papel,
      prefixIcon: icono == null ? null : Icon(icono),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _linea)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _linea)),
    );

/// Cada pantalla entra deslizándose un poco desde el lado hacia donde se avanza, y sin animación si el teléfono la quitó.
class _Entra extends StatelessWidget {
  const _Entra({required super.key, required this.atras, required this.child});

  final bool atras;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 220),
      curve: const Cubic(0.23, 1, 0.32, 1),
      builder: (_, t, hijo) => Opacity(opacity: t, child: Transform.translate(offset: Offset((atras ? -14 : 14) * (1 - t), 0), child: hijo)),
      child: child,
    );
  }
}

/// Un puntaje: se encoge al apretarlo y al elegirlo toma el color de lo que dice.
class _BotonPuntos extends StatefulWidget {
  const _BotonPuntos({super.key, required this.puntos, required this.texto, required this.elegido, required this.alTocar});

  final int puntos;
  final String texto;
  final bool elegido;
  final VoidCallback alTocar;

  @override
  State<_BotonPuntos> createState() => _BotonPuntosState();
}

class _BotonPuntosState extends State<_BotonPuntos> {
  bool _abajo = false;

  Color get _color => switch (widget.puntos) {
        10 => const Color(0xFF15803D),
        8 => const Color(0xFF1D4ED8),
        5 => const Color(0xFFB45309),
        _ => const Color(0xFFB91C1C),
      };

  @override
  Widget build(BuildContext context) {
    final on = widget.elegido;
    return Semantics(
      button: true,
      selected: on,
      label: '${widget.puntos}, ${widget.texto}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _abajo = true),
        onTapUp: (_) => setState(() => _abajo = false),
        onTapCancel: () => setState(() => _abajo = false),
        onTap: widget.alTocar,
        child: AnimatedScale(
          scale: _abajo ? 0.95 : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            constraints: const BoxConstraints(minHeight: 72),
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
            decoration: BoxDecoration(color: on ? _color : _papel, borderRadius: BorderRadius.circular(16), border: Border.all(color: on ? _color : _linea, width: 2)),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${widget.puntos}', style: TextStyle(fontSize: 24, height: 1.1, fontWeight: FontWeight.w900, color: on ? Colors.white : _tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                  Text(widget.texto, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: on ? Colors.white : _suave)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Una frase de un toque.
class _Frase extends StatelessWidget {
  const _Frase({required this.texto, required this.elegida, required this.alTocar});

  final String texto;
  final bool elegida;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) => Material(
        color: elegida ? _azulBoton : _papel,
        borderRadius: BorderRadius.circular(21),
        child: InkWell(
          key: ValueKey('eq_frase_$texto'),
          borderRadius: BorderRadius.circular(21),
          onTap: alTocar,
          child: Container(
            constraints: const BoxConstraints(minHeight: 42),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(21), border: Border.all(color: elegida ? _azulBoton : pal.claro(const Color(0xFFCBD5E1)))),
            child: Text(texto, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: elegida ? Colors.white : _tinta)),
          ),
        ),
      );
}

/// La caja de una observación. Lo que le llega de fuera (una frase tocada) pisa lo escrito; lo que se teclea sube por
/// [alCambiar] y vuelve igual, sin mover el cursor.
class _CampoObs extends StatefulWidget {
  const _CampoObs({super.key, required this.valor, required this.alCambiar, this.pista = 'O escribe la tuya', this.max = 500, this.lineas = 2});

  final String valor;
  final ValueChanged<String> alCambiar;
  final String pista;
  final int max;
  final int lineas;

  @override
  State<_CampoObs> createState() => _CampoObsState();
}

class _CampoObsState extends State<_CampoObs> {
  late final _c = TextEditingController(text: widget.valor);

  @override
  void didUpdateWidget(_CampoObs antes) {
    super.didUpdateWidget(antes);
    if (widget.valor != _c.text) _c.text = widget.valor;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _c,
        minLines: widget.lineas,
        maxLines: 6,
        maxLength: widget.max,
        textCapitalization: TextCapitalization.sentences,
        onChanged: widget.alCambiar,
        decoration: _decoracion(widget.pista),
      );
}
