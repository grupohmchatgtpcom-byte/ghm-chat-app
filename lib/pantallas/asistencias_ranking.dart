import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../config.dart';
import '../estado/app_estado.dart';
import '../estado/asistencias_estado.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../ui/ficha_comun.dart';
import '../ui/tema.dart';
import 'asistencias_hojas.dart';
import '../ui/apariencia.dart';

// «Ranking de asistencia» (`chat/asistencias_ranking.blade.php`, §4 del mapa): la lista del día, la semana o el mes
// y la de cada persona, contra `ranking/datos` y `ranking/persona/{id}`. Los puntos, el nivel y el puesto los da el
// servidor (`RankingAsistencia`); aquí solo se pintan. No se sondea: cuesta medio segundo por mes y persona.

const _bueno = Color(0xFF0CA30C);
const _regular = Color(0xFFFAB219);
const _malo = Color(0xFFD03B3B);

/// «Horas extras» (27 oct 2026): el azul de la web (`--azul` sobre `--azul-suave`).
const _azulExtra = Color(0xFF1D4ED8);
const _azulExtraSuave = Color(0xFFDBEAFE);

/// Desde cuántas horas extra en el período alguien sale con «Horas extras»: un cuarto de hora, como
/// `RankingAsistencia::EXTRAS_MINIMAS` (por debajo, salir a las 5:35 no es extra).
const extrasMinimas = 0.25;

/// «81,4 h»: con un decimal como mucho y sin ceros de más.
String horasExtra(double n) => '${formatoMonto((n * 10).round() / 10).replaceFirst(RegExp(r',?0+$'), '')} h';

/// Las filas con horas extra, de más a menos, y su puesto en `puesto_extras`: 1, 2, 3… sin empates (18 nov 2026). Con
/// las mismas horas va primero el mejor puesto de asistencia (`posicion`), como el chat, el PC y el PDF
/// (`ReporteRanking::armar`). El puesto se da antes de buscar.
List<Map<String, dynamic>> filasDeExtras(List<Map<String, dynamic>> filas) {
  final con = [
    for (final f in filas)
      if (aNum(f['extras']) >= extrasMinimas) {...f},
  ];
  con.sort((a, b) {
    final c = aNum(b['extras']).compareTo(aNum(a['extras']));
    return c != 0 ? c : aInt(a['posicion']).compareTo(aInt(b['posicion']));
  });
  for (var i = 0; i < con.length; i++) {
    con[i]['puesto_extras'] = i + 1;
  }
  return con;
}

/// El PDF del ranking (7 nov 2026, `AsistenciasChatController::rankingPdf`): el período y la vista que se miran
/// (`asistencia` u `extras`), cada persona en una fila con su cara, cargo y puesto.
String urlPdfRanking(String periodo, String fecha, String orden, {String desde = '', String hasta = ''}) =>
    Uri.parse('$apiBase/mi-panel/asistencias/ranking/pdf').replace(queryParameters: {
      'periodo': periodo,
      if (fecha.isNotEmpty) 'fecha': fecha,
      if (desde.isNotEmpty) 'desde': desde,
      if (hasta.isNotEmpty) 'hasta': hasta,
      'orden': orden,
    }).toString();

/// El nombre con que lo manda el servidor (`ReporteRanking::nombreArchivo`).
String archivoPdfRanking(String periodo, String fecha, String orden) => '${orden == 'extras' ? 'Horas-extras' : 'Ranking-asistencia'}-$periodo-$fecha.pdf';

/// Slug ASCII del nombre para el archivo PDF individual (como `ReporteAsistenciaPersona::slugNombre`).
String slugArchivoPdf(String nombre) {
  const de = 'áéíóúüñÁÉÍÓÚÜÑ';
  const a = 'aeiouunAEIOUUN';
  final b = StringBuffer();
  for (final r in nombre.runes) {
    final c = String.fromCharCode(r);
    final i = de.indexOf(c);
    b.write(i >= 0 ? a[i] : c);
  }
  final limpio = b.toString().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  if (limpio.isEmpty) return 'colaborador';
  return limpio.length > 50 ? limpio.substring(0, 50) : limpio;
}

/// El PDF de «Su asistencia» de un colaborador (`AsistenciasChatController::rankingPersonaPdf`): por día, semana o mes.
String urlPdfRankingPersona(int colaborador, String periodo, String fecha, {String desde = '', String hasta = ''}) =>
    Uri.parse('$apiBase/mi-panel/asistencias/ranking/persona/$colaborador/pdf').replace(queryParameters: {
      'periodo': periodo,
      if (fecha.isNotEmpty) 'fecha': fecha,
      if (desde.isNotEmpty) 'desde': desde,
      if (hasta.isNotEmpty) 'hasta': hasta,
    }).toString();

/// El nombre con que lo manda el servidor (`ReporteAsistenciaPersona::nombreArchivo`).
String archivoPdfRankingPersona(String nombre, String periodo, String fecha) => 'Asistencia-${slugArchivoPdf(nombre)}-$periodo-$fecha.pdf';

/// El texto que acompaña al PDF individual al compartirlo: «Asistencia de Ana Pérez · Octubre 2026».
String textoPdfRankingPersona(String nombre, String titulo) {
  final n = nombre.trim().isEmpty ? 'colaborador' : nombre.trim();
  return titulo.trim().isEmpty ? 'Asistencia de $n' : 'Asistencia de $n · ${titulo.trim()}';
}

const _diasPdf = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];
const _mesesPdf = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];

/// El texto que acompaña al PDF del día al compartirlo, como la web: «Asistencia del viernes 20 de noviembre».
String textoPdfDelDia(String ymd) {
  final d = DateTime.tryParse(ymd);
  if (d == null) return 'Asistencia del día';
  return 'Asistencia del ${_diasPdf[d.weekday - 1]} ${d.day} de ${_mesesPdf[d.month - 1]}';
}

/// El del PDF del ranking: «Ranking de asistencia · Octubre 2026», o «Horas extras · …» en esa vista.
String textoPdfRanking(String orden, String titulo) {
  final que = orden == 'extras' ? 'Horas extras' : 'Ranking de asistencia';
  return titulo.trim().isEmpty ? que : '$que · ${titulo.trim()}';
}

enum _UsoPdf { whatsapp, descargar }

/// Para las pruebas: en vez de la hoja de compartir de Android ([compartirPdfDePrueba]) y del «Guardar como»
/// ([guardarPdfDePrueba], que devuelve dónde quedó, o null si se canceló).
@visibleForTesting
Future<void> Function(File archivo, String texto)? compartirPdfDePrueba;
@visibleForTesting
Future<String?> Function(String nombre, Uint8List bytes)? guardarPdfDePrueba;

