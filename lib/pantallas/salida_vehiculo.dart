import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;

import '../api/api.dart';
import '../estado/salida_vehiculo_estado.dart';
import '../modelos/fichas.dart' show tonoAmbar, tonoAzul, tonoGris;
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/checkin_piezas.dart' show BotonObservacionCheckin, CampoObsCheckin, EntraCheckin, VentanaEnvioCheckin, decoracionCheckin, vacioCheckin;
import '../ui/cuatro_fotos.dart';
import '../ui/ficha_comun.dart' show CargandoFicha;
import '../ui/vehiculos_comun.dart' show PlacaVehiculo;

// «Marcar salida», del ⊞ (app 0.9.43, 18 nov 2026), como la herramienta del chat web (`chat/salida_vehiculo.blade.php`):
// - los carros, cada uno con su última salida de hoy («Salió 9:44 am a Galpón»);
// - la salida: «¿A dónde va?» en grande (los destinos más usados, a un toque), las 4 fotos —las mismas vistas del lavado,
//   con la cámara DE LA APP y seguidas, rodeando el carro— y la observación;
// - el «Listo», con a dónde va.
// Solo la salida: ni el regreso ni el kilometraje (decisión del usuario). «Atrás» vuelve a los carros y lo escrito se queda.

Color get _suelo => pal.pantalla(pal.superficie);
Color get _papel => pal.tarjeta;
Color get _tinta => pal.tinta;
Color get _suave => pal.oscuro(const Color(0xFF334155));
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));
Color get _rojo => pal.oscuro(const Color(0xFFB91C1C));

const _azulBoton = Color(0xFF1D4ED8);
const _verdeBoton = Color(0xFF15803D);

/// Abre la herramienta. Devuelve el aviso para el chat (las salidas marcadas), o null si no se marcó ninguna.
Future<String?> abrirSalidaVehiculo(BuildContext context, {required Api api, int conv = 0}) =>
    Navigator.of(context).push<String>(MaterialPageRoute<String>(builder: (_) => SalidaVehiculoPantalla(estado: SalidaVehiculoEstado(api, conv: conv))));

class SalidaVehiculoPantalla extends StatefulWidget {
  const SalidaVehiculoPantalla({super.key, required this.estado});

  final SalidaVehiculoEstado estado;

  @override
  State<SalidaVehiculoPantalla> createState() => _SalidaVehiculoPantallaState();
}

class _SalidaVehiculoPantallaState extends State<SalidaVehiculoPantalla> {
  // El estado se guarda UNA vez: el `builder` de la ruta vuelve a correr cuando se reconstruye el Navigator (al cambiar la
  // apariencia, p. ej. el modo noche automático) y trae un estado nuevo, sin abrir: la lista vacía y lo escrito perdido.
  late final SalidaVehiculoEstado _e = widget.estado;
  final _buscar = TextEditingController();
  final _destino = TextEditingController();
  final _focoDestino = FocusNode();
  bool _haciaAtras = false;
  bool _camara = false;

