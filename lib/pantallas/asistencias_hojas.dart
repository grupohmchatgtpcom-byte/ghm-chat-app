import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../estado/asistencias_estado.dart';
import '../modelos/util.dart';
import '../ui/ficha_comun.dart';
import '../ui/ficha_tarjetas.dart';
import '../ui/tema.dart';
import 'asistencias_ranking.dart';
import 'visor_imagenes.dart';
import '../ui/apariencia.dart';
import '../ui/elegir_hora.dart';

// Las hojas de Asistencias (`chat/asistencias.blade.php`, §3.4 y §3.5 del mapa): la de la persona y los pasos que
// piden algo antes de guardar. Ninguna pregunta «¿seguro?»: las decisiones van de un toque con «Deshacer», y las que
// escriben una hora la dicen en el botón («Guardar salida 5:30 pm»).

// ── Textos y colores ──

/// Las etiquetas de cada acción (`ETIQUETA` de la web).
const etiquetaAccion = {
  'aprobar_retraso': 'Aprobar',
  'no_justificar_retraso': 'No justificar…',
  'no_justificar_ausencia': 'No justificar…',
  'justificar_ausencia': 'Justificar',
  'justificar_falta': 'Justificar…',
  'es_falta': 'Es falta',
  'volver_a_justificar': 'Volver a justificar',
  'registrar_aviso': 'Registrar aviso',
  'poner_entrada': 'Poner entrada…',
  'poner_salida': 'Poner salida…',
  'corregir_entrada': 'Corregir la entrada…',
  'corregir_salida': 'Corregir la salida…',
  'poner_reingreso': 'Poner reingreso…',
  'poner_salida_final': 'Poner salida final…',
  'corregir_reingreso': 'Corregir el reingreso…',
  'corregir_salida_final': 'Corregir la salida final…',
  'no_se_paga': 'No se paga…',
  'cambiar_decision': 'Cambiar decisión…',
  'quitar_justificacion': 'Quitar justificación',
  'anular_aviso': 'Anular aviso',
  'completar_jornada': 'Completar jornada…',
  'usar_como_salida': 'Usar como salida',
  'cerrar_repetida': 'Cerrar como repetida',
  'rechazar_entrada': 'Rechazar…',
  'aprobar_entrada': 'Aprobar',
  'aprobar_jornada': 'Aprobar jornada',
  'llamar': 'Llamar',
};

/// Lo que dice el botón mientras espera (`EN_CURSO`).
const enCursoAccion = {
  'aprobar_retraso': 'Aprobando…',
  'aprobar_entrada': 'Aprobando…',
  'aprobar_jornada': 'Aprobando…',
  'justificar_ausencia': 'Justificando…',
  'volver_a_justificar': 'Justificando…',
  'es_falta': 'Guardando…',
  'no_se_paga': 'Guardando…',
  'cerrar_repetida': 'Cerrando…',
  'usar_como_salida': 'Guardando…',
  'quitar_justificacion': 'Quitando…',
  'anular_aviso': 'Anulando…',
};

/// Desde una tarjeta, estas abren su hoja; las demás se hacen de un toque (`EN_HOJA`).
const accionesConHoja = {'no_justificar_retraso', 'no_justificar_ausencia', 'rechazar_entrada', 'justificar_falta', 'completar_jornada', 'poner_salida', 'poner_entrada'};

/// La decisión de cada estado va abajo y en par: lo seguro a la derecha (`PARES`); el tercero dice «iguales».
const paresAccion = [
  ('no_justificar_retraso', 'aprobar_retraso', false),
  ('no_justificar_ausencia', 'justificar_ausencia', false),
  ('rechazar_entrada', 'aprobar_entrada', false),
  ('rechazar_entrada', 'aprobar_jornada', false),
  ('rechazar_entrada', 'completar_jornada', false),
  ('cerrar_repetida', 'usar_como_salida', false),
  ('es_falta', 'justificar_falta', true),
  ('no_se_paga', 'poner_salida', false),
];
const accionesSolas = ['volver_a_justificar', 'cerrar_repetida'];

/// Los tonos de los sellos del servidor (`sello.tono`).
(Color, Color) tonoSello(String tono) => switch (tono) {
      'morado' => (const Color(0xFFF1EBFE), const Color(0xFF6B3FD4)),
      'rojo' => (const Color(0xFFFDEEED), const Color(0xFFB42318)),
      'rojo_suave' => (const Color(0xFFFEF3F2), const Color(0xFFD0453B)),
      'ambar' => (const Color(0xFFFFF4E2), const Color(0xFF93540A)),
      'azul' => (const Color(0xFFE9EFF9), const Color(0xFF1D4ED8)),
      'verde' => (const Color(0xFFE7F6ED), const Color(0xFF13753C)),
      _ => (const Color(0xFFEEF1F5), const Color(0xFF556274)),
    };

const _verdeRecibo = Color(0xFF13753C);
const _rojoAccion = Color(0xFFB42318);

/// «07:05» → «7:05 am».
String horaTxt(String hhmm) {
  final p = hhmm.split(':');
  if (p.length < 2) return hhmm;
  final h = int.tryParse(p[0]);
  if (h == null) return hhmm;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:${p[1].padLeft(2, '0').substring(0, 2)} ${h >= 12 ? 'pm' : 'am'}';
}

const _diasCortos = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
const _mesesCortos = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];

/// «2026-10-19» → «lun 19»; con [hoy], «hoy» y «ayer».
String diaCorto(String ymd, {String hoy = ''}) {
  final d = DateTime.tryParse(ymd);
  if (d == null) return ymd;
  if (hoy.isNotEmpty) {
    final h = DateTime.tryParse(hoy);
    if (h != null) {
      final dif = DateTime.utc(h.year, h.month, h.day).difference(DateTime.utc(d.year, d.month, d.day)).inDays;
      if (dif == 0) return 'hoy';
      if (dif == 1) return 'ayer';
    }
  }
  return '${_diasCortos[d.weekday - 1]} ${d.day}';
}

/// «2026-10-19» → «lun 19 oct».
String diaConMes(String ymd) {
  final d = DateTime.tryParse(ymd);
  return d == null ? ymd : '${_diasCortos[d.weekday - 1]} ${d.day} ${_mesesCortos[d.month - 1]}';
}

