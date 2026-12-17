import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;

import '../api/api.dart';
import '../estado/lavado_vehiculo_estado.dart';
import '../modelos/fichas.dart' show Tono, tonoAmbar, tonoAzul, tonoGris, tonoRojo, tonoVerde, urlDelSitio;
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/checkin_piezas.dart' show BotonObservacionCheckin, CampoObsCheckin, EntraCheckin, VentanaEnvioCheckin, decoracionCheckin, vacioCheckin;
import '../ui/cuatro_fotos.dart';
import '../ui/ficha_comun.dart' show CargandoFicha, FotoDeRed;
import '../ui/vehiculos_comun.dart' show PlacaVehiculo;
import 'visor_imagenes.dart';

// «Lavado de carro», del ⊞ (app 0.9.43, 18 nov 2026), como la herramienta del chat web (`chat/lavado_vehiculo.blade.php`):
// - los carros, lo urgente arriba (lavándose, vencidos, de hoy) y cada uno del color de lo que le pasa, con la tira de
//   sus 10 días;
// - un carro sin lavar: las 4 fotos de ANTES y «Empezar el lavado»;
// - un carro lavándose: quién lo empezó y cuándo, «Tomar las fotos de después», «Lo termino más tarde» y, a quien puede,
//   «Cancelar este lavado»;
// - las 4 de DESPUÉS, cada una con la de antes tenue detrás (y en la esquina de la cámara) para encuadrarla igual, la
//   observación y «Terminar el lavado»;
// - el «Listo», con el día del próximo lavado.
// Las fotos, con la cámara DE LA APP y las 4 seguidas sin salir de ella (se rodea el carro). «Atrás» retrocede un paso.

Color get _suelo => pal.pantalla(pal.superficie);
Color get _papel => pal.tarjeta;
Color get _tinta => pal.tinta;
Color get _suave => pal.oscuro(const Color(0xFF334155));
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));

// De fondo de un botón con letra blanca: fijos, para que se lean de día y de noche (los de `checkin_piezas`).
const _azulBoton = Color(0xFF1D4ED8);
const _verdeBoton = Color(0xFF15803D);
const _rojoBoton = Color(0xFFB91C1C);

const _cifras = [FontFeature.tabularFigures()];

/// Abre la herramienta. Devuelve el aviso para el chat (los lavados terminados), o null si no se terminó ninguno.
Future<String?> abrirLavadoVehiculo(BuildContext context, {required Api api, int conv = 0}) =>
    Navigator.of(context).push<String>(MaterialPageRoute<String>(builder: (_) => LavadoVehiculoPantalla(estado: LavadoVehiculoEstado(api, conv: conv))));

/// El tono de cada estado: vencido en rojo, hoy en ámbar, lavándose en azul; al día y pronto, tranquilos.
Tono tonoDeLavado(String estado) => switch (estado) {
      'vencido' => tonoRojo,
      'toca' => tonoAmbar,
      'en_curso' => tonoAzul,
      'al_dia' => tonoVerde,
      _ => tonoGris,
    };

class LavadoVehiculoPantalla extends StatefulWidget {
  const LavadoVehiculoPantalla({super.key, required this.estado});

  final LavadoVehiculoEstado estado;

  @override
  State<LavadoVehiculoPantalla> createState() => _LavadoVehiculoPantallaState();
}

class _LavadoVehiculoPantallaState extends State<LavadoVehiculoPantalla> {
  // El estado se guarda UNA vez: el `builder` de la ruta vuelve a correr cuando se reconstruye el Navigator (al cambiar la
  // apariencia, p. ej. el modo noche automático) y trae un estado nuevo, sin abrir: la lista vacía y lo tomado perdido.
  late final LavadoVehiculoEstado _e = widget.estado;
  final _buscar = TextEditingController();

  /// Hacia dónde entra el paso que se pinta (como la web: atrás, desde la izquierda).
  bool _haciaAtras = false;

