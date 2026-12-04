import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/checkin_diario_offline.dart';
import '../modelos/util.dart';

// «Check-in diario» del vehículo, del ⊞ (app 0.9.14, 31 oct 2026), la herramienta del chat web
// (`chat/checkin_diario`): elegir el carro, UNA pregunta por pantalla con sus opciones grandes (y su foto si la lleva),
// revisar y enviar. Guarda con `CheckinDiarioController::guardar` → `App\Vehiculos\Diario\CheckinDiario::registrar` por
// `checkin-diario` con el token, que vuelve a mirar cada pregunta (obligatoria, una de las opciones, un número, la
// foto). La ficha sale en el chat desde donde se abrió si ese chat tiene la herramienta.
//
// Desde la 0.9.31 (9 nov 2026, el «Control diario de vehículo»), cada carro trae `aviso_hoy` y el inicio, `motivos` y
// `hoy`: al carro que no se le pudo hacer se le pone un aviso, que alguien aprueba (`control_diario.dart`).
//
// Desde la 0.9.43 (18 nov 2026, `App\Vehiculos\Diario\Averia`), «Revisa y envía» pregunta «¿Viste alguna avería?», como
// la web: hasta `max_averias` por chequeo, cada una con qué tiene, su urgencia y de 1 a `max_fotos_averia` fotos, en el
// MISMO envío (`averias` en JSON y `averia_fotos[i][]`). Con un servidor sin la clave `averias`, todo queda como antes.

/// Las urgencias de `Averia::URGENCIAS`, por si un inicio las trae vacías: el orden es el de la web.
const urgenciasDeLaApp = <({String clave, String nombre})>[
  (clave: 'leve', nombre: 'Puede esperar'),
  (clave: 'urgente', nombre: 'Urgente'),
  (clave: 'parado', nombre: 'El carro no debe salir'),
];

/// Una avería que se reporta al final del chequeo (18 nov 2026): qué tiene, qué tan urgente es (una clave de las
/// `urgencias` del inicio) y sus fotos. Si salió de una respuesta mala, [de] es esa pregunta y su foto va de primera.
class AveriaChequeo {
  AveriaChequeo({this.descripcion = '', this.urgencia = '', List<File>? fotos, this.de}) : fotos = fotos ?? <File>[];

  String descripcion;
  String urgencia;
  final List<File> fotos;
  final int? de;

  /// Para el editor: lo que se cambia ahí no toca la de la lista hasta que se guarda.
  AveriaChequeo copia() => AveriaChequeo(descripcion: descripcion, urgencia: urgencia, fotos: [...fotos], de: de);

  /// Lo mismo que hace `Averia::revisar` antes de medir: los espacios seguidos, uno, y sin los de los bordes.
  static String limpiar(String t) => t.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Una pregunta de la plantilla (`CheckinDiario::preguntas`).
class PreguntaCheckin {
  PreguntaCheckin.fromJson(Map<String, dynamic> j)
      : id = aInt(j['id']),
        texto = aTexto(j['texto']),
        tipo = aTexto(j['tipo']).isEmpty ? 'texto' : aTexto(j['tipo']),
        opciones = [for (final o in aListaDeMapas(j['opciones'])) (t: aTexto(o['t']), mal: aBool(o['mal']))],
        conFoto = aBool(j['con_foto']),
        obligatoria = aBool(j['obligatoria']);

  final int id;
  final String texto;

  /// opciones | texto | numero | solo_foto
  final String tipo;
  final List<({String t, bool mal})> opciones;
  final bool conFoto;
  final bool obligatoria;

  bool get soloFoto => tipo == 'solo_foto';
}

class CheckinDiarioEstado extends ChangeNotifier {
  CheckinDiarioEstado(this.api, {this.conv = 0, this.local, this.miId = 0});

  final Api api;
  final AlmacenLocal? local;
  final int miId;

  /// El chat desde donde se abrió: la ficha sale ahí si ese chat tiene la herramienta.
  final int conv;

  bool cargando = false;
  String? error;
  List<Map<String, dynamic>> vehiculos = const [];
  List<PreguntaCheckin> preguntas = const [];
  int bytes = 5000000;

  /// El control diario (0.9.31): el servidor manda `motivos` y la fecha de hoy (la de Caracas).
  bool conControl = false;
  List<String> motivos = const [];
  String hoy = '';

