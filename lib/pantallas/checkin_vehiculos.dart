import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../estado/app_estado.dart';
import '../estado/checkin_equipos_estado.dart' show haceCuanto;
import '../estado/checkin_vehiculos_estado.dart';
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/checkin_piezas.dart';
import '../ui/checkin_equipos_comun.dart' show CaraColaborador;
import '../ui/ficha_cambio_negociacion.dart' show colorDeHex;
import '../ui/ficha_comun.dart';
import '../ui/vehiculos_comun.dart';
import 'visor_imagenes.dart';

// «Checkin de vehículos» del ⊞ (app 0.9.18, 4 nov 2026), como la pantalla del chat web (`chat/checkin_vehiculos.blade.php`).
// La vía rápida es lo que la hace llevadera con 83 preguntas: marcar abre la cámara; con un 10, un «Sí» o una pregunta de solo
// foto la observación se pone sola y tomar la foto pasa a la siguiente. Lo demás se detiene a pedir la observación. Y el mapa
// de secciones deja parar y seguir. La foto, con la cámara DE LA APP y al tamaño de la web (1280 px, calidad 40).

Color get _suelo => pal.pantalla(pal.superficie);
Color get _papel => pal.tarjeta;
Color get _tinta => pal.tinta;
Color get _suave => pal.oscuro(const Color(0xFF334155));
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));
Color get _acento => pal.oscuro(const Color(0xFF1D4ED8));
Color get _acentoVelo => pal.claro(const Color(0xFFDBEAFE));
Color get _ambar => pal.oscuro(const Color(0xFFB45309));
Color get _verde => pal.oscuro(const Color(0xFF15803D));

// De fondo de un botón con letra blanca: fijos, para que se lean de día y de noche.
const _azulBoton = Color(0xFF1D4ED8);
const _verdeBoton = Color(0xFF15803D);

const _cifras = [FontFeature.tabularFigures()];

/// Lo que achica la web (`LADO_FOTO`, `CALIDAD_FOTO`).
const _ladoFoto = 1280;
const _calidadFoto = 40;

/// Abre la herramienta. Devuelve el aviso para el chat, o null si se cerró sin enviar. Con [vehiculo] entra directo a él, y con
/// [checkin] sigue esa inspección.
Future<String?> abrirCheckinVehiculos(BuildContext context, {required Api api, int conv = 0, int vehiculo = 0, int checkin = 0}) {
  final app = context.read<AppEstado?>();
  return Navigator.of(context).push<String>(MaterialPageRoute<String>(
    builder: (_) => CheckinVehiculosPantalla(estado: CheckinVehiculosEstado(api, conv: conv, vehiculoInicial: vehiculo, checkinInicial: checkin, local: app?.local, miId: app?.arranque?.usuarioId ?? 0)),
  ));
}

class CheckinVehiculosPantalla extends StatefulWidget {
  const CheckinVehiculosPantalla({super.key, required this.estado});

  final CheckinVehiculosEstado estado;

  @override
  State<CheckinVehiculosPantalla> createState() => _CheckinVehiculosPantallaState();
}

class _CheckinVehiculosPantallaState extends State<CheckinVehiculosPantalla> {
  // El estado se guarda UNA vez: el `builder` de la ruta vuelve a correr cuando se reconstruye el Navigator (al
  // cambiar la apariencia, p. ej. el modo noche automático) y trae un estado nuevo, sin abrir (18 nov 2026).
  late final CheckinVehiculosEstado _e = widget.estado;
  final _buscar = TextEditingController();
  final _nueva = TextEditingController();
  final _firma = FirmaControlador();
  Timer? _avanza;

  /// Si se abrió sola y la cierran sin foto, deja de abrirse sola: repetirla en cada pregunta sería un estorbo. La foto se sigue
  /// pudiendo tomar con su botón.
  bool _camaraSola = true;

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
    _firma.dispose();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  bool get _conPie => _e.fase != FaseInspeccion.vehiculos && _e.fase != FaseInspeccion.listo;

  /// Lo que va debajo del botón grande del pie.
  String? get _textoSecundario => switch (_e.fase) {
        FaseInspeccion.mapa || FaseInspeccion.revisar => _e.hayAlgo ? 'Guardar y seguir después' : null,
        FaseInspeccion.firma => 'Firmar después',
        _ => null,
      };

