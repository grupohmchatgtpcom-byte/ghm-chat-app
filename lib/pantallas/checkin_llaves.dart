import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../estado/app_estado.dart';
import '../estado/checkin_equipos_estado.dart' show haceCuanto;
import '../estado/checkin_llaves_estado.dart';
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/checkin_llaves_comun.dart';
import '../ui/checkin_piezas.dart';
import '../ui/ficha_cambio_negociacion.dart' show colorDeHex;
import '../ui/ficha_comun.dart';
import 'juego_llaves.dart';
import 'visor_imagenes.dart';

// «Checkin de llaves» del ⊞ (app 0.9.35, 11 nov 2026), hermano de «Checkin de equipos»: se elige el juego y se revisa
// puerta por puerta (la foto de la puerta con su llave y cómo está), que pasa sola a la siguiente al completarse; luego se
// revisa y se envía. La foto, con la cámara DE LA APP y al tamaño de equipos (1280 px, calidad 40).

Color get _suelo => pal.pantalla(pal.superficie);
Color get _papel => pal.tarjeta;
Color get _tinta => pal.tinta;
Color get _suave => pal.oscuro(const Color(0xFF334155));
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));
Color get _acento => pal.oscuro(const Color(0xFF1D4ED8));
Color get _acentoVelo => pal.claro(const Color(0xFFDBEAFE));
Color get _ambarVelo => pal.claro(const Color(0xFFFEF3C7));
Color get _ambarTinta => pal.oscuro(const Color(0xFF92400E));

// De fondo de un botón con letra blanca: fijos, para que se lean de día y de noche.
const _azulBoton = Color(0xFF1D4ED8);
const _verdeBoton = Color(0xFF15803D);

/// Lo que achica equipos (`LADO_FOTO`, `CALIDAD_FOTO` de la web).
const _ladoFoto = 1280;
const _calidadFoto = 40;

/// Abre la herramienta. Devuelve el aviso para el chat («Checkin CLL-00012 enviado.», «Juego LLV-00007 registrado.»), o
/// null si se cerró sin hacer nada. Con [juego], entra directo a ese juego.
Future<String?> abrirCheckinLlaves(BuildContext context, {required Api api, int conv = 0, int juego = 0}) {
  final app = context.read<AppEstado?>();
  return Navigator.of(context).push<String>(MaterialPageRoute<String>(
    builder: (_) => CheckinLlavesHerramienta(estado: CheckinLlavesEstado(api, conv: conv, juegoInicial: juego, local: app?.local, miId: app?.arranque?.usuarioId ?? 0)),
  ));
}

class CheckinLlavesHerramienta extends StatefulWidget {
  const CheckinLlavesHerramienta({super.key, required this.estado});

  final CheckinLlavesEstado estado;

  @override
  State<CheckinLlavesHerramienta> createState() => _CheckinLlavesHerramientaState();
}

class _CheckinLlavesHerramientaState extends State<CheckinLlavesHerramienta> {
  // El estado se guarda UNA vez: el `builder` de la ruta vuelve a correr cuando se reconstruye el Navigator (al
  // cambiar la apariencia, p. ej. el modo noche automático) y trae un estado nuevo, sin abrir (18 nov 2026).
  late final CheckinLlavesEstado _e = widget.estado;
  final _buscar = TextEditingController();
  Timer? _avanza;

  /// El bloque de «¿Qué le pasa?» de cada puerta: al marcar Regular o Malo se baja hasta él.
  final _bloquesObs = <int, GlobalKey>{};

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
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  bool get _conPie => switch (_e.fase) {
        FaseLlaves.juegos => _e.puedeGestionar,
        FaseLlaves.listo => false,
        _ => true,
      };

  /// Por encima del botón de abajo: tapado, no se leería qué falta.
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
  bool get _sale => _e.cargando || _e.error != null || _e.fase == FaseLlaves.juegos || (_e.fase == FaseLlaves.inicio && _e.entradaDirecta);

  void _atras() {
    _avanza?.cancel();
    if (_e.enviando) return;
    if (_e.fase == FaseLlaves.listo || _sale || !_e.atras()) _cerrar();
  }

  /// Cierra la herramienta con el aviso de lo último que se hizo, si se hizo algo.
  void _cerrar() => Navigator.of(context).pop(_e.aviso);