  /// Las averías (0.9.43): solo si el servidor tiene su tabla (`averias: true`). Sin eso, ni se preguntan ni se mandan.
  bool conAverias = false;
  List<({String clave, String nombre})> urgencias = const [];
  int maxAverias = 3;
  int maxFotosAveria = 4;

  /// Los archivos que PHP deja en un envío (`max_file_uploads`): lo que pase de ahí se pierde SIN AVISAR, así que las fotos
  /// de la plantilla más las de las averías nunca pasan de aquí.
  int maxArchivos = 20;

  /// 0 = elegir el carro; 1..N = cada pregunta; N+1 = revisar.
  int paso = 0;
  Map<String, dynamic>? vehiculo;
  final respuestas = <int, String>{};
  final fotos = <int, File>{};
  String observacion = '';

  /// Las averías que se reportan con este chequeo, en el orden en que se mandan. Se cambian y se quitan por IDENTIDAD,
  /// nunca por su lugar: un lugar visto antes puede ser ya el de otra.
  final averias = <AveriaChequeo>[];

  /// La que el servidor rechazó (un 422 con `averia`), para reabrirla.
  AveriaChequeo? _reabrir;

  /// La clave de ESTE envío (`cliente_uuid`, `App\Vehiculos\Diario\ClaveDeEnvio`, 18 nov 2026): la misma en sus reintentos,
  /// y una nueva al guardar bien o al elegir carro, como la web. Si el servidor guardó y la respuesta no llegó, el
  /// reintento recibe ese mismo chequeo (`repetido: true`, que es un éxito como cualquier otro) y no se duplican el
  /// chequeo ni sus averías. 36 letras de [0-9a-f-]: el servidor pide de 8 a 64 de [A-Za-z0-9_-].
  String clienteUuid = nuevoUuid();

  bool enviando = false;

  /// Cuánto va de la subida (0 a 1): con las fotos de las averías, el envío puede tardar.
  double progreso = 0;
  Map<String, dynamic>? enviado;
  String mensaje = '';

  bool _cerrado = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  int get pasoRevisar => preguntas.length + 1;
  PreguntaCheckin? get pregunta => paso >= 1 && paso <= preguntas.length ? preguntas[paso - 1] : null;

  Future<void> abrir() async {
    cargando = true;
    error = null;
    _avisar();
    try {
      leer(await api.get('/checkin-diario/inicio', query: {'conv': '$conv'}));
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
    }
    cargando = false;
    _avisar();
  }

  @visibleForTesting
  void leer(Map<String, dynamic> r) {
    vehiculos = aListaDeMapas(r['vehiculos']);
    preguntas = aListaDeMapas(r['preguntas']).map(PreguntaCheckin.fromJson).where((p) => p.id > 0).toList();
    bytes = aInt(r['bytes']) > 0 ? aInt(r['bytes']) : 5000000;
    conControl = r.containsKey('motivos');
    motivos = r['motivos'] is List ? [for (final x in r['motivos'] as List) aTexto(x)].where((x) => x.isNotEmpty).toList() : const [];
    hoy = aTexto(r['hoy']);
    // Las averías (0.9.43), al final del inicio. Las urgencias van en lista {clave, nombre}: el orden es el de la web.
    conAverias = aBool(r['averias']);
    final u = [
      for (final x in aListaDeMapas(r['urgencias']))
        if (aTexto(x['clave']).isNotEmpty) (clave: aTexto(x['clave']), nombre: aTexto(x['nombre']).isEmpty ? aTexto(x['clave']) : aTexto(x['nombre'])),
    ];
    urgencias = u.isEmpty && conAverias ? urgenciasDeLaApp : u;
    maxAverias = aInt(r['max_averias']) > 0 ? aInt(r['max_averias']) : 3;
    maxFotosAveria = aInt(r['max_fotos_averia']) > 0 ? aInt(r['max_fotos_averia']) : 4;
    maxArchivos = aInt(r['max_archivos']) > 0 ? aInt(r['max_archivos']) : 20;
  }

  /// El aviso de hoy de un carro que sigue valiendo: por aprobar o aprobado. Uno rechazado es como si no hubiera.
  String avisoVivo(Map<String, dynamic> v) {
    final a = v['aviso_hoy'] is Map ? aMapa(v['aviso_hoy']) : null;
    final e = aTexto(a?['estado']);
    return e == 'pendiente' || e == 'aprobado' ? e : '';
  }

