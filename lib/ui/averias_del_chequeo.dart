import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../estado/checkin_diario_estado.dart';
import '../modelos/fichas.dart' show Tono, tonoAmbar, tonoGris, tonoRojo;
import '../modelos/util.dart';
import '../pantallas/visor_imagenes.dart';
import 'apariencia.dart';
import 'camara.dart';

// Las averías del chequeo diario en la app (0.9.43, 18 nov 2026, `App\Vehiculos\Diario\Averia`), como la web
// (`averiasHtml` y `averiaHtml` de `chat/checkin_diario.blade.php`): al final de «Revisa y envía», «¿Viste alguna
// avería?» con las ya agregadas, las respuestas que salieron mal para reportarlas de un toque y el editor de cada una:
// qué tiene, qué tan urgente es y de 1 a 4 fotos. Lo usa el mecánico de pie junto al carro: todo se toca grande, la
// urgencia se ve por su color, y lo que ya no cabe se dice con palabras, nunca con un botón que no hace nada.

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

/// La salida rápida y suave de la casa (`EntraCheckin`): lo que entra llega de una vez y se asienta.
const _salida = Cubic(0.23, 1, 0.32, 1);

/// Debajo de cada urgencia, lo que quiere decir (`SUB_URG` de la web).
const _queQuiereDecir = {
  'leve': 'Se revisa en el próximo mantenimiento',
  'urgente': 'Hay que revisarlo en estos días',
  'parado': 'Es peligroso usarlo así',
};

/// El tono de cada urgencia, el de la web (`AV_URG`): lo que no debe salir en rojo, lo urgente en ámbar y lo que puede
/// esperar en gris, tranquilo.
Tono tonoDeUrgencia(String clave) => switch (clave) {
      'parado' => tonoRojo,
      'urgente' => tonoAmbar,
      _ => tonoGris,
    };

/// El punto de color de cada urgencia (`.cd-urg i` de la web). Es el mismo en todos lados: la lista, el editor y las fichas.
Color puntoDeUrgencia(String clave) => switch (clave) {
      'parado' => const Color(0xFFDC2626),
      'urgente' => const Color(0xFFF59E0B),
      _ => const Color(0xFF94A3B8),
    };

/// El borde de lo que no debe salir o es urgente: su color fuerte, transparente. Un tinte claro (`#fca5a5` de la web) de
/// noche se oscurece y la más grave se vería menos que las demás.
Color? bordeDeUrgencia(String clave) => switch (clave) {
      'parado' => puntoDeUrgencia(clave).withValues(alpha: 0.55),
      'urgente' => puntoDeUrgencia(clave).withValues(alpha: 0.6),
      _ => null,
    };

/// La pastilla de una urgencia: su punto y su nombre, del color de lo que dice.
class ChipUrgencia extends StatelessWidget {
  const ChipUrgencia({super.key, required this.clave, required this.nombre, this.chica = false});

  final String clave;
  final String nombre;

  /// La de las fichas del chat, más chica.
  final bool chica;

  @override
  Widget build(BuildContext context) {
    final t = tonoDeUrgencia(clave);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: chica ? 7 : 9, vertical: chica ? 2 : 3),
      decoration: BoxDecoration(color: t.fondo, borderRadius: BorderRadius.circular(999), border: Border.all(color: t.borde)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: chica ? 7 : 8, height: chica ? 7 : 8, decoration: BoxDecoration(color: puntoDeUrgencia(clave), shape: BoxShape.circle)),
          SizedBox(width: chica ? 5 : 6),
          Flexible(
            child: Text(nombre,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: chica ? 11 : 12.5, height: 1.25, fontWeight: FontWeight.w800, color: t.letra)),
          ),
        ],
      ),
    );
  }
}

/// Lo que entra en la pantalla (una avería recién agregada, una foto nueva): sube un poco y aparece, en 220 ms; sin
/// animación si el teléfono la quitó o si no es nuevo ([animar]).
class _Entra extends StatelessWidget {
  const _Entra({super.key, required this.animar, required this.child, this.escala = false});