String ymdDe(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

/// La foto de una marca por la puerta de la app, con el token.
ImageProvider fotoAsistencia(AsistenciasEstado e, String ruta) => NetworkImage(urlFotoRrhh(ruta), headers: e.api.cabeceras);

Future<void> llamarA(BuildContext context, String telefono) async {
  final t = telefono.replaceAll(RegExp(r'[^\d+]'), '');
  if (t.isEmpty) return;
  if (!await launchUrl(Uri(scheme: 'tel', path: t)) && context.mounted) avisoCorto(context, 'No se pudo abrir el teléfono.', mal: true);
}

// ── Los intentos de marcar fuera de horario ──

typedef IntentosDeMarca = ({List<Map<String, dynamic>> lista, int? elegida, int? salida, String caso, List<Map<String, dynamic>> botones});

/// Los intentos de una tarjeta (si es suya) o de la persona, con la entrada que el usuario eligió.
IntentosDeMarca intentosDe(AsistenciasEstado e, Map<String, dynamic> p, {Map<String, dynamic>? item, String? key}) {
  final pi = aMapa(p['intentos']);
  final deItem = item != null && item['intentos'] is List;
  final lista = aListaDeMapas(deItem ? item['intentos'] : pi['intentos']);
  final base = deItem ? item : pi;
  final elegidaServidor = aInt(base['elegida_id']) > 0 ? aInt(base['elegida_id']) : null;
  return (
    lista: lista,
    elegida: (key != null ? e.elegidas[key] : null) ?? elegidaServidor,
    salida: aInt(base['salida_id']) > 0 ? aInt(base['salida_id']) : null,
    caso: aTexto(pi['caso']).isNotEmpty ? aTexto(pi['caso']) : aTexto(item?['caso']),
    botones: aListaDeMapas(pi['botones']),
  );
}

Map<String, dynamic>? intentoPorId(IntentosDeMarca it, int? id) => id == null ? null : it.lista.where((x) => aInt(x['id']) == id).firstOrNull;

/// El texto de un botón de intentos con la hora elegida («Aprobar 9:41 am», «Aprobar 11:20 am → 5:30 pm»).
String textoBotonIntentos(String accion, String texto, IntentosDeMarca it) {
  if (accion == 'aprobar_entrada' || accion == 'aprobar_jornada') {
    final ent = intentoPorId(it, it.elegida);
    if (ent != null && accion == 'aprobar_entrada') return 'Aprobar ${aTexto(ent['hora_txt'])}';
    final sal = intentoPorId(it, it.salida);
    if (ent != null && sal != null) return 'Aprobar ${aTexto(ent['hora_txt'])} → ${aTexto(sal['hora_txt'])}';
  }
  return texto;
}

/// La etiqueta de una acción de la persona: la de sus intentos si la hay; si no, la fija.
String etiquetaDe(AsistenciasEstado e, String accion, Map<String, dynamic> p, {Map<String, dynamic>? item, String? key}) {
  final it = intentosDe(e, p, item: item, key: key);
  final b = it.botones.where((x) => aTexto(x['accion']) == accion).firstOrNull;
  if (b != null) return textoBotonIntentos(accion, aTexto(b['texto']), it);
  return etiquetaAccion[accion] ?? accion;
}

/// La tira de fotos de los intentos: la elegida con su aro; tocar otra elegible la elige; tocar la elegida la abre.
class TiraDeIntentos extends StatelessWidget {
  const TiraDeIntentos({super.key, required this.e, required this.it, required this.nombre, this.alElegir});

  final AsistenciasEstado e;
  final IntentosDeMarca it;
  final String nombre;
  final ValueChanged<int>? alElegir;

  @override
  Widget build(BuildContext context) {
    final elegible = const ['normal', 'sin_senal', 'jornada'].contains(it.caso);
    return SizedBox(
      height: 76,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final i in it.lista)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                onTap: () {
                  final id = aInt(i['id']);
                  final puede = elegible && i['tarde'] != true;
                  if (puede && id != it.elegida && alElegir != null) {
                    alElegir!(id);
                  } else if (aTexto(i['foto']).isNotEmpty) {
                    verImagenes(context, [fotoAsistencia(e, aTexto(i['foto']))], titulo: 'Foto del intento · ${aTexto(i['hora_txt'])}');
                  }
                },
                child: Column(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: aInt(i['id']) == it.elegida ? pal.azulPrimario : Colors.transparent, width: 2.5),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            aTexto(i['foto']).isEmpty
                                ? Container(color: pal.claro(Color(0xFFEEF1F5)), child: Icon(Icons.no_photography_outlined, color: pal.gris2, size: 20))
                                : Image(
                                    image: fotoAsistencia(e, '${aTexto(i['foto'])}${aTexto(i['foto']).contains('?') ? '&' : '?'}mini=1'),
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => Container(color: pal.claro(Color(0xFFEEF1F5)), child: Icon(Icons.broken_image_outlined, color: pal.gris2, size: 20)),
                                  ),
                            if (aInt(i['id']) == it.elegida)
                              Positioned(right: 2, top: 2, child: Icon(Icons.check_circle_rounded, color: pal.azulPrimario, size: 16)),
                          ],
                        ),
                      ),
                    ),
                    Text(aTexto(i['hora_txt']), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: i['tarde'] == true ? pal.oscuro(Color(0xFF93540A)) : pal.tinta2)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Lo que hace cada acción ──

/// Hace [accion] para [p] (y la tarjeta [item], si se pulsó en una): de un toque, o con su hoja. Devuelve lo que
/// contestó el servidor, o null si se cerró la hoja sin guardar. [desdeHoja]: «No se paga» abre su hoja (con nota)
/// desde la ficha de la persona, y de un toque desde la tarjeta.
Future<ResultadoGestion?> ejecutarAccion(
  BuildContext context,
  AsistenciasEstado e,
  String accion,
  Map<String, dynamic> p, {
  Map<String, dynamic>? item,
  String? key,
  bool desdeHoja = false,
}) async {
  if (e.soloLectura && accion != 'llamar') return null;
  final cid = aInt(p['colaborador_id']);
  final fecha = aTexto(p['fecha']);
  final aviso = aMapa(p['aviso']);
  final avisoId = aInt(aviso['id']);
  final version = aInt(aviso['version']);
  final it = intentosDe(e, p, item: item, key: key);
  final ids = [for (final i in it.lista) aInt(i['id'])];
  final fechas = item != null && item['fechas'] is List ? (item['fechas'] as List).map(aTexto).toList() : [fecha];
  final versiones = item != null && item['versiones'] is Map
      ? {for (final x in aMapa(item['versiones']).entries) x.key: aInt(x.value)}
      : {fecha: avisoId > 0 ? version : 0};

  switch (accion) {
    case 'llamar':
      await llamarA(context, aTexto(p['telefono']));
      return null;
    case 'aprobar_retraso':
      return e.resolver(avisoId, 'aprobar', version);
    case 'justificar_ausencia' || 'volver_a_justificar':
      return e.resolver(avisoId, 'justificar', version);
    case 'anular_aviso':
      return e.resolver(avisoId, 'anular', version);
    case 'es_falta':
      return e.faltas(colaborador: cid, fechas: fechas, decision: 'falta', versiones: versiones);
    case 'quitar_justificacion':
      return e.quitarJustificacion(colaborador: cid, fecha: fecha);
    case 'no_se_paga':
      if (!desdeHoja) return e.sinSalida(colaborador: cid, fecha: fecha);
      return _hoja(context, _HojaSinSalida(e: e, p: p));
    case 'aprobar_entrada':
      return e.entradas(ids: ids, decision: 'aprobar', elegida: it.elegida);
    case 'aprobar_jornada':
      return e.entradas(ids: ids, decision: 'aprobar_jornada', elegida: it.elegida, salida: it.salida);
    case 'usar_como_salida':
      return e.entradas(ids: ids, decision: 'como_salida', salida: it.salida);
    case 'cerrar_repetida':
      return e.entradas(ids: ids, decision: 'cerrar');
    case 'no_justificar_retraso' || 'no_justificar_ausencia':
      return _hoja(context, _HojaNoJustificar(e: e, p: p));
    case 'rechazar_entrada':
      return _hoja(context, _HojaRechazar(e: e, p: p, ids: ids, elegida: it.elegida, hora: aTexto(intentoPorId(it, it.elegida)?['hora_txt'])));
    case 'justificar_falta':
      return _hoja(context, _HojaJustificar(e: e, p: p, fechas: fechas, versiones: versiones));
    case 'completar_jornada':
      final s = intentoPorId(it, it.salida) ?? intentoPorId(it, it.elegida);
      return _hoja(context, _HojaCompletarJornada(e: e, p: p, ids: ids, salida: it.salida ?? it.elegida, salidaTxt: aTexto(s?['hora_txt']), salidaHora: aTexto(s?['hora'])));
    case 'registrar_aviso':
      return abrirRegistrarAviso(context, e, persona: p);
    case 'cambiar_decision':
      // Una sola opción, la contraria a la que hay (`:3032-3046` de la web).
      final llegada = aTexto(p['llegada']);
      final clave = aTexto(p['clave']);
      final otra = llegada == 'tarde_justificado'
          ? 'no_justificar_retraso'
          : llegada == 'tarde_no_justificado'
              ? 'aprobar_retraso'
              : clave == 'falta_injustificada'
                  ? 'justificar_falta'
                  : clave == 'no_viene_no_justificado'
                      ? 'justificar_ausencia'
                      : '';
      if (otra.isEmpty) return null;
      return ejecutarAccion(context, e, otra, p, item: item, key: key, desdeHoja: desdeHoja);
  }
  for (final tipo in const ['entrada', 'salida', 'reingreso', 'salida_final']) {
    if (accion == 'poner_$tipo') return _hoja(context, _HojaMarca(e: e, p: p, tipo: tipo, corregir: false));
    if (accion == 'corregir_$tipo') return _hoja(context, _HojaMarca(e: e, p: p, tipo: tipo, corregir: true));
  }
  return null;
}