  /// Los carros a los que se les puede poner el aviso hoy: sin chequeo y sin aviso vivo.
  List<Map<String, dynamic>> get sinHacerHoy => [
        for (final v in vehiculos)
          if (v['hoy'] is! Map && avisoVivo(v).isEmpty) v,
      ];

  /// El domingo no lleva control: el servidor rechaza el aviso.
  bool get esDomingo => DateTime.tryParse(hoy)?.weekday == DateTime.sunday;

  /// «⚠ No se le pudo hacer a un carro».
  bool get ofreceAviso => conControl && !esDomingo && sinHacerHoy.isNotEmpty;

  void elegirVehiculo(Map<String, dynamic> v) {
    // Otro carro, otro envío: la clave se olvida, como la web (`elegirCarro`). La de antes sería de otro chequeo.
    clienteUuid = nuevoUuid();
    vehiculo = v;
    paso = preguntas.isEmpty ? pasoRevisar : 1;
    _avisar();
  }

  /// La opción marcada que es un problema (sale en rojo y cuenta como alerta).
  bool esMala(PreguntaCheckin p) {
    final r = respuestas[p.id];
    return r != null && p.opciones.any((o) => o.t == r && o.mal);
  }

  int get alertas => preguntas.where(esMala).length;

  /// Lo que falta en una pregunta para seguir (lo que mira el servidor), o null.
  String? faltaEn(PreguntaCheckin p) {
    final r = (respuestas[p.id] ?? '').trim();
    if (!p.soloFoto && r.isEmpty && p.obligatoria) return p.tipo == 'opciones' ? 'Elige una opción.' : 'Escribe la respuesta.';
    if (p.tipo == 'numero' && r.isNotEmpty && double.tryParse(r.replaceAll(' ', '').replaceAll(',', '.')) == null) return 'Es un número.';
    if (p.tipo == 'texto' && r.length > 500) return 'Hasta 500 letras.';
    if (p.conFoto && fotos[p.id] == null) return 'Falta la foto.';
    return null;
  }

  void responder(PreguntaCheckin p, String valor) {
    respuestas[p.id] = valor;
    _avisar();
  }

  void ponerFoto(PreguntaCheckin p, File? f) {
    if (f == null) {
      fotos.remove(p.id);
    } else {
      fotos[p.id] = f;
    }
    _avisar();
  }

  /// Seguir: a la siguiente pregunta o a revisar. Devuelve lo que falta, o null si pasó.
  String? siguiente() {
    final p = pregunta;
    if (p != null) {
      final f = faltaEn(p);
      if (f != null) return f;
    }
    if (paso < pasoRevisar) paso++;
    _avisar();
    return null;
  }

  /// Atrás: a la pregunta anterior, o al carro. False si ya está en el carro (se sale). Mientras sale el envío no hace
  /// nada (y dice true, para que nadie cierre la pantalla): con varios toques se llegaba al carro y se salía con el envío
  /// en vuelo.
  bool atras() {
    if (enviando) return true;
    if (paso <= 0 || enviado != null) return false;
    paso--;
    _avisar();
    return true;
  }

  void irA(int p) {
    paso = p.clamp(0, pasoRevisar);
    _avisar();
  }

  // ── Las averías (0.9.43, 18 nov 2026: `App\Vehiculos\Diario\Averia`, como `chat/checkin_diario`) ──

  /// El nombre de una urgencia («El carro no debe salir»), o la clave si no está en la lista.
  String nombreDeUrgencia(String clave) => urgencias.where((u) => u.clave == clave).firstOrNull?.nombre ?? clave;

  /// Las fotos de la plantilla que van en el envío (las de las preguntas que siguen en ella, como en [enviar]).
  int get fotosDeLaPlantilla => fotos.keys.where((id) => preguntas.any((p) => p.id == id)).length;

  /// Todas las fotos del envío: las de la plantilla y las de las averías, menos las de la que se está cambiando ([sin], la
  /// de la lista). La foto de una respuesta que también es la de una avería cuenta dos veces: viaja dos veces.
  int fotosEnElEnvio({AveriaChequeo? sin}) {
    var n = fotosDeLaPlantilla;
    for (final a in averias) {
      if (!identical(a, sin)) n += a.fotos.length;
    }
    return n;
  }

  /// Cuántas fotos más le caben a [a]: hasta [maxFotosAveria], y sin que el envío pase de [maxArchivos]. [editando] es la
  /// de la lista que se está cambiando (sus fotos de antes no cuentan dos veces).
  int fotosLibres(AveriaChequeo a, {AveriaChequeo? editando}) {
    final porAveria = maxFotosAveria - a.fotos.length;
    final porEnvio = maxArchivos - fotosEnElEnvio(sin: editando) - a.fotos.length;
    return math.max(0, math.min(porAveria, porEnvio));
  }