  final bool animar;
  final bool escala;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!animar || (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 220),
      curve: _salida,
      builder: (_, t, hijo) => Opacity(
        opacity: t,
        child: escala ? Transform.scale(scale: 0.94 + 0.06 * t, child: hijo) : Transform.translate(offset: Offset(0, 10 * (1 - t)), child: hijo),
      ),
      child: child,
    );
  }
}

/// Una nota en vez de un botón: lo que ya no cabe, con su porqué.
class _Nota extends StatelessWidget {
  const _Nota({super.key, required this.texto, this.detalle = ''});

  final String texto;
  final String detalle;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
        decoration: BoxDecoration(color: _suelo, borderRadius: BorderRadius.circular(14), border: Border.all(color: _linea)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.only(top: 1), child: Icon(Icons.info_outline_rounded, size: 20, color: _gris)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(texto, style: TextStyle(fontSize: 14, height: 1.35, fontWeight: FontWeight.w700, color: _tinta2)),
                  if (detalle.isNotEmpty)
                    Padding(padding: const EdgeInsets.only(top: 2), child: Text(detalle, style: TextStyle(fontSize: 13, height: 1.35, color: _gris))),
                ],
              ),
            ),
          ],
        ),
      );
}

// ── «¿Viste alguna avería?», en «Revisa y envía» ─────────────────────────

/// La sección de «Revisa y envía» (`averiasHtml` de la web): las ya agregadas (tocar una la abre para cambiarla; la ✕ la
/// quita), las respuestas que salieron mal para reportarlas de un toque y «Reportar una avería». Cuando ya no cabe otra
/// (las 3 del chequeo, o ni una foto más en el envío), lo dice.
class SeccionAverias extends StatelessWidget {
  const SeccionAverias({
    super.key,
    required this.estado,
    required this.alReportar,
    required this.alAbrir,
    required this.alQuitar,
    this.recien,
  });

  final CheckinDiarioEstado estado;

  /// Una nueva: en blanco (null) o de esa respuesta mala.
  final void Function(PreguntaCheckin? de) alReportar;

  /// Abrir o quitar ESA avería: se pasa la avería, no su lugar, que puede ser ya el de otra cuando se usa.
  final void Function(AveriaChequeo a) alAbrir;
  final void Function(AveriaChequeo a) alQuitar;

  /// La que se acaba de agregar: es la única que entra con movimiento.
  final AveriaChequeo? recien;