  /// La cámara ya está abierta: un segundo toque no abre otra encima.
  bool _camara = false;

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
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  /// Un aviso abajo. Con el botón grande del pie a la vista, por encima de él: tapado, el siguiente toque daría en el aviso.
  void _aviso(String t, {bool mal = false}) {
    final conPie = _e.fase == FaseLavado.antes || _e.fase == FaseLavado.despues;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(t),
        behavior: SnackBarBehavior.floating,
        margin: conPie ? const EdgeInsets.fromLTRB(15, 5, 15, 92) : null,
        backgroundColor: mal ? const Color(0xFF991B1B) : null,
      ));
  }

  /// Cierra la herramienta, con el aviso para el chat. Lo tomado sin enviar vive solo en memoria: antes de perderlo, pregunta.
  Future<void> _salir() async {
    if (_e.haySinEnviar) {
      final salir = await _confirmar(
        titulo: '¿Salir sin enviar?',
        texto: 'Lo que tomaste o escribiste todavía no se ha enviado. Si sales, se pierde.',
        si: 'Salir',
        no: 'Seguir aquí',
        peligro: true,
      );
      if (salir != true || !mounted) return;
    }
    Navigator.of(context).pop(_e.avisoParaElChat);
  }

  void _atras() {
    if (_e.enviando || _e.cancelando) return;
    _haciaAtras = true;
    if (!_e.atras()) _salir();
  }

  Future<bool?> _confirmar({required String titulo, required String texto, required String si, String no = 'No', bool peligro = false}) => showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(titulo),
          content: Text(texto),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text(no)),
            FilledButton(
              key: const ValueKey('lv_confirmar'),
              onPressed: () => Navigator.of(d).pop(true),
              style: peligro ? FilledButton.styleFrom(backgroundColor: _rojoBoton, foregroundColor: Colors.white) : null,
              child: Text(si),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final raiz = _e.fase == FaseLavado.carros || _e.fase == FaseLavado.listo;
    final ocupado = _e.enviando || _e.cancelando;
    return PopScope(
      // En los carros o en el «Listo», «atrás» sale; con un lavado terminado, sale llevando el aviso al chat, y con fotos sin
      // enviar, pregunta antes (`_salir`).
      canPop: !ocupado && raiz && _e.avisoParaElChat == null && !_e.haySinEnviar,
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
                        absorbing: ocupado,
                        child: EntraCheckin(key: ValueKey('${_e.fase.name}_${_e.carro?.id ?? 0}'), atras: _haciaAtras, child: _cuerpo()),
                      ),
                    ),
                    if (_e.fase == FaseLavado.antes || _e.fase == FaseLavado.despues) _pie(),
                  ],
                ),
              if (_e.enviando)
                VentanaEnvioCheckin(
                  titulo: _e.fase == FaseLavado.despues ? 'Terminando el lavado' : 'Empezando el lavado',
                  texto: _e.fase == FaseLavado.despues ? 'Las 4 fotos de después y la observación.' : 'Las 4 fotos de antes.',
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
    final raiz = _e.fase == FaseLavado.carros || _e.fase == FaseLavado.listo;
    final titulo = switch (_e.fase) {
      FaseLavado.carros => 'Lavado de carro',
      FaseLavado.antes => 'Fotos de antes',
      FaseLavado.lavando => 'Lavando',
      FaseLavado.despues => 'Fotos de después',
      FaseLavado.listo => 'Lavado listo',
    };
    final sub = c != null && _e.fase != FaseLavado.carros ? '${c.nombre}${c.placa.isEmpty ? '' : ' · ${c.placa}'}' : 'Cada carro, cada ${_e.cada} días';
    return Container(
      color: _papel,
      padding: const EdgeInsets.fromLTRB(4, 4, 14, 10),
      child: Row(
        children: [
          IconButton(
            tooltip: raiz ? 'Cerrar' : 'Atrás',
            onPressed: _atras,
            icon: Icon(raiz ? Icons.close_rounded : Icons.arrow_back_rounded, color: _tinta),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta)),
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: _gris)),
              ],
            ),
          ),
          if (_e.fase != FaseLavado.listo) ...[const SizedBox(width: 6), BotonObservacionCheckin(api: _e.api, conv: _e.conv)],
        ],
      ),
    );
  }

  /// Un solo botón grande, como la web: mientras falten fotos abre la cámara en la que sigue; con las 4, guarda.
  Widget _pie() {
    final despues = _e.fase == FaseLavado.despues;
    final listas = _e.listas;
    final (String texto, IconData icono, Color color) = listas
        ? (despues ? ('Terminar el lavado', Icons.check_rounded, _verdeBoton) : ('Empezar el lavado', Icons.check_rounded, _azulBoton))
        : (_e.cuantas == 0 ? 'Tomar las 4 fotos' : 'Seguir: ${_e.nombreDe(_e.siguienteVista).toLowerCase()}', Icons.photo_camera_outlined, _azulBoton);
    return Material(
      color: _papel,
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: SizedBox(
          height: 56,
          width: double.infinity,
          child: FilledButton.icon(
            key: const ValueKey('lv_seguir'),
            onPressed: _e.enviando ? null : (listas ? _enviar : () => _tomar()),
            icon: Icon(icono, size: 22),
            label: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
            style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
          ),
        ),
      ),
    );
  }

  Widget _cuerpo() => switch (_e.fase) {
        FaseLavado.carros => _carros(),
        FaseLavado.antes || FaseLavado.despues => _fotos(),
        FaseLavado.lavando => _lavando(),
        FaseLavado.listo => _listo(),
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
    final r = _e.resumen;
    final ya = r.vencidos + r.toca;
    final sub = '${ya == 0 ? 'Ninguno vencido' : (ya == 1 ? '1 carro toca lavarlo ya' : '$ya carros toca lavarlos ya')}${r.enCurso > 0 ? ' · ${r.enCurso} lavándose' : ''}';
    final lista = _e.lista(_buscar.text);
    return RefreshIndicator(
      onRefresh: _e.refrescar,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
        itemCount: lista.length + 1,
        itemBuilder: (_, k) {
          if (k > 0) return _filaCarro(lista[k - 1]);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _h('¿Qué carro vas a lavar?', sub: sub),
              if (_e.vehiculos.length > 6)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TextField(
                    key: const ValueKey('lv_buscar'),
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
      ),
    );
  }

  /// Lo que dice el estado de un carro, en palabras de la calle (`chipDe` de la web).
  String _textoDe(CarroLavado v) {
    final l = v.enCurso;
    if (l != null) {
      final cuando = l.fecha == _e.hoy ? l.hora : fechaCortaDe(l.fecha, _e.hoy);
      if (l.porId > 0 && l.porId == _e.usuario) return 'Lavándose · lo empezaste $cuando'.trim();
      final quien = primerNombreDe(l.por);
      return 'Lavándose · lo empezó ${quien.isEmpty ? '—' : quien} $cuando'.trim();
    }
    return switch (v.estado) {
      'vencido' => 'Vencido hace ${diasDe(-v.dias)}',
      'toca' => 'Le toca hoy',
      'pronto' => 'Le toca en ${diasDe(v.dias)}',
      _ => 'Al día · le toca en ${diasDe(v.dias)}',
    };
  }

  Widget _filaCarro(CarroLavado v) {
    final tono = tonoDeLavado(v.estado);
    final borde = switch (v.estado) {
      'vencido' => pal.claro(const Color(0xFFFECACA)),
      'en_curso' => pal.claro(const Color(0xFFBFDBFE)),
      _ => _linea,
    };
    final u = v.ultimo;
    final linea = u == null ? 'Sin lavados todavía' : 'Último: ${fechaCortaDe(u.fecha, _e.hoy)}${u.por.isEmpty ? '' : ' · ${primerNombreDe(u.por)}'}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Apretable(
        escala: 0.985,
        child: Material(
          color: _papel,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            key: ValueKey('lv_carro_${v.id}'),
            borderRadius: BorderRadius.circular(16),
            onTap: () => _elegir(v),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: borde, width: v.estado == 'vencido' || v.estado == 'en_curso' ? 1.5 : 1)),
              child: Row(
                children: [
                  CuadroDeEstado(icono: v.enCurso != null ? Icons.water_drop_rounded : Icons.directions_car_filled_rounded, tono: tono),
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
                        const SizedBox(height: 3),
                        Text(linea, style: TextStyle(fontSize: 12.5, color: _gris, fontFeatures: _cifras)),
                        const SizedBox(height: 7),
                        Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ChipDeEstado(_textoDe(v), tono, key: ValueKey('lv_chip_${v.id}')),
                            if (v.enCurso == null) _ciclo(v),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right_rounded, color: _gris),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Los días del ciclo, una raya por día, llenas las que ya pasaron (`.lv-ciclo` de la web); vencido, toda en rojo.
  Widget _ciclo(CarroLavado v) {
    final cada = _e.cada;
    final pasados = (cada - v.dias).clamp(0, cada);
    final vencido = v.estado == 'vencido';
    final lleno = v.estado == 'pronto' || v.estado == 'toca' ? const Color(0xFFFCD34D) : const Color(0xFF86EFAC);
    return ExcludeSemantics(
      child: SizedBox(
        width: 120,
        child: Row(
          children: [
            for (var k = 0; k < cada; k++)
              Expanded(
                child: Container(
                  height: 4,
                  margin: EdgeInsets.only(left: k == 0 ? 0 : 2),
                  decoration: BoxDecoration(
                    color: vencido ? const Color(0xFFFCA5A5) : (k < pasados ? lleno : pal.claro(const Color(0xFFE2E8F0))),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _elegir(CarroLavado v) async {
    if (_e.enviando || _e.cancelando) return;
    final u = v.ultimo;
    if (u != null && _e.recienLavado(v)) {
      final si = await _confirmar(titulo: '¿Lavarlo otra vez?', texto: '${v.nombre} se lavó ${u.hace == 0 ? 'hoy' : 'hace ${diasDe(u.hace)}'}.', si: 'Sí, lavarlo');
      if (si != true || !mounted) return;
    }
    HapticFeedback.selectionClick();
    _haciaAtras = false;
    if (_e.elegir(v)) _aviso('Seguimos donde ibas: tus fotos siguen aquí.');
  }

  // ── Las 4 fotos (antes y después) ──────────────────────────

  Widget _fotos() {
    final despues = _e.fase == FaseLavado.despues;
    final n = _e.cuantas;
    final total = _e.angulos.length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        _h(
          despues ? 'Ya está limpio: las 4 de después' : 'Antes de mojarlo: las 4 fotos',
          sub: despues ? 'Las mismas vistas que antes, para compararlas lado a lado.' : 'Rodea el carro: frente, los dos lados y atrás.',
        ),
        Padding(padding: const EdgeInsets.only(bottom: 10), child: CuentaDeFotos(titulo: despues ? 'Después' : 'Antes', hechas: n, total: total)),
        CuatroFotos(
          vistas: _e.angulos,
          fotos: _e.fotos,
          guias: despues ? _e.guias : const {},
          falta: _e.falta,
          prefijo: 'lv',
          alTocar: _tocarVista,
        ),
        if (n < total)
          Center(
            child: TextButton(
              key: const ValueKey('lv_galeria'),
              onPressed: _deLaGaleria,
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              child: const Text('o elegir de la galería', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
            ),
          ),
        if (despues) ...[
          SizedBox(height: n < total ? 6 : 18),
          Text('Observación · opcional', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _suave)),
          const SizedBox(height: 6),
          CampoObsCheckin(
            key: const ValueKey('lv_observacion'),
            valor: _e.observacion,
            alCambiar: (t) => _e.observacion = t,
            pista: 'Algo que notaste al lavarlo: un golpe, una raya…',
            max: 1000,
          ),
        ],
      ],
    );
  }

  /// La de antes de cada vista, como imagen para la esquina de la cámara (solo en las de después).
  List<ImageProvider?>? _guiasDe(List<String> claves) {
    if (_e.fase != FaseLavado.despues) return null;
    final g = _e.guias;
    return [for (final k in claves) (g[k] ?? '').isEmpty ? null : NetworkImage(urlDelSitio(g[k]!))];
  }

  /// Las que faltan, seguidas y sin salir de la cámara: se rodea el carro. [desde]: si se tocó un hueco vacío, se empieza
  /// por ese y se sigue con las demás que faltan, como la web.
  Future<void> _tomar({String desde = ''}) async {
    if (_camara || _e.enviando) return;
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
      final tomadas = await tomarFotosEnSerie(
        context,
        [for (final k in claves) _e.nombreDe(k)],
        lado: 1600,
        calidad: 82,
        guias: _guiasDe(claves),
        textoGuia: 'Así estaba antes',
      );
      if (tomadas == null || !mounted) return;
      _poner([for (var i = 0; i < tomadas.length && i < claves.length; i++) (clave: claves[i], foto: File(tomadas[i].path))]);
    } finally {
      _camara = false;
    }
  }

  /// Un hueco: vacío, empieza por él; con foto, la repite.
  void _tocarVista(String clave) {
    if (_e.fotos[clave] == null) {
      _tomar(desde: clave);
    } else if (!_camara && !_e.enviando) {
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

  /// Las tomadas, cada una en su vista. Con las 4, el botón de abajo ya dice qué sigue: basta la vibración.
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
      HapticFeedback.lightImpact();
    }
  }

  Future<void> _enviar() async {
    FocusScope.of(context).unfocus();
    final antes = _e.fase == FaseLavado.antes;
    final error = antes ? await _e.empezar() : await _e.terminar();
    if (!mounted) return;
    _haciaAtras = false;
    if (error != null) {
      HapticFeedback.mediumImpact();
      _aviso(error, mal: true);
      return;
    }
    HapticFeedback.lightImpact();
    if (antes && _e.fase == FaseLavado.lavando) _aviso('Listo: las de antes quedaron guardadas.');
  }

  // ── Lavándose ──────────────────────────────────────────────

  Widget _lavando() {
    final c = _e.carro;
    final l = c?.enCurso;
    if (c == null || l == null) return const SizedBox.shrink();
    final mio = l.porId > 0 && l.porId == _e.usuario;
    final cuando = l.fecha.isEmpty || l.fecha == _e.hoy ? (l.hora.isEmpty ? '' : ' a las ${l.hora}') : ' el ${diaCortoDe(l.fecha)}${l.hora.isEmpty ? '' : ', ${l.hora}'}';
    final quien = mio ? 'Lo empezaste' : 'Lo empezó ${l.por.isEmpty ? 'alguien' : l.por}';
    final antes = [for (var i = 0; i < l.antes.length && i < _e.angulos.length; i++) if (l.antes[i].isNotEmpty) (nombre: _e.angulos[i].nombre, url: l.antes[i])];
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
      children: [
        Center(
          child: Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(color: pal.claro(const Color(0xFFDBEAFE)), shape: BoxShape.circle),
            child: Icon(Icons.water_drop_rounded, size: 40, color: pal.oscuro(_azulBoton)),
          ),
        ),
        const SizedBox(height: 16),
        Text('Lavando el ${c.nombre}', textAlign: TextAlign.center, style: TextStyle(fontSize: 21, height: 1.25, fontWeight: FontWeight.w800, color: _tinta)),
        const SizedBox(height: 6),
        Text('$quien$cuando. Cuando quede limpio, toma las 4 fotos de después.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, height: 1.4, color: _suave)),
        if (antes.isNotEmpty) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              for (var i = 0; i < antes.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: Semantics(
                    button: true,
                    label: '${antes[i].nombre}, antes. Ver la foto',
                    excludeSemantics: true,
                    child: GestureDetector(
                      key: ValueKey('lv_antes_$i'),
                      onTap: () => verImagenes(
                        context,
                        [for (final a in antes) NetworkImage(urlDelSitio(a.url))],
                        inicial: i,
                        titulo: 'Antes',
                        titulos: [for (final a in antes) '${a.nombre} · antes'],
                      ),
                      child: AspectRatio(
                        aspectRatio: 4 / 3,
                        child: ClipRRect(borderRadius: BorderRadius.circular(8), child: FotoDeRed(urlDelSitio(antes[i].url))),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
        const SizedBox(height: 24),
        SizedBox(
          height: 56,
          child: FilledButton.icon(
            key: const ValueKey('lv_despues'),
            onPressed: _e.cancelando ? null : _irADespues,
            icon: const Icon(Icons.photo_camera_outlined, size: 22),
            label: const Text('Tomar las fotos de después', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            style: FilledButton.styleFrom(backgroundColor: _verdeBoton, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 52,
          child: OutlinedButton(
            key: const ValueKey('lv_luego'),
            onPressed: _e.cancelando ? null : _luego,
            style: OutlinedButton.styleFrom(foregroundColor: _tinta, side: BorderSide(color: _linea, width: 1.5), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
            child: const Text('Lo termino más tarde', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
          ),
        ),
        if (_e.puedeCancelar)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Center(
              child: TextButton.icon(
                key: const ValueKey('lv_cancelar'),
                onPressed: _e.cancelando ? null : _cancelar,
                style: TextButton.styleFrom(foregroundColor: pal.oscuro(_rojoBoton), minimumSize: const Size(0, 48)),
                icon: _e.cancelando
                    ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: pal.oscuro(_rojoBoton)))
                    : const Icon(Icons.close_rounded, size: 18),
                label: const Text('Cancelar este lavado', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
      ],
    );
  }

  void _irADespues() {
    HapticFeedback.selectionClick();
    _haciaAtras = false;
    if (_e.irADespues()) _aviso('Seguimos donde ibas: tus fotos siguen aquí.');
  }

  void _luego() {
    _haciaAtras = true;
    _e.dejarParaLuego();
    _aviso('Queda «Lavándose»: vuelve a abrirlo para las fotos de después.');
  }

  Future<void> _cancelar() async {
    final c = _e.carro;
    if (c == null) return;
    final si = await _confirmar(
      titulo: '¿Cancelar el lavado?',
      texto: 'Se borran las 4 fotos de antes del ${c.nombre}.',
      si: 'Sí, cancelarlo',
      peligro: true,
    );
    if (si != true || !mounted) return;
    _haciaAtras = true;
    final r = await _e.cancelar();
    if (!mounted || r.msg.isEmpty) return;
    _aviso(r.msg, mal: !r.ok);
  }

  // ── Listo ──────────────────────────────────────────────────

  Widget _listo() {
    final h = _e.hecho;
    if (h == null) return const SizedBox.shrink();
    final proximo = conMayuscula(diaCortoDe(h.proximo));
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: CirculoDeListo(icono: Icons.check_rounded, fondo: pal.claro(const Color(0xFFDCFCE7)), color: pal.oscuro(_verdeBoton))),
            const SizedBox(height: 18),
            Text('${h.nombre} quedó lavado', textAlign: TextAlign.center, style: TextStyle(fontSize: 21, height: 1.25, fontWeight: FontWeight.w800, color: _tinta)),
            const SizedBox(height: 6),
            Text('El antes y el después quedaron en el chat.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, height: 1.4, color: _suave)),
            if (proximo.isNotEmpty) ...[
              const SizedBox(height: 18),
              Center(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                  decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(14), border: Border.all(color: _linea)),
                  child: Column(
                    children: [
                      Text('El próximo lavado', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _gris)),
                      const SizedBox(height: 2),
                      Text(proximo, key: const ValueKey('lv_proximo'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta, fontFeatures: _cifras)),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 26),
            SizedBox(
              height: 56,
              child: FilledButton(
                key: const ValueKey('lv_listo'),
                onPressed: _salir,
                style: FilledButton.styleFrom(backgroundColor: _azulBoton, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                child: const Text('Listo', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 52,
              child: OutlinedButton(
                key: const ValueKey('lv_otro'),
                onPressed: () {
                  _haciaAtras = false;
                  _buscar.clear();
                  _e.otro();
                },
                style: OutlinedButton.styleFrom(foregroundColor: _tinta, side: BorderSide(color: _linea, width: 1.5), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                child: const Text('Lavar otro carro', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