  /// El carro cuyo destino está en la casilla: al abrir otro, la casilla toma el suyo.
  int _destinoDe = -1;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _e.abrir();
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    _e.cerrar();
    _buscar.dispose();
    _destino.dispose();
    _focoDestino.dispose();
    super.dispose();
  }

  void _alCambiar() {
    if (!mounted) return;
    final id = _e.fase == FaseSalida.salida ? (_e.carro?.id ?? 0) : -1;
    if (id != _destinoDe) {
      _destinoDe = id;
      if (id >= 0) _destino.text = _e.destino;
    }
    setState(() {});
  }

  /// Un aviso abajo. Con el botón grande del pie a la vista, por encima de él: tapado, el siguiente toque daría en el aviso.
  void _aviso(String t, {bool mal = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(t),
        behavior: SnackBarBehavior.floating,
        margin: _e.fase == FaseSalida.salida ? const EdgeInsets.fromLTRB(15, 5, 15, 92) : null,
        backgroundColor: mal ? const Color(0xFF991B1B) : null,
      ));
  }

  /// Cierra la herramienta, con el aviso para el chat. Una salida a medias vive solo en memoria: antes de perderla, pregunta.
  Future<void> _salir() async {
    if (_e.haySinEnviar) {
      final salir = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('¿Salir sin marcar?'),
          content: const Text('Hay una salida a medias, con fotos o con a dónde va. Si sales, se pierde.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Seguir aquí')),
            FilledButton(
              key: const ValueKey('sv_confirmar'),
              onPressed: () => Navigator.of(d).pop(true),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB91C1C), foregroundColor: Colors.white),
              child: const Text('Salir'),
            ),
          ],
        ),
      );
      if (salir != true || !mounted) return;
    }
    Navigator.of(context).pop(_e.avisoParaElChat);
  }

  void _atras() {
    if (_e.enviando) return;
    FocusScope.of(context).unfocus();
    _haciaAtras = true;
    if (!_e.atras()) _salir();
  }

  @override
  Widget build(BuildContext context) {
    final raiz = _e.fase != FaseSalida.salida;
    return PopScope(
      // En los carros o en el «Listo», «atrás» sale; con algo que avisar al chat o una salida a medias, por `_salir`.
      canPop: !_e.enviando && raiz && _e.avisoParaElChat == null && !_e.haySinEnviar,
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
                  Align(alignment: Alignment.centerLeft, child: IconButton(tooltip: 'Cerrar', onPressed: _salir, icon: Icon(Icons.close_rounded, color: _tinta))),
                  Expanded(child: CargandoFicha(error: _e.error, alReintentar: _e.errorFijo ? null : _e.abrir)),
                ])
              else
                Column(
                  children: [
                    _cabecera(),
                    Expanded(
                      child: AbsorbPointer(
                        absorbing: _e.enviando,
                        child: EntraCheckin(key: ValueKey('${_e.fase.name}_${_e.carro?.id ?? 0}'), atras: _haciaAtras, child: _cuerpo()),
                      ),
                    ),
                    if (_e.fase == FaseSalida.salida) _pie(),
                  ],
                ),
              if (_e.enviando)
                VentanaEnvioCheckin(
                  titulo: 'Marcando la salida',
                  texto: 'Las 4 fotos y a dónde va.',
                  detalle: _e.progreso < 1 ? 'Subiendo las fotos…' : 'Guardando…',
                  avance: _e.progreso,
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ── La cabecera y el pie ───────────────────────────────────

  Widget _cabecera() {
    final c = _e.carro;
    final raiz = _e.fase != FaseSalida.salida;
    final sub = c != null && _e.fase != FaseSalida.carros ? '${c.nombre}${c.placa.isEmpty ? '' : ' · ${c.placa}'}' : conMayuscula(diaLargoDe(_e.hoy));
    return Container(
      color: _papel,
      padding: const EdgeInsets.fromLTRB(4, 4, 14, 10),
      child: Row(
        children: [
          IconButton(tooltip: raiz ? 'Cerrar' : 'Atrás', onPressed: _atras, icon: Icon(raiz ? Icons.close_rounded : Icons.arrow_back_rounded, color: _tinta)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_e.fase == FaseSalida.listo ? 'Salida marcada' : 'Marcar salida',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta)),
                if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: _gris)),
              ],
            ),
          ),
          if (_e.fase != FaseSalida.listo) ...[const SizedBox(width: 6), BotonObservacionCheckin(api: _e.api, conv: _e.conv)],
        ],
      ),
    );
  }

  /// Un solo botón grande, como la web: mientras falten fotos abre la cámara en la que sigue; con las 4, marca la salida.
  Widget _pie() {
    final listas = _e.listas;
    final texto = listas ? 'Marcar salida' : (_e.cuantas == 0 ? 'Tomar las 4 fotos' : 'Seguir: ${_e.nombreDe(_e.siguienteVista).toLowerCase()}');
    return Material(
      color: _papel,
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: SizedBox(
          height: 56,
          width: double.infinity,
          child: FilledButton.icon(
            key: const ValueKey('sv_seguir'),
            onPressed: _e.enviando ? null : (listas ? _marcar : () => _tomar()),
            icon: Icon(listas ? Icons.arrow_forward_rounded : Icons.photo_camera_outlined, size: 22),
            label: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
            style: FilledButton.styleFrom(
              backgroundColor: listas ? _verdeBoton : _azulBoton,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cuerpo() => switch (_e.fase) {
        FaseSalida.carros => _carros(),
        FaseSalida.salida => _salida(),
        FaseSalida.listo => _listo(),
      };

  Widget _h(String t, {String? sub}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t, style: TextStyle(fontSize: 22, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: _tinta)),
            if (sub != null && sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(sub, style: TextStyle(fontSize: 14, height: 1.35, color: _gris))),
          ],
        ),
      );

  // ── Los carros ─────────────────────────────────────────────

  Widget _carros() {
    final n = _e.salidasDeHoy;
    final sub = n == 0 ? 'Ninguna salida marcada hoy' : (n == 1 ? '1 salida marcada hoy' : '$n salidas marcadas hoy');
    final lista = _e.lista(_buscar.text);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
      itemCount: lista.length + 1,
      itemBuilder: (_, k) {
        if (k > 0) return _filaCarro(lista[k - 1]);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _h('¿Qué carro va a salir?', sub: sub),
            if (_e.vehiculos.length > 6)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(
                  key: const ValueKey('sv_buscar'),
                  controller: _buscar,
                  autocorrect: false,
                  onChanged: (_) => setState(() {}),
                  decoration: decoracionCheckin('Buscar por modelo o placa', icono: Icons.search_rounded),
                ),
              ),
            if (_e.vehiculos.isEmpty)
              vacioCheckin('No hay vehículos activos', 'Se agregan en Control de vehículos.')
            else if (lista.isEmpty)
              vacioCheckin('Ningún vehículo coincide', 'Prueba con la placa.'),
          ],
        );
      },
    );
  }

  Widget _filaCarro(CarroSalida v) {
    final u = v.ultima;
    final salio = u != null;
    final faltaRevision = !v.revisionDiariaHoy;
    final tono = salio ? tonoAzul : tonoGris;
    final tonoIcono = faltaRevision ? tonoAmbar : tono;
    final linea = [v.detalle, if (u != null) primerNombreDe(u.por)].where((x) => x.isNotEmpty).join(' · ');
    final chip = u != null ? 'Salió ${u.hora} a ${u.destino}${v.hoy > 1 ? ' · ${v.hoy} salidas hoy' : ''}' : 'Sin salidas hoy';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Apretable(
        escala: 0.985,
        child: Material(
          color: _papel,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            key: ValueKey('sv_carro_${v.id}'),
            borderRadius: BorderRadius.circular(16),
            onTap: () => _elegir(v),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: faltaRevision ? tonoAmbar.borde : _linea),
              ),
              child: Row(
                children: [
                  CuadroDeEstado(icono: Icons.directions_car_filled_rounded, tono: tonoIcono),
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
                            Text(v.nombre.isEmpty ? 'Vehículo' : v.nombre, style: TextStyle(fontSize: 16, height: 1.25, fontWeight: FontWeight.w800, color: _tinta)),
                            PlacaVehiculo(v.placa),
                          ],
                        ),
                        if (linea.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(linea, style: TextStyle(fontSize: 12.5, color: _gris))),
                        const SizedBox(height: 7),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (faltaRevision)
                              ChipDeEstado(
                                '⚠ Falta revisión diaria hoy',
                                tonoAmbar,
                                key: ValueKey('sv_falta_revision_${v.id}'),
                              ),
                            ChipDeEstado(chip, tono, key: ValueKey('sv_chip_${v.id}')),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(faltaRevision ? Icons.lock_outline_rounded : Icons.chevron_right_rounded, color: faltaRevision ? tonoAmbar.letra : _gris),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _elegir(CarroSalida v) {
    if (_e.enviando) return;
    if (!v.revisionDiariaHoy) {
      HapticFeedback.mediumImpact();
      final nombre = v.nombre.isEmpty ? 'este vehículo' : v.nombre;
      _aviso('Debes hacer la revisión diaria de $nombre antes de marcar su salida.', mal: true);
      return;
    }
    HapticFeedback.selectionClick();
    _haciaAtras = false;
    if (_e.elegir(v)) _aviso('Seguimos donde ibas: lo que habías puesto sigue aquí.');
  }

  // ── La salida ──────────────────────────────────────────────

  Widget _salida() {
    final faltaDestino = _e.falta == 'destino';
    final elegido = SalidaVehiculoEstado.limpiarDestino(_e.destino);
    final n = _e.cuantas;
    final total = _e.angulos.length;
    final borde = faltaDestino ? _rojo : pal.claro(const Color(0xFFCBD5E1));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
      children: [
        Text('¿A dónde va?', style: TextStyle(fontSize: 22, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: _tinta)),
        const SizedBox(height: 10),
        // El dato de la salida, en grande (`.sv-destino` de la web).
        TextField(
          key: const ValueKey('sv_destino'),
          controller: _destino,
          focusNode: _focoDestino,
          maxLength: 200,
          autocorrect: false,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          onChanged: _e.ponerDestino,
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: _tinta),
          decoration: InputDecoration(
            hintText: 'Ciudad, cliente o tienda',
            hintStyle: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: pal.oscuro(const Color(0xFF64748B))),
            counterText: '',
            filled: true,
            fillColor: _papel,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
            prefixIcon: Icon(Icons.place_outlined, color: faltaDestino ? _rojo : _gris),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: borde, width: faltaDestino ? 2.5 : 1.5)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: faltaDestino ? _rojo : pal.oscuro(_azulBoton), width: 2.5)),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: borde, width: 1.5)),
          ),
        ),
        if (faltaDestino)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text('Escribe a dónde va: la ciudad, el cliente o la tienda.', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _rojo)),
          ),
        if (_e.destinos.isNotEmpty) ...[
          const SizedBox(height: 12),
          Semantics(
            label: 'Destinos recientes',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final d in _e.destinos) _destinoRapido(d, elegido == d)],
            ),
          ),
        ],
        const SizedBox(height: 26),
        Padding(padding: const EdgeInsets.only(bottom: 10), child: CuentaDeFotos(titulo: 'Las 4 fotos de la salida', hechas: n, total: total, grande: true)),
        CuatroFotos(vistas: _e.angulos, fotos: _e.fotos, falta: _e.falta, prefijo: 'sv', alTocar: _tocarVista),
        if (n < total)
          Center(
            child: TextButton(
              key: const ValueKey('sv_galeria'),
              onPressed: _deLaGaleria,
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              child: const Text('o elegir de la galería', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
            ),
          ),
        SizedBox(height: n < total ? 6 : 20),
        Text('Observación · opcional', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _suave)),
        const SizedBox(height: 6),
        CampoObsCheckin(
          key: const ValueKey('sv_observacion'),
          valor: _e.observacion,
          alCambiar: (t) => _e.observacion = t,
          pista: 'Lo que lleva, quién va con el chofer…',
          max: 1000,
        ),
      ],
    );
  }

  /// Un destino reciente, a un toque (`.sv-recientes` de la web): el elegido, lleno.
  Widget _destinoRapido(String d, bool elegido) {
    return Semantics(
      button: true,
      selected: elegido,
      child: Apretable(
        escala: 0.96,
        child: Material(
          color: elegido ? _azulBoton : _papel,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            key: ValueKey('sv_destino_$d'),
            borderRadius: BorderRadius.circular(999),
            onTap: () => _ponerDestino(d),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: elegido ? _azulBoton : pal.claro(const Color(0xFFCBD5E1)))),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.place_outlined, size: 16, color: elegido ? Colors.white : _gris),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(d, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: elegido ? Colors.white : _tinta)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _ponerDestino(String d) {
    HapticFeedback.selectionClick();
    _destino.value = TextEditingValue(text: d, selection: TextSelection.collapsed(offset: d.length));
    _e.ponerDestino(d);
  }

  /// Las que faltan, seguidas y sin salir de la cámara. [desde]: un hueco vacío tocado va primero.
  Future<void> _tomar({String desde = ''}) async {
    if (_camara || _e.enviando) return;
    FocusScope.of(context).unfocus();
    final faltan = [for (final a in _e.faltan) a.clave];
    if (desde.isNotEmpty) {
      faltan
        ..remove(desde)
        ..insert(0, desde);
    }
    if (faltan.isEmpty) return;
    await _abrirCamara(faltan);
  }

  Future<void> _abrirCamara(List<String> claves) async {
    _camara = true;
    try {
      final tomadas = await tomarFotosEnSerie(context, [for (final k in claves) _e.nombreDe(k)], lado: 1600, calidad: 82);
      if (tomadas == null || !mounted) return;
      _poner([for (var i = 0; i < tomadas.length && i < claves.length; i++) (clave: claves[i], foto: File(tomadas[i].path))]);
    } finally {
      _camara = false;
    }
  }

  void _tocarVista(String clave) {
    if (_e.fotos[clave] == null) {
      _tomar(desde: clave);
    } else if (!_camara && !_e.enviando) {
      FocusScope.of(context).unfocus();
      _abrirCamara([clave]);
    }
  }

  Future<void> _deLaGaleria() async {
    final k = _e.siguienteVista;
    if (k.isEmpty || _camara) return;
    _camara = true;
    try {
      final x = await pedirFoto(context, ImageSource.gallery, lado: 1600, calidad: 82);
      if (x == null || !mounted) return;
      _poner([(clave: k, foto: File(x.path))]);
    } finally {
      _camara = false;
    }
  }

  void _poner(List<({String clave, File foto})> tomadas) {
    String? error;
    for (final t in tomadas) {
      final e = _e.ponerFoto(t.clave, t.foto);
      error ??= e;
    }
    if (error != null) {
      HapticFeedback.mediumImpact();
      _aviso(error, mal: true);
    } else if (_e.listas && tomadas.isNotEmpty) {
      // El botón de abajo ya dice «Marcar salida»; si todavía no dice a dónde va, eso es lo que falta.
      HapticFeedback.lightImpact();
      if (SalidaVehiculoEstado.limpiarDestino(_e.destino).length < 3) _aviso('Listas las 4: falta a dónde va.');
    }
  }

  Future<void> _marcar() async {
    FocusScope.of(context).unfocus();
    final error = await _e.marcar();
    if (!mounted) return;
    _haciaAtras = false;
    if (error != null) {
      HapticFeedback.mediumImpact();
      _aviso(error, mal: true);
      if (_e.falta == 'destino') _focoDestino.requestFocus();
      return;
    }
    HapticFeedback.lightImpact();
  }

  // ── Listo ──────────────────────────────────────────────────

  Widget _listo() {
    final h = _e.hecho;
    if (h == null) return const SizedBox.shrink();
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: CirculoDeListo(icono: Icons.arrow_forward_rounded, fondo: pal.claro(const Color(0xFFDBEAFE)), color: pal.oscuro(_azulBoton))),
            const SizedBox(height: 18),
            Text('Salió el ${h.nombre}', textAlign: TextAlign.center, style: TextStyle(fontSize: 21, height: 1.25, fontWeight: FontWeight.w800, color: _tinta)),
            const SizedBox(height: 6),
            Text(
              h.hora.isEmpty ? 'La salida quedó en el chat con sus 4 fotos.' : '${h.hora} · la salida quedó en el chat con sus 4 fotos.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14.5, height: 1.4, color: _suave),
            ),
            const SizedBox(height: 18),
            // A dónde va (`.sv-rumbo` de la web).
            Center(
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 16, 10),
                decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(14), border: Border.all(color: _linea)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.place_rounded, color: pal.oscuro(_azulBoton)),
                    const SizedBox(width: 8),
                    Flexible(child: Text(h.destino, key: const ValueKey('sv_rumbo'), style: TextStyle(fontSize: 17, height: 1.25, fontWeight: FontWeight.w800, color: _tinta))),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 26),
            SizedBox(
              height: 56,
              child: FilledButton(
                key: const ValueKey('sv_listo'),
                onPressed: _salir,
                style: FilledButton.styleFrom(backgroundColor: _azulBoton, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                child: const Text('Listo', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 52,
              child: OutlinedButton(
                key: const ValueKey('sv_otra'),
                onPressed: () {
                  _haciaAtras = false;
                  _buscar.clear();
                  _e.otra();
                },
                style: OutlinedButton.styleFrom(foregroundColor: _tinta, side: BorderSide(color: _linea, width: 1.5), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                child: const Text('Marcar otra salida', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