/// El PDF de Asistencias (el del día y el del ranking) con «Enviar por WhatsApp» o «Descargar», como la web desde el
/// 20 nov 2026 (a7bc98e5). El PDF se empieza a bajar al abrir la hoja, así que al elegir casi siempre ya está.
/// «Enviar por WhatsApp» abre la hoja de compartir del teléfono con el archivo y [texto]; Android no deja ir directo a
/// WhatsApp sin un proveedor de archivos propio, y en esa hoja WhatsApp sale arriba. «Descargar» abre el «Guardar como»
/// de Android con el nombre del archivo, y avisa con «Abrir».
Future<void> enviarODescargarPdf(BuildContext context, Api api, {required String url, required String archivo, required String titulo, required String texto}) async {
  final mensajero = ScaffoldMessenger.of(context);
  final bajada = _bajarPdf(api, url, archivo);
  final uso = await showModalBottomSheet<_UsoPdf>(
    context: context,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (hoja) => _HojaUsoPdf(titulo: titulo, texto: texto, archivo: archivo),
  );
  if (uso == null) return;
  final (f, error) = await bajada;
  if (f == null) {
    mensajero.showSnackBar(SnackBar(content: Text(error ?? 'No se pudo bajar el PDF.')));
    return;
  }
  try {
    if (uso == _UsoPdf.whatsapp) {
      final prueba = compartirPdfDePrueba;
      if (prueba != null) {
        await prueba(f, texto);
      } else {
        await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'application/pdf')], text: texto, subject: texto));
      }
      return;
    }
    final bytes = await f.readAsBytes();
    final prueba = guardarPdfDePrueba;
    final donde = prueba != null ? await prueba(archivo, bytes) : await FilePicker.saveFile(fileName: archivo, bytes: bytes);
    if (donde == null) return; // canceló el «Guardar como»
    mensajero.showSnackBar(SnackBar(
      content: Text('Guardado: $archivo'),
      action: SnackBarAction(label: 'Abrir', onPressed: () => OpenFilex.open(f.path, type: 'application/pdf')),
    ));
  } catch (_) {
    mensajero.showSnackBar(SnackBar(content: Text(uso == _UsoPdf.whatsapp ? 'No se pudo abrir la hoja de compartir.' : 'No se pudo guardar el PDF.')));
  }
}

/// Baja el PDF a la carpeta temporal. Nunca lanza: devuelve el archivo, o el motivo si no se pudo (se espera después de
/// la hoja, y si se cierra sin elegir nadie la espera).
Future<(File?, String?)> _bajarPdf(Api api, String url, String archivo) async {
  try {
    final dir = await getTemporaryDirectory();
    return (await api.descargar(url, File('${dir.path}/$archivo')), null);
  } on ApiError catch (e) {
    return (null, e.sinRed ? '${e.avisoCorto}: el PDF no se pudo bajar.' : e.mensaje);
  } catch (_) {
    return (null, 'No se pudo bajar el PDF.');
  }
}

class _HojaUsoPdf extends StatelessWidget {
  const _HojaUsoPdf({required this.titulo, required this.texto, required this.archivo});

  final String titulo;
  final String texto;
  final String archivo;

  @override
  Widget build(BuildContext context) {
    Widget opcion(_UsoPdf uso, {required Key clave, required Color color, required IconData icono, required String nombre, required String detalle}) => InkWell(
          key: clave,
          borderRadius: BorderRadius.circular(12),
          onTap: () => Navigator.of(context).pop(uso),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  child: Icon(icono, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(nombre, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                      const SizedBox(height: 2),
                      Text(detalle, style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.3)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(titulo, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 8, 10),
              child: Text(texto, style: TextStyle(fontSize: 13, color: pal.gris)),
            ),
            opcion(
              _UsoPdf.whatsapp,
              clave: const ValueKey('pdf_whatsapp'),
              color: const Color(0xFF25D366),
              icono: Icons.send_rounded,
              nombre: 'Enviar por WhatsApp',
              detalle: 'Se abre la hoja de compartir con el PDF: ahí eliges WhatsApp.',
            ),
            opcion(
              _UsoPdf.descargar,
              clave: const ValueKey('pdf_descargar'),
              color: const Color(0xFF2563EB),
              icono: Icons.download_rounded,
              nombre: 'Descargar',
              detalle: 'Lo guardas en el teléfono como $archivo.',
            ),
          ],
        ),
      ),
    );
  }
}

/// Baja un PDF con el token y lo abre con el visor del teléfono (la carta de exposición de motivos del pedido; antes,
/// también los de Asistencias). Los avisos van a [mensajero], tomado antes de bajar: la pantalla puede cerrarse mientras
/// tanto.
Future<void> abrirPdfDeAsistencias(ScaffoldMessengerState mensajero, Api api, String url, String archivo) async {
  try {
    final dir = await getTemporaryDirectory();
    final f = await api.descargar(url, File('${dir.path}/$archivo'));
    final r = await OpenFilex.open(f.path, type: 'application/pdf');
    if (r.type == ResultType.noAppToOpen) {
      mensajero.showSnackBar(const SnackBar(content: Text('No hay en el teléfono una app que abra PDF.')));
    } else if (r.type != ResultType.done) {
      mensajero.showSnackBar(SnackBar(content: Text(r.message.isEmpty ? 'No se pudo abrir el PDF.' : r.message)));
    }
  } on ApiError catch (e) {
    mensajero.showSnackBar(SnackBar(content: Text(e.sinRed ? '${e.avisoCorto}: el PDF no se pudo bajar.' : e.mensaje)));
  } catch (_) {
    mensajero.showSnackBar(const SnackBar(content: Text('No se pudo abrir el PDF.')));
  }
}

/// El almacén del teléfono si la pantalla cuelga de la app. Suelta (en una prueba) no hay `AppEstado` y no se recuerda.
AlmacenLocal? _almacenDe(BuildContext context) {
  try {
    return Provider.of<AppEstado>(context, listen: false).local;
  } on ProviderNotFoundException {
    return null;
  }
}

Color colorNivel(String tono) => switch (tono) {
      'verde' => _bueno,
      'ambar' => _regular,
      'rojo' => _malo,
      _ => pal.gris2,
    };

Future<void> abrirRanking(BuildContext context, AsistenciasEstado e, {String periodo = 'mes', String fecha = ''}) {
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RankingPantalla(e: e, periodo: periodo, fecha: fecha)));
}

Future<void> abrirRankingPersona(BuildContext context, AsistenciasEstado e, int colaborador, String nombre, {String periodo = 'mes', String fecha = ''}) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => RankingPersonaPantalla(e: e, colaborador: colaborador, nombre: nombre, periodo: periodo, fecha: fecha),
  ));
}