  void _siguiente() {
    FocusScope.of(context).unfocus();
    _avanza?.cancel();
    if (_e.fase == FaseLlaves.revisar) {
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

  /// Regular o Malo: las frases y el campo salen debajo, a veces bajo el borde; se baja hasta ellos.
  void _mostrarObservacion(PuertaDelJuego p) {
    if (!_e.pideObservacion(p)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _bloquesObs[p.id]?.currentContext;
      if (c == null || !mounted) return;
      Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
    });
  }

  /// Completa, pasa sola: con un respiro para ver lo elegido, y más con la foto, para verla.
  void _avanzarSiCompleta(PuertaDelJuego p, {int ms = 260}) {
    if (!_e.completa(p)) return;
    _avanza?.cancel();
    _avanza = Timer(Duration(milliseconds: ms), () {
      if (mounted && identical(_e.puerta, p)) _siguiente();
    });
  }

  Future<void> _elegirJuego(Map<String, dynamic> j) async {
    final fallo = await _e.elegirJuego(aInt(j['id']));
    if (fallo != null && mounted) _aviso(fallo, mal: true);
  }

  Future<void> _continuar(PendienteLlaves x) async {
    final fallo = await _e.continuar(x);
    if (fallo != null && mounted) _aviso(fallo, mal: true);
  }

  Future<void> _descartar(PendienteLlaves x) async {
    final si = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Descartar este checkin?'),
        content: const Text('Se pierde lo que llevas, con sus fotos.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Conservarlo')),
          FilledButton(key: const ValueKey('ll_descartar_si'), onPressed: () => Navigator.of(d).pop(true), child: const Text('Descartar')),
        ],
      ),
    );
    if (si == true) await _e.descartar(x);
  }

  /// «Registrar juego de llaves»: con «Hacer el checkin ahora», se entra a él; con «Listo», se cierra con su aviso.
  Future<void> _registrarJuego() async {
    final r = await abrirJuegoLlaves(context, api: _e.api, conv: _e.conv);
    if (r == null || !mounted) return;
    if (!r.hacerCheckin) {
      _e.anotarAviso(r.aviso);
      _cerrar();
      return;
    }
    _buscar.clear();
    final fallo = await _e.revisarRegistrado(r.id, r.aviso);
    if (fallo != null && mounted) _aviso(fallo, mal: true);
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
        content: const Text('Se pierde lo que llevas de este checkin, con sus fotos.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Seguir con él')),
          FilledButton(key: const ValueKey('ll_de_cero_si'), onPressed: () => Navigator.of(d).pop(true), child: const Text('Empezar de cero')),
        ],
      ),
    );
    if (si == true) await _e.empezarDeCero();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _sale && !_e.enviando && _e.aviso == null,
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
                  Align(alignment: Alignment.centerLeft, child: IconButton(tooltip: 'Cerrar', onPressed: _cerrar, icon: const Icon(Icons.close_rounded))),
                  Expanded(child: CargandoFicha(error: _e.error, alReintentar: _e.abrir)),
                ])
              else
                Column(
                  children: [
                    _cabecera(),
                    if (_e.abriendo) const LinearProgressIndicator(minHeight: 2),
                    Expanded(child: _cuerpo()),
                    if (_conPie) _pie(),
                  ],
                ),
              if (_e.enviando) VentanaEnvioCheckin(titulo: _e.enviandoTitulo, texto: _e.enviandoTexto, detalle: _e.enviandoDetalle, avance: _e.enviandoAvance),
            ],
          ),
        ),
      ),
    );
  }

  // ── La cabecera y el pie ───────────────────────────────────

  Widget _cabecera() {
    final listo = _e.fase == FaseLlaves.listo;
    final j = _e.juego;
    final subtitulo = j == null || _e.fase == FaseLlaves.juegos ? '' : [aTexto(j['ubicacion']), aTexto(j['codigo'])].where((t) => t.isNotEmpty).join(' · ');
    final primero = _e.fase == FaseLlaves.juegos || (_e.fase == FaseLlaves.inicio && _e.entradaDirecta);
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
                    Text(listo ? 'Checkin enviado' : 'Checkin de llaves', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta)),
                    if (subtitulo.isNotEmpty) Text(subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: _gris)),
                  ],
                ),
              ),
              if (!listo) ...[const SizedBox(width: 6), BotonObservacionCheckin(api: _e.api, conv: _e.conv, soloIcono: _e.enCheckin)],
              if (_e.enCheckin) ...[const SizedBox(width: 8), _botonCuenta()],
            ],
          ),
          if (_e.enCheckin) Padding(padding: const EdgeInsets.fromLTRB(12, 8, 0, 0), child: _avance()),
        ],
      ),
    );
  }

  Widget _botonCuenta() => Semantics(
        button: true,
        label: 'Ver todas las puertas: ${_e.hechas} de ${_e.puertas.length} listas',
        child: Material(
          color: pal.claro(const Color(0xFFF1F5F9)),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            key: const ValueKey('ll_cuenta'),
            borderRadius: BorderRadius.circular(12),
            onTap: _indice,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.door_front_door_outlined, size: 16, color: _tinta),
                  const SizedBox(width: 6),
                  Text('${_e.hechas}/${_e.puertas.length}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                ],
              ),
            ),
          ),
        ),
      );

  /// El avance: un tramo por puerta, que se llena al tenerla lista; la que está en pantalla, a medias.
  Widget _avance() => Row(
        children: [
          for (final (k, p) in _e.puertas.indexed) ...[
            if (k > 0) const SizedBox(width: 4),
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                height: 5,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  color: _e.completa(p) ? _tinta : (_e.fase == FaseLlaves.puerta && k == _e.i ? _tinta.withValues(alpha: 0.3) : _linea),
                ),
              ),
            ),
          ],
        ],
      );

  Widget _pie() {
    if (_e.fase == FaseLlaves.juegos) {
      return botonDePieCheckin(
        key: const ValueKey('ll_registrar'),
        texto: 'Registrar juego de llaves',
        icono: Icons.add_rounded,
        color: _azulBoton,
        alTocar: _e.abriendo ? null : _registrarJuego,
      );
    }
    final f = _e.fase;
    final p = _e.puerta;
    final revisar = f == FaseLlaves.revisar;
    final texto = switch (f) {
      FaseLlaves.inicio => _e.medias != null ? 'Seguir donde ibas' : 'Empezar el checkin',
      FaseLlaves.revisar => 'Enviar checkin',
      _ => _e.i < _e.puertas.length - 1 ? 'Siguiente puerta' : 'Revisar y enviar',
    };
    return Material(
      color: _papel,
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: SizedBox(
          height: 54,
          width: double.infinity,
          child: FilledButton(
            key: const ValueKey('ll_seguir'),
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
                if (!revisar && f != FaseLlaves.inicio) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.chevron_right_rounded, size: 22)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _cuerpo() {
    final f = _e.fase;
    final p = _e.puerta;
    return EntraCheckin(
      key: ValueKey(f == FaseLlaves.puerta ? 'p${_e.i}' : f.name),
      atras: _e.haciaAtras,
      child: switch (f) {
        FaseLlaves.juegos => _juegos(),
        FaseLlaves.inicio => _inicio(),
        FaseLlaves.puerta => p == null ? const SizedBox.shrink() : _puerta(p),
        FaseLlaves.revisar => _revisar(),
        FaseLlaves.listo => _listo(),
      },
    );
  }

  // ── Los juegos ─────────────────────────────────────────────

  Widget _h(String t, {String? sub}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t, style: TextStyle(fontSize: 22, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: _tinta)),
            if (sub != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(sub, style: TextStyle(fontSize: 14, height: 1.35, color: _gris))),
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

  /// Sin ningún juego: la llave grande y cómo empezar.
  Widget _sinJuegos() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 48, 16, 24),
        child: Column(
          children: [
            Container(
              width: 88,
              height: 88,
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, color: _ambarVelo),
              child: const Text('🔑', style: TextStyle(fontSize: 40)),
            ),
            const SizedBox(height: 18),
            Text('Todavía no hay juegos de llaves', textAlign: TextAlign.center, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: _tinta)),
            const SizedBox(height: 6),
            Text(
              _e.puedeGestionar
                  ? 'Registra el primero con el botón de abajo: dónde están, cuántas llaves tiene y qué puertas abre.'
                  : 'Cuando registren uno, sale aquí para revisarlo.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14.5, height: 1.4, color: _gris),
            ),
          ],
        ),
      );

  Widget _tarjetaPendiente(PendienteLlaves x) {
    final j = x.juego;
    final avance = x.total > 0 ? (x.hechas / x.total).clamp(0.0, 1.0) : 0.0;
    final cuenta = x.hechas > 0 ? '${x.hechas} de ${x.total} ${x.total == 1 ? 'puerta lista' : 'puertas listas'}' : 'Recién empezado';
    return Container(
      key: ValueKey('ll_pendiente_${x.juegoId}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(16), border: Border.all(color: _linea)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              FotoJuegoLlaves(foto: aTexto(j['foto']), lado: 48, radio: 12),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(aTexto(j['ubicacion']), style: TextStyle(fontSize: 16, height: 1.25, fontWeight: FontWeight.w800, color: _tinta)),
                    if (aTexto(j['direccion']).isNotEmpty) Text(aTexto(j['direccion']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: _gris)),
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
                child: SizedBox(height: 46, child: OutlinedButton(key: ValueKey('ll_descartar_${x.juegoId}'), onPressed: () => _descartar(x), child: const Text('Descartar'))),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 46,
                  child: FilledButton(
                    key: ValueKey('ll_continuar_${x.juegoId}'),
                    onPressed: _e.abriendo ? null : () => _continuar(x),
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
    final n = _e.pendientes.length;
    if (n == 0) return const [];
    return [
      _h(n == 1 ? 'Tienes un checkin sin terminar' : 'Tienes $n checkins sin terminar', sub: 'Síguelo donde ibas o empieza uno nuevo más abajo.'),
      for (final x in _e.pendientes) _tarjetaPendiente(x),
      const SizedBox(height: 12),
    ];
  }

  Widget _juegos() {
    final arriba = _sinTerminar();
    if (_e.juegos.isEmpty) {
      return ListView(padding: const EdgeInsets.fromLTRB(14, 16, 14, 24), children: [...arriba, _sinJuegos()]);
    }
    final titulo = arriba.isEmpty
        ? _h('¿Qué juego de llaves vas a revisar?', sub: 'Revisas sus puertas una por una: la foto de cada una con su llave y cómo está.')
        : _h('Comenzar uno nuevo', sub: '¿Qué juego de llaves vas a revisar?');
    final lista = _e.juegosCon(_buscar.text);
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
                  key: const ValueKey('ll_buscar'),
                  controller: _buscar,
                  autocorrect: false,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 16),
                  decoration: decoracionCheckin('Ubicación, dirección o código', icono: Icons.search_rounded),
                ),
              ),
              if (lista.isEmpty) _vacio('Ningún juego coincide', 'Prueba con otra ubicación o dirección.'),
            ],
          );
        }
        final j = lista[k - 1];
        return FilaJuegoLlaves(key: ValueKey('ll_juego_${aInt(j['id'])}'), j: j, alTocar: _e.abriendo ? null : () => _elegirJuego(j));
      },
    );
  }

  // ── El juego, antes de empezar ─────────────────────────────

  Widget _rotulo(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _suave)),
      );

  Widget _grupo(String t) => Padding(padding: const EdgeInsets.fromLTRB(2, 0, 2, 8), child: Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _suave)));

  Widget _lista(List<Widget> filas) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(16), border: Border.all(color: _linea)),
        child: Material(type: MaterialType.transparency, child: Column(children: filas)),
      );

  Widget _chip(String icono, String texto) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(color: _ambarVelo, borderRadius: BorderRadius.circular(999)),
        child: Text('$icono $texto', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _ambarTinta, fontFeatures: const [FontFeature.tabularFigures()])),
      );

  /// Las fotos de cómo es la puerta y su llave, en grande: para reconocerla.
  void _verReferencias(PuertaDelJuego p, {bool llave = false}) {
    final fotos = [
      if (p.fotoPuerta.isNotEmpty) (p.fotoPuerta, 'Así es la puerta'),
      if (p.fotoLlave.isNotEmpty) (p.fotoLlave, 'Su llave, frente a la puerta'),
    ];
    verImagenes(
      context,
      [for (final f in fotos) NetworkImage(urlDelSitio(f.$1))],
      inicial: llave && p.fotoPuerta.isNotEmpty ? 1 : 0,
      titulo: p.nombre,
      titulos: [for (final f in fotos) f.$2],
    );
  }

  Widget _filaReferencia(int k, PuertaDelJuego p) {
    final foto = p.fotoLlave.isNotEmpty ? p.fotoLlave : p.fotoPuerta;
    return InkWell(
      key: ValueKey('ll_ref_${p.id}'),
      onTap: foto.isEmpty ? null : () => _verReferencias(p, llave: p.fotoLlave.isNotEmpty),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(border: k == 0 ? null : Border(top: BorderSide(color: _linea))),
        child: Row(
          children: [
            FotoJuegoLlaves(foto: foto, lado: 56, radio: 12),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.nombre, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: _tinta)),
                  Text('Puerta ${k + 1}${foto.isEmpty ? '' : ' · toca para ver su llave'}', style: TextStyle(fontSize: 12.5, color: _gris)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _inicio() {
    final j = _e.juego ?? const <String, dynamic>{};
    final foto = aTexto(j['foto']);
    final ubicacion = aTexto(j['ubicacion']);
    final direccion = aTexto(j['direccion']);
    final n = _e.puertas.length;
    final llaves = aInt(j['llaves']);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
      children: [
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(18), border: Border.all(color: _linea)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (foto.isNotEmpty)
                Semantics(
                  button: true,
                  label: 'Ver la foto del juego',
                  child: GestureDetector(
                    onTap: () => verImagenes(context, [NetworkImage(urlDelSitio(foto))], titulo: ubicacion),
                    child: AspectRatio(aspectRatio: 16 / 10, child: FotoDeRed(urlDelSitio(foto))),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(ubicacion, style: TextStyle(fontSize: 21, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: _tinta)),
                    if (direccion.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(direccion, style: TextStyle(fontSize: 14, height: 1.35, color: _gris))),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _chip('🔑', '$llaves ${llaves == 1 ? 'llave' : 'llaves'}'),
                        _chip('🚪', '$n ${n == 1 ? 'puerta' : 'puertas'}'),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _grupo(n == 1 ? 'La puerta que abre' : 'Las puertas que abre'),
        _lista([for (final (k, p) in _e.puertas.indexed) _filaReferencia(k, p)]),
        if (_e.medias != null) ...[
          Container(
            key: const ValueKey('ll_medias'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: _acentoVelo, borderRadius: BorderRadius.circular(14)),
            child: Row(
              children: [
                Icon(Icons.door_front_door_outlined, size: 20, color: _acento),
                const SizedBox(width: 12),
                Expanded(
                  child: Text('Tienes este checkin a medias: ${_e.medias} de $n ${n == 1 ? 'puerta lista' : 'puertas listas'}.',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _acento)),
                ),
              ],
            ),
          ),
          Center(child: TextButton(key: const ValueKey('ll_de_cero'), onPressed: _deCero, child: const Text('Empezar de cero'))),
        ] else
          Text(
            'A cada puerta, la foto con su llave puesta y cómo está. Lo que hagas se guarda en este teléfono.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, height: 1.4, color: _gris),
          ),
      ],
    );
  }

  // ── Una puerta ─────────────────────────────────────────────

  Widget _referencia(PuertaDelJuego p, String titulo, {required bool llave}) {
    final url = llave ? p.fotoLlave : p.fotoPuerta;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Semantics(
        button: true,
        label: '$titulo. Ver la foto',
        child: GestureDetector(
          key: ValueKey('ll_ref_${p.id}_${llave ? 'llave' : 'puerta'}'),
          onTap: () => _verReferencias(p, llave: llave),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(borderRadius: BorderRadius.circular(10), child: FotoDeRed(urlDelSitio(url), alto: 76, ancho: 76)),
              const SizedBox(height: 4),
              Text(titulo, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _gris)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _foto(PuertaDelJuego p) {
    final foto = _e.fotos[p.id];
    void despues() => _avanzarSiCompleta(p, ms: 600);
    if (foto == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: _acentoVelo,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              key: ValueKey('ll_foto_${p.id}'),
              borderRadius: BorderRadius.circular(18),
              onTap: () => _tomar(ImageSource.camera, (f) => _e.ponerFoto(p, f), despues: despues),
              child: SizedBox(
                height: 168,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.photo_camera_outlined, size: 38, color: _acento),
                    const SizedBox(height: 8),
                    Text('Tomar la foto', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _acento)),
                    const SizedBox(height: 2),
                    Text('La puerta, con su llave puesta', style: TextStyle(fontSize: 13, color: _acento)),
                  ],
                ),
              ),
            ),
          ),
          Center(
            child: TextButton(
              key: ValueKey('ll_galeria_${p.id}'),
              onPressed: () => _tomar(ImageSource.gallery, (f) => _e.ponerFoto(p, f), despues: despues),
              child: const Text('o elegir de la galería'),
            ),
          ),
        ],
      );
    }
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(18), border: Border.all(color: _linea)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            onTap: () => verImagenes(context, [FileImage(foto)], titulo: p.nombre),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: 200,
                child: Image.file(
                  foto,
                  fit: BoxFit.cover,
                  cacheWidth: 720,
                  errorBuilder: (context, error, pila) => Container(color: _linea, alignment: Alignment.center, child: Icon(Icons.image_not_supported_outlined, color: _gris)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton.icon(
                    onPressed: () => _tomar(ImageSource.camera, (f) => _e.ponerFoto(p, f)),
                    icon: const Icon(Icons.photo_camera_outlined, size: 18),
                    label: const Text('Repetir'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(height: 44, child: OutlinedButton(key: ValueKey('ll_quitar_${p.id}'), onPressed: () => _e.quitarFoto(p), child: const Text('Quitar'))),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _puerta(PuertaDelJuego p) {
    final elegido = _e.estados[p.id];
    final frases = _e.frasesDe(p);
    final escrito = _e.obs[p.id] ?? '';
    final conReferencia = p.fotoPuerta.isNotEmpty || p.fotoLlave.isNotEmpty;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
      children: [
        Text('Puerta ${_e.i + 1} de ${_e.puertas.length}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _gris)),
        const SizedBox(height: 4),
        Text(p.nombre, style: TextStyle(fontSize: 26, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: _tinta)),
        if (conReferencia) ...[
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (p.fotoPuerta.isNotEmpty) _referencia(p, 'Así es', llave: false),
              if (p.fotoLlave.isNotEmpty) _referencia(p, 'Su llave', llave: true),
              Expanded(child: Padding(padding: const EdgeInsets.only(top: 4), child: Text('Para reconocerla. Tócalas para verlas en grande.', style: TextStyle(fontSize: 12.5, height: 1.35, color: _gris)))),
            ],
          ),
        ],
        const SizedBox(height: 18),
        _rotulo('Foto de la puerta con su llave'),
        _foto(p),
        const SizedBox(height: 18),
        _rotulo('¿Cómo está?'),
        Row(
          children: [
            for (final (k, x) in estadosDePuerta.indexed) ...[
              if (k > 0) const SizedBox(width: 8),
              Expanded(
                child: BotonPuntos(
                  key: ValueKey('ll_e_${x.clave}'),
                  puntos: x.puntos,
                  texto: x.texto,
                  soloTexto: true,
                  elegido: elegido == x.clave,
                  alTocar: () {
                    HapticFeedback.selectionClick();
                    _e.marcar(p, x.clave);
                    _mostrarObservacion(p);
                    _avanzarSiCompleta(p);
                  },
                ),
              ),
            ],
          ],
        ),
        if (_e.pideObservacion(p))
          Column(
            key: _bloquesObs.putIfAbsent(p.id, GlobalKey.new),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 18),
              _rotulo('¿Qué le pasa?'),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in frases)
                      FraseCheckin(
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
              ),
              CampoObsCheckin(key: ValueKey('ll_obs_${p.id}'), valor: escrito, alCambiar: (t) => _e.escribir(p, t), pista: 'O escribe qué le pasa'),
            ],
          ),
      ],
    );
  }

  // ── Revisar ────────────────────────────────────────────────

  Widget _filaPuerta(int k, {required VoidCallback alTocar, bool primera = false}) {
    final p = _e.puertas[k];
    final ok = _e.completa(p);
    final e = _e.estados[p.id];
    final foto = _e.fotos[p.id];
    final o = (_e.obs[p.id] ?? '').trim();
    return InkWell(
      key: ValueKey('ll_fila_$k'),
      onTap: alTocar,
      child: Container(
        constraints: const BoxConstraints(minHeight: 60),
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
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.nombre, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _tinta)),
                  if (e != null && e != 'bueno' && o.isNotEmpty) Text(o, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: _gris)),
                ],
              ),
            ),
            if (foto != null) ...[
              const SizedBox(width: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Image.file(foto, width: 44, height: 44, fit: BoxFit.cover, cacheWidth: 132, errorBuilder: (context, error, pila) => SizedBox(width: 44, height: 44, child: ColoredBox(color: _linea))),
              ),
            ],
            if (e != null) ...[const SizedBox(width: 10), PastillaLlaves(textoDeEstado(e), color: colorDeResultado(e))],
          ],
        ),
      ),
    );
  }

  Widget _revisar() {
    final r = _e.resultado;
    final color = pal.oscuro(colorDeResultado(r));
    final n = _e.puertas.length;
    final fotos = _e.fotos.length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
      children: [
        _h('Revisa y envía', sub: '$n ${n == 1 ? 'puerta' : 'puertas'} · $fotos ${fotos == 1 ? 'foto' : 'fotos'}'),
        Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(18), border: Border.all(color: _linea)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(textoDeEstado(r), key: const ValueKey('ll_resultado'), style: TextStyle(fontSize: 44, height: 1, fontWeight: FontWeight.w900, letterSpacing: -1.2, color: color)),
              const SizedBox(height: 8),
              Text('${_e.bien} bien · ${_e.regulares} regular · ${_e.malas} mal', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _tinta, fontFeatures: const [FontFeature.tabularFigures()])),
              const SizedBox(height: 2),
              Text('El resultado es el de la peor puerta.', style: TextStyle(fontSize: 13, color: _gris)),
            ],
          ),
        ),
        _grupo('Cada puerta'),
        _lista([for (var k = 0; k < n; k++) _filaPuerta(k, primera: k == 0, alTocar: () => _e.irA(k))]),
        _rotulo('Observación final · opcional'),
        CampoObsCheckin(key: const ValueKey('ll_final'), valor: _e.observacionFinal, alCambiar: _e.escribirFinal, pista: 'Algo más que notaste en las puertas', lineas: 3),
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
        initialChildSize: 0.7,
        minChildSize: 0.4,
        maxChildSize: 0.95,
        builder: (_, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Todas las puertas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta)),
                  Text('${_e.hechas} de ${_e.puertas.length} listas', style: TextStyle(fontSize: 13, color: _gris)),
                ],
              ),
            ),
            _lista([for (var k = 0; k < _e.puertas.length; k++) _filaPuerta(k, primera: k == 0, alTocar: () => Navigator.of(hoja).pop(k))]),
          ],
        ),
      ),
    );
    if (ir != null) _e.irA(ir);
  }

  // ── Listo ──────────────────────────────────────────────────

  Widget _listo() {
    final r = _e.hecho ?? const <String, dynamic>{};
    final clave = aTexto(r['resultado']).isNotEmpty ? aTexto(r['resultado']) : _e.resultado;
    final color = pal.oscuro(colorDeHex(aTexto(r['color']), colorDeResultado(clave)));
    final texto = aTexto(r['resultado_texto']).isNotEmpty ? aTexto(r['resultado_texto']) : textoDeEstado(clave);
    final j = _e.juego ?? const <String, dynamic>{};
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.86, end: 1),
              duration: const Duration(milliseconds: 420),
              curve: const Cubic(0.23, 1, 0.32, 1),
              builder: (_, t, hijo) => Opacity(opacity: ((t - 0.86) / 0.14).clamp(0.0, 1.0), child: Transform.scale(scale: t, child: hijo)),
              child: Text(texto, key: const ValueKey('ll_resultado_final'), textAlign: TextAlign.center, style: TextStyle(fontSize: 54, height: 1, fontWeight: FontWeight.w900, letterSpacing: -1.6, color: color)),
            ),
            const SizedBox(height: 12),
            Text('${aTexto(r['codigo'])} · ${aTexto(j['ubicacion'])}', textAlign: TextAlign.center, style: TextStyle(fontSize: 20, height: 1.25, fontWeight: FontWeight.w800, color: _tinta)),
            const SizedBox(height: 6),
            Text('Queda por confirmar por Dirección.${_e.conv > 0 ? ' El resumen quedó en el chat.' : ''}', textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, height: 1.35, color: _suave)),
            const SizedBox(height: 22),
            SizedBox(
              height: 52,
              child: FilledButton(
                key: const ValueKey('ll_listo'),
                onPressed: _cerrar,
                style: FilledButton.styleFrom(backgroundColor: _azulBoton, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                child: const Text('Listo', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 52,
              child: OutlinedButton(
                key: const ValueKey('ll_otro'),
                onPressed: () {
                  _buscar.clear();
                  _e.otroJuego();
                },
                style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                child: const Text('Revisar otro juego', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