Future<ResultadoGestion?> _hoja(BuildContext context, Widget hoja) {
  return showModalBottomSheet<ResultadoGestion>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (_) => hoja,
  );
}

/// El armazón de una hoja: título, lo de dentro, el error y el botón (que dice lo que va a guardar).
class _Paso extends StatelessWidget {
  const _Paso({required this.titulo, required this.children, required this.boton, required this.alEnviar, this.error, this.enviando = false, this.peligro = false, this.extraAbajo});

  final String titulo;
  final List<Widget> children;
  final String boton;
  final VoidCallback? alEnviar;
  final String? error;
  final bool enviando;
  final bool peligro;
  final Widget? extraAbajo;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
              child: Text(titulo, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                children: children,
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (error != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: pal.claro(Color(0xFFFDEEED)), borderRadius: BorderRadius.circular(12)),
                        child: Text(error!, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.oscuro(_rojoAccion))),
                      ),
                    FilledButton(
                      onPressed: enviando ? null : alEnviar,
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 50), backgroundColor: peligro ? _rojoAccion : azulGhm),
                      child: Text(enviando ? 'Guardando…' : boton, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
                    ),
                    if (extraAbajo != null) extraAbajo!,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

InputDecoration _deco(String etiqueta, {String? ayuda}) => InputDecoration(
      labelText: etiqueta,
      helperText: ayuda,
      filled: true,
      fillColor: pal.superficie,
      counterText: '',
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: azulGhm, width: 1.6)),
    );

class _Frases extends StatelessWidget {
  const _Frases({required this.frases, required this.alElegir});

  final List<String> frases;
  final ValueChanged<String> alElegir;

  @override
  Widget build(BuildContext context) {
    if (frases.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [for (final f in frases) ActionChip(label: Text(f, style: const TextStyle(fontSize: 12.5)), onPressed: () => alElegir(f), visualDensity: VisualDensity.compact)],
      ),
    );
  }
}

class _Nota extends StatelessWidget {
  const _Nota(this.texto, {this.tono = 'gris'});

  final String texto;
  final String tono;

  @override
  Widget build(BuildContext context) {
    final (fondo, letra) = tonoSello(tono);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(12)),
      child: Text(texto, style: TextStyle(fontSize: 13.5, color: pal.oscuro(letra), fontWeight: FontWeight.w600, height: 1.35)),
    );
  }
}

List<String> _textos(dynamic v) => (v is List ? v : const []).map(aTexto).where((x) => x.isNotEmpty).toList();

// ── Poner o corregir una hora ──

const _tiposMarca = {
  'entrada': (cap: 'Entrada', la: 'la entrada', tipica: '07:00'),
  'salida': (cap: 'Salida', la: 'la salida', tipica: '17:30'),
  'reingreso': (cap: 'Reingreso', la: 'el reingreso', tipica: '13:00'),
  'salida_final': (cap: 'Salida final', la: 'la salida final', tipica: '17:30'),
};

class _HojaMarca extends StatefulWidget {
  const _HojaMarca({required this.e, required this.p, required this.tipo, required this.corregir});

  final AsistenciasEstado e;
  final Map<String, dynamic> p;
  final String tipo;
  final bool corregir;

  @override
  State<_HojaMarca> createState() => _HojaMarcaState();
}

class _HojaMarcaState extends State<_HojaMarca> {
  late String _hora = _tiposMarca[widget.tipo]!.tipica;
  final _obs = TextEditingController();
  String? _error;
  ({String hora, String texto})? _sugerencia;
  bool _enviando = false;

  @override
  void dispose() {
    _obs.dispose();
    super.dispose();
  }

  Map<String, dynamic>? get _marca => aListaDeMapas(widget.p['marcas']).where((m) => aTexto(m['tipo']) == widget.tipo).firstOrNull;

  Future<void> _otraHora() async {
    final p = _hora.split(':');
    final t = await elegirHora(context, inicial: TimeOfDay(hour: int.tryParse(p[0]) ?? 7, minute: int.tryParse(p.length > 1 ? p[1] : '0') ?? 0));
    if (t == null) return;
    setState(() => _hora = '${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}');
  }

  Future<void> _enviar() async {
    final obs = _obs.text.trim();
    if (obs.isEmpty) {
      setState(() => _error = aTexto(widget.e.catalogo[widget.corregir ? 'obs_al_corregir' : 'obs_obligatoria']).isNotEmpty
          ? aTexto(widget.e.catalogo[widget.corregir ? 'obs_al_corregir' : 'obs_obligatoria'])
          : 'Escribe la observación: es obligatoria.');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
      _sugerencia = null;
    });
    final r = await widget.e.marcas(
      colaborador: aInt(widget.p['colaborador_id']),
      fecha: aTexto(widget.p['fecha']),
      tipo: widget.tipo,
      hora: _hora,
      observacion: obs,
      corregir: widget.corregir,
      esperado: aTexto(widget.p[widget.tipo]),
    );
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(r);
      return;
    }
    setState(() {
      _enviando = false;
      _error = r.mensaje;
      _sugerencia = r.sugerencia;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = _tiposMarca[widget.tipo]!;
    final e = widget.e;
    final p = widget.p;
    final dia = diaCorto(aTexto(p['fecha']), hoy: e.hoy);
    final marca = _marca;
    final comoAyer = aMapa(p['como_ayer']);
    final hayComoAyer = !widget.corregir && aTexto(comoAyer['tipo']) == widget.tipo && aTexto(comoAyer['hora']).isNotEmpty;
    final esHoy = aTexto(p['fecha']) == e.hoy;
    final ahora = e.horaAhora;
    final frecuentes = _textos(e.datos?['frecuentes']);
    final opciones = <(String, String)>[
      (t.tipica, horaTxt(t.tipica)),
      if (esHoy && ahora.isNotEmpty && ahora != t.tipica) (ahora, 'Ahora · ${horaTxt(ahora)}'),
      if (hayComoAyer && aTexto(comoAyer['hora']) != t.tipica) (aTexto(comoAyer['hora']), 'Como ayer · ${aTexto(comoAyer['hora_txt'])}'),
    ];
    final elegidaEsOtra = !opciones.any((o) => o.$1 == _hora);
    return _Paso(
      titulo: widget.corregir ? 'Corregir ${t.la} · ${aTexto(p['nombre'])} · $dia' : 'Poner ${t.cap.toLowerCase()} · ${aTexto(p['nombre'])} · $dia',
      boton: widget.corregir ? 'Guardar corrección ${horaTxt(_hora)}' : 'Guardar ${t.cap.toLowerCase()} ${horaTxt(_hora)}',
      alEnviar: _enviar,
      enviando: _enviando,
      error: _error,
      extraAbajo: _sugerencia == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(
                onPressed: () {
                  setState(() => _hora = _sugerencia!.hora);
                  _enviar();
                },
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46), foregroundColor: pal.oscuro(azulGhm)),
                child: Text(_sugerencia!.texto),
              ),
            ),
      children: [
        if (widget.corregir && marca != null)
          _Nota(
            'Ahora está a las ${aTexto(marca['hora_txt'])} '
            '(${marca['manual'] == true ? 'a mano por ${aTexto(marca['por'])}' : (marca['auto'] == true ? 'automática' : 'del terminal${marca['con_foto'] == true ? ', con foto' : ''}')}).',
          ),
        if (!widget.corregir && widget.tipo == 'entrada' && aTexto(p['clave']) == 'ausente_justificado')
          const _Nota('Estaba como ausente justificado: al poner la entrada deja de estarlo.', tono: 'ambar'),
        if (aTexto(p['nomina_alerta']).isNotEmpty) _Nota(aTexto(p['nomina_alerta']), tono: 'ambar'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final o in opciones)
              ChoiceChip(
                label: Text(o.$2),
                selected: _hora == o.$1,
                onSelected: (_) => setState(() {
                  _hora = o.$1;
                  if (o.$2.startsWith('Como ayer') && _obs.text.trim().isEmpty) _obs.text = aTexto(comoAyer['observacion']);
                }),
              ),
            ChoiceChip(label: Text(elegidaEsOtra ? 'Otra: ${horaTxt(_hora)}' : 'Otra hora…'), selected: elegidaEsOtra, onSelected: (_) => _otraHora()),
          ],
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _obs,
          maxLines: 3,
          minLines: 2,
          inputFormatters: [LengthLimitingTextInputFormatter(200)],
          textCapitalization: TextCapitalization.sentences,
          decoration: _deco('Observación *', ayuda: widget.corregir ? 'Por qué la cambias.' : 'Por qué se pone a mano.'),
        ),
        if (!widget.corregir) _Frases(frases: frecuentes, alElegir: (f) => setState(() => _obs.text = f)),
      ],
    );
  }
}