/// El ‹ título › del período, con «hasta hoy» cuando el período sigue abierto. [debajo]: lo que va bajo el período en la
/// misma franja (el «Asistencia | Horas extras» del ranking).
class _Periodo extends StatelessWidget {
  const _Periodo({required this.periodo, required this.d, required this.alPeriodo, required this.alFecha, this.alRango, this.debajo});

  final String periodo;
  final Map<String, dynamic>? d;
  final ValueChanged<String> alPeriodo;
  final ValueChanged<String> alFecha;
  final void Function(String desde, String hasta)? alRango;
  final Widget? debajo;

  static String _ymd(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  Future<void> _elegirFechas(BuildContext context) async {
    final hoy = DateTime.now();
    final dTxt = aTexto(d?['desde']);
    final hTxt = aTexto(d?['hasta']);
    final ini = DateTime.tryParse(dTxt) ?? hoy.subtract(const Duration(days: 14));
    final finRaw = DateTime.tryParse(hTxt) ?? hoy;
    final fin = finRaw.isAfter(hoy) ? hoy : finRaw;
    final res = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024, 1, 1),
      lastDate: hoy,
      initialDateRange: DateTimeRange(start: ini.isAfter(fin) ? fin : ini, end: fin),
      helpText: 'Elegir rango de fechas',
      saveText: 'Aplicar',
    );
    if (res != null) {
      alRango?.call(_ymd(res.start), _ymd(res.end));
    }
  }

  Future<void> _elegirMeses(BuildContext context) async {
    final hoy = DateTime.now();
    final dTxt = aTexto(d?['desde']);
    final hTxt = aTexto(d?['hasta']);
    final iniDt = DateTime.tryParse(dTxt) ?? DateTime(hoy.year, hoy.month - 2, 1);
    final finDt = DateTime.tryParse(hTxt) ?? hoy;
    final meses = <DateTime>[];
    for (var y = hoy.year; y >= 2024; y--) {
      final maxM = y == hoy.year ? hoy.month : 12;
      for (var m = maxM; m >= 1; m--) {
        meses.add(DateTime(y, m, 1));
      }
    }
    String ym(DateTime x) => '${x.year.toString().padLeft(4, '0')}-${x.month.toString().padLeft(2, '0')}';
    String label(DateTime x) => '${_mesesPdf[x.month - 1][0].toUpperCase()}${_mesesPdf[x.month - 1].substring(1)} ${x.year}';

    var selIni = ym(iniDt);
    var selFin = ym(finDt);
    if (!meses.any((m) => ym(m) == selIni)) selIni = ym(meses.first);
    if (!meses.any((m) => ym(m) == selFin)) selFin = ym(meses.first);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Elegir meses'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: selIni,
                decoration: const InputDecoration(labelText: 'Desde mes', isDense: true),
                items: [for (final m in meses) DropdownMenuItem(value: ym(m), child: Text(label(m)))],
                onChanged: (v) {
                  if (v != null) setS(() => selIni = v);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: selFin,
                decoration: const InputDecoration(labelText: 'Hasta mes', isDense: true),
                items: [for (final m in meses) DropdownMenuItem(value: ym(m), child: Text(label(m)))],
                onChanged: (v) {
                  if (v != null) setS(() => selFin = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Aplicar')),
          ],
        ),
      ),
    );
    if (ok == true) {
      alRango?.call(selIni, selFin);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = this.d;
    final anterior = aTexto(d?['anterior']);
    final siguiente = aTexto(d?['siguiente']);
    final hasta = aTexto(d?['hasta']);
    final hoy = aTexto(d?['hoy']);
    final abierto = hasta.isNotEmpty && hoy.isNotEmpty && hasta.compareTo(hoy) > 0;
    final esCustom = periodo == 'rango' || periodo == 'meses';
    return Container(
      color: pal.tarjeta,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'dia', label: Text('Día')),
                ButtonSegment(value: 'semana', label: Text('Semana')),
                ButtonSegment(value: 'mes', label: Text('Mes')),
                ButtonSegment(value: 'rango', label: Text('Rango')),
                ButtonSegment(value: 'meses', label: Text('Meses')),
              ],
              selected: {periodo},
              showSelectedIcon: false,
              onSelectionChanged: (s) => alPeriodo(s.first),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              if (!esCustom) IconButton(onPressed: anterior.isEmpty ? null : () => alFecha(anterior), icon: const Icon(Icons.chevron_left_rounded)),
              Expanded(
                child: Column(
                  children: [
                    Text(aTexto(d?['titulo']), textAlign: TextAlign.center, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                    if (abierto) Text('hasta hoy', style: TextStyle(fontSize: 12, color: pal.gris)),
                  ],
                ),
              ),
              if (esCustom && alRango != null)
                TextButton.icon(
                  onPressed: () => periodo == 'rango' ? _elegirFechas(context) : _elegirMeses(context),
                  icon: const Icon(Icons.date_range_rounded, size: 18),
                  label: Text(periodo == 'rango' ? 'Fechas' : 'Meses'),
                ),
              if (!esCustom) IconButton(onPressed: siguiente.isEmpty ? null : () => alFecha(siguiente), icon: const Icon(Icons.chevron_right_rounded)),
            ],
          ),
          if (debajo != null) ...[const SizedBox(height: 4), debajo!],
        ],
      ),
    );
  }
}

class RankingPantalla extends StatefulWidget {
  const RankingPantalla({super.key, required this.e, this.periodo = 'mes', this.fecha = '', this.local});

  final AsistenciasEstado e;
  final String periodo;
  final String fecha;

  /// Dónde se recuerda «Asistencia | Horas extras». Si no se da, el de la app (`AppEstado.local`).
  final AlmacenLocal? local;

  @override
  State<RankingPantalla> createState() => _RankingPantallaState();
}

class _RankingPantallaState extends State<RankingPantalla> {
  late String _periodo = widget.periodo;

  /// El día «foco»: al cambiar de período se queda ese día, no el comienzo del período.
  late String _foco = widget.fecha;
  String _desde = '';
  String _hasta = '';
  Map<String, dynamic>? _d;
  String? _error;
  bool _cargando = false;
  final _buscar = TextEditingController();
  bool _verSin = false;
  bool _bajandoPdf = false;

  /// «Horas extras» (27 oct 2026, Marcos: «en el ranking un filtro de horas extras»): `asistencia` es el ranking de
  /// siempre; `extras`, solo quien las hizo, de más a menos. Se recuerda en el teléfono, como `rk_orden` de la web.
  String _orden = 'asistencia';
  AlmacenLocal? _local;
  static const _claveOrden = 'ranking_orden';

  @override
  void initState() {
    super.initState();
    _local = widget.local ?? _almacenDe(context);
    _leerOrden();
    _cargar();
  }