  @override
  Widget build(BuildContext context) {
    final e = estado;
    final n = e.averias.length;
    final tope = e.topeDeAverias;
    final sugerencias = tope == null ? e.sugerencias : const <PreguntaCheckin>[];
    final quieto = e.enviando;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 24, 2, 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(child: Text('¿Viste alguna avería?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: _tinta))),
              if (n > 0)
                Text('$n de ${e.maxAverias}',
                    key: const ValueKey('cd_averias_cuenta'),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _gris, fontFeatures: const [FontFeature.tabularFigures()])),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 12),
          child: Text('Repórtala y la revisan en Control de vehículos hasta que quede reparada.', style: TextStyle(fontSize: 13.5, height: 1.4, color: _gris)),
        ),
        AnimatedSize(
          duration: MediaQuery.maybeDisableAnimationsOf(context) ?? false ? Duration.zero : const Duration(milliseconds: 200),
          curve: _salida,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < n; i++)
                _Entra(
                  key: ObjectKey(e.averias[i]),
                  animar: identical(e.averias[i], recien),
                  child: _TarjetaAveria(
                    indice: i,
                    averia: e.averias[i],
                    urgencia: e.nombreDeUrgencia(e.averias[i].urgencia),
                    alAbrir: quieto ? null : () => alAbrir(e.averias[i]),
                    alQuitar: quieto ? null : () => alQuitar(e.averias[i]),
                  ),
                ),
              for (final p in sugerencias)
                Padding(
                  key: ValueKey('cd_sug_fila_${p.id}'),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OutlinedButton.icon(
                    key: ValueKey('cd_sugerencia_${p.id}'),
                    onPressed: quieto ? null : () => alReportar(p),
                    icon: const Icon(Icons.build_rounded, size: 18),
                    // El estilo va en el texto, no en `textStyle`: ese reemplaza el del tema y se perdería la letra (Inter).
                    label: Text('Reportar «${p.texto}: ${(e.respuestas[p.id] ?? '').trim()}»',
                        textAlign: TextAlign.left, style: const TextStyle(fontSize: 14.5, height: 1.3, fontWeight: FontWeight.w800)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _rojo,
                      backgroundColor: _papel,
                      side: BorderSide(color: _rojo.withValues(alpha: 0.42), width: 1.5),
                      minimumSize: const Size.fromHeight(50),
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
              if (tope == null)
                OutlinedButton.icon(
                  key: const ValueKey('cd_averia_nueva'),
                  onPressed: quieto ? null : () => alReportar(null),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(n == 0 ? 'Reportar una avería' : 'Reportar otra avería', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _tinta,
                    backgroundColor: _papel,
                    side: const BorderSide(color: Color(0xFF94A3B8), width: 1.5),
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                )
              else
                _Nota(
                  key: const ValueKey('cd_averias_tope'),
                  texto: tope,
                  detalle: n >= e.maxAverias ? '' : 'Cada avería lleva al menos una foto: para reportar otra, quita alguna de las que ya van.',
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Una avería ya agregada: su primera foto (con «+N» si lleva más), qué tiene y su urgencia. El borde se tiñe si no debe
/// salir o si es urgente, como `.cd-avr` de la web.
class _TarjetaAveria extends StatelessWidget {
  const _TarjetaAveria({required this.indice, required this.averia, required this.urgencia, required this.alAbrir, required this.alQuitar});

  final int indice;
  final AveriaChequeo averia;
  final String urgencia;
  final VoidCallback? alAbrir;
  final VoidCallback? alQuitar;

  @override
  Widget build(BuildContext context) {
    final u = averia.urgencia;
    final tenido = bordeDeUrgencia(u);
    final fotos = averia.fotos;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: _papel,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: tenido ?? _linea, width: tenido != null ? 1.5 : 1)),
        child: InkWell(
          key: ValueKey('cd_averia_$indice'),
          onTap: alAbrir,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 2, 10),
            child: Row(
              children: [
                SizedBox(
                  width: 58,
                  height: 58,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: fotos.isEmpty ? ColoredBox(color: _linea) : Image.file(fotos.first, fit: BoxFit.cover, cacheWidth: 174, gaplessPlayback: true),
                      ),
                      if (fotos.length > 1)
                        Positioned(
                          right: 3,
                          bottom: 3,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(color: const Color(0xBF0F172A), borderRadius: BorderRadius.circular(6)),
                            child: Text('+${fotos.length - 1}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white)),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(averia.descripcion, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w700, color: _tinta)),
                      const SizedBox(height: 6),
                      ChipUrgencia(clave: u, nombre: urgencia),
                    ],
                  ),
                ),
                IconButton(
                  key: ValueKey('cd_averia_quitar_$indice'),
                  tooltip: 'Quitar esta avería',
                  onPressed: alQuitar,
                  icon: Icon(Icons.close_rounded, color: _gris),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── El editor de una avería ─────────────────────────────────────────────

/// La galería en las pruebas (varias a la vez): la de verdad pide Android. Recibe cuántas caben.
@visibleForTesting
Future<List<XFile>> Function(int libres)? galeriaDePrueba;

/// Abre el editor: una avería nueva (en blanco, o de la respuesta [de] con su texto y su foto) o [editando], una de la
/// lista, sobre una copia que solo vuelve a la lista al guardarla, en el lugar de ESA (por identidad). [error] es lo que
/// el servidor dijo de ella (un 422 con `averia`). True si quedó guardada.
Future<bool> abrirEditorAveria(BuildContext context, {required CheckinDiarioEstado estado, AveriaChequeo? editando, PreguntaCheckin? de, String? error}) async {
  final original = editando != null && estado.averias.any((x) => identical(x, editando)) ? editando : null;
  final borrador = original?.copia() ?? estado.nuevaAveria(de);
  final r = await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(
    builder: (_) => EditorAveriaPantalla(estado: estado, averia: borrador, original: original, error: error),
  ));
  return r ?? false;
}

/// «Reportar avería» (`averiaHtml` de la web): qué tiene, qué tan urgente es y sus fotos, con «Agregar la avería» abajo.
/// Las fotos con la cámara DE LA APP (la del teléfono puede cerrarla) o varias de la galería, hasta las que caben.
class EditorAveriaPantalla extends StatefulWidget {
  const EditorAveriaPantalla({super.key, required this.estado, required this.averia, this.original, this.error});

  final CheckinDiarioEstado estado;

  /// La que se escribe aquí: una copia de [original], o una nueva.
  final AveriaChequeo averia;

  /// La de la lista que se está cambiando (null si es nueva): al guardar, [averia] va en SU lugar.
  final AveriaChequeo? original;
  final String? error;

  @override
  State<EditorAveriaPantalla> createState() => _EditorAveriaPantallaState();
}

class _EditorAveriaPantallaState extends State<EditorAveriaPantalla> {
  // UNA vez, como la pantalla de la herramienta: si el Navigator se reconstruye (Apariencia rehace el MaterialApp), el
  // builder de la ruta vuelve a correr y lo de `widget` podría ser otro.
  late final CheckinDiarioEstado _e = widget.estado;
  late final AveriaChequeo _a = widget.averia;
  late final AveriaChequeo? _original = widget.original;
  late final _texto = TextEditingController(text: _a.descripcion);
  late String? _error = widget.error;

  /// Algo que se perdería al salir sin guardar.
  bool _cambio = false;

  /// La cámara o la galería abiertas: un segundo toque no abre otra.
  bool _tomando = false;

  /// Las fotos que entraron aquí: solo esas entran con movimiento.
  final _nuevas = <File>{};

  bool get _nueva => _original == null;

  /// Ya se guardó: un segundo toque en «Guardar» (antes de que el editor se cierre) no hace nada.
  bool _guardada = false;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  void _cambiar(VoidCallback f) => setState(() {
        f();
        _cambio = true;
        _error = null;
      });

  void _aviso(String t, {bool mal = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t), behavior: SnackBarBehavior.floating, backgroundColor: mal ? const Color(0xFF991B1B) : null));
  }

  Future<void> _camara() async {
    if (_tomando) return;
    final tope = _e.topeDeFotos(_a, editando: _original);
    if (tope != null) {
      _aviso(tope, mal: true);
      return;
    }
    FocusScope.of(context).unfocus();
    _tomando = true;
    try {
      final x = await pedirFoto(context, ImageSource.camera, lado: 1600, calidad: 82);
      if (x != null && mounted) await _poner([File(x.path)]);
    } on PlatformException {
      if (mounted) _aviso('No se pudo abrir la cámara.', mal: true);
    } finally {
      _tomando = false;
    }
  }

  /// De la galería se eligen varias a la vez, hasta las que caben; para una sola, la galería de una (la de varias deja
  /// marcar más y el resto se perdería).
  Future<void> _galeria() async {
    if (_tomando) return;
    final libres = _e.fotosLibres(_a, editando: _original);
    if (libres <= 0) {
      _aviso(_e.topeDeFotos(_a, editando: _original) ?? 'Ya no caben más fotos.', mal: true);
      return;
    }
    FocusScope.of(context).unfocus();
    _tomando = true;
    try {
      final prueba = galeriaDePrueba;
      final List<XFile> xs;
      if (prueba != null) {
        xs = await prueba(libres);
      } else if (libres == 1) {
        final x = await pedirFoto(context, ImageSource.gallery, lado: 1600, calidad: 82);
        xs = x == null ? const [] : [x];
      } else {
        xs = await ImagePicker().pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 82, limit: libres);
      }
      if (xs.isNotEmpty && mounted) await _poner([for (final x in xs) File(x.path)]);
    } on PlatformException {
      if (mounted) _aviso('No se pudo abrir la galería.', mal: true);
    } finally {
      _tomando = false;
    }
  }

  /// Pone las que caben y no pesan de más (el tope `bytes` del inicio); lo que quedó fuera, lo dice.
  Future<void> _poner(List<File> nuevas) async {
    final buenas = <File>[];
    var pesadas = 0;
    for (final f in nuevas) {
      try {
        if (await f.length() > _e.bytes) {
          pesadas++;
          continue;
        }
      } on FileSystemException {
        pesadas++;
        continue;
      }
      buenas.add(f);
    }
    if (!mounted) return;
    final entran = buenas.take(_e.fotosLibres(_a, editando: _original)).toList();
    if (entran.isNotEmpty) {
      HapticFeedback.selectionClick();
      _cambiar(() {
        _a.fotos.addAll(entran);
        _nuevas.addAll(entran);
      });
    }
    // Lo que quedó fuera, todo: las que pesaban de más y las que ya no cabían (antes callaba las segundas si había de las
    // primeras).
    final mb = (_e.bytes / 1000000).round();
    final partes = <String>[
      if (pesadas > 0)
        nuevas.length == 1
            ? 'La foto pasa de $mb MB: tómala otra vez.'
            : (pesadas == 1 ? 'Una pasa de $mb MB y no entró.' : '$pesadas pasan de $mb MB y no entraron.'),
      if (entran.length < buenas.length) 'Entraron ${entran.length} de ${buenas.length}. ${_e.topeDeFotos(_a, editando: _original) ?? ''}'.trim(),
    ];
    if (partes.isNotEmpty) _aviso(partes.join(' '), mal: true);
  }

  void _quitarFoto(int j) {
    HapticFeedback.selectionClick();
    _cambiar(() => _nuevas.remove(_a.fotos.removeAt(j)));
  }

  void _guardar() {
    FocusScope.of(context).unfocus();
    _a.descripcion = _texto.text;
    if (_guardada) return;
    final falta = _e.guardarAveria(_a, en: _original);
    if (falta != null) {
      HapticFeedback.mediumImpact();
      _aviso(falta, mal: true);
      return;
    }
    _guardada = true;
    HapticFeedback.lightImpact();
    Navigator.of(context).pop(true);
  }

  Future<void> _salir() async {
    final si = await showDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(
            content: Text(_nueva ? '¿Salir sin agregar la avería? Lo que escribiste y sus fotos se pierden.' : '¿Salir sin guardar los cambios de la avería?'),
            actions: [
              TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Seguir aquí')),
              FilledButton(key: const ValueKey('cd_av_salir'), onPressed: () => Navigator.of(d).pop(true), child: const Text('Salir')),
            ],
          ),
        ) ??
        false;
    if (si && mounted) Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final v = _e.vehiculo;
    final carro = v == null ? '' : '${aTexto(v['nombre'])}${aTexto(v['placa']).isEmpty ? '' : ' · ${aTexto(v['placa'])}'}';
    return PopScope(
      canPop: !_cambio,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _salir();
      },
      child: Scaffold(
        backgroundColor: _suelo,
        // El pie, abajo del Scaffold y no dentro del cuerpo: los avisos flotantes salen POR ENCIMA de «Guardar» (dentro del
        // cuerpo lo tapaban). Sube con el teclado, como antes.
        bottomNavigationBar: _pie(),
        body: SafeArea(
          child: Column(
            children: [
              Container(
                color: _papel,
                padding: const EdgeInsets.fromLTRB(4, 4, 14, 12),
                child: Row(
                  children: [
                    IconButton(tooltip: 'Atrás', onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.arrow_back_rounded, color: _tinta)),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_nueva ? 'Reportar avería' : 'Cambiar la avería', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta)),
                          Text(carro.isEmpty ? 'Check-in diario del vehículo' : carro, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: _gris)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
                  children: [
                    if (_error != null)
                      Container(
                        key: const ValueKey('cd_av_error'),
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
                        decoration: BoxDecoration(color: _rojoVelo, borderRadius: BorderRadius.circular(14)),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.error_outline_rounded, size: 20, color: _rojo),
                            const SizedBox(width: 10),
                            Expanded(child: Text(_error!, style: TextStyle(fontSize: 14, height: 1.35, fontWeight: FontWeight.w700, color: _rojo))),
                          ],
                        ),
                      ),
                    Text('¿Qué tiene?', style: TextStyle(fontSize: 24, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: _tinta)),
                    Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 12),
                      child: Text('Lo que viste, para que lo revisen. Queda en Control de vehículos hasta que se repare.',
                          style: TextStyle(fontSize: 13.5, height: 1.4, color: _gris)),
                    ),
                    TextField(
                      key: const ValueKey('cd_av_texto'),
                      controller: _texto,
                      autofocus: _nueva && _a.descripcion.isEmpty,
                      minLines: 3,
                      maxLines: 6,
                      maxLength: 500,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (t) => _cambiar(() => _a.descripcion = t),
                      style: TextStyle(fontSize: 17, height: 1.35, fontWeight: FontWeight.w500, color: _tinta),
                      decoration: InputDecoration(
                        hintText: 'Ej. Pastillas de freno gastadas, fuga de aceite debajo del motor…',
                        counterText: '',
                        filled: true,
                        fillColor: _papel,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: _linea)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: _linea)),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text('¿Qué tan urgente es?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _tinta)),
                    const SizedBox(height: 10),
                    for (final u in _e.urgencias)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _OpcionUrgencia(
                          clave: u.clave,
                          nombre: u.nombre,
                          elegida: _a.urgencia == u.clave,
                          alTocar: () {
                            FocusScope.of(context).unfocus();
                            HapticFeedback.selectionClick();
                            _cambiar(() => _a.urgencia = u.clave);
                          },
                        ),
                      ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Expanded(child: Text('Las fotos de la avería', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _tinta))),
                        Text('${_a.fotos.length} de ${_e.maxFotosAveria}',
                            key: const ValueKey('cd_av_fotos_cuenta'),
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _gris, fontFeatures: const [FontFeature.tabularFigures()])),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _fotos(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// «Agregar la avería» o «Guardar los cambios»: con el margen de abajo del teléfono y, con el teclado abierto, encima de él.
  Widget _pie() => Padding(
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
                child: FilledButton.icon(
                  key: const ValueKey('cd_av_guardar'),
                  onPressed: _guardar,
                  icon: const Icon(Icons.check_rounded),
                  label: Text(_nueva ? 'Agregar la avería' : 'Guardar los cambios', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  // El azul fijo de la herramienta, también de noche: el `_acento`, aclarado para leerse como texto, deja el
                  // blanco del botón sin contraste.
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1D4ED8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  /// La cuadrícula de 2 de las fotos (cada una con su ✕) y el cuadro para la siguiente; sin fotos, el cuadro a lo ancho.
  /// Cuando ya no cabe otra, en vez del cuadro, por qué.
  Widget _fotos() {
    final fotos = _a.fotos;
    final n = fotos.length;
    final tope = _e.topeDeFotos(_a, editando: _original);
    final libres = _e.fotosLibres(_a, editando: _original);
    final deLaPregunta = _e.fotoDeLaPregunta(_a);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (context, caja) {
          final ancho = caja.maxWidth;
          final celda = (ancho - 10) / 2;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (var j = 0; j < n; j++)
                _Entra(
                  key: ObjectKey(fotos[j]),
                  animar: _nuevas.contains(fotos[j]),
                  escala: true,
                  child: SizedBox(width: celda, height: celda * 3 / 4, child: _foto(j)),
                ),
              if (tope == null)
                SizedBox(width: n == 0 ? ancho : celda, height: n == 0 ? 150 : celda * 3 / 4, child: _cuadroCamara(n, libres)),
            ],
          );
        }),
        if (tope == null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: TextButton.icon(
              key: const ValueKey('cd_av_galeria'),
              onPressed: _galeria,
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(libres > 1 ? 'Elegir de la galería (varias a la vez)' : 'Elegir de la galería', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              style: TextButton.styleFrom(foregroundColor: _acento, minimumSize: const Size.fromHeight(48)),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _Nota(
              key: const ValueKey('cd_av_tope'),
              texto: tope,
              detalle: n >= _e.maxFotosAveria ? 'Para poner otra, quita una de estas.' : 'Para poner otra, quita una de aquí o de otra avería.',
            ),
          ),
        if (deLaPregunta.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 8, 2, 0),
            child: Text('La primera es la foto de «$deLaPregunta». Agrega otras de cerca si ayudan a verla.', style: TextStyle(fontSize: 13, height: 1.4, color: _gris)),
          ),
      ],
    );
  }

  Widget _foto(int j) {
    final fotos = _a.fotos;
    return Stack(
      fit: StackFit.expand,
      children: [
        Semantics(
          button: true,
          label: 'Foto ${j + 1} de la avería. Verla en grande',
          excludeSemantics: true,
          child: GestureDetector(
            onTap: () => verImagenes(
              context,
              [for (final f in fotos) FileImage(f)],
              inicial: j,
              titulo: 'La avería',
              titulos: [for (var k = 0; k < fotos.length; k++) 'Foto ${k + 1} de ${fotos.length}'],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: ColoredBox(color: const Color(0xFF0F172A), child: Image.file(fotos[j], fit: BoxFit.cover, cacheWidth: 640, gaplessPlayback: true)),
            ),
          ),
        ),
        Positioned(
          top: 0,
          right: 0,
          child: Semantics(
            button: true,
            label: 'Quitar la foto ${j + 1}',
            excludeSemantics: true,
            child: GestureDetector(
              key: ValueKey('cd_av_quitar_foto_$j'),
              behavior: HitTestBehavior.opaque,
              onTap: () => _quitarFoto(j),
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: const BoxDecoration(color: Color(0xB80F172A), shape: BoxShape.circle),
                    child: const Icon(Icons.close_rounded, size: 18, color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _cuadroCamara(int n, int libres) => Material(
        color: _acentoVelo,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: const ValueKey('cd_av_camara'),
          borderRadius: BorderRadius.circular(16),
          onTap: _camara,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.photo_camera_outlined, size: n == 0 ? 36 : 30, color: _acento),
                const SizedBox(height: 6),
                Text(n == 0 ? 'Tomar la foto' : 'Otra foto', textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _acento)),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    n == 0 ? 'De cerca, que se vea el detalle' : (libres == 1 ? 'Cabe 1 más' : 'Caben $libres más'),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _acento),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

/// Una urgencia grande, con su punto de color, su nombre y lo que quiere decir. La elegida se tiñe de su color: rojo la que
/// no deja salir el carro, ámbar la urgente, y la que puede esperar se queda tranquila, con el borde de la tinta.
class _OpcionUrgencia extends StatelessWidget {
  const _OpcionUrgencia({required this.clave, required this.nombre, required this.elegida, required this.alTocar});

  final String clave;
  final String nombre;
  final bool elegida;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final t = tonoDeUrgencia(clave);
    final fuerte = clave == 'parado' || clave == 'urgente';
    final color = fuerte ? t.letra : _tinta;
    final sub = _queQuiereDecir[clave] ?? '';
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    // El fondo y el borde van en el Material, que los cambia en 160 ms, y la onda del toque se pinta encima.
    return Semantics(
      button: true,
      selected: elegida,
      inMutuallyExclusiveGroup: true,
      label: sub.isEmpty ? nombre : '$nombre. $sub',
      excludeSemantics: true,
      child: Material(
        color: elegida ? (fuerte ? t.fondo : _suelo) : _papel,
        animationDuration: quieto ? Duration.zero : const Duration(milliseconds: 160),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: elegida ? color : _linea, width: 2)),
        child: InkWell(
          key: ValueKey('cd_av_urgencia_$clave'),
          onTap: alTocar,
          child: Container(
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                Container(width: 14, height: 14, decoration: BoxDecoration(color: puntoDeUrgencia(clave), shape: BoxShape.circle)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(nombre, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: elegida ? color : _tinta)),
                      if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 12.5, height: 1.3, color: _gris)),
                    ],
                  ),
                ),
                AnimatedOpacity(
                  opacity: elegida ? 1 : 0,
                  duration: quieto ? Duration.zero : const Duration(milliseconds: 160),
                  child: Icon(fuerte ? Icons.warning_amber_rounded : Icons.check_circle_rounded, color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