// ── No justificar ──

class _HojaNoJustificar extends StatefulWidget {
  const _HojaNoJustificar({required this.e, required this.p});

  final AsistenciasEstado e;
  final Map<String, dynamic> p;

  @override
  State<_HojaNoJustificar> createState() => _HojaNoJustificarState();
}

class _HojaNoJustificarState extends State<_HojaNoJustificar> {
  final _nota = TextEditingController();
  String? _error;
  bool _enviando = false;

  @override
  void dispose() {
    _nota.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    final nota = _nota.text.trim();
    if (nota.isEmpty) {
      setState(() => _error = 'Escribe el motivo.');
      return;
    }
    final aviso = aMapa(widget.p['aviso']);
    setState(() {
      _enviando = true;
      _error = null;
    });
    final r = await widget.e.resolver(aInt(aviso['id']), 'no_justificar', aInt(aviso['version']), nota: nota);
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(r);
    } else {
      setState(() {
        _enviando = false;
        _error = r.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final aviso = aMapa(widget.p['aviso']);
    final retraso = aTexto(aviso['tipo']) == 'retraso';
    return _Paso(
      titulo: retraso ? 'No justificar el retraso · ${aTexto(widget.p['nombre'])}' : 'No justificar la ausencia · ${aTexto(widget.p['nombre'])}',
      boton: 'No justificar',
      peligro: true,
      alEnviar: _enviar,
      enviando: _enviando,
      error: _error,
      children: [
        _Nota(retraso ? 'Queda como retraso no justificado.' : 'Queda como falta injustificada.', tono: 'rojo'),
        const SizedBox(height: 12),
        TextField(
          controller: _nota,
          maxLines: 3,
          minLines: 2,
          inputFormatters: [LengthLimitingTextInputFormatter(255)],
          textCapitalization: TextCapitalization.sentences,
          decoration: _deco('Motivo *'),
        ),
        _Frases(frases: _textos(widget.e.catalogo['motivos_no_justificar']), alElegir: (f) => setState(() => _nota.text = f)),
      ],
    );
  }
}

// ── Rechazar una entrada ──

class _HojaRechazar extends StatefulWidget {
  const _HojaRechazar({required this.e, required this.p, required this.ids, required this.elegida, required this.hora});

  final AsistenciasEstado e;
  final Map<String, dynamic> p;
  final List<int> ids;
  final int? elegida;
  final String hora;

  @override
  State<_HojaRechazar> createState() => _HojaRechazarState();
}

class _HojaRechazarState extends State<_HojaRechazar> {
  final _motivo = TextEditingController();
  String? _error;
  bool _enviando = false;

  @override
  void dispose() {
    _motivo.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    final motivo = _motivo.text.trim();
    if (motivo.isEmpty) {
      setState(() => _error = 'Escribe el motivo del rechazo.');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    final r = await widget.e.entradas(ids: widget.ids, decision: 'rechazar', elegida: widget.elegida, motivo: motivo);
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(r);
    } else {
      setState(() {
        _enviando = false;
        _error = r.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Paso(
      titulo: widget.hora.isEmpty ? 'Rechazar la entrada' : 'Rechazar la entrada de las ${widget.hora}',
      boton: 'Rechazar entrada',
      peligro: true,
      alEnviar: _enviar,
      enviando: _enviando,
      error: _error,
      children: [
        const _Nota('La entrada no se guarda y la foto se borra. Si de verdad llegó, ponle la entrada a mano después.', tono: 'rojo'),
        const SizedBox(height: 12),
        TextField(
          controller: _motivo,
          maxLines: 2,
          inputFormatters: [LengthLimitingTextInputFormatter(255)],
          textCapitalization: TextCapitalization.sentences,
          decoration: _deco('Motivo *'),
        ),
        _Frases(frases: _textos(widget.e.catalogo['motivos_rechazo']), alElegir: (f) => setState(() => _motivo.text = f)),
      ],
    );
  }
}

// ── Justificar una o varias faltas ──

class _HojaJustificar extends StatefulWidget {
  const _HojaJustificar({required this.e, required this.p, required this.fechas, required this.versiones});

  final AsistenciasEstado e;
  final Map<String, dynamic> p;
  final List<String> fechas;
  final Map<String, int> versiones;

  @override
  State<_HojaJustificar> createState() => _HojaJustificarState();
}

class _HojaJustificarState extends State<_HojaJustificar> {
  String? _motivo;
  final _relato = TextEditingController();
  String? _hasta;
  String? _error;
  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    // Lo que avisó, de entrada.
    final aviso = aMapa(widget.p['aviso']);
    final m = aTexto(aviso['motivo']);
    if (_motivos.contains(m)) _motivo = m;
    _relato.text = aTexto(aviso['relato']);
  }

  @override
  void dispose() {
    _relato.dispose();
    super.dispose();
  }

  List<String> get _motivos {
    final l = _textos(widget.e.catalogo['motivos_justificar']);
    return l.isEmpty ? const ['salud', 'personal', 'transporte', 'lluvia', 'vacaciones', 'permiso', 'otro'] : l;
  }

  bool get _conHasta => _motivo != null && _textos(widget.e.catalogo['motivos_con_hasta']).contains(_motivo);

  String _etiqueta(String m) {
    final t = aTexto(aMapa(aMapa(widget.e.catalogo['motivos'])[m])['etiqueta']);
    return t.isNotEmpty ? t : '${m[0].toUpperCase()}${m.substring(1)}';
  }

  Future<void> _elegirHasta() async {
    final ultima = DateTime.tryParse(widget.fechas.reduce((a, b) => a.compareTo(b) >= 0 ? a : b)) ?? DateTime.now();
    final hoy = DateTime.tryParse(widget.e.hoy) ?? DateTime.now();
    final ini = ultima.add(const Duration(days: 1));
    final fin = hoy.add(const Duration(days: 30));
    if (ini.isAfter(fin)) return;
    final d = await showDatePicker(context: context, firstDate: ini, lastDate: fin, initialDate: ini);
    if (d != null) setState(() => _hasta = ymdDe(d));
  }

  Future<void> _enviar() async {
    final min = aInt(widget.e.catalogo['relato_min']) > 0 ? aInt(widget.e.catalogo['relato_min']) : 6;
    final relato = _relato.text.trim();
    if (_motivo == null) {
      setState(() => _error = 'Elige por qué.');
      return;
    }
    if (relato.replaceAll(RegExp(r'\s'), '').length < min) {
      setState(() => _error = 'Escribe qué te dijo (al menos $min letras).');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    final r = await widget.e.faltas(
      colaborador: aInt(widget.p['colaborador_id']),
      fechas: widget.fechas,
      decision: 'justificar',
      versiones: widget.versiones,
      motivo: _motivo,
      relato: relato,
      hasta: _conHasta ? _hasta : null,
    );
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(r);
    } else {
      setState(() {
        _enviando = false;
        _error = r.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.fechas.length;
    final ordenadas = [...widget.fechas]..sort();
    return _Paso(
      titulo: n == 1 ? 'Justificar la falta del ${diaConMes(widget.fechas.first)}' : 'Justificar las $n faltas · ${diaCorto(ordenadas.first)} – ${diaCorto(ordenadas.last)}',
      boton: n == 1 ? 'Justificar' : 'Justificar las $n',
      alEnviar: _enviar,
      enviando: _enviando,
      error: _error,
      children: [
        Text('¿Por qué?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.gris)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final m in _motivos) ChoiceChip(label: Text(_etiqueta(m)), selected: _motivo == m, onSelected: (_) => setState(() => _motivo = m))],
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _relato,
          maxLines: 3,
          minLines: 2,
          inputFormatters: [LengthLimitingTextInputFormatter(300)],
          textCapitalization: TextCapitalization.sentences,
          decoration: _deco('¿Qué te dijo? *'),
        ),
        _Frases(frases: _textos(widget.e.catalogo['frases_canal']), alElegir: (f) => setState(() => _relato.text = _relato.text.trim().isEmpty ? f : '${_relato.text.trim()} · $f')),
        if (_conHasta) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _elegirHasta,
            icon: const Icon(Icons.date_range_rounded),
            label: Text(_hasta == null ? '¿Hasta cuándo? (opcional)' : 'Hasta el ${diaConMes(_hasta!)}'),
          ),
        ],
        const _Nota('Queda como ausente justificado. Justificar no paga el día: en la rejilla de nómina sale «A».', tono: 'azul'),
      ],
    );
  }
}

// ── Completar la jornada con un intento de la tarde ──

class _HojaCompletarJornada extends StatefulWidget {
  const _HojaCompletarJornada({required this.e, required this.p, required this.ids, required this.salida, required this.salidaTxt, required this.salidaHora});

  final AsistenciasEstado e;
  final Map<String, dynamic> p;
  final List<int> ids;
  final int? salida;
  final String salidaTxt;
  final String salidaHora;

  @override
  State<_HojaCompletarJornada> createState() => _HojaCompletarJornadaState();
}

class _HojaCompletarJornadaState extends State<_HojaCompletarJornada> {
  String _hora = '07:00';
  final _obs = TextEditingController();
  String? _error;
  bool _enviando = false;

  @override
  void dispose() {
    _obs.dispose();
    super.dispose();
  }

  Future<void> _otraHora() async {
    final t = await elegirHora(context, inicial: const TimeOfDay(hour: 7, minute: 0));
    if (t != null) setState(() => _hora = '${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}');
  }

  Future<void> _enviar() async {
    final obs = _obs.text.trim();
    if (obs.isEmpty) {
      setState(() => _error = aTexto(widget.e.catalogo['obs_obligatoria']).isNotEmpty ? aTexto(widget.e.catalogo['obs_obligatoria']) : 'Escribe la observación.');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    final r = await widget.e.entradas(ids: widget.ids, decision: 'como_salida', salida: widget.salida, horaEntrada: _hora, observacion: obs);
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(r);
    } else {
      setState(() {
        _enviando = false;
        _error = r.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final otra = _hora != '07:00';
    return _Paso(
      titulo: 'Completar la jornada · ${aTexto(widget.p['nombre'])}',
      boton: 'Guardar jornada',
      alEnviar: _enviar,
      enviando: _enviando,
      error: _error,
      children: [
        _Nota('Marcó a las ${widget.salidaTxt} como entrada: se usa como su salida. ¿A qué hora llegó?'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(label: const Text('7:00 am'), selected: !otra, onSelected: (_) => setState(() => _hora = '07:00')),
            ChoiceChip(label: Text(otra ? 'Otra: ${horaTxt(_hora)}' : 'Otra hora…'), selected: otra, onSelected: (_) => _otraHora()),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _obs,
          maxLines: 3,
          minLines: 2,
          inputFormatters: [LengthLimitingTextInputFormatter(200)],
          textCapitalization: TextCapitalization.sentences,
          decoration: _deco('Observación *'),
        ),
        if (widget.salidaTxt.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('Quedará: ${horaTxt(_hora)} → ${widget.salidaTxt} · cuenta como día trabajado', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta)),
          ),
      ],
    );
  }
}

// ── No se paga ──

class _HojaSinSalida extends StatefulWidget {
  const _HojaSinSalida({required this.e, required this.p});

  final AsistenciasEstado e;
  final Map<String, dynamic> p;

  @override
  State<_HojaSinSalida> createState() => _HojaSinSalidaState();
}

class _HojaSinSalidaState extends State<_HojaSinSalida> {
  final _nota = TextEditingController();
  String? _error;
  bool _enviando = false;

  @override
  void dispose() {
    _nota.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    setState(() {
      _enviando = true;
      _error = null;
    });
    final r = await widget.e.sinSalida(colaborador: aInt(widget.p['colaborador_id']), fecha: aTexto(widget.p['fecha']), nota: _nota.text.trim());
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(r);
    } else {
      setState(() {
        _enviando = false;
        _error = r.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Paso(
      titulo: 'Dejar el ${diaConMes(aTexto(widget.p['fecha']))} sin salida',
      boton: 'Dejar sin salida',
      peligro: true,
      alEnviar: _enviar,
      enviando: _enviando,
      error: _error,
      children: [
        const _Nota('Ese día no se paga: no cuenta como trabajado en la nómina.', tono: 'ambar'),
        const SizedBox(height: 12),
        TextField(
          controller: _nota,
          maxLines: 2,
          inputFormatters: [LengthLimitingTextInputFormatter(255)],
          textCapitalization: TextCapitalization.sentences,
          decoration: _deco('¿Por qué? (opcional)'),
        ),
      ],
    );
  }
}

// ── Registrar un aviso (una llamada o un mensaje), solo de hoy ──

Future<ResultadoGestion?> abrirRegistrarAviso(BuildContext context, AsistenciasEstado e, {Map<String, dynamic>? persona}) {
  return _hoja(context, _HojaRegistrarAviso(e: e, inicial: persona));
}

class _HojaRegistrarAviso extends StatefulWidget {
  const _HojaRegistrarAviso({required this.e, this.inicial});

  final AsistenciasEstado e;
  final Map<String, dynamic>? inicial;

  @override
  State<_HojaRegistrarAviso> createState() => _HojaRegistrarAvisoState();
}

class _HojaRegistrarAvisoState extends State<_HojaRegistrarAviso> {
  Map<String, dynamic>? _p;
  List<Map<String, dynamic>> _personas = const [];
  bool _cargando = true;
  final _buscar = TextEditingController();
  String _tipo = '';
  String? _motivo;
  final _relato = TextEditingController();
  String? _llega;
  String? _error;
  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _buscar.dispose();
    _relato.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    final d = await widget.e.datosDeHoy();
    if (!mounted) return;
    final personas = aListaDeMapas(d?['personas']);
    // Primero quien no ha marcado.
    personas.sort((a, b) {
      final sa = aTexto(a['entrada']).isEmpty ? 0 : 1;
      final sb = aTexto(b['entrada']).isEmpty ? 0 : 1;
      return sa != sb ? sa - sb : aTexto(a['nombre']).compareTo(aTexto(b['nombre']));
    });
    setState(() {
      _personas = personas;
      _cargando = false;
      final ini = widget.inicial;
      if (ini != null) _elegir(personas.where((x) => aInt(x['colaborador_id']) == aInt(ini['colaborador_id'])).firstOrNull ?? ini);
    });
  }

  void _elegir(Map<String, dynamic> p) {
    _p = p;
    final tieneEntrada = aTexto(p['entrada']).isNotEmpty;
    _tipo = tieneEntrada ? 'retraso' : '';
    _motivo = null;
    _llega = null;
    _error = null;
  }

  bool get _tieneEntrada => aTexto(_p?['entrada']).isNotEmpty;

  /// Hasta 5 medias horas desde ahora (redondeado hacia arriba, no antes de las 6:30), hasta las 9:00.
  List<String> get _mediasHoras {
    final ahora = widget.e.minutosAhora;
    var m = ahora < 0 ? 390 : ((ahora + 29) ~/ 30) * 30;
    if (m < 390) m = 390;
    final out = <String>[];
    while (m <= 540 && out.length < 5) {
      out.add('${'${m ~/ 60}'.padLeft(2, '0')}:${'${m % 60}'.padLeft(2, '0')}');
      m += 30;
    }
    return out;
  }

  String? get _bloqueo {
    final p = _p;
    if (p == null) return null;
    if (p['propio'] == true) return 'Tu propio aviso lo envías desde tu tarjeta de Mi panel.';
    final aviso = aMapa(p['aviso']);
    if (aviso.isNotEmpty) return 'Ya avisó: ${aTexto(aviso['origen_txt'])} (${aTexto(aviso['motivo_txt'])}).';
    if (aTexto(p['clave']) == 'ausente_justificado') return 'Ya está como ausente justificado hoy.';
    if (!(p['acciones'] is List && (p['acciones'] as List).contains('registrar_aviso'))) return 'Hoy no se le puede registrar un aviso.';
    return null;
  }

  Future<void> _enviar({bool soloGuardar = false}) async {
    final p = _p!;
    final min = aInt(widget.e.catalogo['relato_min']) > 0 ? aInt(widget.e.catalogo['relato_min']) : 6;
    if (_tipo.isEmpty) {
      setState(() => _error = 'Elige qué avisó.');
      return;
    }
    if (_motivo == null) {
      setState(() => _error = 'Elige por qué.');
      return;
    }
    if (_relato.text.replaceAll(RegExp(r'\s'), '').length < min) {
      setState(() => _error = 'Escribe qué te dijo (al menos $min letras).');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    final r = await widget.e.registrarAviso(
      colaborador: aInt(p['colaborador_id']),
      tipo: _tipo,
      motivo: _motivo!,
      relato: _relato.text.trim(),
      llegaAprox: _tipo == 'retraso' && !_tieneEntrada ? _llega : null,
      soloGuardar: soloGuardar,
    );
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(r);
    } else {
      setState(() {
        _enviando = false;
        _error = r.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    if (p == null) return _elegirPersona();
    final bloqueo = _bloqueo;
    final cat = widget.e.catalogo;
    final porTipo = aMapa(cat['motivos_rrhh']);
    final motivos = _textos(porTipo[_tipo]);
    final etiquetas = aMapa(cat['motivos']);
    final entradaATiempo = _tieneEntrada && p['tarde'] != true;
    final boton = _tipo == 'retraso' ? (_tieneEntrada ? 'Guardar y aprobar' : 'Guardar aviso') : 'Guardar y justificar';
    return _Paso(
      titulo: 'Registrar aviso · hoy',
      boton: boton,
      alEnviar: bloqueo == null ? () => _enviar() : null,
      enviando: _enviando,
      error: _error,
      extraAbajo: _tipo == 'ausencia' && bloqueo == null
          ? TextButton(onPressed: _enviando ? null : () => _enviar(soloGuardar: true), child: const Text('Solo guardar el aviso'))
          : null,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(aTexto(p['nombre']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.tinta)),
                    Text(_tieneEntrada ? 'Entró a las ${aTexto(p['entrada_txt'])}' : 'Sin entrada todavía', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                  ],
                ),
              ),
              if (widget.inicial == null) TextButton(onPressed: () => setState(() => _p = null), child: const Text('Cambiar')),
            ],
          ),
        ),
        if (bloqueo != null) _Nota(bloqueo, tono: 'ambar')
        else ...[
          const SizedBox(height: 14),
          Text('¿Qué avisó?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.gris)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Con retraso'),
                selected: _tipo == 'retraso',
                onSelected: entradaATiempo ? null : (_) => setState(() => _tipo = 'retraso'),
              ),
              ChoiceChip(
                label: const Text('Ausente'),
                selected: _tipo == 'ausencia',
                onSelected: _tieneEntrada ? null : (_) => setState(() => _tipo = 'ausencia'),
              ),
            ],
          ),
          if (entradaATiempo) const _Nota('Entró a tiempo: no hace falta un aviso de retraso.'),
          if (_tipo.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('¿Por qué?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.gris)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in motivos)
                  ChoiceChip(
                    label: Text(aTexto(aMapa(etiquetas[m])['etiqueta']).isEmpty ? m : aTexto(aMapa(etiquetas[m])['etiqueta'])),
                    selected: _motivo == m,
                    onSelected: (_) => setState(() => _motivo = m),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _relato,
              maxLines: 3,
              minLines: 2,
              inputFormatters: [LengthLimitingTextInputFormatter(300)],
              textCapitalization: TextCapitalization.sentences,
              decoration: _deco('¿Qué te dijo? *'),
            ),
            _Frases(frases: _textos(cat['frases_canal']), alElegir: (f) => setState(() => _relato.text = _relato.text.trim().isEmpty ? f : '${_relato.text.trim()} · $f')),
            if (_tipo == 'retraso' && !_tieneEntrada) ...[
              const SizedBox(height: 14),
              Text('¿Como a qué hora llega?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.gris)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final h in _mediasHoras) ChoiceChip(label: Text(horaTxt(h)), selected: _llega == h, onSelected: (_) => setState(() => _llega = _llega == h ? null : h)),
                  ChoiceChip(
                    label: Text(_llega != null && !_mediasHoras.contains(_llega) ? 'Otra: ${horaTxt(_llega!)}' : 'Otra hora…'),
                    selected: _llega != null && !_mediasHoras.contains(_llega),
                    onSelected: (_) async {
                      final t = await elegirHora(context, inicial: const TimeOfDay(hour: 8, minute: 0), titulo: 'Hora de llegada');
                      if (t != null) setState(() => _llega = '${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}');
                    },
                  ),
                ],
              ),
            ],
          ],
        ],
      ],
    );
  }

  Widget _elegirPersona() {
    final q = _buscar.text.trim().toLowerCase();
    final lista = q.isEmpty ? _personas : _personas.where((p) => aTexto(p['busqueda']).contains(q) || aTexto(p['nombre']).toLowerCase().contains(q)).toList();
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(18, 0, 18, 8),
            child: Text('Registrar aviso · ¿de quién?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
            child: TextField(
              controller: _buscar,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Nombre o cédula',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                filled: true,
                fillColor: pal.superficie,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
          ),
          if (_cargando)
            const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
          else
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: lista.length,
                itemBuilder: (context, i) {
                  final p = lista[i];
                  final sellos = aListaDeMapas(p['sellos']);
                  return ListTile(
                    leading: FotoColaborador(e: widget.e, foto: aTexto(p['foto']), iniciales: aTexto(p['iniciales']), radio: 20),
                    title: Text(aTexto(p['nombre']), maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(sellos.isNotEmpty ? aTexto(sellos.first['texto']) : (aTexto(p['entrada']).isEmpty ? 'Sin marcar' : 'Entró ${aTexto(p['entrada_txt'])}'),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () => setState(() => _elegir(p)),
                  );
                },
              ),
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

// ── La ficha de la persona ──

/// La hoja de una persona en un día (§3.4): sus marcas con foto, su aviso, los intentos por aprobar y lo que se
/// puede hacer. Lo que se hace aquí repinta la hoja con la `persona` que devuelve el servidor.
Future<void> abrirPersona(BuildContext context, AsistenciasEstado e, Map<String, dynamic> persona, {Map<String, dynamic>? item}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (_) => _FichaPersona(e: e, inicial: persona, item: item),
  );
}

class _FichaPersona extends StatefulWidget {
  const _FichaPersona({required this.e, required this.inicial, this.item});

  final AsistenciasEstado e;
  final Map<String, dynamic> inicial;
  final Map<String, dynamic>? item;

  @override
  State<_FichaPersona> createState() => _FichaPersonaState();
}

class _FichaPersonaState extends State<_FichaPersona> {
  late Map<String, dynamic> _p = widget.inicial;
  Map<String, dynamic>? _item;
  ResultadoGestion? _recibo;
  String? _enCurso;
  Timer? _reloj;

  @override
  void initState() {
    super.initState();
    _item = widget.item;
  }

  @override
  void dispose() {
    _reloj?.cancel();
    super.dispose();
  }

  String get _key => 'p:${aInt(_p['colaborador_id'])}:${aTexto(_p['fecha'])}';

  Future<void> _hacer(String accion) async {
    if (_enCurso != null) return;
    final conHoja = accionesConHoja.contains(accion) || accion.startsWith('poner_') || accion.startsWith('corregir_') ||
        accion == 'no_se_paga' || accion == 'registrar_aviso' || accion == 'cambiar_decision';
    if (!conHoja && accion != 'llamar') setState(() => _enCurso = accion);
    final r = await ejecutarAccion(context, widget.e, accion, _p, item: _item, key: _key, desdeHoja: true);
    if (!mounted) return;
    setState(() => _enCurso = null);
    if (r == null) return;
    _alResultado(r);
  }

  void _alResultado(ResultadoGestion r) {
    setState(() {
      _recibo = r;
      if (r.persona != null) {
        _p = r.persona!;
        // La tarjeta ya no describe a la persona: lo de ahora sale de ella.
        _item = null;
      }
    });
    _reloj?.cancel();
    if (r.puedeDeshacer) {
      _reloj = Timer(r.deshacerHasta!.difference(DateTime.now()), () {
        if (mounted) setState(() {});
      });
    }
    widget.e.cargar(silencioso: true);
  }

  Future<void> _deshacer() async {
    final token = _recibo?.deshacer;
    if (token == null) return;
    setState(() => _enCurso = 'deshacer');
    final r = await widget.e.deshacer(token);
    if (!mounted) return;
    setState(() => _enCurso = null);
    _alResultado(r.ok ? ResultadoGestion(ok: true, mensaje: 'Deshecho.', persona: r.persona) : r);
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.e;
    final p = _p;
    final acciones = (p['acciones'] is List ? p['acciones'] as List : const [])
        .map(aTexto)
        .where((a) => !e.soloLectura || a == 'llamar')
        .toList();
    final sellos = aListaDeMapas(p['sellos']);
    final marcas = aListaDeMapas(p['marcas']);
    final aviso = aMapa(p['aviso']);
    final sinSalida = aMapa(p['sin_salida']);
    final it = intentosDe(e, p, item: _item, key: _key);
    final fechas = _item != null && _item!['fechas'] is List ? (_item!['fechas'] as List).map(aTexto).toList() : const <String>[];

    // El par de abajo: el primero de `PARES` que la persona tenga entero.
    (String, String, bool)? par;
    for (final x in paresAccion) {
      if (acciones.contains(x.$1) && acciones.contains(x.$2)) {
        par = x;
        break;
      }
    }
    final sola = par == null ? accionesSolas.where(acciones.contains).firstOrNull : null;
    final usadas = {if (par != null) ...[par.$1, par.$2], if (sola != null) sola, 'llamar'};
    final otras = acciones.where((a) => !usadas.contains(a)).toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
              children: [
                if (_recibo != null) _LineaRecibo(r: _recibo!, alDeshacer: !e.soloLectura && _recibo!.puedeDeshacer && _enCurso == null ? _deshacer : null),
                Row(
                  children: [
                    FotoColaborador(e: e, foto: aTexto(p['foto']), iniciales: aTexto(p['iniciales']), radio: 26),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(aTexto(p['nombre']), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
                          Text(
                            [aTexto(p['cargo']), aTexto(p['empresa']), if (aTexto(p['cedula']).isNotEmpty) 'C.I. ${aTexto(p['cedula'])}'].where((x) => x.isNotEmpty).join(' · '),
                            style: TextStyle(fontSize: 12.5, color: pal.gris),
                          ),
                          Text(diaConMes(aTexto(p['fecha'])) + (aTexto(p['fecha']) == e.hoy ? ' · hoy' : ''), style: TextStyle(fontSize: 12.5, color: pal.gris)),
                        ],
                      ),
                    ),
                    if (aTexto(p['telefono']).isNotEmpty)
                      IconButton.filledTonal(tooltip: 'Llamar', onPressed: () => llamarA(context, aTexto(p['telefono'])), icon: const Icon(Icons.call_rounded)),
                  ],
                ),
                if (fechas.length > 1)
                  _Nota('Esta tarjeta junta ${fechas.length} faltas seguidas (${diaCorto(fechas.first)} – ${diaCorto(fechas.last)}). Lo que decidas aquí vale para todas.', tono: 'azul'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (e.soloLectura)
                      const Pastilla(
                        'Solo lectura',
                        key: ValueKey('asist_hoja_solo_lectura'),
                        fondo: Color(0xFFE9EFF9),
                        letra: Color(0xFF1D4ED8),
                      ),
                    for (final s in sellos) _SelloAsistencia(s),
                  ],
                ),
                if (aTexto(p['frase']).isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 8), child: Text(aTexto(p['frase']), style: TextStyle(fontSize: 14.5, color: pal.tinta2, height: 1.4))),
                if (p['activo'] == false) const _Nota('Ya no está activo.'),
                if (p['propio'] == true) const _Nota('Tu propia asistencia la revisa otra persona de RRHH.'),
                if (aTexto(p['nomina']).isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 8), child: Text(aTexto(p['nomina']), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.gris))),
                if (aTexto(p['nomina_alerta']).isNotEmpty) _Nota(aTexto(p['nomina_alerta']), tono: 'ambar'),
                const _Subtitulo('Marcas'),
                for (final tipo in const ['entrada', 'salida', 'reingreso', 'salida_final'])
                  if (tipo == 'entrada' || tipo == 'salida' || marcas.any((m) => aTexto(m['tipo']) == tipo))
                    _FilaMarca(e: e, p: p, tipo: tipo, marca: marcas.where((m) => aTexto(m['tipo']) == tipo).firstOrNull, marcas: marcas),
                if (aTexto(p['observacion']).isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 6), child: Text('Observación: ${aTexto(p['observacion'])}', style: TextStyle(fontSize: 13, color: pal.tinta2))),
                if (aviso.isNotEmpty) ...[
                  const _Subtitulo('Aviso'),
                  _BloqueAviso(aviso: aviso),
                ],
                if (sinSalida.isNotEmpty) ...[
                  const _Subtitulo('Sin salida'),
                  Text('Decidido por ${aTexto(sinSalida['por_txt'])}${aTexto(sinSalida['nota']).isNotEmpty ? ' · «${aTexto(sinSalida['nota'])}»' : ''}',
                      style: TextStyle(fontSize: 13.5, color: pal.tinta2)),
                ],
                if (it.lista.isNotEmpty) ...[
                  const _Subtitulo('Por aprobar'),
                  if (aTexto(aMapa(p['intentos'])['texto']).isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        [aTexto(aMapa(p['intentos'])['texto']), aTexto(aMapa(p['intentos'])['detalle'])].where((x) => x.isNotEmpty).join(' '),
                        style: TextStyle(fontSize: 13.5, color: pal.tinta2),
                      ),
                    ),
                  TiraDeIntentos(
                    e: e,
                    it: it,
                    nombre: aTexto(p['nombre']),
                    alElegir: e.soloLectura ? null : (id) => setState(() => e.elegidas[_key] = id),
                  ),
                  if (aTexto(p['entrada']).isEmpty && acciones.contains('rechazar_entrada'))
                    _Nota('Para ponerle la entrada a mano, primero aprueba o rechaza la de las ${aTexto(intentoPorId(it, it.elegida)?['hora_txt'])}.'),
                ],
                if (otras.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final a in otras)
                        OutlinedButton(
                          onPressed: _enCurso == null ? () => _hacer(a) : null,
                          style: OutlinedButton.styleFrom(foregroundColor: pal.oscuro(azulGhm), side: BorderSide(color: pal.borde, width: 1.5)),
                          child: Text(_enCurso == a ? (enCursoAccion[a] ?? 'Guardando…') : etiquetaDe(e, a, p, item: _item, key: _key)),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                TextButton.icon(
                  onPressed: () => abrirRankingPersona(context, e, aInt(p['colaborador_id']), aTexto(p['nombre']), fecha: aTexto(p['fecha'])),
                  icon: const Icon(Icons.insights_rounded, size: 19),
                  label: const Text('Ver su asistencia del mes, con gráficas'),
                ),
              ],
            ),
          ),
          if (par != null || sola != null)
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
                child: Row(
                  children: [
                    if (par != null) ...[
                      Expanded(child: _BotonDecision(texto: _enCurso == par.$1 ? (enCursoAccion[par.$1] ?? 'Guardando…') : etiquetaDe(e, par.$1, p, item: _item, key: _key), principal: par.$3, alTocar: _enCurso == null ? () => _hacer(par!.$1) : null)),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: par.$3 ? 1 : 2,
                        child: _BotonDecision(
                          texto: _enCurso == par.$2 ? (enCursoAccion[par.$2] ?? 'Guardando…') : etiquetaDe(e, par.$2, p, item: _item, key: _key),
                          principal: !(par.$1 == 'no_se_paga' && aTexto(p['salida_estado']) != 'sin_salida'),
                          alTocar: _enCurso == null ? () => _hacer(par!.$2) : null,
                        ),
                      ),
                    ] else
                      Expanded(child: _BotonDecision(texto: _enCurso == sola ? (enCursoAccion[sola] ?? 'Guardando…') : etiquetaDe(e, sola!, p, item: _item, key: _key), principal: true, alTocar: _enCurso == null ? () => _hacer(sola!) : null)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LineaRecibo extends StatelessWidget {
  const _LineaRecibo({required this.r, this.alDeshacer});

  final ResultadoGestion r;
  final VoidCallback? alDeshacer;

  @override
  Widget build(BuildContext context) {
    final bien = r.ok;
    final (fondo, letra) = bien ? (const Color(0xFFE7F6ED), _verdeRecibo) : (r.conflicto ? (const Color(0xFFEEF1F5), pal.gris) : (const Color(0xFFFDEEED), _rojoAccion));
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Icon(bien ? Icons.check_circle_rounded : Icons.info_outline_rounded, size: 19, color: pal.oscuro(letra)),
          const SizedBox(width: 8),
          Expanded(child: Text(r.mensaje, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.oscuro(letra)))),
          if (alDeshacer != null) TextButton(onPressed: alDeshacer, child: const Text('Deshacer')),
        ],
      ),
    );
  }
}