  Future<void> _leerOrden() async {
    final v = await _local?.leer(_claveOrden);
    if (!mounted || v == null) return;
    final o = v == 'extras' ? 'extras' : 'asistencia';
    if (o != _orden) setState(() => _orden = o);
  }

  void _elegirOrden(String o) {
    if (o == _orden) return;
    setState(() => _orden = o);
    _local?.guardar(_claveOrden, o);
  }

  @override
  void dispose() {
    _buscar.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final d = exigirExito(await widget.e.api.get('/mi-panel/asistencias/ranking/datos', query: {
        'periodo': _periodo,
        if (_foco.isNotEmpty) 'fecha': _foco,
        if ((_periodo == 'rango' || _periodo == 'meses') && _desde.isNotEmpty) 'desde': _desde,
        if ((_periodo == 'rango' || _periodo == 'meses') && _hasta.isNotEmpty) 'hasta': _hasta,
      }));
      if (!mounted) return;
      setState(() {
        _d = d;
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
      });
    }
  }

  /// El PDF del ranking que se mira: el período de la respuesta (su comienzo, como lo nombra el servidor) y la vista.
  /// Se envía por WhatsApp o se descarga (20 nov 2026).
  Future<void> _pdf() async {
    final d = _d;
    if (_bajandoPdf || d == null) return;
    final periodo = aTexto(d['periodo']).isEmpty ? _periodo : aTexto(d['periodo']);
    final fecha = aTexto(d['fecha']);
    final desde = aTexto(d['desde']);
    final hasta = aTexto(d['hasta']);
    setState(() => _bajandoPdf = true);
    await enviarODescargarPdf(
      context,
      widget.e.api,
      url: urlPdfRanking(periodo, fecha, _orden, desde: (periodo == 'rango' || periodo == 'meses') ? desde : '', hasta: (periodo == 'rango' || periodo == 'meses') ? hasta : ''),
      archivo: archivoPdfRanking(periodo, fecha, _orden),
      titulo: _orden == 'extras' ? 'PDF de las horas extras' : 'PDF del ranking',
      texto: textoPdfRanking(_orden, aTexto(d['titulo'])),
    );
    if (mounted) setState(() => _bajandoPdf = false);
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final q = textoBusqueda(_buscar.text);
    final extras = _orden == 'extras';
    final todas = aListaDeMapas(d?['filas']);
    final conExtras = extras ? filasDeExtras(todas) : const <Map<String, dynamic>>[];
    final filas = (extras ? conExtras : todas).where((f) => q.isEmpty || q.every((t) => aTexto(f['busqueda']).contains(t))).toList();
    // El medidor de cada uno, contra quien más hizo.
    final maxExtras = conExtras.isEmpty ? 0.0 : aNum(conExtras.first['extras']);
    final sin = extras ? const <Map<String, dynamic>>[] : aListaDeMapas(d?['sin_contar']);
    final buscado = _buscar.text.trim();
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.fondo,
        surfaceTintColor: Colors.white,
        foregroundColor: pal.tinta,
        title: const Text('Ranking de asistencia', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        actions: [
          // El PDF del ranking que se mira (7 nov 2026): período y vista, con la cara, el cargo y el puesto de cada uno.
          IconButton(
            key: const ValueKey('rk_pdf'),
            tooltip: _orden == 'extras' ? 'PDF de las horas extras' : 'PDF del ranking',
            onPressed: _bajandoPdf || d == null ? null : _pdf,
            icon: _bajandoPdf
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.picture_as_pdf_outlined),
          ),
          IconButton(tooltip: 'Actualizar', onPressed: _cargando ? null : _cargar, icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: Column(
        children: [
          _Periodo(
            periodo: _periodo,
            d: d,
            alPeriodo: (p) {
              _periodo = p;
              _desde = '';
              _hasta = '';
              _cargar();
            },
            alFecha: (f) {
              _foco = f;
              _cargar();
            },
            alRango: (desde, hasta) {
              _desde = desde;
              _hasta = hasta;
              _cargar();
            },
            debajo: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'asistencia', label: Text('Asistencia', maxLines: 1, overflow: TextOverflow.ellipsis)),
                ButtonSegment(value: 'extras', label: Text('Horas extras', maxLines: 1, overflow: TextOverflow.ellipsis)),
              ],
              selected: {_orden},
              showSelectedIcon: false,
              onSelectionChanged: (s) => _elegirOrden(s.first),
            ),
          ),
          if (_cargando) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: d == null
                ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
                : RefreshIndicator(
                    onRefresh: _cargar,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                      children: [
                        if (!extras)
                          _Resumen(r: aMapa(d['resumen']))
                        else if (aInt(aMapa(d['resumen'])['personas']) > 0)
                          _ResumenExtras(
                            total: conExtras.fold<double>(0, (a, f) => a + aNum(f['extras'])),
                            con: conExtras.length,
                            personas: aInt(aMapa(d['resumen'])['personas']),
                          ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _buscar,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: 'Buscar por nombre, cargo o empresa',
                            prefixIcon: const Icon(Icons.search_rounded),
                            isDense: true,
                            filled: true,
                            fillColor: pal.tarjeta,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (filas.isEmpty)
                          Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              !extras
                                  ? 'Nadie coincide con esa búsqueda.'
                                  : (buscado.isNotEmpty ? 'Nadie con «$buscado» hizo horas extras en este período.' : 'Nadie hizo horas extras en este período.'),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: pal.gris),
                            ),
                          ),
                        for (final f in filas)
                          if (extras)
                            _FilaExtras(
                              e: widget.e,
                              f: f,
                              maximo: maxExtras,
                              alTocar: () => abrirRankingPersona(context, widget.e, aInt(f['colaborador_id']), aTexto(f['nombre']), periodo: _periodo, fecha: aTexto(d['fecha'])),
                            )
                          else
                            _FilaRanking(
                              e: widget.e,
                              f: f,
                              periodo: _periodo,
                              alTocar: () => abrirRankingPersona(context, widget.e, aInt(f['colaborador_id']), aTexto(f['nombre']), periodo: _periodo, fecha: aTexto(d['fecha'])),
                            ),
                        if (sin.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          InkWell(
                            onTap: () => setState(() => _verSin = !_verSin),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                              child: Row(
                                children: [
                                  Icon(_verSin ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: pal.gris),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text('${sin.length} ${sin.length == 1 ? 'persona' : 'personas'} sin días que contar (justificado o pendiente)',
                                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.gris)),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (_verSin)
                            for (final s in sin)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(34, 4, 4, 6),
                                child: Row(
                                  children: [
                                    FotoColaborador(e: widget.e, foto: aTexto(s['foto']), iniciales: aTexto(s['iniciales']), radio: 15),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        '${aTexto(s['nombre'])} · ${[if (aInt(s['justificadas']) > 0) '${aInt(s['justificadas'])} justificadas', if (aInt(s['pendientes']) > 0) '${aInt(s['pendientes'])} pendientes'].join(' · ')}',
                                        style: TextStyle(fontSize: 13, color: pal.tinta2),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                        ],
                        const SizedBox(height: 16),
                        Text(
                          'Cómo se calcula. Cada día de lunes a sábado vale 6 puntos: la entrada antes de las 7:30 suma 3, de 7:30 a 8:00 suma 2 y '
                          'después, 1; la salida después de las 5:30 pm suma 3, de 5:00 a 5:30 suma 2 y antes de las 5:00, 1 (si salió y volvió, '
                          'cuenta la salida final). Una falta injustificada cuenta 0 de 6, y un día sin salida, solo la entrada. No cuentan domingos, '
                          'feriados ni lo justificado; hoy, mientras no sale, vale solo la entrada. 80 % o más es Excelente, 55 % o más Regular, y '
                          'menos, Deficiente. Cada puesto es de una sola persona: con el mismo porcentaje va primero quien trabajó más días, '
                          'y luego quien faltó menos, llegó tarde menos veces, entró más temprano en promedio e hizo más horas extras.',
                          style: TextStyle(fontSize: 12, color: pal.gris, height: 1.45),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Las palabras de la búsqueda, sin tildes ni puntos entre cifras (como `persona.busqueda`).
List<String> textoBusqueda(String q) {
  const de = 'áéíóúüñ';
  const a = 'aeiouun';
  final b = StringBuffer();
  for (final r in q.toLowerCase().runes) {
    final c = String.fromCharCode(r);
    final i = de.indexOf(c);
    b.write(i >= 0 ? a[i] : c);
  }
  return b.toString().replaceAllMapped(RegExp(r'(\d)\.(?=\d)'), (m) => m.group(1)!).split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
}

class _Resumen extends StatelessWidget {
  const _Resumen({required this.r});

  final Map<String, dynamic> r;

  @override
  Widget build(BuildContext context) {
    final promedio = r['promedio'] == null ? null : aInt(r['promedio']);
    final ex = aInt(r['excelentes']);
    final re = aInt(r['regulares']);
    final de = aInt(r['deficientes']);
    final total = ex + re + de;
    final tono = promedio == null ? '' : (promedio >= 80 ? 'verde' : (promedio >= 55 ? 'ambar' : 'rojo'));
    final nivel = promedio == null ? '' : (promedio >= 80 ? 'Excelente' : (promedio >= 55 ? 'Regular' : 'Deficiente'));
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Wrap y no Row (27 oct 2026): con la letra grande la pastilla del nivel no cabía al lado y se salía; ahora
          // baja a la línea siguiente, como en el resumen de las horas extras.
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 10,
            runSpacing: 4,
            children: [
              Text(promedio == null ? '—' : '$promedio %', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: [FontFeature.tabularFigures()])),
              if (nivel.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Pastilla('Promedio · $nivel', fondo: colorNivel(tono).withValues(alpha: 0.14), letra: tono == 'ambar' ? const Color(0xFF93540A) : colorNivel(tono)),
                ),
            ],
          ),
          Text(
            '${aInt(r['personas'])} personas · ${aInt(r['faltas'])} faltas injustificadas · ${aInt(r['tardes'])} tardanzas',
            style: TextStyle(fontSize: 13, color: pal.gris),
          ),
          if (total > 0) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 10,
                child: Row(
                  children: [
                    if (ex > 0) Expanded(flex: ex, child: Container(color: _bueno)),
                    if (ex > 0 && (re > 0 || de > 0)) const SizedBox(width: 2),
                    if (re > 0) Expanded(flex: re, child: Container(color: _regular)),
                    if (re > 0 && de > 0) const SizedBox(width: 2),
                    if (de > 0) Expanded(flex: de, child: Container(color: _malo)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                _Leyenda(color: _bueno, texto: '$ex excelentes'),
                _Leyenda(color: _regular, texto: '$re regulares'),
                _Leyenda(color: _malo, texto: '$de deficientes'),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// El resumen con «Horas extras»: el total del período y cuántos las hicieron, de cuántos en el ranking.
class _ResumenExtras extends StatelessWidget {
  const _ResumenExtras({required this.total, required this.con, required this.personas});

  final double total;
  final int con;
  final int personas;

  @override
  Widget build(BuildContext context) {
    String plural(int n, String uno, String varios) => '$n ${n == 1 ? uno : varios}';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 10,
            runSpacing: 4,
            children: [
              Text(horasExtra(total), style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Pastilla('Horas extras', fondo: _azulExtraSuave, letra: _azulExtra),
              ),
            ],
          ),
          Text(
            con > 0
                ? '${plural(con, 'persona las hizo', 'personas las hicieron')} · de ${plural(personas, 'persona', 'personas')} en el ranking'
                : 'Nadie se quedó después de la salida en este período',
            style: TextStyle(fontSize: 13, color: pal.gris),
          ),
        ],
      ),
    );
  }
}

class _Leyenda extends StatelessWidget {
  const _Leyenda({required this.color, required this.texto});

  final Color color;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 5),
        Text(texto, style: TextStyle(fontSize: 12.5, color: pal.tinta2)),
      ],
    );
  }
}

class _FilaRanking extends StatelessWidget {
  const _FilaRanking({required this.e, required this.f, required this.periodo, required this.alTocar});

  final AsistenciasEstado e;
  final Map<String, dynamic> f;
  final String periodo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final pct = f['pct'] == null ? null : aNum(f['pct']);
    final tono = aTexto(f['tono']);
    final posicion = aInt(f['posicion']);
    final dia = aMapa(f['dia']);
    final linea = periodo == 'dia' && dia.isNotEmpty
        ? (aTexto(dia['tipo']) == 'falta'
            ? 'Falta injustificada'
            : [
                if (aTexto(dia['entrada_txt']).isNotEmpty) 'Entró ${aTexto(dia['entrada_txt'])}',
                if (aTexto(dia['salida_dia_txt']).isNotEmpty) 'salió ${aTexto(dia['salida_dia_txt'])}',
                if (aTexto(dia['pausa']).isNotEmpty) 'salió y volvió',
              ].join(' · '))
        : '${aInt(f['trabajados'])} días · ${aInt(f['faltas'])} faltas · ${aInt(f['tardes'])} tardanzas';
    final medalla = switch (posicion) {
      1 => const Color(0xFFE6B422),
      2 => const Color(0xFFA7B1BD),
      3 => const Color(0xFFC77B3B),
      _ => null,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
            child: Row(
              children: [
                SizedBox(
                  width: 30,
                  child: Center(
                    child: medalla == null
                        ? Text(posicion > 0 ? '$posicion' : '', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.gris))
                        : Container(
                            width: 26,
                            height: 26,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: medalla, shape: BoxShape.circle),
                            child: Text('$posicion', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white)),
                          ),
                  ),
                ),
                const SizedBox(width: 6),
                FotoColaborador(e: e, foto: aTexto(f['foto']), iniciales: aTexto(f['iniciales']), radio: 19),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(aTexto(f['nombre']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                      Text([aTexto(f['cargo']), aTexto(f['empresa'])].where((x) => x.isNotEmpty).join(' · '),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: pal.gris)),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: pct == null ? 0 : (pct < 2 ? 2 : pct) / 100,
                          minHeight: 5,
                          color: colorNivel(tono),
                          backgroundColor: pal.claro(Color(0xFFEEF1F5)),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(linea, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: pal.tinta2)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(pct == null ? '—' : '${pct.round()} %', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: [FontFeature.tabularFigures()])),
                    Text(aTexto(f['nivel']), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(tono == 'ambar' ? pal.oscuro(Color(0xFF93540A)) : colorNivel(tono)))),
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

/// Una fila con «Horas extras»: su puesto en horas, las horas a la derecha con el sello «extra» y el medidor contra
/// quien más hizo ([maximo]), en azul (`htmlFilaExtras` de la web).
class _FilaExtras extends StatelessWidget {
  const _FilaExtras({required this.e, required this.f, required this.maximo, required this.alTocar});

  final AsistenciasEstado e;
  final Map<String, dynamic> f;
  final double maximo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final puesto = aInt(f['puesto_extras']);
    final horas = aNum(f['extras']);
    final trabajados = aInt(f['trabajados']);
    final medalla = switch (puesto) {
      1 => const Color(0xFFE6B422),
      2 => const Color(0xFFA7B1BD),
      3 => const Color(0xFFC77B3B),
      _ => null,
    };
    final parte = maximo > 0 ? horas / maximo : 0.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
            child: Row(
              children: [
                SizedBox(
                  width: 30,
                  child: Center(
                    child: medalla == null
                        ? Text(puesto > 0 ? '$puesto' : '', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.gris))
                        : Container(
                            width: 26,
                            height: 26,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: medalla, shape: BoxShape.circle),
                            child: Text('$puesto', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white)),
                          ),
                  ),
                ),
                const SizedBox(width: 6),
                FotoColaborador(e: e, foto: aTexto(f['foto']), iniciales: aTexto(f['iniciales']), radio: 19),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(aTexto(f['nombre']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                      Text([aTexto(f['cargo']), aTexto(f['empresa'])].where((x) => x.isNotEmpty).join(' · '),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: pal.gris)),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: parte < 0.04 ? 0.04 : parte,
                          minHeight: 5,
                          color: pal.oscuro(_azulExtra),
                          backgroundColor: pal.claro(_azulExtraSuave),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$trabajados ${trabajados == 1 ? 'día trabajado' : 'días trabajados'} · ${aInt(f['pct'])} % de asistencia',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: pal.tinta2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(horasExtra(horas), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                    const SizedBox(height: 2),
                    const Pastilla('extra', fondo: _azulExtraSuave, letra: _azulExtra),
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

// ── La de una persona ──

class RankingPersonaPantalla extends StatefulWidget {
  const RankingPersonaPantalla({super.key, required this.e, required this.colaborador, required this.nombre, this.periodo = 'mes', this.fecha = ''});

  final AsistenciasEstado e;
  final int colaborador;
  final String nombre;
  final String periodo;
  final String fecha;

  @override
  State<RankingPersonaPantalla> createState() => _RankingPersonaPantallaState();
}

class _RankingPersonaPantallaState extends State<RankingPersonaPantalla> {
  late String _periodo = widget.periodo;
  late String _foco = widget.fecha;
  String _desde = '';
  String _hasta = '';
  Map<String, dynamic>? _d;
  String? _error;
  bool _cargando = false;
  bool _bajandoPdf = false;
  Map<String, dynamic>? _diaTocado;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
      _diaTocado = null;
    });
    try {
      final d = exigirExito(await widget.e.api.get('/mi-panel/asistencias/ranking/persona/${widget.colaborador}', query: {
        'periodo': _periodo,
        if (_foco.isNotEmpty) 'fecha': _foco,
        if ((_periodo == 'rango' || _periodo == 'meses') && _desde.isNotEmpty) 'desde': _desde,
        if ((_periodo == 'rango' || _periodo == 'meses') && _hasta.isNotEmpty) 'hasta': _hasta,
      }));
      if (!mounted) return;
      setState(() {
        _d = d;
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
      });
    }
  }

  /// El PDF de «Su asistencia» para el período que se mira (día, semana o mes). Se envía por WhatsApp o se descarga.
  Future<void> _pdf() async {
    final d = _d;
    if (_bajandoPdf || d == null) return;
    final periodo = aTexto(d['periodo']).isEmpty ? _periodo : aTexto(d['periodo']);
    final fecha = aTexto(d['fecha']);
    final desde = aTexto(d['desde']);
    final hasta = aTexto(d['hasta']);
    final nombre = aTexto(aMapa(d['persona'])['nombre']).isNotEmpty ? aTexto(aMapa(d['persona'])['nombre']) : widget.nombre;
    setState(() => _bajandoPdf = true);
    await enviarODescargarPdf(
      context,
      widget.e.api,
      url: urlPdfRankingPersona(widget.colaborador, periodo, fecha, desde: (periodo == 'rango' || periodo == 'meses') ? desde : '', hasta: (periodo == 'rango' || periodo == 'meses') ? hasta : ''),
      archivo: archivoPdfRankingPersona(nombre, periodo, fecha),
      titulo: 'PDF de su asistencia',
      texto: textoPdfRankingPersona(nombre, aTexto(d['titulo'])),
    );
    if (mounted) setState(() => _bajandoPdf = false);
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.fondo,
        surfaceTintColor: Colors.white,
        foregroundColor: pal.tinta,
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Su asistencia', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            Text(widget.nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
          ],
        ),
        actions: [
          IconButton(
            key: const ValueKey('rk_persona_pdf'),
            tooltip: 'PDF de su asistencia',
            onPressed: _bajandoPdf || d == null ? null : _pdf,
            icon: _bajandoPdf
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.picture_as_pdf_outlined),
          ),
          IconButton(tooltip: 'Actualizar', onPressed: _cargando ? null : _cargar, icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: Column(
        children: [
          _Periodo(
            periodo: _periodo,
            d: d,
            alPeriodo: (p) {
              _periodo = p;
              _desde = '';
              _hasta = '';
              _cargar();
            },
            alFecha: (f) {
              _foco = f;
              _cargar();
            },
            alRango: (desde, hasta) {
              _desde = desde;
              _hasta = hasta;
              _cargar();
            },
          ),
          if (_cargando) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: d == null
                ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
                : RefreshIndicator(onRefresh: _cargar, child: _cuerpo(d)),
          ),
        ],
      ),
    );
  }

  Widget _cuerpo(Map<String, dynamic> d) {
    final p = aMapa(d['persona']);
    final dias = aListaDeMapas(d['dias']);
    final pct = p['pct'] == null ? null : aNum(p['pct']);
    final tono = aTexto(p['tono']);
    final esDia = _periodo == 'dia';
    final dia = esDia && dias.isNotEmpty ? dias.first : const <String, dynamic>{};
    final puesto = p['posicion'] == null ? '' : 'Puesto ${aInt(p['posicion'])} de ${aInt(p['de'])}';
    final String detalle;
    if (esDia) {
      final tipo = aTexto(dia['tipo']);
      detalle = tipo == 'trabajo' || tipo == 'falta'
          ? '${tipo == 'falta' ? 'Falta injustificada · ' : ''}$puesto este día${dia['parcial'] == true ? ' · todavía no sale: cuenta solo la entrada' : ''}'
          : '${aTexto(dia['motivo']).isNotEmpty ? aTexto(dia['motivo']) : aTexto(dia['estado_txt'])}: no cuenta para el ranking.';
    } else {
      detalle = [
        if (puesto.isNotEmpty) puesto,
        '${aInt(p['puntos'])} de ${aInt(p['max'])} puntos',
        if (aInt(p['sin_salida']) > 0) '${aInt(p['sin_salida'])} días sin salida',
        if (aInt(p['justificadas']) > 0) '${aInt(p['justificadas'])} días justificados (no cuentan)',
      ].join(' · ');
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
          child: Column(
            children: [
              // Su foto (la del registro facial más reciente, 26 oct 2026), como la cabecera de la web.
              FotoColaborador(e: widget.e, foto: aTexto(p['foto']), iniciales: aTexto(p['iniciales']).isNotEmpty ? aTexto(p['iniciales']) : inicialesDe(widget.nombre), radio: 38),
              const SizedBox(height: 10),
              Text(
                esDia ? '${aInt(dia['pts'])} de ${aInt(dia['max'])}' : (pct == null ? '—' : '${pct.round()} %'),
                style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: [FontFeature.tabularFigures()]),
              ),
              if (aTexto(p['nivel']).isNotEmpty)
                Pastilla(aTexto(p['nivel']), fondo: colorNivel(tono).withValues(alpha: 0.14), letra: tono == 'ambar' ? const Color(0xFF93540A) : colorNivel(tono)),
              const SizedBox(height: 8),
              Text(detalle, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35)),
            ],
          ),
        ),
        if (esDia && dia.isNotEmpty) ...[
          const _Titulo('Sus marcas'),
          _Caja(
            children: [
              _FilaDato('Entrada', aTexto(dia['entrada_txt']).isEmpty ? '—' : aTexto(dia['entrada_txt']), dia['pts_e'] == null ? '' : '${aInt(dia['pts_e'])} de 3'),
              if (aTexto(dia['pausa']).isNotEmpty) _FilaDato('Pausa', aTexto(dia['pausa']), ''),
              _FilaDato('Salida', aTexto(dia['salida_dia_txt']).isEmpty ? '—' : aTexto(dia['salida_dia_txt']), dia['pts_s'] == null ? '' : '${aInt(dia['pts_s'])} de 3'),
              if (aNum(dia['extras']) >= 0.25) _FilaDato('Extra', '${formatoMonto(aNum(dia['extras'])).replaceFirst(RegExp(r',?0+$'), '')} h', ''),
            ],
          ),
        ],
        if (!esDia) ...[
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.15,
            children: [
              _Kpi(valor: '${aInt(p['trabajados'])}', titulo: 'días trabajados', sub: 'de ${aInt(p['trabajados']) + aInt(p['faltas'])}'),
              _Kpi(valor: '${aInt(p['faltas'])}', titulo: 'faltas injustificadas', alerta: aInt(p['faltas']) > 0),
              _Kpi(valor: '${aInt(p['tardes'])}', titulo: 'tardanzas', sub: 'desde las 7:30'),
              _Kpi(valor: aTexto(p['entrada_media_txt']).isEmpty ? '—' : aTexto(p['entrada_media_txt']), titulo: 'entrada promedio'),
              _Kpi(valor: '${aInt(p['tempranas'])}', titulo: 'salidas antes de las 5:00'),
              _Kpi(valor: '${formatoMonto(aNum(p['extras'])).replaceFirst(RegExp(r',?0+$'), '')} h', titulo: 'extra después de las 5:30'),
            ],
          ),
        ],
        if (_periodo == 'mes' && dias.isNotEmpty) ...[
          const _Titulo('El mes'),
          _Calendario(dias: dias, alTocar: (x) => setState(() => _diaTocado = x)),
          if (_diaTocado != null)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 4),
              child: Text(_lineaDia(_diaTocado!), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tinta)),
            ),
        ],
        if (!esDia) ...[
          const _Titulo('Entradas y salidas'),
          _Caja(
            children: [
              _Barras(titulo: 'Entradas', n: aMapa(p['entradas']), etiquetas: const ['antes de 7:30', '7:30 – 8:00', 'después de 8:00']),
              const SizedBox(height: 12),
              _Barras(titulo: 'Salidas', n: aMapa(p['salidas']), etiquetas: const ['después de 5:30', '5:00 – 5:30', 'antes de 5:00']),
            ],
          ),
          const _Titulo('Día a día'),
          _Caja(
            children: [
              for (final x in dias.where((x) => aTexto(x['tipo']) != 'futuro'))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      SizedBox(width: 56, child: Text(aTexto(x['dia_txt']), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta2))),
                      Expanded(child: Text(_lineaDia(x), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: pal.tinta2))),
                      Text(
                        aTexto(x['tipo']) == 'trabajo' || aTexto(x['tipo']) == 'falta' ? '${aInt(x['pts'])}/${aInt(x['max'])}' : '',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _colorDia(x), fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  static String _lineaDia(Map<String, dynamic> x) {
    final tipo = aTexto(x['tipo']);
    if (tipo == 'falta') return 'Falta injustificada';
    if (tipo == 'justificado') return aTexto(x['estado_txt']).isEmpty ? 'Justificado (no cuenta)' : '${aTexto(x['estado_txt'])} (no cuenta)';
    if (tipo == 'pendiente') return 'Pendiente de revisar';
    if (tipo == 'no_cuenta') return aTexto(x['motivo']).isEmpty ? 'No cuenta' : aTexto(x['motivo']);
    if (tipo == 'futuro') return 'Todavía no llega';
    final e = aTexto(x['entrada_txt']);
    final s = aTexto(x['salida_dia_txt']);
    return [
      '${e.isEmpty ? '—' : e} → ${s.isEmpty ? (x['parcial'] == true ? 'aún no sale' : 'sin salida') : s}',
      if (aTexto(x['pausa']).isNotEmpty) 'salió y volvió',
      if (x['tarde'] == true) 'tarde',
    ].join(' · ');
  }

  static Color _colorDia(Map<String, dynamic> x) {
    final tipo = aTexto(x['tipo']);
    if (tipo == 'falta') return _malo;
    final max = aInt(x['max']);
    final pts = aInt(x['pts']);
    if (max <= 0) return pal.gris;
    if (pts >= max) return _bueno;
    return pts / max >= 0.66 ? const Color(0xFFB7791F) : _malo;
  }
}

class _Calendario extends StatelessWidget {
  const _Calendario({required this.dias, required this.alTocar});

  final List<Map<String, dynamic>> dias;
  final ValueChanged<Map<String, dynamic>> alTocar;

  @override
  Widget build(BuildContext context) {
    final primero = dias.isEmpty ? 1 : (aInt(dias.first['dow']) > 0 ? aInt(dias.first['dow']) : 1);
    final celdas = <Widget>[
      for (final d in const ['L', 'M', 'M', 'J', 'V', 'S', 'D'])
        Center(child: Text(d, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.gris))),
      for (var i = 1; i < primero; i++) const SizedBox.shrink(),
      for (final x in dias) _celda(x),
    ];
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
      child: GridView.count(
        crossAxisCount: 7,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
        childAspectRatio: 0.82,
        children: celdas,
      ),
    );
  }

  Widget _celda(Map<String, dynamic> x) {
    final tipo = aTexto(x['tipo']);
    final max = aInt(x['max']);
    final pts = aInt(x['pts']);
    final (Color fondo, Color letra, String texto) = switch (tipo) {
      'falta' => (const Color(0xFFFDEEED), _malo, 'Falta'),
      'justificado' => (const Color(0xFFE9EFF9), const Color(0xFF1D4ED8), 'Just.'),
      'pendiente' => (const Color(0xFFFFF4E2), const Color(0xFF93540A), '…'),
      'trabajo' when max > 0 && pts >= max => (const Color(0xFFE7F6ED), _bueno, '$pts/$max'),
      'trabajo' when max > 0 && pts / max >= 0.66 => (const Color(0xFFFFF7E0), const Color(0xFFB7791F), '$pts/$max'),
      'trabajo' => (const Color(0xFFFDEEED), _malo, '$pts/$max'),
      _ => (const Color(0xFFF4F6FA), pal.gris2, ''),
    };
    final futuro = tipo == 'futuro';
    return GestureDetector(
      onTap: futuro ? null : () => alTocar(x),
      child: Container(
        decoration: BoxDecoration(
          color: pal.claro(fondo),
          borderRadius: BorderRadius.circular(8),
          border: x['hoy'] == true ? Border.all(color: azulGhm, width: 1.6) : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('${aInt(x['num'])}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: futuro ? pal.gris2 : pal.tinta)),
            if (texto.isNotEmpty) Text(texto, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: pal.oscuro(letra))),
          ],
        ),
      ),
    );
  }
}