  /// Por qué a [a] no le cabe otra foto, dicho con palabras; null si le cabe.
  String? topeDeFotos(AveriaChequeo a, {AveriaChequeo? editando}) {
    if (a.fotos.length >= maxFotosAveria) return 'Ya tiene ${a.fotos.length} fotos: es lo más que lleva una avería.';
    if (fotosEnElEnvio(sin: editando) + a.fotos.length >= maxArchivos) return 'Ya van $maxArchivos fotos: es lo que cabe en un envío.';
    return null;
  }

  /// Por qué no se puede reportar otra avería, o null si se puede: el tope por chequeo, o que ya no cabe ni una foto.
  String? get topeDeAverias {
    if (averias.length >= maxAverias) return 'Son hasta $maxAverias averías por chequeo.';
    if (fotosEnElEnvio() >= maxArchivos) return 'Ya van $maxArchivos fotos: es lo que cabe en un envío.';
    return null;
  }

  /// Las respuestas que salieron mal y todavía no son una avería: se ofrecen para reportarlas con un toque.
  List<PreguntaCheckin> get sugerencias => [
        for (final p in preguntas)
          if (esMala(p) && !averias.any((a) => a.de == p.id)) p,
      ];

  /// Una avería nueva: en blanco, o de una respuesta que salió mal, con su texto («Liga de freno: Baja») y su foto si cabe.
  AveriaChequeo nuevaAveria([PreguntaCheckin? de]) {
    if (de == null) return AveriaChequeo();
    final f = fotos[de.id];
    return AveriaChequeo(
      descripcion: '${de.texto}: ${(respuestas[de.id] ?? '').trim()}',
      de: de.id,
      fotos: [if (f != null && fotosEnElEnvio() < maxArchivos) f],
    );
  }

  /// Si la primera foto de [a] es la de la respuesta de la que salió: el editor lo dice.
  String fotoDeLaPregunta(AveriaChequeo a) {
    final id = a.de;
    if (id == null || a.fotos.isEmpty || fotos[id]?.path != a.fotos.first.path) return '';
    return preguntas.where((p) => p.id == id).firstOrNull?.texto ?? '';
  }

  /// Lo que le falta a una avería para agregarla (lo mismo que mira `Averia::revisar`), o null.
  String? faltaEnAveria(AveriaChequeo a) {
    final d = AveriaChequeo.limpiar(a.descripcion).runes.length;
    if (d < 4) return 'Escribe qué tiene.';
    if (d > 500) return 'Es demasiado larga: hasta 500 letras.';
    if (!urgencias.any((u) => u.clave == a.urgencia)) return 'Di qué tan urgente es.';
    if (a.fotos.isEmpty) return 'Falta la foto de la avería.';
    if (a.fotos.length > maxFotosAveria) return 'Cada avería lleva hasta $maxFotosAveria fotos.';
    return null;
  }

  /// Agrega [a] a la lista, o reemplaza a [en], la que se abrió en el editor: por IDENTIDAD, no por el lugar que tenía al
  /// abrirse (si mientras tanto cambió la lista, ese lugar sería el de otra y se escribiría encima). Si [en] ya no está,
  /// [a] entra como nueva; si [a] ya está (guardada dos veces), se queda donde está. Devuelve lo que falta, o null.
  String? guardarAveria(AveriaChequeo a, {AveriaChequeo? en}) {
    final f = faltaEnAveria(a);
    if (f != null) return f;
    var k = en == null ? -1 : averias.indexWhere((x) => identical(x, en));
    if (k < 0) k = averias.indexWhere((x) => identical(x, a));
    final cambia = k >= 0;
    if (!cambia && averias.length >= maxAverias) return 'Son hasta $maxAverias averías por chequeo.';
    if (fotosEnElEnvio(sin: cambia ? averias[k] : null) + a.fotos.length > maxArchivos) return 'Ya van $maxArchivos fotos: es lo que cabe en un envío.';
    a.descripcion = AveriaChequeo.limpiar(a.descripcion);
    if (cambia) {
      averias[k] = a;
    } else {
      averias.add(a);
    }
    _avisar();
    return null;
  }