class _BotonDecision extends StatelessWidget {
  const _BotonDecision({required this.texto, required this.principal, required this.alTocar});

  final String texto;
  final bool principal;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    return principal
        ? FilledButton(
            onPressed: alTocar,
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48), backgroundColor: const Color(0xFF0F766E)),
            child: Text(texto, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontWeight: FontWeight.w700)),
          )
        : OutlinedButton(
            onPressed: alTocar,
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), foregroundColor: pal.tinta2, side: BorderSide(color: pal.borde, width: 1.5)),
            child: Text(texto, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontWeight: FontWeight.w700)),
          );
  }
}

class _Subtitulo extends StatelessWidget {
  const _Subtitulo(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Text(texto.toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.gris, letterSpacing: 0.6)),
    );
  }
}

class _SelloAsistencia extends StatelessWidget {
  const _SelloAsistencia(this.s);

  final Map<String, dynamic> s;

  @override
  Widget build(BuildContext context) {
    final (fondo, letra) = tonoSello(aTexto(s['tono']));
    return Pastilla(aTexto(s['texto']), fondo: fondo, letra: letra);
  }
}

/// Sello del servidor, para las tarjetas y las filas.
Widget selloAsistencia(Map<String, dynamic> s) => _SelloAsistencia(s);

class _FilaMarca extends StatelessWidget {
  const _FilaMarca({required this.e, required this.p, required this.tipo, required this.marca, required this.marcas});