class _Barras extends StatelessWidget {
  const _Barras({required this.titulo, required this.n, required this.etiquetas});

  final String titulo;

  /// `{"3": n, "2": n, "1": n}` (claves de texto, como las manda PHP).
  final Map<String, dynamic> n;
  final List<String> etiquetas;

  @override
  Widget build(BuildContext context) {
    final v = [aInt(n['3']), aInt(n['2']), aInt(n['1'])];
    final colores = [_bueno, _regular, _malo];
    final total = v.fold<int>(0, (a, b) => a + b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(titulo, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta)),
        const SizedBox(height: 6),
        if (total == 0)
          Text('Sin días que contar.', style: TextStyle(fontSize: 12.5, color: pal.gris))
        else ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 12,
              child: Row(
                children: [
                  for (var i = 0; i < 3; i++)
                    if (v[i] > 0) ...[
                      if (v.take(i).any((x) => x > 0)) const SizedBox(width: 2),
                      Expanded(flex: v[i], child: Container(color: colores[i])),
                    ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [for (var i = 0; i < 3; i++) _Leyenda(color: colores[i], texto: '${v[i]} ${etiquetas[i]}')],
          ),
        ],
      ],
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({required this.valor, required this.titulo, this.sub = '', this.alerta = false});

  final String valor;
  final String titulo;
  final String sub;
  final bool alerta;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(valor, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: pal.oscuro(alerta ? _malo : pal.tinta), fontFeatures: const [FontFeature.tabularFigures()])),
          ),
          Text(titulo, textAlign: TextAlign.center, maxLines: 2, style: TextStyle(fontSize: 11, color: pal.gris, height: 1.2)),
          if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 10.5, color: pal.gris2)),
        ],
      ),
    );
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
      child: Text(texto, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
    );
  }
}