  /// Quita [a] (por identidad). La pantalla pregunta antes, como la web: no hay «Deshacer». False si ya no estaba.
  bool quitarAveria(AveriaChequeo a) {
    final k = averias.indexWhere((x) => identical(x, a));
    if (k < 0) return false;
    averias.removeAt(k);
    _avisar();
    return true;
  }

  /// Cuántas quedaron reportadas, según la respuesta del envío.
  int get averiasReportadas => aInt(enviado?['averias']);

  /// La más grave de las averías: `parado` si alguna no deja salir el carro, si no `urgente`, si no `leve`; '' sin ninguna.
  String get urgenciaMasGrave {
    final u = [for (final a in averias) a.urgencia];
    if (u.isEmpty) return '';
    return u.contains('parado') ? 'parado' : (u.contains('urgente') ? 'urgente' : 'leve');
  }

  /// La avería que el servidor rechazó, una sola vez: la pantalla la reabre. Null si ya no está en la lista.
  AveriaChequeo? tomarAveriaPorReabrir() {
    final a = _reabrir;
    _reabrir = null;
    return a != null && averias.any((x) => identical(x, a)) ? a : null;
  }

  /// Enviar. Null si quedó; si no, el mensaje (y vuelve a la pregunta que lo pide, o deja para reabrir la avería).
  Future<String?> enviar() async {
    final v = vehiculo;
    if (v == null || enviando) return null;
    for (var i = 0; i < preguntas.length; i++) {
      final f = faltaEn(preguntas[i]);
      if (f != null) {
        paso = i + 1;
        _avisar();
        return '«${preguntas[i].texto}»: $f';
      }
    }
    // Las averías (0.9.43) solo viajan si el servidor las tiene; sin ninguna, el envío es el de siempre. Van las de ESTE
    // momento ([enviadas]): el `averia` de un 422 es su lugar en esa lista, aunque la de la pantalla cambie mientras tanto.
    final enviadas = conAverias ? List<AveriaChequeo>.of(averias) : const <AveriaChequeo>[];
    final conAv = enviadas.isNotEmpty;
    if (conAv) {
      for (var i = 0; i < enviadas.length; i++) {
        final f = faltaEnAveria(enviadas[i]);
        if (f != null) {
          _reabrir = enviadas[i];
          _avisar();
          return enviadas.length > 1 ? 'Avería ${i + 1}: $f' : f;
        }
      }
      // PHP tira SIN AVISAR lo que pase de `max_file_uploads`: antes que perder fotos, no se manda.
      final total = fotosEnElEnvio();
      if (total > maxArchivos) return 'Son $total fotos y en un envío caben $maxArchivos: quita alguna de las averías.';
    }
    enviando = true;
    progreso = 0;
    _avisar();
    try {
      final r = await api.enviarConArchivos(
        '/checkin-diario',
        campos: {
          'vehiculo_id': '${aInt(v['id'])}',
          'conv': '$conv',
          'respuestas': jsonEncode({for (final p in preguntas) if (!p.soloFoto && (respuestas[p.id] ?? '').trim().isNotEmpty) '${p.id}': respuestas[p.id]!.trim()}),
          'observacion': observacion.trim(),
          'cliente_uuid': clienteUuid,
          // Lo escrito de cada avería, en el orden de sus fotos (`averia_fotos[i][]`).
          if (conAv) 'averias': jsonEncode([for (final a in enviadas) {'descripcion': AveriaChequeo.limpiar(a.descripcion), 'urgencia': a.urgencia}]),
        },
        archivos: [
          for (final e in fotos.entries)
            if (preguntas.any((p) => p.id == e.key)) (campo: 'fotos[${e.key}]', archivo: e.value, nombre: 'p${e.key}.jpg', tipo: 'image/jpeg'),
          for (var i = 0; i < enviadas.length; i++)
            for (var j = 0; j < enviadas[i].fotos.length; j++)
              (campo: 'averia_fotos[$i][]', archivo: enviadas[i].fotos[j], nombre: 'averia${i}_$j.jpg', tipo: 'image/jpeg'),
        ],
        alProgreso: _alSubir,
      );
      enviando = false;
      if (r['ok'] == false) return _fallo(r, enviadas);
      enviado = r;
      // Salió bien: el próximo envío, si lo hubiera, es otro chequeo y lleva su propia clave.
      clienteUuid = nuevoUuid();
      mensaje = aTexto(r['msg']).isEmpty ? 'Check-in guardado.' : aTexto(r['msg']);
      _avisar();
      return null;
    } on ApiError catch (e) {
      if (e.sinRed && miId > 0) {
        final respuestasMapa = <String, String>{
          for (final p in preguntas)
            if (!p.soloFoto && (respuestas[p.id] ?? '').trim().isNotEmpty) '${p.id}': respuestas[p.id]!.trim(),
        };
        final fotosPregCopiadas = <int, String>{};
        for (final entry in fotos.entries) {
          if (!preguntas.any((p) => p.id == entry.key)) continue;
          fotosPregCopiadas[entry.key] = await ColaCheckinDiarioOffline.instancia.copiarFoto(
            miId,
            clienteUuid,
            'p_${entry.key}',
            entry.value,
          );
        }
        final averiasCopiadas = <({String descripcion, String urgencia, List<String> fotos})>[];
        for (var i = 0; i < enviadas.length; i++) {
          final av = enviadas[i];
          final rutasAv = <String>[];
          for (var j = 0; j < av.fotos.length; j++) {
            rutasAv.add(await ColaCheckinDiarioOffline.instancia.copiarFoto(
              miId,
              clienteUuid,
              'av_${i}_$j',
              av.fotos[j],
            ));
          }
          averiasCopiadas.add((
            descripcion: AveriaChequeo.limpiar(av.descripcion),
            urgencia: av.urgencia,
            fotos: rutasAv,
          ));
        }
        await ColaCheckinDiarioOffline.instancia.encolar(
          CheckinDiarioPendiente(
            usuarioId: miId,
            clienteUuid: clienteUuid,
            vehiculoId: aInt(v['id']),
            vehiculoNombre: aTexto(v['nombre']),
            placa: aTexto(v['placa']),
            conv: conv,
            timestampMs: DateTime.now().millisecondsSinceEpoch,
            creadoEnIso: DateTime.now().toIso8601String(),
            respuestas: respuestasMapa,
            observacion: observacion.trim(),
            fotosPreguntas: fotosPregCopiadas,
            averias: averiasCopiadas,
          ),
          local: local,
        );
        enviando = false;
        enviado = {
          'ok': true,
          '_encolado_offline': true,
          'averias': enviadas.length,
        };
        clienteUuid = nuevoUuid();
        mensaje = 'Check-in guardado sin conexión. Se enviará automáticamente al volver internet.';
        _avisar();
        return null;
      }
      enviando = false;
      if (e.sinRed) {
        _avisar();
        return 'Sin conexión: no se envió. Lo respondido sigue aquí; vuelve a intentarlo.';
      }
      return _fallo({'msg': e.mensaje, ...?e.cuerpo}, enviadas);
    } on FileSystemException {
      // Una foto que ya no estaba al leerla para subirla: lo demás sigue aquí y se puede volver a intentar.
      enviando = false;
      _avisar();
      return 'Una de las fotos ya no está en el teléfono: vuelve a tomarla y envía otra vez. Lo demás sigue aquí.';
    } catch (_) {
      // Cualquier otra cosa (la conexión segura que no se pudo armar, por ejemplo) no puede dejar el envío colgado.
      enviando = false;
      _avisar();
      return 'No se pudo enviar el check-in. Lo respondido sigue aquí; vuelve a intentarlo.';
    }
  }

  /// La barra del envío: se repinta cuando cambia el número entero, no con cada trozo que sale.
  void _alSubir(double p) {
    final antes = (progreso * 100).floor();
    progreso = p;
    if ((p * 100).floor() != antes) _avisar();
  }

  /// El error del servidor: si dice qué pregunta (`pregunta`), se reabre esa; si dice qué avería (`averia`, su lugar en
  /// la lista que se mandó, [enviadas]), la pantalla la reabre desde «Revisa y envía».
  String _fallo(Map<String, dynamic> r, List<AveriaChequeo> enviadas) {
    final id = aInt(r['pregunta']);
    final i = preguntas.indexWhere((p) => p.id == id);
    if (i >= 0) paso = i + 1;
    final k = r['averia'];
    if (i < 0 && k != null && aTexto(k).trim().isNotEmpty && aInt(k) >= 0 && aInt(k) < enviadas.length) {
      paso = pasoRevisar;
      _reabrir = enviadas[aInt(k)];
    }
    _avisar();
    final m = aTexto(r['msg']);
    return m.isEmpty ? 'No se pudo enviar el check-in.' : m;
  }

  void cerrar() => _cerrado = true;
}
