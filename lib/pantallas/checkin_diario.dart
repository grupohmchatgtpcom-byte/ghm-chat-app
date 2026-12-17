import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:provider/provider.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/checkin_diario_offline.dart';
import '../estado/app_estado.dart';
import '../estado/checkin_diario_estado.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/averias_del_chequeo.dart';
import '../ui/camara.dart';
import '../ui/checkin_piezas.dart' show BotonObservacionCheckin;
import '../ui/ficha_comun.dart';
import 'control_diario.dart';
import 'visor_imagenes.dart';

// «Check-in diario» del vehículo, del ⊞ (app 0.9.14, 31 oct 2026), como la pantalla del chat web
// (`chat/checkin_diario.blade.php`): elegir el carro (con buscador y la marca «Hecho hoy»), UNA pregunta por pantalla
// con sus opciones grandes (si no lleva foto, elegir avanza sola), la foto con la cámara DE LA APP (con la del teléfono,
// Android puede cerrar la app y la foto se pierde), revisar tocando una fila para volver a esa pregunta, y enviar.
//
// Desde la 0.9.43 (18 nov 2026), «Revisa y envía» lleva «¿Viste alguna avería?» (`ui/averias_del_chequeo.dart`) si el
// servidor las tiene; «Listo» dice cuántas quedaron reportadas.

Color get _suelo => pal.pantalla(pal.superficie);
Color get _papel => pal.tarjeta;
Color get _tinta => pal.tinta;
Color get _tinta2 => pal.oscuro(const Color(0xFF334155));
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));
Color get _acento => pal.oscuro(const Color(0xFF1D4ED8));
Color get _acentoVelo => pal.claro(const Color(0xFFDBEAFE));
Color get _rojo => pal.oscuro(const Color(0xFFB91C1C));
Color get _rojoVelo => pal.claro(const Color(0xFFFEE2E2));
Color get _verde => pal.oscuro(const Color(0xFF15803D));
Color get _verdeVelo => pal.claro(const Color(0xFFDCFCE7));
Color get _ambar => pal.oscuro(const Color(0xFFB45309));
Color get _ambarVelo => pal.claro(const Color(0xFFFEF3C7));

// El FONDO de los botones llenos, con su letra blanca: fijo, de día y de noche. `pal.oscuro` aclara el color para que
// se lea como LETRA sobre lo oscuro, y como fondo dejaba el blanco de «Seguir», «Enviar el check-in» y «Listo» casi
// sin contraste de noche (lo vio la revisión de las averías, 18 nov 2026).
const _botonAzul = Color(0xFF1D4ED8);
const _botonVerde = Color(0xFF15803D);

/// Abre la herramienta. Devuelve el aviso para el chat, o null si se cerró sin enviar.
Future<String?> abrirCheckinDiario(BuildContext context, {required Api api, int conv = 0, AlmacenLocal? local, int? miId}) {
  AppEstado? app;
  try {
    app = Provider.of<AppEstado?>(context, listen: false);
  } catch (_) {}
  final uid = miId ?? app?.arranque?.usuarioId ?? 0;
  return Navigator.of(context).push<String>(
    MaterialPageRoute<String>(
      builder: (_) => CheckinDiarioPantalla(
        estado: CheckinDiarioEstado(api, conv: conv, local: local ?? app?.local, miId: uid),
      ),
    ),
  );
}

class CheckinDiarioPantalla extends StatefulWidget {
  const CheckinDiarioPantalla({super.key, required this.estado});

  final CheckinDiarioEstado estado;

  @override
  State<CheckinDiarioPantalla> createState() => _CheckinDiarioPantallaState();
}