class _Caja extends StatelessWidget {
  const _Caja({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

class _FilaDato extends StatelessWidget {
  const _FilaDato(this.titulo, this.valor, this.nota);

  final String titulo;
  final String valor;
  final String nota;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(width: 80, child: Text(titulo, style: TextStyle(fontSize: 13.5, color: pal.gris))),
          Expanded(child: Text(valor, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta))),
          if (nota.isNotEmpty) Text(nota, style: TextStyle(fontSize: 12.5, color: pal.gris)),
        ],
      ),
    );
  }
}

/// La foto de un colaborador en el ranking (26 oct 2026, Marcos): la miniatura del registro facial más reciente, que
/// sirve el servidor con permiso (`rrhh/uploads`, con el token). Sin foto —no tiene registro o quien mira no puede
/// ver esa carpeta— o si no carga, las iniciales de antes.
class FotoColaborador extends StatelessWidget {
  const FotoColaborador({super.key, required this.e, required this.foto, required this.iniciales, this.radio = 19});

  final AsistenciasEstado e;
  final String foto;
  final String iniciales;
  final double radio;

  @override
  Widget build(BuildContext context) {
    final letras = Text(iniciales, style: TextStyle(fontSize: radio * 0.68, fontWeight: FontWeight.w800, color: pal.oscuro(azulGhm)));
    return Container(
      width: radio * 2,
      height: radio * 2,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: pal.claro(Color(0xFFE9EFF9)), shape: BoxShape.circle),
      clipBehavior: Clip.antiAlias,
      child: foto.isEmpty
          ? letras
          : Image(
              image: fotoAsistencia(e, foto),
              width: radio * 2,
              height: radio * 2,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (context, error, pila) => letras,
            ),
    );
  }
}