  final AsistenciasEstado e;
  final Map<String, dynamic> p;
  final String tipo;
  final Map<String, dynamic>? marca;
  final List<Map<String, dynamic>> marcas;

  @override
  Widget build(BuildContext context) {
    final m = marca;
    final etiqueta = _tiposMarca[tipo]!.cap;
    final foto = aTexto(m?['foto']);
    final mini = aTexto(m?['foto_mini']);
    final como = m == null
        ? ''
        : (m['auto'] == true
            ? 'automática'
            : (m['manual'] == true ? 'a mano por ${aTexto(m['por'])}' : (m['con_foto'] == true ? 'con foto · la registró ${aTexto(m['por'])}' : aTexto(m['por']))));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          GestureDetector(
            onTap: foto.isEmpty
                ? null
                : () {
                    final conFoto = marcas.where((x) => aTexto(x['foto']).isNotEmpty).toList();
                    verImagenes(
                      context,
                      [for (final x in conFoto) fotoAsistencia(e, aTexto(x['foto']))],
                      inicial: conFoto.indexWhere((x) => aTexto(x['tipo']) == tipo),
                      titulo: '${aTexto(p['nombre'])} · $etiqueta · ${aTexto(m?['hora_txt'])}',
                    );
                  },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: 48,
                height: 48,
                color: pal.claro(Color(0xFFF1F5F9)),
                child: mini.isEmpty
                    ? Icon(m == null ? Icons.remove_rounded : Icons.schedule_rounded, color: pal.gris2)
                    : Image(image: fotoAsistencia(e, mini), fit: BoxFit.cover, errorBuilder: (_, __, ___) => Icon(Icons.broken_image_outlined, color: pal.gris2)),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(TextSpan(
                  style: TextStyle(fontSize: 14.5, color: pal.tinta),
                  children: [
                    TextSpan(text: '$etiqueta  ', style: const TextStyle(fontWeight: FontWeight.w700)),
                    TextSpan(text: m == null || aTexto(m['hora']).isEmpty ? '— sin marcar' : aTexto(m['hora_txt']), style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
                  ],
                )),
                if (como.isNotEmpty || m?['fuera_horario'] == true)
                  Text([como, if (m?['fuera_horario'] == true) 'fuera de hora'].where((x) => x.isNotEmpty).join(' · '), style: TextStyle(fontSize: 12.5, color: pal.gris)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BloqueAviso extends StatelessWidget {
  const _BloqueAviso({required this.aviso});

  final Map<String, dynamic> aviso;

  @override
  Widget build(BuildContext context) {
    final a = aviso;
    final cab = [aTexto(a['tipo_txt']), aTexto(a['motivo_txt']), aTexto(a['llega_txt'])].where((x) => x.isNotEmpty).join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(cab.isEmpty ? 'Aviso' : '${cab[0].toUpperCase()}${cab.substring(1)}', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta)),
        if (aTexto(a['relato']).isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.borde)),
            child: Text('«${aTexto(a['relato'])}»', style: TextStyle(fontSize: 13.5, fontStyle: FontStyle.italic, color: pal.tinta2)),
          ),
        for (final t in [aTexto(a['origen_txt']), aTexto(a['cambiado_txt'])])
          if (t.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(t, style: TextStyle(fontSize: 12.5, color: pal.gris))),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text([aTexto(a['estado_txt']), aTexto(a['resuelto_txt'])].where((x) => x.isNotEmpty).join(' · '), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.gris)),
        ),
        if (aTexto(a['nota']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Nota: «${aTexto(a['nota'])}»', style: TextStyle(fontSize: 12.5, color: pal.gris))),
      ],
    );
  }
}