  /// Por encima del pie, como en la web: tapado, no se leería qué falta.
  void _aviso(String t, {bool mal = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(t),
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(14, 0, 14, !_conPie ? 14 : (_textoSecundario == null ? 84 : 124)),
        backgroundColor: mal ? const Color(0xFF991B1B) : null,
      ));
  }

  void _malo(String t) {
    HapticFeedback.mediumImpact();
    _aviso(t, mal: true);
  }

  /// Sale de verdad en vez de retroceder dentro de la herramienta.
  bool get _sale => _e.cargando || _e.error != null || _e.fase == FaseInspeccion.vehiculos || (_e.vinoDeFuera && (_e.fase == FaseInspeccion.km || _e.fase == FaseInspeccion.mapa));

  void _atras() {
    _avanza?.cancel();
    if (_e.enviando) return;
    if (_e.fase == FaseInspeccion.listo) {
      _terminar();
      return;
    }
    if (_sale || !_e.atras()) Navigator.of(context).maybePop();
  }

  void _terminar() {
    final r = _e.hecho ?? const <String, dynamic>{};
    Navigator.of(context).pop(aBool(r['firmada']) ? 'Inspección ${aTexto(r['codigo'])} firmada.' : 'Inspección ${aTexto(r['codigo'])} guardada sin firmar.');
  }

  void _siguiente() {
    FocusScope.of(context).unfocus();
    _avanza?.cancel();
    if (_e.fase == FaseInspeccion.firma) {
      unawaited(_firmar());
      return;
    }
    final f = _e.siguiente();
    if (f == null) return;
    if (f.mal) {
      _malo(f.texto);
    } else {
      _aviso(f.texto);
    }
  }

  Future<void> _enviar({({File archivo, String nombre, String? tipo})? firma}) async {
    final error = await _e.enviar(firma: firma);
    if (!mounted) return;
    if (error != null) {
      _malo(error);
    } else {
      HapticFeedback.lightImpact();
    }
  }

  Future<void> _firmar() async {
    final doc = _e.firmado;
    if (doc != null) return _enviar(firma: doc);
    if (!_firma.lista) return _malo('Falta la firma del chofer.');
    final f = await _firma.comoArchivo();
    if (!mounted) return;
    if (f == null) return _malo('No se pudo leer la firma: vuelve a firmar.');
    await _enviar(firma: (archivo: f, nombre: 'firma.png', tipo: 'image/png'));
  }

  /// «Guardar y seguir después» y «Firmar después»: queda en el servidor, y se sigue desde cualquier teléfono.
  Future<void> _guardarSinFirma() async {
    if (_e.fase == FaseInspeccion.firma) {
      final si = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('¿Dejarla sin firmar?'),
          content: const Text('Queda guardada y falta la firma del chofer para cerrarla.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Seguir aquí')),
            FilledButton(key: const ValueKey('vk_sin_firma_si'), onPressed: () => Navigator.of(d).pop(true), child: const Text('Dejarla sin firmar')),
          ],
        ),
      );
      if (si != true) return;
    }
    if (_e.km.isEmpty) {
      _e.irAFase(FaseInspeccion.km);
      return;
    }
    await _enviar();
  }

  /// Completa, pasa sola: con un respiro para ver lo elegido, y más con la foto, para ver la miniatura.
  void _avanzarSiCompleta(PasoInspeccion p, {int ms = 260}) {
    if (!_e.completa(p)) return;
    _avanza?.cancel();
    _avanza = Timer(Duration(milliseconds: ms), () {
      if (mounted && identical(_e.paso, p)) _siguiente();
    });
  }

  Future<void> _abrirVehiculo(int id) async {
    final fallo = await _e.abrirVehiculo(id);
    if (fallo != null && mounted) _malo(fallo);
  }

  Future<void> _continuar(PendienteInspeccion x) async {
    final fallo = await _e.continuar(x);
    if (fallo != null && mounted) _malo(fallo);
  }

  Future<void> _seguirGuardada(Map<String, dynamic> f) async {
    final fallo = await _e.seguirGuardada(f);
    if (fallo != null && mounted) _malo(fallo);
  }

  Future<void> _descartar(PendienteInspeccion x) async {
    final si = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Descartar lo de este teléfono?'),
        content: const Text('Se pierde lo que llevas, con sus fotos.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Conservarlo')),
          FilledButton(key: const ValueKey('vk_descartar_si'), onPressed: () => Navigator.of(d).pop(true), child: const Text('Descartar')),
        ],
      ),
    );
    if (si == true) await _e.descartar(x);
  }

  Future<File?> _pedirFoto(ImageSource fuente) async {
    final x = await pedirFoto(context, fuente, lado: _ladoFoto, calidad: _calidadFoto);
    return x == null ? null : File(x.path);
  }

  Future<void> _tomar(PasoInspeccion p, ImageSource fuente) async {
    final f = await _pedirFoto(fuente);
    if (f == null || !mounted) return;
    await _e.ponerFoto(p, f);
    if (mounted) _avanzarSiCompleta(p, ms: 600);
  }

  /// Marcar abre la cámara si a esa pregunta le falta su foto.
  Future<void> _camaraDe(PasoInspeccion p) async {
    if (!_camaraSola || _e.tieneFoto(p)) return;
    final f = await _pedirFoto(ImageSource.camera);
    if (!mounted) return;
    if (f == null) {
      _camaraSola = false;
      return;
    }
    await _e.ponerFoto(p, f);
    if (mounted) _avanzarSiCompleta(p, ms: 600);
  }

  void _marcar(PasoInspeccion p, void Function() poner) {
    HapticFeedback.selectionClick();
    poner();
    _avanzarSiCompleta(p);
    unawaited(_camaraDe(p));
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
    final listo = _e.fase == FaseInspeccion.listo;
    final v = _e.vehiculo;
    final placa = aTexto(v?['placa']);
    final nombre = aTexto(v?['nombre']);
    final titulo = listo ? 'Inspección enviada' : (v == null ? 'Checkin de vehículos' : (placa.isEmpty ? nombre : placa));
    final subtitulo = v == null || listo || placa.isEmpty ? '' : nombre;
    final primero = _sale;
    final enPregunta = _e.fase == FaseInspeccion.pregunta;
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
              if (!listo) ...[const SizedBox(width: 6), BotonObservacionCheckin(api: _e.api, conv: _e.conv, soloIcono: enPregunta)],
              if (enPregunta) ...[const SizedBox(width: 8), _botonCuenta()],
            ],
          ),
          if (enPregunta) Padding(padding: const EdgeInsets.fromLTRB(12, 8, 0, 0), child: _avance()),
        ],
      ),
    );
  }

  Widget _botonCuenta() => Semantics(
        button: true,
        label: 'Ver el mapa de secciones: ${_e.hechas} de ${_e.pasos.length} listos',
        child: Material(
          color: pal.claro(const Color(0xFFF1F5F9)),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            key: const ValueKey('vk_cuenta'),
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              _avanza?.cancel();
              _e.irAlMapa();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.map_outlined, size: 16, color: _tinta),
                  const SizedBox(width: 6),
                  Text('${_e.hechas}/${_e.pasos.length}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _tinta, fontFeatures: _cifras)),
                ],
              ),
            ),
          ),
        ),
      );

  /// El avance: un tramo por sección, largo según sus preguntas, que se llena con lo respondido.
  Widget _avance() => Row(
        children: [
          for (var k = 0; k < _e.secciones.length; k++) ...[
            if (k > 0) const SizedBox(width: 4),
            _tramo(_e.pasosDe(k)),
          ],
        ],
      );

  Widget _tramo(List<PasoInspeccion> ps) => Expanded(
        flex: ps.isEmpty ? 1 : ps.length,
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
              widthFactor: ps.isEmpty ? 0 : ps.where(_e.completa).length / ps.length,
              child: ColoredBox(color: _tinta),
            ),
          ),
        ),
      );

  static String _corto(String t) => t.length > 26 ? '${t.substring(0, 24).trim()}…' : t;

  Widget _pie() {
    final f = _e.fase;
    final p = _e.paso;
    final k = _e.primeraPendiente();
    final verde = f == FaseInspeccion.firma || (f == FaseInspeccion.revisar && _e.listaParaFirmar);
    final String texto = switch (f) {
      FaseInspeccion.km => 'Empezar',
      FaseInspeccion.mapa => k < 0 ? (_e.docsSinResponder > 0 ? 'Seguir con lo que va a bordo' : 'Seguir') : (_e.hechas > 0 ? 'Seguir con «${_corto(_e.pasos[k].seccion)}»' : 'Empezar'),
      FaseInspeccion.revisar => _e.listaParaFirmar ? 'Pasar a la firma' : 'Completar lo que falta',
      FaseInspeccion.firma => 'Enviar inspección',
      _ => 'Siguiente',
    };
    // Sin terminar se ve apagado, pero responde: decir qué falta es mejor que un botón muerto.
    final apagado = (p != null && !_e.completa(p)) || (f == FaseInspeccion.docs && _e.docsSinResponder > 0);
    final secundario = _textoSecundario;
    return Material(
      color: _papel,
      elevation: 8,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 10, 14, secundario == null ? 12 : 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 52,
              child: FilledButton(
                key: const ValueKey('vk_seguir'),
                onPressed: _e.enviando ? null : _siguiente,
                style: FilledButton.styleFrom(
                  backgroundColor: (verde ? _verdeBoton : _azulBoton).withValues(alpha: apagado ? 0.5 : 1),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (f == FaseInspeccion.firma) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.check_rounded, size: 20)),
                    Flexible(child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                    if (f != FaseInspeccion.firma) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.chevron_right_rounded, size: 22)),
                  ],
                ),
              ),
            ),
            if (secundario != null)
              SizedBox(
                height: 40,
                child: TextButton(key: const ValueKey('vk_secundario'), onPressed: _e.enviando ? null : _guardarSinFirma, child: Text(secundario, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800))),
              ),
          ],
        ),
      ),
    );
  }

  Widget _cuerpo() {
    final f = _e.fase;
    final p = _e.paso;
    return EntraCheckin(
      key: ValueKey(f == FaseInspeccion.pregunta ? 'p${_e.i}' : f.name),
      atras: _e.haciaAtras,
      child: switch (f) {
        FaseInspeccion.vehiculos => _vehiculos(),
        FaseInspeccion.km => _km(),
        FaseInspeccion.mapa => _mapa(),
        FaseInspeccion.pregunta => p == null ? const SizedBox.shrink() : _pregunta(p),
        FaseInspeccion.docs => _docs(),
        FaseInspeccion.reparar => _reparar(),
        FaseInspeccion.revisar => _revisar(),
        FaseInspeccion.firma => _pantallaFirma(),
        FaseInspeccion.listo => _listo(),
      },
    );
  }

  // ── Qué vehículo ───────────────────────────────────────────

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

  Widget _cabezaVehiculo(Map<String, dynamic> v, String linea) => Row(
        children: [
          IconoVehiculo(tipo: aTexto(v['tipo'])),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PlacaVehiculo(aTexto(v['placa'])),
                const SizedBox(height: 3),
                Text(aTexto(v['nombre']), style: TextStyle(fontSize: 15.5, height: 1.25, fontWeight: FontWeight.w800, color: _tinta)),
                if (linea.isNotEmpty)
                  Row(
                    children: [
                      if (aTexto(v['responsable']).isNotEmpty && aTexto(v['cara']).isNotEmpty) ...[
                        CaraColaborador(api: _e.api, foto: aTexto(v['cara']), nombre: aTexto(v['responsable']), lado: 18),
                        const SizedBox(width: 6),
                      ],
                      Expanded(child: Text(linea, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: _gris))),
                    ],
                  ),
              ],
            ),
          ),
        ],
      );

  Widget _barraPendiente(double avance) => ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: LinearProgressIndicator(value: avance, minHeight: 6, color: const Color(0xFFB45309), backgroundColor: _linea),
      );

  Widget _botonContinuar({required Key key, required VoidCallback alTocar}) => SizedBox(
        height: 46,
        child: FilledButton(
          key: key,
          onPressed: _e.abriendo ? null : alTocar,
          style: FilledButton.styleFrom(backgroundColor: _azulBoton, foregroundColor: Colors.white),
          child: const Text('Continuar', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        ),
      );

  BoxDecoration get _caja => BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(16), border: Border.all(color: _linea));

  Widget _tarjetaPendiente(PendienteInspeccion x) {
    final avance = x.total > 0 ? (x.hechas / x.total).clamp(0.0, 1.0) : 0.0;
    final cuenta = x.hechas > 0 ? '${x.total > 0 ? '${x.hechas} de ${x.total}' : '${x.hechas}'} listas' : 'Recién empezada';
    return Container(
      key: ValueKey('vk_pendiente_${x.vehiculoId}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: _caja,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cabezaVehiculo(x.vehiculo, ''),
          if (x.total > 0) Padding(padding: const EdgeInsets.only(top: 10), child: _barraPendiente(avance)),
          Padding(padding: const EdgeInsets.only(top: 6, bottom: 10), child: Text('$cuenta · ${haceCuanto(x.cuando)}', style: TextStyle(fontSize: 13, color: _gris, fontFeatures: _cifras))),
          Row(
            children: [
              Expanded(child: SizedBox(height: 46, child: OutlinedButton(key: ValueKey('vk_descartar_${x.vehiculoId}'), onPressed: () => _descartar(x), child: const Text('Descartar')))),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: _botonContinuar(key: ValueKey('vk_continuar_${x.vehiculoId}'), alTocar: () => _continuar(x))),
            ],
          ),
        ],
      ),
    );
  }

  static String _textoFalta(Map<String, dynamic> f) {
    final fotos = aInt(f['faltan_fotos']);
    final notas = aInt(f['faltan_obs']);
    final partes = [
      if (fotos > 0) '$fotos ${fotos == 1 ? 'foto' : 'fotos'}',
      if (notas > 0) '$notas ${notas == 1 ? 'observación' : 'observaciones'}',
    ];
    return partes.isEmpty ? 'Lista para firmar' : 'Faltan ${partes.join(' y ')}';
  }

  Widget _tarjetaGuardada(Map<String, dynamic> f) {
    final v = _e.vehiculoDe(aInt(f['vehiculo_id'])) ?? const <String, dynamic>{};
    final preguntas = aInt(f['preguntas']);
    final hecho = preguntas > 0 ? (1 - (aInt(f['faltan_fotos']) + aInt(f['faltan_obs'])) / (preguntas * 2)).clamp(0.0, 1.0) : 0.0;
    final de = f['mia'] == false && aTexto(f['quien']).isNotEmpty ? ' por ${aTexto(f['quien'])}' : '';
    return Container(
      key: ValueKey('vk_guardada_${aInt(f['id'])}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: _caja,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cabezaVehiculo(v, '${aTexto(f['fecha']) == 'hoy' ? 'Guardada hoy' : 'Guardada el ${aTexto(f['fecha'])}'}$de'),
          Padding(padding: const EdgeInsets.only(top: 10), child: _barraPendiente(hecho)),
          Padding(padding: const EdgeInsets.only(top: 6, bottom: 10), child: Text(_textoFalta(f), style: TextStyle(fontSize: 13, color: _gris, fontFeatures: _cifras))),
          _botonContinuar(key: ValueKey('vk_seguir_guardada_${aInt(f['id'])}'), alTocar: () => _seguirGuardada(f)),
        ],
      ),
    );
  }

  /// Lo que quedó sin terminar, encima de todo, y el título de lo que sigue.
  List<Widget> _arriba() {
    final guardadas = _e.guardadasEnServidor;
    final n = _e.pendientes.length + guardadas.length;
    if (n == 0) return [_h('¿Qué vehículo vas a revisar?', sub: 'Lo que respondas se guarda en este teléfono.')];
    // Con las de otros en la lista no son «tuyas»: quien supervisa las sigue igual.
    final ajenas = guardadas.any((f) => f['mia'] == false);
    final quien = ajenas ? 'Hay' : 'Tienes';
    return [
      _h(n == 1 ? '$quien una inspección sin terminar' : '$quien $n inspecciones sin terminar', sub: '${ajenas ? 'Sigue la que quieras' : 'Síguelas donde ibas'} o empieza una nueva más abajo.'),
      for (final x in _e.pendientes) _tarjetaPendiente(x),
      for (final f in guardadas) _tarjetaGuardada(f),
      const SizedBox(height: 12),
      _h('Empezar una nueva', sub: '¿Qué vehículo vas a revisar?'),
    ];
  }

  Widget _filaVehiculo(Map<String, dynamic> v) {
    final pct = v['ultimo_pct'];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: _papel,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: ValueKey('vk_vehiculo_${aInt(v['id'])}'),
          borderRadius: BorderRadius.circular(16),
          onTap: _e.abriendo ? null : () => _abrirVehiculo(aInt(v['id'])),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: _linea)),
            child: Row(
              children: [
                Expanded(child: _cabezaVehiculo(v, aTexto(v['responsable']).isEmpty ? 'Sin responsable' : aTexto(v['responsable']))),
                const SizedBox(width: 8),
                if (pct == null)
                  Pastilla('Sin checkin', fondo: pal.claro(const Color(0xFFF1F5F9)), letra: _gris)
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('${aInt(pct)} %', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: pal.oscuro(colorDeHex(colorDePctVehiculo(aInt(pct)), _verdeBoton)), fontFeatures: _cifras)),
                      Text(aTexto(v['ultimo']), style: TextStyle(fontSize: 12, color: _gris, fontFeatures: _cifras)),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _vehiculos() {
    final arriba = _arriba();
    if (_e.vehiculos.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
        children: [...arriba, vacioCheckin('No hay vehículos activos', 'Regístralos en Control de vehículos.')],
      );
    }
    final lista = _e.vehiculosCon(_buscar.text);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
      itemCount: lista.length + 1,
      itemBuilder: (_, k) {
        if (k > 0) return _filaVehiculo(lista[k - 1]);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...arriba,
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                key: const ValueKey('vk_buscar'),
                controller: _buscar,
                autocorrect: false,
                onChanged: (_) => setState(() {}),
                decoration: decoracionCheckin('Placa, marca o chofer', icono: Icons.search_rounded),
              ),
            ),
            if (lista.isEmpty) vacioCheckin('Ningún vehículo coincide', 'Prueba con la placa o el chofer.'),
          ],
        );
      },
    );
  }

  // ── El odómetro ────────────────────────────────────────────

  Widget _km() {
    final v = _e.vehiculo ?? const <String, dynamic>{};
    final antes = aInt(v['km']);
    final nota = _e.kmMenor ? 'Es menos que la última lectura (${conMiles(antes)} km). Revísalo.' : (antes > 0 ? 'Última lectura: ${conMiles(antes)} km' : 'Este vehículo todavía no tiene lectura.');
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
      children: [
        _h('¿Cuánto marca el odómetro?', sub: 'Míralo en el tablero, con el vehículo encendido.'),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(18), border: Border.all(color: _linea)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [PlacaVehiculo(aTexto(v['placa'])), Text(aTexto(v['nombre']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _suave))],
              ),
              const SizedBox(height: 14),
              _CampoKm(valor: _e.km, alCambiar: _e.escribirKm, alTerminar: _siguiente),
              const SizedBox(height: 10),
              Text(nota, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, fontWeight: _e.kmMenor ? FontWeight.w700 : FontWeight.w400, color: _e.kmMenor ? _ambar : _gris, fontFeatures: _cifras)),
            ],
          ),
        ),
        Text(
          '${_e.pasos.length} puntos por revisar en ${_e.secciones.length} ${_e.secciones.length == 1 ? 'sección' : 'secciones'}, cada uno con foto y observación.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13.5, height: 1.4, color: _gris),
        ),
      ],
    );
  }

  // ── El mapa ────────────────────────────────────────────────

  Widget _mapa() {
    final h = _e.hechas;
    final n = _e.pasos.length;
    final k = _e.primeraPendiente();
    final aqui = k >= 0 ? _e.pasos[k].s : -1;
    final pend = _e.docsSinResponder;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(color: fondoDeCabeceraVehiculo, borderRadius: BorderRadius.circular(18)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(alignment: Alignment.centerLeft, child: PlacaVehiculo(aTexto(_e.vehiculo?['placa']), sobreOscuro: true)),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text('$h', style: const TextStyle(fontSize: 38, height: 1, fontWeight: FontWeight.w900, letterSpacing: -0.8, color: Colors.white, fontFeatures: _cifras)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'de $n puntos listos${_e.km.isEmpty ? '' : ' · ${conMiles(int.tryParse(_e.km) ?? 0)} km'}',
                      style: const TextStyle(fontSize: 14, color: Color(0xCCFFFFFF), fontFeatures: _cifras),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(value: n > 0 ? h / n : 0, minHeight: 8, color: const Color(0xFF4ADE80), backgroundColor: const Color(0x33FFFFFF)),
              ),
            ],
          ),
        ),
        for (var s = 0; s < _e.secciones.length; s++) _filaSeccion(s, aqui: s == aqui),
        if (_e.docs.isNotEmpty)
          _filaMapa(
            key: const ValueKey('vk_mapa_docs'),
            marca: '${_e.secciones.length + 1}',
            lista: pend == 0,
            titulo: 'Documentos y herramientas',
            linea: '${_e.docs.length - pend} de ${_e.docs.length}',
            alTocar: () => _e.irAFase(FaseInspeccion.docs),
          ),
      ],
    );
  }

  Widget _filaSeccion(int s, {required bool aqui}) {
    final ps = _e.pasosDe(s);
    final l = ps.where(_e.completa).length;
    return _filaMapa(
      key: ValueKey('vk_mapa_$s'),
      marca: '${s + 1}',
      lista: ps.isNotEmpty && l == ps.length,
      aqui: aqui,
      titulo: _e.secciones[s],
      linea: '$l de ${ps.length}',
      avance: ps.isEmpty ? 0 : l / ps.length,
      alTocar: () => _e.irASeccion(s),
    );
  }

  Widget _filaMapa({required Key key, required String marca, required bool lista, required String titulo, required String linea, required VoidCallback alTocar, bool aqui = false, double? avance}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: _papel,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(14),
            onTap: alTocar,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: aqui ? _tinta : _linea, width: aqui ? 2 : 1)),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: lista ? _verdeBoton : pal.claro(const Color(0xFFF1F5F9))),
                    child: lista ? const Icon(Icons.check_rounded, size: 18, color: Colors.white) : Text(marca, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _suave, fontFeatures: _cifras)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(titulo, style: TextStyle(fontSize: 15, height: 1.25, fontWeight: FontWeight.w800, color: _tinta)),
                        Text(linea, style: TextStyle(fontSize: 12.5, color: _gris, fontFeatures: _cifras)),
                        if (avance != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(value: avance, minHeight: 4, color: lista ? _verdeBoton : _tinta, backgroundColor: _linea),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right_rounded, color: pal.oscuro(const Color(0xFF94A3B8))),
                ],
              ),
            ),
          ),
        ),
      );

  // ── Una pregunta ───────────────────────────────────────────

  Widget _rotulo(String t, {required bool falta}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            Expanded(child: Text(t, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _suave))),
            Text(falta ? 'Obligatoria' : 'Lista', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: falta ? _ambar : _verde)),
          ],
        ),
      );

  Widget _pregunta(PasoInspeccion p) {
    final frases = _e.frasesDe(p);
    final escrito = _e.obs[p.id] ?? '';
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
      children: [
        Text(p.seccion, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _gris)),
        const SizedBox(height: 4),
        Text(p.texto, style: TextStyle(fontSize: 22, height: 1.22, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: _tinta)),
        const SizedBox(height: 16),
        if (p.esPuntos) ...[
          Row(
            children: [
              for (final (k, v) in const [(10, 'Excelente'), (8, 'Bueno'), (5, 'Regular'), (0, 'Deficiente')].indexed) ...[
                if (k > 0) const SizedBox(width: 8),
                Expanded(
                  child: BotonPuntos(
                    key: ValueKey('vk_p_${v.$1}'),
                    puntos: v.$1,
                    texto: v.$2,
                    elegido: _e.puntos[p.id] == v.$1,
                    alTocar: () => _marcar(p, () => _e.marcar(p, v.$1)),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
        ],
        if (p.esSiNo) ...[
          Row(
            children: [
              Expanded(child: BotonPuntos(key: const ValueKey('vk_r_si'), puntos: 10, texto: 'Sí', soloTexto: true, elegido: _e.resultado[p.id] == 'si', alTocar: () => _marcar(p, () => _e.marcarSiNo(p, 'si')))),
              const SizedBox(width: 8),
              Expanded(child: BotonPuntos(key: const ValueKey('vk_r_no'), puntos: 0, texto: 'No', soloTexto: true, elegido: _e.resultado[p.id] == 'no', alTocar: () => _marcar(p, () => _e.marcarSiNo(p, 'no')))),
            ],
          ),
          const SizedBox(height: 16),
        ],
        _rotulo('Foto', falta: !_e.tieneFoto(p)),
        _foto(p),
        const SizedBox(height: 14),
        _rotulo('Observación', falta: escrito.trim().isEmpty),
        if (frases.isNotEmpty)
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
        CampoObsCheckin(key: ValueKey('vk_obs_${p.id}'), valor: escrito, alCambiar: (t) => _e.escribir(p, t), pista: 'Escribe lo que viste'),
      ],
    );
  }

  Widget _miniatura(PasoInspeccion p, double lado) {
    final nueva = _e.fotos[p.id] ?? _e.previas[p.id]?.archivo;
    final url = _e.previas[p.id]?.url ?? '';
    final respaldo = Container(width: lado, height: lado, alignment: Alignment.center, color: _linea, child: Text('Foto\nguardada', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, height: 1.2, color: _gris)));
    final img = nueva != null
        ? Image.file(nueva, width: lado, height: lado, fit: BoxFit.cover, cacheWidth: (lado * 3).round(), errorBuilder: (_, __, ___) => respaldo)
        : (url.isEmpty ? respaldo : FotoDeRed(urlDelSitio(url), alto: lado, ancho: lado, respaldo: respaldo));
    return ClipRRect(borderRadius: BorderRadius.circular(11), child: img);
  }

  void _verFoto(PasoInspeccion p) {
    final nueva = _e.fotos[p.id] ?? _e.previas[p.id]?.archivo;
    final url = _e.previas[p.id]?.url ?? '';
    if (nueva != null) {
      verImagenes(context, [FileImage(nueva)], titulo: p.texto);
    } else if (url.isNotEmpty) {
      verImagenes(context, [NetworkImage(urlDelSitio(url))], titulo: p.texto);
    }
  }

  Widget _foto(PasoInspeccion p) {
    if (!_e.tieneFoto(p)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: _acentoVelo,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              key: ValueKey('vk_foto_${p.id}'),
              borderRadius: BorderRadius.circular(18),
              onTap: () => _tomar(p, ImageSource.camera),
              child: SizedBox(
                height: 116,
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
          Center(child: TextButton(onPressed: () => _tomar(p, ImageSource.gallery), child: const Text('Elegir de la galería'))),
        ],
      );
    }
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: _caja,
      child: Row(
        children: [
          Semantics(button: true, label: 'Ver la foto', child: GestureDetector(onTap: () => _verFoto(p), child: _miniatura(p, 72))),
          const SizedBox(width: 12),
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(onPressed: () => _tomar(p, ImageSource.camera), icon: const Icon(Icons.photo_camera_outlined, size: 18), label: const Text('Repetir')),
                if (_e.fotos[p.id] != null) OutlinedButton(key: ValueKey('vk_quitar_${p.id}'), onPressed: () => _e.quitarFoto(p), child: const Text('Quitar')),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Lo que va a bordo ──────────────────────────────────────

  Widget _docs() => ListView(
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
        children: [
          _h('¿Va todo a bordo?', sub: 'Lo que este vehículo tiene registrado. Lo que no esté, márcalo «No».'),
          if (_e.docsSinResponder > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  key: const ValueKey('vk_todo_si'),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    _e.todoABordo();
                  },
                  icon: const Icon(Icons.check_rounded, size: 20),
                  label: const Text('Todo está a bordo', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          for (final d in _e.docs) _doc(d),
        ],
      );

  Widget _doc(Map<String, dynamic> d) {
    final clave = aTexto(d['clave']);
    final r = _e.respuestasDocs[clave];
    final sub = [aTexto(d['grupo']) == 'herramienta' ? 'Herramienta' : 'Documento', aTexto(d['detalle'])].where((t) => t.isNotEmpty).join(' · ');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: _caja,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(aTexto(d['titulo']), style: TextStyle(fontSize: 15, height: 1.25, fontWeight: FontWeight.w800, color: _tinta)),
                    Text(sub, style: TextStyle(fontSize: 12.5, color: _gris)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              _SiNo(clave: clave, valor: r?.estado ?? '', alElegir: (v) => _e.marcarDoc(clave, v)),
            ],
          ),
          if (r?.estado == 'no')
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: CampoObsCheckin(key: ValueKey('vk_doc_obs_$clave'), valor: r?.obs ?? '', alCambiar: (t) => _e.escribirDoc(clave, t), pista: '¿Qué pasó? (opcional)', lineas: 1),
            ),
        ],
      ),
    );
  }

  // ── Lo que va al taller ────────────────────────────────────

  void _agregarReparacion() {
    if (_e.agregarReparacion(_nueva.text)) _nueva.clear();
  }

  Widget _reparar() {
    final hs = _e.hallazgos;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
      children: [
        _h('¿Algo para el taller?', sub: hs.isNotEmpty ? 'Esto salió regular o mal. Marca lo que hay que reparar: se planifica al firmar.' : 'Nada salió mal. Si viste algo más, anótalo aquí.'),
        for (final p in hs) _hallazgo(p),
        for (final r in _e.repsSueltas) _tarjetaReparacion(r),
        if (_e.repsGuardadas.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4, bottom: 10), child: Text('Ya anotadas: ${_e.repsGuardadas.join(', ')}.', style: TextStyle(fontSize: 13.5, height: 1.35, color: _gris))),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('vk_rep_nueva'),
                controller: _nueva,
                maxLength: 150,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _agregarReparacion(),
                decoration: decoracionCheckin('Otra reparación'),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(height: 48, child: OutlinedButton(key: const ValueKey('vk_rep_mas'), onPressed: _agregarReparacion, child: const Text('Agregar'))),
          ],
        ),
      ],
    );
  }

  Widget _casilla(bool on) => Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(color: on ? _azulBoton : null, borderRadius: BorderRadius.circular(7), border: on ? null : Border.all(color: pal.claro(const Color(0xFFCBD5E1)), width: 2)),
        child: on ? const Icon(Icons.check_rounded, size: 17, color: Colors.white) : null,
      );

  Widget _hallazgo(PasoInspeccion p) {
    final r = _e.repDe(p);
    final detalle = [p.seccion, _e.obs[p.id] ?? ''].where((t) => t.isNotEmpty).join(' · ');
    return Container(
      key: ValueKey('vk_hallazgo_${p.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(16), border: Border.all(color: r != null ? _azulBoton : _linea)),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              button: true,
              selected: r != null,
              child: InkWell(
                key: ValueKey('vk_rep_de_${p.id}'),
                onTap: () => _e.alternarReparacion(p),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      _casilla(r != null),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.texto, style: TextStyle(fontSize: 15, height: 1.25, fontWeight: FontWeight.w800, color: _tinta)),
                            Text(detalle, style: TextStyle(fontSize: 12.5, color: _gris)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (r != null) Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), child: _camposReparacion(r)),
          ],
        ),
      ),
    );
  }

  Widget _tarjetaReparacion(ReparacionPedida r) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 12),
        decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(16), border: Border.all(color: _azulBoton)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(r.titulo, style: TextStyle(fontSize: 15, height: 1.25, fontWeight: FontWeight.w800, color: _tinta))),
                IconButton(tooltip: 'Quitar ${r.titulo}', onPressed: () => _e.quitarReparacion(r), icon: Icon(Icons.close_rounded, color: _suave)),
              ],
            ),
            Padding(padding: const EdgeInsets.only(right: 8), child: _camposReparacion(r)),
          ],
        ),
      );

  Future<void> _elegirFecha(ReparacionPedida r) async {
    final hoy = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(r.fecha) ?? hoy,
      firstDate: DateTime(hoy.year - 1),
      lastDate: DateTime(hoy.year + 3),
      helpText: 'Para cuándo',
    );
    if (d == null) return;
    _e.cambiarReparacion(r, fecha: '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
  }

  static String _fechaBonita(String f) {
    final d = DateTime.tryParse(f);
    return d == null ? 'Sin fecha' : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  Widget _camposReparacion(ReparacionPedida r) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: _linea)),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _e.tiposReparacion.containsKey(r.tipo) ? r.tipo : null,
                      isExpanded: true,
                      hint: const Text('Tipo'),
                      items: [for (final t in _e.tiposReparacion.entries) DropdownMenuItem(value: t.key, child: Text(t.value, overflow: TextOverflow.ellipsis))],
                      onChanged: (v) {
                        if (v != null) _e.cambiarReparacion(r, tipo: v);
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 46,
                  child: OutlinedButton.icon(
                    onPressed: () => _elegirFecha(r),
                    icon: const Icon(Icons.event_outlined, size: 18),
                    label: Text(r.fecha.isEmpty ? 'Para cuándo' : _fechaBonita(r.fecha), maxLines: 1, overflow: TextOverflow.ellipsis),
                    style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          CampoObsCheckin(key: ValueKey('vk_rep_desc_${identityHashCode(r)}'), valor: r.descripcion, alCambiar: (t) => _e.cambiarReparacion(r, descripcion: t), pista: 'Qué hay que hacer', lineas: 1),
        ],
      );

  // ── Revisar ────────────────────────────────────────────────

  Color _colorDe(int pct) => pal.oscuro(colorDeHex(colorDePctVehiculo(pct), _acento));

  Widget _grupo(String t) => Padding(padding: const EdgeInsets.fromLTRB(2, 0, 2, 8), child: Text(t, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _suave)));

  Widget _lista(List<Widget> filas) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        clipBehavior: Clip.antiAlias,
        decoration: _caja,
        child: Material(type: MaterialType.transparency, child: Column(children: filas)),
      );

  Widget _filaLista({required Key key, required String titulo, required String linea, required VoidCallback alTocar, required bool primera, Widget? fin}) => InkWell(
        key: key,
        onTap: alTocar,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(border: primera ? null : Border(top: BorderSide(color: _linea))),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _tinta)),
                    if (linea.isNotEmpty) Text(linea, style: TextStyle(fontSize: 12.5, color: _gris, fontFeatures: _cifras)),
                  ],
                ),
              ),
              if (fin != null) ...[const SizedBox(width: 10), fin],
              Icon(Icons.chevron_right_rounded, color: pal.oscuro(const Color(0xFF94A3B8))),
            ],
          ),
        ),
      );

  String _faltaParaFirmar() {
    final m = _e.faltanMarcas;
    final f = _e.faltanFotos;
    final o = _e.faltanObs;
    final d = _e.docsSinResponder;
    return [
      if (m > 0) '$m por marcar',
      if (f > 0) '$f ${f == 1 ? 'foto' : 'fotos'}',
      if (o > 0) '$o ${o == 1 ? 'observación' : 'observaciones'}',
      if (d > 0) '$d ${d == 1 ? 'documento o herramienta' : 'documentos o herramientas'}',
    ].join(', ');
  }

  Widget _revisar() {
    final pct = _e.porcentaje;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
      children: [
        _h('Revisa antes de enviar'),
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
                  Text('$pct %', style: TextStyle(fontSize: 44, height: 1, fontWeight: FontWeight.w900, letterSpacing: -1.2, color: _colorDe(pct), fontFeatures: _cifras)),
                  const SizedBox(width: 10),
                  Expanded(child: Text('${_e.puntaje} de ${_e.maximo} puntos', style: TextStyle(fontSize: 14, color: _gris, fontFeatures: _cifras))),
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: (pct / 100).clamp(0.0, 1.0), minHeight: 8, color: _colorDe(pct), backgroundColor: _linea)),
            ],
          ),
        ),
        if (!_e.listaParaFirmar)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
            decoration: BoxDecoration(color: pal.claro(const Color(0xFFFEF3C7)), borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.claro(const Color(0xFFFCD34D)))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Para firmar falta', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _ambar)),
                Padding(padding: const EdgeInsets.only(top: 2), child: Text('${_faltaParaFirmar()}. Puedes guardarla y seguir después.', style: TextStyle(fontSize: 13.5, height: 1.35, color: _ambar))),
              ],
            ),
          ),
        _grupo('Por sección'),
        _lista([
          for (var s = 0; s < _e.secciones.length; s++) _filaSeccionRevisar(s),
        ]),
        if (_e.reps.isNotEmpty) ...[
          _grupo('A reparación'),
          _lista([
            for (final (k, r) in _e.reps.indexed)
              _filaLista(key: ValueKey('vk_rev_rep_$k'), titulo: r.titulo, linea: _e.tiposReparacion[r.tipo] ?? '', primera: k == 0, alTocar: () => _e.irAFase(FaseInspeccion.reparar)),
          ]),
        ],
        _grupo('Comentario final · opcional'),
        CampoObsCheckin(key: const ValueKey('vk_final'), valor: _e.comentario, alCambiar: _e.escribirComentario, pista: 'Algo que deba saberse de este vehículo', max: 5000, lineas: 3),
      ],
    );
  }

  Widget _filaSeccionRevisar(int s) {
    final ps = _e.pasosDe(s);
    final puntos = ps.fold<int>(0, (t, p) => t + _e.puntosDe(p));
    final maximo = ps.length * 10;
    final pct = maximo > 0 ? (puntos / maximo * 100).round() : 0;
    return _filaLista(
      key: ValueKey('vk_rev_$s'),
      titulo: _e.secciones[s],
      linea: '${ps.where(_e.completa).length} de ${ps.length}',
      primera: s == 0,
      alTocar: () => _e.irASeccion(s),
      fin: Text('$pct %', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _colorDe(pct), fontFeatures: _cifras)),
    );
  }

  // ── La firma ───────────────────────────────────────────────

  Future<void> _elegirDocumento() async {
    final opcion = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: _papel,
      builder: (hoja) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(key: const ValueKey('vk_doc_camara'), leading: const Icon(Icons.photo_camera_outlined), title: const Text('Tomarle una foto al papel'), onTap: () => Navigator.of(hoja).pop('camara')),
            ListTile(leading: const Icon(Icons.description_outlined), title: const Text('Elegir un archivo'), subtitle: const Text('PDF, Word o una imagen'), onTap: () => Navigator.of(hoja).pop('archivo')),
          ],
        ),
      ),
    );
    if (!mounted || opcion == null) return;
    if (opcion == 'camara') {
      final f = await _pedirFoto(ImageSource.camera);
      if (f != null && mounted) setState(() => _e.firmado = (archivo: f, nombre: 'firma.jpg', tipo: 'image/jpeg'));
      return;
    }
    try {
      final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf', 'doc', 'docx', 'jpg', 'jpeg', 'png', 'webp'], allowMultiple: false);
      final x = r == null || r.files.isEmpty ? null : r.files.first;
      final ruta = x?.path;
      if (x == null || ruta == null || !mounted) return;
      if (x.size > 15 * 1024 * 1024) return _malo('El documento firmado debe pesar menos de 15 MB.');
      setState(() => _e.firmado = (archivo: File(ruta), nombre: x.name, tipo: null));
    } on PlatformException {
      _malo('No se pudo abrir el selector de archivos.');
    }
  }

  Widget _pantallaFirma() {
    final chofer = aTexto(_e.vehiculo?['responsable']).isEmpty ? 'el chofer' : aTexto(_e.vehiculo?['responsable']);
    final titulo = _h('Firma del chofer', sub: 'Pásale el teléfono a $chofer para que firme que está conforme.');
    final doc = _e.firmado;
    if (doc != null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
        children: [
          titulo,
          Container(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            decoration: _caja,
            child: Row(
              children: [
                Icon(Icons.check_circle_rounded, color: _verde),
                const SizedBox(width: 10),
                Expanded(child: Text(doc.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _tinta))),
                TextButton(key: const ValueKey('vk_doc_quitar'), onPressed: () => setState(() => _e.firmado = null), child: const Text('Quitar')),
              ],
            ),
          ),
        ],
      );
    }
    // Sin deslizar: un trazo vertical movería la lista en vez de dibujar.
    return LayoutBuilder(
      builder: (_, caja) => ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 8),
        children: [
          titulo,
          LienzoFirma(c: _firma, alto: (caja.maxHeight - 212).clamp(120.0, 320.0)),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Expanded(child: Text('${_e.puntaje} de ${_e.maximo} puntos · ${_e.porcentaje} %', style: TextStyle(fontSize: 13, color: _gris, fontFeatures: _cifras))),
                TextButton(key: const ValueKey('vk_firma_borrar'), onPressed: _firma.borrar, child: const Text('Borrar')),
              ],
            ),
          ),
          Center(child: TextButton(key: const ValueKey('vk_doc_firmado'), onPressed: _elegirDocumento, child: const Text('Subir el documento firmado en papel'))),
        ],
      ),
    );
  }

  // ── Listo ──────────────────────────────────────────────────

  Widget _listo() {
    final r = _e.hecho ?? const <String, dynamic>{};
    final pct = aInt(r['pct']);
    final color = pal.oscuro(colorDeHex(aTexto(r['color']), _verde));
    final firmada = aBool(r['firmada']);
    final planificadas = aInt(r['planificadas']);
    final codigo = aTexto(r['codigo']);
    final texto = firmada
        ? 'Inspección $codigo firmada.${planificadas == 1 ? ' Se planificó 1 reparación.' : (planificadas > 1 ? ' Se planificaron $planificadas reparaciones.' : '')}'
        : 'Inspección $codigo guardada sin firmar. La sigues cuando quieras.';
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
              child: Text('$pct %', textAlign: TextAlign.center, style: TextStyle(fontSize: 60, height: 1, fontWeight: FontWeight.w900, letterSpacing: -1.8, color: color, fontFeatures: _cifras)),
            ),
            const SizedBox(height: 10),
            Center(child: Pastilla(aTexto(r['estado']), fondo: const Color(0xFFF1F5F9), letra: const Color(0xFF475569), grande: true)),
            const SizedBox(height: 12),
            Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 15.5, height: 1.35, color: _suave)),
            const SizedBox(height: 22),
            SizedBox(
              height: 50,
              child: FilledButton(
                key: const ValueKey('vk_listo'),
                onPressed: _terminar,
                style: FilledButton.styleFrom(backgroundColor: _azulBoton, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                child: const Text('Listo', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ),
            ),
            if (!_e.vinoDeFuera) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 50,
                child: OutlinedButton(
                  key: const ValueKey('vk_otro'),
                  onPressed: () {
                    _buscar.clear();
                    _firma.borrar();
                    _e.otraInspeccion();
                  },
                  style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                  child: const Text('Revisar otro vehículo', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Sí o No, pegados, de lo que va a bordo.
class _SiNo extends StatelessWidget {
  const _SiNo({required this.clave, required this.valor, required this.alElegir});

  final String clave;
  final String valor;
  final ValueChanged<String> alElegir;

  Widget _boton(String v, String texto, Color color) {
    final on = valor == v;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? color : pal.claro(const Color(0xFFF1F5F9)),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          key: ValueKey('vk_doc_${v}_$clave'),
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            HapticFeedback.selectionClick();
            alElegir(v);
          },
          child: SizedBox(
            width: 52,
            height: 44,
            child: Center(child: Text(texto, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: on ? Colors.white : _suave))),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [_boton('si', 'Sí', _verdeBoton), const SizedBox(width: 6), _boton('no', 'No', const Color(0xFFB91C1C))],
      );
}

/// Los miles con punto mientras se teclea: «423.533» se lee de una ojeada contra el tablero.
class _MilesAlTeclear extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue antes, TextEditingValue ahora) {
    var digitos = ahora.text.replaceAll(RegExp(r'\D'), '');
    if (digitos.length > 9) digitos = digitos.substring(0, 9);
    final texto = digitos.isEmpty ? '' : conMiles(int.parse(digitos));
    return TextEditingValue(text: texto, selection: TextSelection.collapsed(offset: texto.length));
  }
}

class _CampoKm extends StatefulWidget {
  const _CampoKm({required this.valor, required this.alCambiar, required this.alTerminar});

  final String valor;
  final ValueChanged<String> alCambiar;
  final VoidCallback alTerminar;

  @override
  State<_CampoKm> createState() => _CampoKmState();
}

class _CampoKmState extends State<_CampoKm> {
  late final _c = TextEditingController(text: widget.valor.isEmpty ? '' : conMiles(int.tryParse(widget.valor) ?? 0));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: Container(
            padding: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: _tinta, width: 2))),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('vk_km'),
                    controller: _c,
                    autofocus: widget.valor.isEmpty,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    textInputAction: TextInputAction.done,
                    inputFormatters: [_MilesAlTeclear()],
                    onChanged: (t) => widget.alCambiar(t.replaceAll('.', '')),
                    onSubmitted: (_) => widget.alTerminar(),
                    style: TextStyle(fontSize: 42, height: 1.1, fontWeight: FontWeight.w900, letterSpacing: -0.4, color: _tinta, fontFeatures: _cifras),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                      hintText: '0',
                      hintStyle: TextStyle(fontSize: 42, fontWeight: FontWeight.w900, color: pal.claro(const Color(0xFFCBD5E1))),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text('km', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _gris)),
              ],
            ),
          ),
        ),
      );
}