class _CheckinDiarioPantallaState extends State<CheckinDiarioPantalla> {
  // UNA vez (18 nov 2026, como las demás herramientas en 9acdb56): el builder de la ruta vuelve a correr cuando se
  // reconstruye el Navigator (Apariencia rehace el MaterialApp, p. ej. con el modo noche automático) y trae un estado
  // nuevo, sin abrir. Leído de `widget` en cada build, la pantalla pasaba a ese y se perdía lo respondido.
  late final CheckinDiarioEstado _e = widget.estado;
  final _buscar = TextEditingController();
  final _respuesta = TextEditingController();
  final _observacion = TextEditingController();
  Timer? _avanza;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    if (_e.miId > 0) {
      unawaited(ColaCheckinDiarioOffline.instancia.cargar(_e.miId, local: _e.local));
    }
    _e.abrir();
  }

  @override
  void dispose() {
    _avanza?.cancel();
    _pieCalmo?.cancel();
    _e.removeListener(_alCambiar);
    _e.cerrar();
    _buscar.dispose();
    _respuesta.dispose();
    _observacion.dispose();
    super.dispose();
  }

  int _pasoMostrado = -1;

  void _alCambiar() {
    if (!mounted) return;
    // Al llegar a una pregunta escrita, la casilla con lo que ya se respondió.
    if (_e.paso != _pasoMostrado) {
      _pasoMostrado = _e.paso;
      final p = _e.pregunta;
      if (p != null) _respuesta.text = _e.respuestas[p.id] ?? '';
      // Al volver a «Revisa y envía», ninguna avería entra otra vez con movimiento.
      _recien = null;
    }
    setState(() {});
  }

  void _aviso(String t, {bool mal = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t), behavior: SnackBarBehavior.floating, backgroundColor: mal ? const Color(0xFF991B1B) : null));
  }

  void _siguiente() {
    FocusScope.of(context).unfocus();
    _avanza?.cancel();
    if (_e.paso == _e.pasoRevisar) {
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
      // Una avería mal (un 422 con `averia`): se reabre esa, con lo que dijo el servidor arriba.
      final a = _e.tomarAveriaPorReabrir();
      if (a != null) {
        await _abrirAveria(a, error: error);
        return;
      }
      _aviso(error, mal: true);
    } else {
      HapticFeedback.lightImpact();
    }
  }

  // ── Las averías (0.9.43) ───────────────────────────────────

  /// La que se acaba de agregar: es la que entra con movimiento en la lista.
  AveriaChequeo? _recien;

  /// «Reportar una avería» o la de una respuesta mala.
  Future<void> _reportar(PreguntaCheckin? de) async {
    if (_e.enviando) return;
    final antes = _e.averias.length;
    final guardada = await abrirEditorAveria(context, estado: _e, de: de);
    _calmarPie();
    if (!mounted || !guardada) return;
    setState(() => _recien = _e.averias.length > antes ? _e.averias.last : null);
    _aviso('Avería agregada: se reporta al enviar el check-in.');
  }

  /// Abrir una de la lista para cambiarla: el editor la guarda por identidad, no por el lugar que tenía.
  Future<void> _abrirAveria(AveriaChequeo a, {String? error}) async {
    _recien = null;
    await abrirEditorAveria(context, estado: _e, editando: a, error: error);
    _calmarPie();
  }

  /// La pregunta de antes de quitar una avería está abierta: un doble toque en la ✕ no abre otra ni quita dos.
  bool _preguntando = false;

  /// Quitarla pregunta antes, como la web (`confirm` de `quitarAveria`): se pierden lo escrito y sus fotos, y no hay
  /// «Deshacer» (devolverla a su lugar de antes podía dejar al editor guardando encima de otra).
  Future<void> _quitarAveria(AveriaChequeo a) async {
    if (_preguntando || _e.enviando) return;
    _preguntando = true;
    final si = await showDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(
            content: const Text('¿Quitar esta avería? Se pierden lo escrito y sus fotos.'),
            actions: [
              TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancelar')),
              FilledButton(
                key: const ValueKey('cd_averia_quitar_si'),
                onPressed: () => Navigator.of(d).pop(true),
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB91C1C)),
                child: const Text('Quitar'),
              ),
            ],
          ),
        ) ??
        false;
    _preguntando = false;
    if (!si || !mounted) return;
    if (_e.quitarAveria(a)) HapticFeedback.lightImpact();
  }

  /// Al volver del editor, el botón de abajo no escucha un momento: el segundo toque de un doble toque en «Guardar»
  /// caería, durante la transición de cierre, en «Enviar el check-in», que ocupa la misma caja.
  Timer? _pieCalmo;
  void _calmarPie() {
    _pieCalmo?.cancel();
    _pieCalmo = Timer(const Duration(milliseconds: 450), () => _pieCalmo = null);
  }

  Future<void> _foto(PreguntaCheckin p) async {
    final x = await pedirFoto(context, ImageSource.camera, lado: 1600, calidad: 82);
    if (x == null || !mounted) return;
    final f = File(x.path);
    if (await f.length() > _e.bytes) {
      _aviso('La foto pasa de ${(_e.bytes / 1000000).round()} MB: tómala otra vez.', mal: true);
      return;
    }
    _e.ponerFoto(p, f);
  }

  /// Elegir una opción: si la pregunta no lleva foto, avanza sola (como la web), con un respiro para ver lo elegido.
  void _elegir(PreguntaCheckin p, String t) {
    HapticFeedback.selectionClick();
    _e.responder(p, t);
    _avanza?.cancel();
    if (!p.conFoto) {
      _avanza = Timer(const Duration(milliseconds: 260), () {
        if (mounted && _e.pregunta?.id == p.id) _siguiente();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cargado = !_e.cargando && _e.error == null && (_e.vehiculos.isNotEmpty || _e.preguntas.isNotEmpty);
    return PopScope(
      canPop: !_e.enviando && (_e.paso <= 0 || _e.enviado != null),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_e.enviando) _e.atras();
      },
      child: Scaffold(
        backgroundColor: _suelo,
        // El pie va abajo del Scaffold y no dentro del cuerpo: así los avisos flotantes salen POR ENCIMA de él (dentro del
        // cuerpo tapaban «Enviar el check-in»). Sube con el teclado, como antes.
        bottomNavigationBar: cargado && _e.enviado == null && _e.paso > 0 ? _pie() : null,
        body: SafeArea(
          child: _e.cargando || (!cargado && _e.error == null)
              ? (_e.cargando ? const CargandoFicha() : _vacio())
              : _e.error != null
                  ? Column(children: [
                      Align(alignment: Alignment.centerLeft, child: IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.close_rounded))),
                      Expanded(child: CargandoFicha(error: _e.error, alReintentar: _e.abrir)),
                    ])
                  : _e.enviado != null
                      ? _listo()
                      : Column(
                          children: [
                            _cabecera(),
                            Expanded(child: _cuerpo()),
                          ],
                        ),
        ),
      ),
    );
  }

  Widget _vacio() => Column(children: [
        Align(alignment: Alignment.centerLeft, child: IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.close_rounded))),
        Expanded(child: Center(child: Padding(padding: const EdgeInsets.all(28), child: Text('No hay vehículos activos o la plantilla no tiene preguntas.', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: _gris))))),
      ]);

  Widget _cabecera() {
    final n = _e.preguntas.length;
    final p = _e.pregunta;
    final titulo = _e.paso == 0 ? '¿Qué vehículo revisas?' : (p != null ? 'Pregunta ${_e.paso} de $n' : 'Revisa y envía');
    final v = _e.vehiculo;
    return Container(
      color: _papel,
      padding: const EdgeInsets.fromLTRB(4, 4, 14, 12),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: _e.paso == 0 ? 'Cerrar' : 'Atrás',
                // Apagada mientras sale el envío: con varios toques se llegaba al carro y se cerraba con el envío en vuelo.
                onPressed: _e.enviando
                    ? null
                    : () {
                        if (!_e.atras()) Navigator.of(context).maybePop();
                      },
                icon: Icon(_e.paso == 0 ? Icons.close_rounded : Icons.arrow_back_rounded, color: _tinta),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta)),
                    Text(v == null ? 'Check-in diario del vehículo' : '${aTexto(v['nombre'])}${aTexto(v['placa']).isEmpty ? '' : ' · ${aTexto(v['placa'])}'}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: _gris)),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              BotonObservacionCheckin(api: _e.api, conv: _e.conv),
            ],
          ),
          if (_e.paso > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 0, 0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(value: _e.paso / _e.pasoRevisar, minHeight: 4, color: _acento, backgroundColor: _linea),
              ),
            ),
        ],
      ),
    );
  }

  Widget _cuerpo() {
    if (_e.paso == 0) return _vehiculos();
    final p = _e.pregunta;
    if (p != null) return _pregunta(p);
    return _revisar();
  }

  /// El pie: en `bottomNavigationBar`, con el margen de abajo del teléfono y, con el teclado abierto, encima de él.
  Widget _pie() {
    final revisar = _e.paso == _e.pasoRevisar;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Material(
        color: _papel,
        elevation: 8,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: SizedBox(
              height: 52,
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey('cd_seguir'),
                onPressed: _e.enviando
                    ? null
                    : () {
                        if (_pieCalmo == null) _siguiente();
                      },
                // Mientras sale, el botón conserva su color: el blanco del círculo y de cuánto va se leen sobre él.
                style: FilledButton.styleFrom(
                  backgroundColor: revisar ? _botonVerde : _botonAzul,
                  disabledBackgroundColor: (revisar ? _botonVerde : _botonAzul).withValues(alpha: 0.8),
                  disabledForegroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: _e.enviando
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)),
                          // Con las fotos de las averías el envío puede tardar: cuánto va, como «Subiendo las fotos…» de la web.
                          if (_e.progreso > 0 && _e.progreso < 1)
                            Flexible(
                              child: Padding(
                                padding: const EdgeInsets.only(left: 12),
                                child: Text('Subiendo las fotos… ${(_e.progreso * 100).floor()} %',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
                              ),
                            ),
                        ],
                      )
                    : Text(revisar ? 'Enviar el check-in' : 'Seguir', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── El carro ───────────────────────────────────────────────

  bool _subiendoCola = false;

  Future<void> _sincronizarCola() async {
    if (_subiendoCola || _e.miId <= 0) return;
    setState(() => _subiendoCola = true);
    try {
      final n = await ColaCheckinDiarioOffline.instancia.sincronizar(_e.api, _e.miId, local: _e.local);
      if (!mounted) return;
      if (n > 0) {
        _aviso(n == 1 ? '✅ 1 check-in subido al sistema.' : '✅ $n check-ins subidos al sistema.');
        await _e.abrir();
      } else {
        final rem = ColaCheckinDiarioOffline.instancia.pendientesDe(_e.miId);
        if (rem.isNotEmpty) {
          _aviso(rem.first.ultimoError ?? 'Sin conexión: siguen en cola para subir.', mal: rem.first.ultimoError != null);
        }
      }
    } finally {
      if (mounted) setState(() => _subiendoCola = false);
    }
  }

  Widget _vehiculos() {
    final q = _buscar.text.trim().toLowerCase();
    final lista = _e.vehiculos.where((v) => q.isEmpty || '${aTexto(v['nombre'])} ${aTexto(v['placa'])} ${aTexto(v['detalle'])}'.toLowerCase().contains(q)).toList();
    return Column(
      children: [
        if (_e.miId > 0)
          ValueListenableBuilder<int>(
            valueListenable: ColaCheckinDiarioOffline.instancia.cambios,
            builder: (context, _, __) {
              final cola = ColaCheckinDiarioOffline.instancia.pendientesDe(_e.miId);
              if (cola.isEmpty) return const SizedBox.shrink();
              return Container(
                key: const ValueKey('cd_cola_offline'),
                margin: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                decoration: BoxDecoration(
                  color: _ambarVelo,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _ambar.withValues(alpha: 0.45)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.cloud_upload_outlined, size: 19, color: _ambar),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        cola.length == 1
                            ? '1 check-in pendiente por subir (${cola.first.vehiculoNombre})'
                            : '${cola.length} check-ins pendientes por subir',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _ambar),
                      ),
                    ),
                    TextButton(
                      key: const ValueKey('cd_cola_subir'),
                      onPressed: _subiendoCola ? null : _sincronizarCola,
                      child: Text(_subiendoCola ? 'Subiendo…' : 'Subir ahora'),
                    ),
                  ],
                ),
              );
            },
          ),
        if (_e.vehiculos.length > 5)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            child: TextField(
              key: const ValueKey('cd_buscar'),
              controller: _buscar,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: 'Buscar por marca, modelo o placa',
                isDense: true,
                filled: true,
                fillColor: _papel,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _linea)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _linea)),
              ),
            ),
          ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
            itemCount: lista.length + (_e.ofreceAviso ? 1 : 0),
            itemBuilder: (_, i) {
              if (i == lista.length) return _botonAviso();
              final v = lista[i];
              final aviso = _e.avisoVivo(v);
              final hoy = v['hoy'] is Map ? aMapa(v['hoy']) : null;
              final alertas = aInt(hoy?['alertas']);
              // Las averías de ese chequeo (`hoy.averias`, 18 nov 2026, como la web): con alguna, «Hecho hoy» no es «todo bien».
              final averiasHoy = aInt(hoy?['averias']);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: _papel,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    key: ValueKey('cd_vehiculo_${aInt(v['id'])}'),
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => _e.elegirVehiculo(v),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: _linea)),
                      child: Row(
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: _acentoVelo, borderRadius: BorderRadius.circular(13)),
                            child: const Text('🚐', style: TextStyle(fontSize: 22)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(aTexto(v['nombre']), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _tinta)),
                                    if (aTexto(v['placa']).isNotEmpty)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(color: _acentoVelo, borderRadius: BorderRadius.circular(6)),
                                        child: Text(aTexto(v['placa']), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.7, color: _acento)),
                                      ),
                                  ],
                                ),
                                if (aTexto(v['detalle']).isNotEmpty) Text(aTexto(v['detalle']), style: TextStyle(fontSize: 13, color: _gris)),
                                if (hoy != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      '${alertas > 0 ? '⚠️ $alertas por revisar' : (averiasHoy > 0 ? '🔧 Hecho hoy' : '✅ Hecho hoy')} · ${aTexto(hoy['hora'])}${aTexto(hoy['por']).isEmpty ? '' : ' · ${aTexto(hoy['por'])}'}',
                                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: alertas > 0 ? _rojo : (averiasHoy > 0 ? _ambar : _verde)),
                                    ),
                                  )
                                else if (_e.conControl)
                                  // El control diario (0.9.31): lo que pasa hoy con un carro sin chequeo.
                                  Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: switch (aviso) {
                                      'pendiente' => _chip('⚠ Aviso por aprobar', _ambarVelo, _ambar, ValueKey('cd_chip_${aInt(v['id'])}')),
                                      'aprobado' => _chip('Justificado hoy', _acentoVelo, _acento, ValueKey('cd_chip_${aInt(v['id'])}')),
                                      _ => _chip('Pendiente hoy', _suelo, _gris, ValueKey('cd_chip_${aInt(v['id'])}')),
                                    },
                                  ),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded, color: _gris),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _chip(String t, Color fondo, Color letra, Key key) => Align(
        alignment: Alignment.centerLeft,
        child: Container(
          key: key,
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(20), border: Border.all(color: _linea)),
          child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: letra)),
        ),
      );

  /// «⚠ No se le pudo hacer a un carro»: el aviso de hoy, que queda por aprobar (0.9.31).
  Widget _botonAviso() => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: OutlinedButton(
          key: const ValueKey('cd_no_se_pudo'),
          onPressed: _avisar,
          style: OutlinedButton.styleFrom(
            foregroundColor: _ambar,
            side: BorderSide(color: _ambar.withValues(alpha: 0.45), width: 1.5),
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          child: const Text('⚠ No se le pudo hacer a un carro', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        ),
      );

  Future<void> _avisar() async {
    final msg = await abrirAvisoNoSePudo(
      context,
      api: _e.api,
      fecha: _e.hoy,
      motivos: _e.motivos.isEmpty ? motivosDeAvisoDeLaApp : _e.motivos,
      vehiculos: _e.sinHacerHoy,
      conv: _e.conv,
    );
    if (msg == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
    await _e.abrir();
  }

  // ── Una pregunta ───────────────────────────────────────────

  Widget _pregunta(PreguntaCheckin p) {
    final r = _e.respuestas[p.id];
    final foto = _e.fotos[p.id];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
      children: [
        Text(p.texto, style: TextStyle(fontSize: 24, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: _tinta)),
        if (!p.obligatoria && !p.soloFoto) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Opcional', style: TextStyle(fontSize: 13, color: _gris))),
        const SizedBox(height: 16),
        if (p.tipo == 'opciones')
          for (final o in p.opciones)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _Opcion(texto: o.t, mal: o.mal, elegida: r == o.t, alTocar: () => _elegir(p, o.t)),
            )
        else if (p.tipo == 'texto' || p.tipo == 'numero')
          TextField(
            key: ValueKey('cd_respuesta_${p.id}'),
            controller: _respuesta,
            autofocus: !p.conFoto,
            keyboardType: p.tipo == 'numero' ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
            textCapitalization: TextCapitalization.sentences,
            maxLength: p.tipo == 'texto' ? 500 : 20,
            minLines: p.tipo == 'texto' ? 2 : 1,
            maxLines: p.tipo == 'texto' ? 5 : 1,
            onChanged: (v) => _e.responder(p, v),
            style: TextStyle(fontSize: p.tipo == 'numero' ? 24 : 17, fontWeight: p.tipo == 'numero' ? FontWeight.w800 : FontWeight.w500, color: _tinta),
            decoration: InputDecoration(
              hintText: p.tipo == 'numero' ? '0' : 'Escribe aquí',
              counterText: '',
              filled: true,
              fillColor: _papel,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: _linea)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: _linea)),
            ),
          ),
        if (p.conFoto || p.soloFoto) ...[
          const SizedBox(height: 14),
          if (foto == null)
            Material(
              color: _acentoVelo,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                key: ValueKey('cd_foto_${p.id}'),
                borderRadius: BorderRadius.circular(18),
                onTap: () => _foto(p),
                child: SizedBox(
                  height: 140,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.photo_camera_outlined, size: 36, color: _acento),
                      const SizedBox(height: 8),
                      Text(p.conFoto ? 'Tomar la foto (obligatoria)' : 'Tomar la foto', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _acento)),
                    ],
                  ),
                ),
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GestureDetector(
                  onTap: () => verImagenes(context, [FileImage(foto)], titulo: p.texto),
                  child: ClipRRect(borderRadius: BorderRadius.circular(18), child: AspectRatio(aspectRatio: 4 / 3, child: Image.file(foto, fit: BoxFit.cover))),
                ),
                TextButton.icon(onPressed: () => _foto(p), icon: const Icon(Icons.refresh_rounded), label: const Text('Repetir la foto')),
              ],
            ),
        ],
      ],
    );
  }

  // ── Revisar ────────────────────────────────────────────────

  Widget _revisar() {
    final alertas = _e.alertas;
    // Sin respuestas malas pero con averías, tampoco es «Todo en orden» (18 nov 2026, como la web): en ámbar, o en rojo si
    // alguna no deja salir el carro.
    final nAv = _e.conAverias ? _e.averias.length : 0;
    final grave = _e.urgenciaMasGrave == 'parado';
    final (fondo, letra, franja) = alertas > 0
        ? (_rojoVelo, _rojo, '⚠️ ${alertas == 1 ? 'Hay 1 cosa por revisar' : 'Hay $alertas cosas por revisar'}')
        : nAv > 0
            ? (grave ? _rojoVelo : _ambarVelo, grave ? _rojo : _ambar, '🔧 $nAv ${nAv == 1 ? 'avería por reportar' : 'averías por reportar'}')
            : (_verdeVelo, _verde, '✅ Todo en orden');
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Container(
          key: const ValueKey('cd_franja'),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(14)),
          child: Text(franja, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: letra)),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(18), border: Border.all(color: _linea)),
          child: Column(
            children: [
              for (var i = 0; i < _e.preguntas.length; i++) _filaRevisar(i),
            ],
          ),
        ),
        // Las averías (0.9.43), entre lo respondido y la observación, como la web. Sin `averias` en el inicio, nada.
        if (_e.conAverias)
          SeccionAverias(
            estado: _e,
            recien: _recien,
            alReportar: _reportar,
            alAbrir: _abrirAveria,
            alQuitar: _quitarAveria,
          ),
        SizedBox(height: _e.conAverias ? 22 : 14),
        Text('Observación', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _tinta2)),
        const SizedBox(height: 6),
        TextField(
          key: const ValueKey('cd_observacion'),
          controller: _observacion,
          minLines: 2,
          maxLines: 5,
          maxLength: 1000,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (v) => _e.observacion = v,
          decoration: InputDecoration(
            hintText: 'Opcional · algo que deban saber',
            counterText: '',
            filled: true,
            fillColor: _papel,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _linea)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _linea)),
          ),
        ),
      ],
    );
  }

  Widget _filaRevisar(int i) {
    final p = _e.preguntas[i];
    final r = (_e.respuestas[p.id] ?? '').trim();
    final mal = _e.esMala(p);
    final foto = _e.fotos[p.id];
    final texto = p.soloFoto ? (foto != null ? 'Foto' : '—') : (r.isEmpty ? '—' : r);
    return InkWell(
      key: ValueKey('cd_fila_$i'),
      onTap: () => _e.irA(i + 1),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: _linea))),
        child: Row(
          children: [
            if (foto != null) ...[
              ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.file(foto, width: 40, height: 40, fit: BoxFit.cover, cacheWidth: 120)),
              const SizedBox(width: 10),
            ],
            Expanded(child: Text(p.texto, style: TextStyle(fontSize: 14, color: _tinta2))),
            const SizedBox(width: 8),
            Flexible(
              child: Text('${mal ? '⚠️ ' : ''}$texto',
                  textAlign: TextAlign.right, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: mal ? _rojo : _tinta)),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: _gris),
          ],
        ),
      ),
    );
  }

  // ── Listo ──────────────────────────────────────────────────

  Widget _listo() {
    final encolado = aBool(_e.enviado?['_encolado_offline']);
    final alertas = aInt(_e.enviado?['alertas']);
    // Con averías reportadas tampoco es «Todo en orden» (como la web): el icono de alerta, en ámbar, o en rojo si alguna no
    // deja salir el carro (o si hay respuestas malas, como siempre).
    final averias = _e.averiasReportadas;
    final conAlgo = alertas > 0 || averias > 0;
    final rojo = alertas > 0 || (averias > 0 && _e.urgenciaMasGrave == 'parado');
    final fondoIcono = encolado ? _ambarVelo : (!conAlgo ? _verdeVelo : (rojo ? _rojoVelo : _ambarVelo));
    final colorIcono = encolado ? _ambar : (!conAlgo ? _verde : (rojo ? _rojo : _ambar));
    // Centrado; pero con las averías y la letra grande del teléfono puede no caber, y entonces se desliza.
    return LayoutBuilder(
      builder: (context, caja) => SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: (caja.maxHeight - 48).clamp(0.0, double.infinity)),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 88,
                  height: 88,
                  key: const ValueKey('cd_listo_icono'),
                  decoration: BoxDecoration(color: fondoIcono, shape: BoxShape.circle),
                  child: Icon(
                    encolado ? Icons.schedule_send_rounded : (conAlgo ? Icons.report_gmailerrorred_rounded : Icons.check_rounded),
                    size: 50,
                    color: colorIcono,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(_e.mensaje, textAlign: TextAlign.center, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: _tinta)),
              const SizedBox(height: 8),
              if (encolado)
                Text(
                  'Las fotos y respuestas quedaron seguras en este teléfono.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, color: _gris),
                )
              else if (alertas > 0 || averias == 0)
                Text(alertas > 0 ? (alertas == 1 ? 'Quedó 1 cosa por revisar.' : 'Quedaron $alertas cosas por revisar.') : 'Todo en orden.',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: alertas > 0 ? _rojo : _gris)),
              if (averias > 0) _averiasListas(averias),
              const SizedBox(height: 26),
              SizedBox(
                height: 52,
                child: FilledButton(
                  key: const ValueKey('cd_listo'),
                  onPressed: () => Navigator.of(context).pop(_e.mensaje),
                  style: FilledButton.styleFrom(backgroundColor: _botonVerde, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                  child: const Text('Listo', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Cuántas averías quedaron reportadas (la cifra es la del servidor) y dónde las siguen, con el tono de la más grave de
  /// las que se mandaron: rojo si alguna no deja salir el carro, ámbar si hay una urgente.
  Widget _averiasListas(int n) {
    final t = tonoDeUrgencia(_e.urgenciaMasGrave);
    return Container(
      key: const ValueKey('cd_listo_averias'),
      margin: const EdgeInsets.only(top: 18),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: t.fondo, borderRadius: BorderRadius.circular(16), border: Border.all(color: t.borde)),
      child: Row(
        children: [
          Icon(Icons.build_rounded, color: t.letra),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(n == 1 ? '1 avería reportada' : '$n averías reportadas', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: t.letra)),
                Text(n == 1 ? 'La siguen en Control de vehículos hasta que quede reparada.' : 'Las siguen en Control de vehículos hasta que queden reparadas.',
                    style: TextStyle(fontSize: 13, height: 1.35, color: _tinta2)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Una opción grande. La que es un problema, en rojo al elegirla.
class _Opcion extends StatelessWidget {
  const _Opcion({required this.texto, required this.mal, required this.elegida, required this.alTocar});

  final String texto;
  final bool mal;
  final bool elegida;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final color = mal ? _rojo : _acento;
    return Material(
      color: elegida ? (mal ? _rojoVelo : _acentoVelo) : _papel,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: ValueKey('cd_opcion_$texto'),
        borderRadius: BorderRadius.circular(16),
        onTap: alTocar,
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: elegida ? color : _linea, width: elegida ? 2 : 1)),
          child: Row(
            children: [
              Expanded(child: Text(texto, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: elegida ? color : _tinta))),
              if (elegida) Icon(mal ? Icons.warning_amber_rounded : Icons.check_circle_rounded, color: color),
            ],
          ),
        ),
      ),
    );
  }
}
