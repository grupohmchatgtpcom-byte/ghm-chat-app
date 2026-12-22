import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../api/almacen_local.dart';
import '../api/agenda_offline.dart';
import '../api/api.dart';
import '../api/avisos_push.dart';
import '../api/catalogo_offline.dart';
import '../api/checkin_diario_offline.dart';
import '../api/clientes_nuevos_offline.dart';
import '../api/cobros_offline.dart';
import '../api/conteos_offline.dart';
import '../api/fotos.dart';
import '../api/hora_servidor.dart';
import '../api/pos_offline.dart';
import '../api/predespacho_offline.dart';
import '../api/red_telefono.dart';
import '../api/rutas_entrega_offline.dart';
import '../api/tiempo_real.dart';
import '../api/ubicacion_en_vivo.dart';
import '../api/visitas_offline.dart';
import '../asistencia/cola_asistencia.dart';
import '../modelos/carpeta.dart';
import '../modelos/comunidad.dart';
import '../modelos/conversacion.dart';
import '../modelos/detalle_chat.dart';
import '../modelos/util.dart';
import '../api/ritmo.dart';
import '../ui/herramientas_chat.dart' show HerramientasDelChat, chatConHerramientas;
import 'cola_envio.dart';
import 'conversacion_estado.dart';

/// La lista de chats y el SONDEO, como en la web (`ajax/poll`): una sola
/// petición trae lo que cambió en la lista y los mensajes nuevos del chat
/// abierto. El servidor responde `sin_cambios` cuando nada cambió desde el
/// último `hash`: es la respuesta del 95 % de las veces, y pesa casi nada.
///
/// Con el tiempo real (Ably) conectado, un toque del timbre sondea AL
/// INSTANTE y el sondeo fijo es solo un LATIDO cada 100 s (9 nov 2026: el
/// servidor se cayó y el chat era el 40 % de lo que recibía); sin él, se
/// sondea cada 4-8 s. Con la app en segundo plano no se sondea ni se escucha:
/// los avisos van por FCM.
class ChatsEstado extends ChangeNotifier with WidgetsBindingObserver {
  ChatsEstado(
    this.api, {
    Map<String, dynamic>? tiempoReal,
    this.observarCicloDeVida = true,
    bool? escucharRed,
    this.local,
    this.miId = 0,
    this.esAdmin = false,
  })  : _escucharRed = escucharRed ?? observarCicloDeVida,
        cola = ColaEnvio(api, local, miId) {
    if (observarCicloDeVida) {
      WidgetsBinding.instance.addObserver(this);
      RedTelefono.instancia.iniciarEscucha();
    }
    if (_escucharRed) {
      _conectadoPrevio = RedTelefono.instancia.conectadoActual.value;
      RedTelefono.instancia.conectadoActual.addListener(_alCambiarConexionRed);
    }
    final canal = aTexto(tiempoReal?['canal']);
    // Los nombres de los timbres nuevos (9 nov 2026) los dice el arranque.
    if (aTexto(tiempoReal?['leido']).isNotEmpty) _evLeido = aTexto(tiempoReal?['leido']);
    if (aTexto(tiempoReal?['coment']).isNotEmpty) _evComent = aTexto(tiempoReal?['coment']);
    if (aTexto(tiempoReal?['ubicacion']).isNotEmpty) _evUbicacion = aTexto(tiempoReal?['ubicacion']);
    if (canal.isNotEmpty) {
      _tr = TiempoReal(api, canal: canal)
        ..alCambiarEstado = () {
          Ritmo.instancia.tiempoReal = _tr?.conectado ?? false;
          // Al conectarse se pregunta en el acto: lo que llegó durante el corte no sonó (la web, igual).
          if (_tr?.conectado ?? false) {
            sondear();
          } else {
            _programar();
          }
          _avisar();
        };
      _toques = _tr!.toques.listen(_alToque);
    }
  }

  final Api api;
  final bool observarCicloDeVida;
  final bool _escucharRed;
  bool? _conectadoPrevio;
  Timer? _debounceRed;

  /// Lo guardado en el teléfono (lista, carpetas, mensajes, cola). Null en
  /// pruebas que no lo necesitan.
  final AlmacenLocal? local;
  final int miId;
  final bool esAdmin;
  bool _herramientasPrecalentadas = false;

  /// Lo escrito sin red, esperando a que vuelva la señal.
  final ColaEnvio cola;

  List<Conversacion> conversaciones = [];

  /// Las carpetas del usuario, en su orden. Sus chats no salen sueltos.
  List<Carpeta> carpetas = [];

  /// Las comunidades compartidas del chat (`ajax/comunidades` y `ajax/poll`).
  List<Comunidad> comunidades = [];

  /// Si el usuario puede crear/editar/eliminar comunidades (`Admin` o `chat.manage_group`).
  bool puedeGestionarComunidades = false;
  int totalNoLeidos = 0;
  Set<int> enLinea = {};
  bool cargando = true;

  /// El último error del sondeo («Sin conexión»…), o null si va bien.
  String? error;

  /// El último sondeo (o la lista) no llegó al servidor: sin red, o el anti-bots del hosting con su página. Lo dice la
  /// cabecera del chat abierto («Esperando red…», 29 oct 2026), que si no se veía igual que con conexión.
  bool sinRed = false;

  /// El chat abierto: el sondeo le trae sus mensajes nuevos.
  ConversacionEstado? abierta;

  TiempoReal? _tr;
  StreamSubscription<Toque>? _toques;

  /// Quién escribe en cada chat: conversación → usuario → (nombre, hasta cuándo). Varias personas a la vez, como la
  /// web (`ESCRIBIENDO`); cada aviso dura 6 s y un reloj de 1 s quita los vencidos mientras quede alguien.
  final Map<int, Map<int, (String, DateTime)>> _escribiendo = {};
  Timer? _relojEscribiendo;

  String _hash = '';
  Timer? _timer;
  bool _sondeando = false;
  bool _otroSondeo = false;

  /// Sonó el timbre del chat abierto: si el sondeo no trae mensajes nuevos, fue una reacción, un fijado o un borrado,
  /// y entonces sí se repasan sus últimos mensajes (24 oct 2026: antes se repasaban a cada aviso, también por los
  /// mensajes nuevos, que ya trae el sondeo).
  bool _toqueDelAbierto = false;
  Timer? _repaso;
  bool _enPrimerPlano = true;
  bool _cerrado = false;

  /// Los timbres de Ably: `leido` {conv} (leyeron mensajes míos) y `coment` {t, id} (comentario en la conversación de una
  /// ficha). Sus nombres vienen en `arranque.tiempo_real`.
  String _evLeido = 'leido';
  String _evComent = 'coment';

  /// `ubicacion` {conv, m, contenido} (14 nov 2026): se movió una ubicación en tiempo real, con su contenido nuevo.
  String _evUbicacion = 'ubicacion';

  /// Los timbres seguidos se juntan en un solo sondeo.
  Timer? _junta;
  static const juntar = Duration(milliseconds: 150);

  /// Las veces seguidas que el servidor falló (5xx, 508), y hasta cuándo no se le vuelve a pedir.
  int _fallosServidor = 0;
  DateTime _noAntesDe = DateTime(2000);

  bool get tiempoRealConectado => _tr?.conectado ?? false;

  /// Con Ably conectado, el LATIDO: dice al servidor que la app está a la vista, que es lo que marca «viendo» (no le
  /// suenan avisos del chat que tiene delante) y «en línea». Sus ventanas son de 150 s (`Push::VIENDO_SEGUNDOS`,
  /// `CHAT_PRESENCIA_SEGUNDOS`): el latido tiene que quedar por debajo.
  static const latido = Duration(seconds: 100);

  Duration get intervalo {
    if (tiempoRealConectado) return latido;
    return abierta != null ? const Duration(seconds: 4) : const Duration(seconds: 8);
  }

  /// Quiénes escriben ahora en ese chat (sus nombres).
  List<String> quienesEscriben(int conv) {
    final ahora = DateTime.now();
    return [for (final e in (_escribiendo[conv] ?? const <int, (String, DateTime)>{}).values) if (ahora.isBefore(e.$2)) e.$1];
  }

  /// Lo que dice la lista y la cabecera, como la web (`textoEscribiendo`): «escribiendo…» en un privado; en un grupo,
  /// «Ana está escribiendo…» (el primer nombre) o «3 personas están escribiendo…». Null si nadie.
  String? textoEscribiendo(Conversacion c) {
    final q = quienesEscriben(c.id);
    if (q.isEmpty) return null;
    if (!c.esGrupo) return 'escribiendo…';
    return q.length == 1 ? '${_primerNombre(q.first)} está escribiendo…' : '${q.length} personas están escribiendo…';
  }

  /// Lo que va encima de la burbuja de los tres puntos en un grupo: «Ana» o «3 personas». Null si nadie.
  String? quienEscribeCorto(int conv) {
    final q = quienesEscriben(conv);
    if (q.isEmpty) return null;
    return q.length == 1 ? _primerNombre(q.first) : '${q.length} personas';
  }

  static String _primerNombre(String n) => n.trim().split(RegExp(r'\s+')).first;

  /// Llegó su mensaje: deja de escribir (la web lo quita igual, sin esperar los 6 s).
  void dejoDeEscribir(int conv, int usuario) {
    if (_escribiendo[conv]?.remove(usuario) != null) _avisar();
  }

  void _relojDeEscribiendo() {
    if (_relojEscribiendo?.isActive ?? false) return;
    _relojEscribiendo = Timer.periodic(const Duration(seconds: 1), (t) {
      final ahora = DateTime.now();
      var cambio = false;
      for (final quienes in _escribiendo.values) {
        final antes = quienes.length;
        quienes.removeWhere((_, e) => !ahora.isBefore(e.$2));
        cambio = cambio || quienes.length != antes;
      }
      _escribiendo.removeWhere((_, quienes) => quienes.isEmpty);
      if (_escribiendo.isEmpty) t.cancel();
      if (cambio) _avisar();
    });
  }

  /// Las menciones sin ver de ese chat, al día en la lista en cuanto el chat abierto las marca vistas (la web,
  /// `mencAlDiaEnLaLista`), sin esperar al siguiente sondeo.
  void ponerMenciones(int conv, int n) {
    final i = conversaciones.indexWhere((x) => x.id == conv);
    if (i < 0 || conversaciones[i].menciones == n) return;
    conversaciones = [...conversaciones]..[i] = Conversacion.fromJson({...conversaciones[i].toJson(), 'menciones': n});
    _avisar();
  }

  /// Igual con los comentarios nuevos de sus fichas (el 💬 naranja, 10 nov 2026).
  void ponerComentarios(int conv, int n) {
    final i = conversaciones.indexWhere((x) => x.id == conv);
    if (i < 0 || conversaciones[i].comentarios == n) return;
    conversaciones = [...conversaciones]..[i] = Conversacion.fromJson({...conversaciones[i].toJson(), 'comentarios': n});
    _avisar();
  }

  /// Marca como leídos todos los chats pendientes (`todos: true`) o una selección (`convIds`) usando `POST /ajax/leidos`.
  Future<({int marcadas, String? error})> marcarLeidos({bool todos = false, List<int>? convIds}) async {
    final ids = [for (final id in convIds ?? const <int>[]) if (id > 0) id].toSet().toList();
    if (!todos && ids.isEmpty) return (marcadas: 0, error: null);
    try {
      final cuerpo = todos ? {'todos': '1'} : {'conversacion_ids': ids.join(',')};
      final r = exigirExito(await api.post('/ajax/leidos', cuerpo));
      final actualizadas = aListaDeMapas(r['actualizadas']);
      final idsMarcados = <int>{
        for (final a in actualizadas)
          if (aInt(a['id']) > 0) aInt(a['id']),
      };
      if (todos || idsMarcados.isNotEmpty || ids.isNotEmpty) {
        final objetivo = todos ? null : (idsMarcados.isNotEmpty ? idsMarcados : ids.toSet());
        var cambio = false;
        final nuevas = <Conversacion>[];
        for (final c in conversaciones) {
          if (c.noLeidos > 0 && (objetivo == null || objetivo.contains(c.id))) {
            nuevas.add(Conversacion.fromJson({...c.toJson(), 'no_leidos': 0}));
            cambio = true;
          } else {
            nuevas.add(c);
          }
        }
        if (cambio) {
          conversaciones = nuevas;
          totalNoLeidos = conversaciones.fold(0, (a, c) => a + c.noLeidos);
          _guardarLista();
          _avisar();
        }
      }
      return (marcadas: aInt(r['marcadas']), error: null);
    } on ApiError catch (e) {
      return (marcadas: 0, error: e.sinRed ? e.avisoCorto : e.mensaje);
    }
  }

  Future<void> cargar() async {
    // Lo guardado, al instante; la red lo pone al día enseguida.
    if (conversaciones.isEmpty) {
      final guardada = _lista(await _leerGuardado('lista'));
      if (guardada.isNotEmpty) {
        conversaciones = guardada;
        totalNoLeidos = conversaciones.fold(0, (a, c) => a + c.noLeidos);
        cargando = false;
        _avisar();
      }
      if (carpetas.isEmpty) {
        carpetas = _carpetas(await _leerGuardado('carpetas'));
      }
      if (comunidades.isEmpty) {
        comunidades = _comunidades(await _leerGuardado('comunidades'));
      }
    }
    // El tiempo real arranca a la vez que la lista, no después: el primer aviso no espera a que llegue.
    _tr?.arrancar();
    await cola.cargar();
    try {
      final r = await api.get('/ajax/conversaciones');
      conversaciones = _lista(r['conversaciones']);
      totalNoLeidos = conversaciones.fold(0, (a, c) => a + c.noLeidos);
      error = null;
      sinRed = false;
      _guardarLista();
      vaciarCola();
    } on ApiError catch (e) {
      error = e.sinRed ? e.avisoCorto : e.mensaje;
      sinRed = e.sinRed;
    }
    cargando = false;
    _avisar();
    _programar();
    _tr?.arrancar();
    if (!_carpetasPedidas) {
      _carpetasPedidas = true;
      cargarCarpetas();
    }
    if (!_comunidadesPedidas) {
      _comunidadesPedidas = true;
      cargarComunidades();
    }
    if (!sinRed && observarCicloDeVida && local != null && !_herramientasPrecalentadas) {
      _herramientasPrecalentadas = true;
      unawaited(precalentarHerramientas());
    }
  }

  /// Pre-calienta en segundo plano los menús ⊞ (`ajax/integraciones`) de los chats del usuario
  /// para que funcionen sin internet incluso si aún no se abrieron manualmente.
  Future<void> precalentarHerramientas({int maxChats = 25}) async {
    final almacen = local;
    if (almacen == null || _cerrado) return;
    final candidatos = <Conversacion>[
      ...conversaciones.where((c) => c.esPropia && chatConHerramientas(c, admin: esAdmin)),
      ...conversaciones.where((c) => !c.esPropia && c.favorito && chatConHerramientas(c, admin: esAdmin)),
      ...conversaciones.where((c) => !c.esPropia && !c.favorito && chatConHerramientas(c, admin: esAdmin)),
    ].take(maxChats).toList();

    final claveBase = 'u${miId}_herramientas_base';
    var baseLista = (await almacen.leer(claveBase))?.isNotEmpty ?? false;
    final propia = candidatos.where((c) => c.esPropia).firstOrNull;
    if (!baseLista) {
      final convBase = propia?.id ?? 0;
      try {
        final r = await api.get('/ajax/integraciones', query: {'conv': '$convBase'});
        if (_cerrado) return;
        final h = HerramientasDelChat.fromJson(r);
        if (propia != null) {
          await almacen.guardar('u${miId}_herramientas_${propia.id}', jsonEncode(h.paraGuardar()));
        }
        await _guardarHerramientasBase(almacen, claveBase, h);
        baseLista = true;
      } on ApiError catch (e) {
        if (e.sinRed) return;
      } catch (_) {}
    }

    final faltantes = <Conversacion>[];
    for (final c in candidatos) {
      if (_cerrado) return;
      final clave = 'u${miId}_herramientas_${c.id}';
      final ya = await almacen.leer(clave);
      if (ya == null || ya.isEmpty) faltantes.add(c);
    }

    var sinRedDetectada = false;
    for (var i = 0; i < faltantes.length; i += 3) {
      if (_cerrado || sinRedDetectada) return;
      final lote = faltantes.sublist(i, (i + 3).clamp(0, faltantes.length));
      await Future.wait([
        for (final c in lote)
          () async {
            final clave = 'u${miId}_herramientas_${c.id}';
            try {
              final r = await api.get('/ajax/integraciones', query: {'conv': '${c.id}'});
              if (_cerrado) return;
              final h = HerramientasDelChat.fromJson(r);
              await almacen.guardar(clave, jsonEncode(h.paraGuardar()));
              if (!baseLista) {
                baseLista = true;
                await _guardarHerramientasBase(almacen, claveBase, h);
              }
            } on ApiError catch (e) {
              if (e.sinRed) sinRedDetectada = true;
            } catch (_) {}
          }(),
      ]);
    }
  }

  Future<void> _guardarHerramientasBase(AlmacenLocal almacen, String claveBase, HerramientasDelChat h) async {
    final limpias = <Map<String, dynamic>>[
      for (final item in h.lista) Map<String, dynamic>.from(item)..remove('en_chat'),
    ];
    final base = HerramientasDelChat(lista: limpias, adminTodas: false);
    await almacen.guardar(claveBase, jsonEncode(base.paraGuardar()));
  }

  bool _carpetasPedidas = false;
  bool _comunidadesPedidas = false;

  Future<void> cargarCarpetas() async {
    try {
      final r = await api.get('/ajax/carpetas');
      carpetas = _carpetas(r['carpetas']);
      _guardar('carpetas', r['carpetas']);
      _avisar();
    } on ApiError {
      // Sin carpetas la lista sigue sirviendo: salen todos sueltos.
    }
  }

  /// Carga las comunidades compartidas y si el usuario puede administrarlas (`GET /ajax/comunidades`).
  Future<void> cargarComunidades() async {
    try {
      final r = await api.get('/ajax/comunidades');
      comunidades = _comunidades(r['comunidades']);
      puedeGestionarComunidades = aBool(r['puede_gestionar']);
      _guardar('comunidades', r['comunidades']);
      _avisar();
    } on ApiError {
      // En un servidor anterior o sin red, la lista de chats sigue funcionando igual.
    }
  }

  /// Lista los grupos corporativos disponibles para asignar a una comunidad (solo gestores).
  Future<List<GrupoDisponibleComunidad>> gruposParaComunidad({int? comunidadId}) async {
    final r = exigirExito(await api.get('/ajax/comunidades', query: {
      'accion': 'grupos_disponibles',
      if (comunidadId != null && comunidadId > 0) 'comunidad_id': '$comunidadId',
    }));
    return aListaDeMapas(r['grupos']).map(GrupoDisponibleComunidad.fromJson).toList();
  }

  /// Ejecuta una acción sobre comunidades (`crear`, `editar`, `asignar_grupos`, `eliminar`).
  /// Devuelve `null` si salió bien, o el mensaje de error.
  Future<String?> accionComunidad(
    String accion, {
    int comunidadId = 0,
    String? nombre,
    String? icono,
    String? descripcion,
    List<int>? grupoIds,
  }) async {
    final campos = <String, String>{
      'accion': accion,
      if (comunidadId > 0) 'comunidad_id': '$comunidadId',
      if (nombre != null) 'nombre': nombre,
      if (icono != null) 'icono': icono,
      if (descripcion != null) 'descripcion': descripcion,
      if (grupoIds != null) 'actualizar_grupos': '1',
    };
    if (grupoIds != null) {
      for (var i = 0; i < grupoIds.length; i++) {
        campos['grupo_ids[$i]'] = '${grupoIds[i]}';
      }
    }
    try {
      final r = exigirExito(await api.post('/ajax/comunidades', campos));
      if (r['comunidades'] is List) {
        comunidades = _comunidades(r['comunidades']);
        _guardar('comunidades', r['comunidades']);
      }
      if (r.containsKey('puede_gestionar')) {
        puedeGestionarComunidades = aBool(r['puede_gestionar']);
      }
      if (r['conversaciones'] is List) {
        conversaciones = _lista(r['conversaciones']);
        totalNoLeidos = conversaciones.fold(0, (a, c) => a + c.noLeidos);
        _guardarLista();
      }
      _avisar();
      return null;
    } on ApiError catch (e) {
      return e.sinRed ? e.avisoCorto : e.mensaje;
    }
  }

  /// La carpeta en la que está un chat, o null.
  Carpeta? carpetaDe(int conv) => carpetas.where((c) => c.convs.contains(conv)).firstOrNull;

  /// Una acción de carpetas (`crear`, `editar`, `mover`, `eliminar`,
  /// `agregar`, `quitar`). El servidor devuelve siempre la lista entera.
  /// Null si salió bien; si no, el motivo.
  Future<String?> carpeta(String accion, {int carpetaId = 0, String? nombre, String? icono, List<int> convs = const [], int paso = 0}) async {
    final campos = <String, String>{
      'accion': accion,
      if (carpetaId > 0) 'carpeta_id': '$carpetaId',
      if (nombre != null) 'nombre': nombre,
      if (icono != null) 'icono': icono,
      if (paso != 0) 'paso': '$paso',
    };
    for (var i = 0; i < convs.length; i++) {
      campos['conv_ids[$i]'] = '${convs[i]}';
    }
    try {
      final r = await api.post('/ajax/carpetas', campos);
      carpetas = _carpetas(r['carpetas']);
      _guardar('carpetas', r['carpetas']);
      _avisar();
      return null;
    } on ApiError catch (e) {
      return e.mensaje;
    }
  }

  /// Fijar, archivar, silenciar o quitar un chat (`ajax/preferencias`). La
  /// lista se vuelve a pedir: así sale en su sitio y con su marca. Con varios
  /// elegidos, `recargar: false` en cada uno y una sola `cargar()` al final.
  Future<String?> preferencia(Conversacion c, String accion, {bool valor = true, bool recargar = true}) async {
    try {
      await api.post('/ajax/preferencias', {
        'conversacion_id': '${c.id}',
        'accion': accion,
        if (accion == 'favorito' || accion == 'archivado') 'valor': valor ? '1' : '0',
        if (accion == 'silenciar') 'permanente': '1',
      });
      if (recargar) await cargar();
      return null;
    } on ApiError catch (e) {
      return e.mensaje;
    }
  }

  // ── Grupos (fase 4) ────────────────────────────────────────────────────

  /// La información de un chat (`ajax/conv_detalle`): miembros, herramientas, la ficha del otro y lo compartido.
  Future<DetalleChat> detalle(int conv) async {
    final r = await api.get('/ajax/conv_detalle', query: {'conv': '$conv'});
    return DetalleChat.fromJson(r);
  }

  /// «Nuevo grupo», como la web (`ajax/grupos`, `accion=crear`): quien lo crea queda de dueño y entra solo. Devuelve
  /// el chat nuevo o el motivo.
  Future<(Conversacion?, String?)> crearGrupo({
    required String nombre,
    String descripcion = '',
    required List<int> miembros,
    List<String> herramientas = const [],
    bool vistaRestringida = false,
  }) async {
    try {
      final r = await api.post('/ajax/grupos', {
        'accion': 'crear',
        'nombre': nombre.trim(),
        'descripcion': descripcion.trim(),
        for (var i = 0; i < miembros.length; i++) 'miembros[$i]': '${miembros[i]}',
        for (var i = 0; i < herramientas.length; i++) 'extensiones[$i]': herramientas[i],
        if (vistaRestringida) 'vista_restringida': '1',
      });
      final id = aInt(r['conversacion_id']);
      if (id <= 0) return (null, 'No se pudo crear el grupo.');
      await cargar();
      final c = conversaciones.where((x) => x.id == id).firstOrNull ??
          Conversacion.fromJson({'id': id, 'tipo': 'grupo', 'titulo': nombre.trim()});
      return (c, null);
    } on ApiError catch (e) {
      return (null, e.mensaje);
    }
  }

  /// Cambiar el nombre y la descripción (el dueño, quien administra grupos o el Admin; lo comprueba el servidor).
  Future<String?> editarGrupo(int conv, {required String nombre, String descripcion = ''}) async {
    try {
      await api.post('/ajax/grupos', {'accion': 'editar', 'conversacion_id': '$conv', 'nombre': nombre.trim(), 'descripcion': descripcion.trim()});
      await cargar();
      return null;
    } on ApiError catch (e) {
      return e.mensaje;
    }
  }

  /// Las herramientas del grupo: reemplaza la lista entera y el grupo recibe el aviso de lo que quedó.
  Future<String?> herramientasDelGrupo(int conv, List<String> claves) async {
    try {
      await api.post('/ajax/grupos', {
        'accion': 'herramientas',
        'conversacion_id': '$conv',
        for (var i = 0; i < claves.length; i++) 'extensiones[$i]': claves[i],
      });
      return null;
    } on ApiError catch (e) {
      return e.mensaje;
    }
  }

  /// Configura la vista restringida de mensajes de un grupo (`ajax/grupos`, `accion=visibilidad`).
  Future<(Map<String, dynamic>?, String?)> cambiarVisibilidadGrupo(
    int conv, {
    bool? vistaRestringida,
    String? aplicarATodos,
    int? usuarioId,
    bool? soloPropios,
  }) async {
    try {
      final r = await api.post('/ajax/grupos', {
        'accion': 'visibilidad',
        'conversacion_id': '$conv',
        if (vistaRestringida != null) 'vista_restringida': vistaRestringida ? '1' : '0',
        if (aplicarATodos != null && aplicarATodos.isNotEmpty) 'aplicar_a_todos': aplicarATodos,
        if (usuarioId != null && usuarioId > 0) 'usuario_id': '$usuarioId',
        if (soloPropios != null) 'solo_propios': soloPropios ? '1' : '0',
      });
      return (r, null);
    } on ApiError catch (e) {
      return (null, e.mensaje);
    }
  }

  /// Agregar o retirar a alguien de un grupo (`chat.manage_group`). Retirar cierra su período: deja de ver lo que se
  /// escriba desde entonces, como en la web.
  Future<String?> miembroDelGrupo(int conv, int usuarioId, {required bool agregar}) async {
    try {
      await api.post('/ajax/miembros', {'conversacion_id': '$conv', 'usuario_id': '$usuarioId', 'accion': agregar ? 'agregar' : 'retirar'});
      return null;
    } on ApiError catch (e) {
      return e.mensaje;
    }
  }

  /// Las personas con las que se puede abrir un chat (sin mí).
  Future<List<Map<String, dynamic>>> contactos(String busqueda) async {
    final r = await api.get('/ajax/buscar_contactos', query: {'q': busqueda.trim(), 'con_yo': '0'});
    return aListaDeMapas(r['contactos']);
  }

  /// Abre (o crea) el chat privado con alguien; con mi propio id, «Mis
  /// notas». Devuelve el chat, o el motivo si no se pudo.
  Future<(Conversacion?, String?)> iniciarCon(int usuarioId, String nombre) async {
    try {
      final r = await api.post('/ajax/buscar_contactos', {'iniciar_con': '$usuarioId'});
      final id = aInt(r['conversacion_id']);
      if (id <= 0) return (null, 'No se pudo abrir el chat.');
      await cargar();
      final c = conversaciones.where((x) => x.id == id).firstOrNull ??
          Conversacion.fromJson({'id': id, 'tipo': 'privada', 'titulo': nombre, 'otro_usuario_id': usuarioId});
      return (c, null);
    } on ApiError catch (e) {
      return (null, e.mensaje);
    }
  }

  Future<void> sondear() async {
    if (_cerrado) return;
    // El servidor falló hace poco: se espera, aunque suene un timbre. Reintentar seguido lo mantenía caído.
    if (DateTime.now().isBefore(_noAntesDe)) {
      _programar();
      return;
    }
    if (_sondeando) {
      // Un toque mientras se sondeaba: otra vuelta en cuanto termine.
      _otroSondeo = true;
      return;
    }
    _sondeando = true;
    _timer?.cancel();
    final a = abierta;
    final porToque = _toqueDelAbierto;
    _toqueDelAbierto = false;
    try {
      final r = await api.get('/ajax/poll', query: {
        'vis': '1',
        if (_hash.isNotEmpty) 'hash': _hash,
        if (a != null) 'conv': '${a.id}',
        if (a != null) 'desde': '${a.ultimoIdServidor}',
        if (a != null) 'leido': '${a.maxLeidoId}',
        // Editar mensajes (27 oct 2026): con el número de ediciones que conoce, el servidor trae lo editado.
        if (a != null) 'ed': '${a.ediciones}',
      });
      _hash = aTexto(r['hash']);
      // Alguien cambió su foto (o la de un grupo): se vuelve a pedir el mapa de fotos.
      FotosDeGente.instancia.revisarFirma(aTexto(r['fotos_firma']), api);
      // El servidor contesta: las fotos que fallaron se vuelven a pedir ya (29 oct 2026).
      CacheFotos.redOk();
      final presencia = aMapa(r['presencia']);
      if (presencia['en_linea'] is List) {
        enLinea = (presencia['en_linea'] as List).map(aInt).toSet();
      }
      if (a != null && identical(a, abierta) && aInt(r['conversacion_id']) == a.id) {
        a.alSondear(r);
        final trajo = aListaDeMapas(r['mensajes']);
        final editados = aListaDeMapas(r['editados']);
        // Quien mandó el mensaje ya no está escribiendo.
        for (final m in trajo) {
          dejoDeEscribir(a.id, aInt(m['usuario_id']));
        }
        // El timbre sonó y no hay mensajes nuevos ni ediciones: una reacción, un fijado o un borrado de otro. No por el eco de lo
        // que uno acaba de mandar.
        if (porToque && trajo.isEmpty && editados.isEmpty && !a.recienEnviado) {
          _repaso?.cancel();
          _repaso = Timer(const Duration(milliseconds: 1200), () {
            if (identical(abierta, a)) a.refrescarRecientes();
          });
        }
      }
      if (r['sin_cambios'] != true && r['conversaciones'] is List) {
        conversaciones = _lista(r['conversaciones']);
        totalNoLeidos = aInt(r['total_no_leidos']);
        _guardarLista();
        if (r['comunidades'] is List) {
          comunidades = _comunidades(r['comunidades']);
          _guardar('comunidades', r['comunidades']);
        }
        // Una mención en un comentario no trae mensaje: si la lista dice más de las que tiene el botón «@», se piden.
        if (a != null && identical(a, abierta)) {
          final c = conversaciones.where((x) => x.id == a.id).firstOrNull;
          if (c != null) a.siLaListaTraeMas(c.menciones, c.comentarios);
        }
      }
      final veniaSinRed = sinRed;
      // Volvió la señal (o nunca se fue): lo que esperaba en todas las colas offline, sale.
      if (veniaSinRed ||
          cola.pendientes.isNotEmpty ||
          (local != null &&
              (CatalogoOffline.instancia.puedeHaberPublicacionesPendientes ||
                  ColaClientesNuevosOffline.instancia.puedeHaberPendientes ||
                  ColaPedidosOffline.instancia.puedeHaberPendientes ||
                  ColaVisitasOffline.instancia.puedeHaberPendientes ||
                  ColaCobrosOffline.instancia.puedeHaberPendientes ||
                  ColaCheckinDiarioOffline.instancia.puedeHaberPendientes ||
                  ColaPredespachoOffline.instancia.puedeHaberPendientes ||
                  ColaEntregasRutaOffline.instancia.puedeHaberPendientes ||
                  ColaConteosOffline.instancia.puedeHaberPendientes))) {
        unawaited(vaciarCola());
      }
      if (veniaSinRed && miId > 0) {
        unawaited(ColaAsistencia().subir(api, miId).catchError((_) => (subidas: 0, rechazos: const <String>[])));
        unawaited(AgendaOffline.instancia.sincronizarColaPendiente(api, miId, local: local).catchError((_) => 0));
      }
      error = null;
      sinRed = false;
      _fallosServidor = 0;
    } on ApiError catch (e) {
      error = e.sinRed ? e.avisoCorto : e.mensaje;
      sinRed = e.sinRed;
      if (e.status >= 500) {
        _fallosServidor++;
        _noAntesDe = DateTime.now().add(esperaTrasFallos(_fallosServidor)!);
      }
    } finally {
      _sondeando = false;
      _avisar();
      if (_otroSondeo) {
        _otroSondeo = false;
        scheduleMicrotask(sondear);
      } else {
        _programar();
      }
    }
  }

  /// Los chats abiertos uno encima de otro (un chat abierto desde una ficha de otro, «Escribirle»): al cerrar el de
  /// arriba, el de debajo vuelve a ser el del sondeo, y se pone al día de lo que llegó mientras tanto.
  final _abiertos = <ConversacionEstado>[];

  /// Al abrir un chat: pasa a ser el del sondeo.
  void abrir(ConversacionEstado c) {
    _abiertos
      ..remove(c)
      ..add(c);
    abierta = c;
    _programar();
    // Su aviso de la bandeja ya no hace falta, ni avisar de él mientras se mira.
    AvisosPush.instancia.convAbierta = c.id;
    AvisosPush.instancia.quitarAvisoDe(c.id);
  }

  void cerrar(ConversacionEstado c) {
    _abiertos.remove(c);
    if (identical(abierta, c)) {
      abierta = _abiertos.isEmpty ? null : _abiertos.last;
      abierta?.refrescarRecientes();
      AvisosPush.instancia.convAbierta = abierta?.id ?? 0;
    }
    // Lo leído en el chat se ve ya en la lista.
    sondear();
    unawaited(_seguirDeFondo(c));
  }

  /// Lo que el chat dejó por subir pasa a la cola y sale de fondo (18 nov 2026, [ConversacionEstado.pasarALaCola]).
  Future<void> _seguirDeFondo(ConversacionEstado c) async {
    final n = await c.pasarALaCola();
    if (n > 0 && !_cerrado) await vaciarCola();
  }

  /// Un sondeo enseguida, juntando los timbres que lleguen seguidos.
  void _sondearPronto() {
    _junta?.cancel();
    _junta = Timer(juntar, sondear);
  }

  void _alToque(Toque t) {
    if (t.evento == _evUbicacion) {
      // Una ubicación en tiempo real se movió: el chat abierto la pone al día con lo que trae el timbre, sin sondear.
      if (abierta != null && abierta!.id == t.conv) abierta!.alMoverseUbicacion(aInt(t.datos['m']), aTexto(t.datos['contenido']));
      return;
    }
    if (t.evento == _evLeido) {
      // Leyeron mensajes míos: los vistos azules, solo del chat abierto y a la vista.
      if (_enPrimerPlano && abierta != null && abierta!.id == t.conv) _sondearPronto();
      return;
    }
    if (t.evento == _evComent) {
      // Comentario en la conversación de una ficha: lo repasa quien la tenga en pantalla, y el sondeo trae el «@» de
      // una mención.
      Ritmo.instancia.comento(aTexto(t.datos['t']), aInt(t.datos['id']));
      _sondearPronto();
      return;
    }
    switch (t.evento) {
      case 'chat':
        // Lo que el sondeo no trae (reacciones, fijados y borrados en mensajes ya pintados) se repasa solo si el
        // sondeo vuelve sin mensajes nuevos (`sondear`).
        if (abierta != null && abierta!.id == t.conv) _toqueDelAbierto = true;
        _sondearPronto();
      case 'efecto':
        // Tocaron un emoji grande en el privado abierto: aquí se ve el mismo efecto.
        if (abierta != null && abierta!.id == t.conv) {
          abierta!.alRecibirEfecto(aInt(t.datos['m']), aInt(t.datos['t']));
        }
      case 'escribiendo':
        final nombre = aTexto(t.datos['n']).trim();
        final usuario = aInt(t.datos['u']);
        if (t.conv > 0 && nombre.isNotEmpty && usuario != miId) {
          (_escribiendo[t.conv] ??= {})[usuario] = (nombre, DateTime.now().add(const Duration(seconds: 6)));
          _avisar();
          _relojDeEscribiendo();
        }
    }
  }

  void _programar() {
    _timer?.cancel();
    if (!_enPrimerPlano || _cerrado) return;
    var cuando = intervalo;
    final resto = _noAntesDe.difference(DateTime.now());
    if (resto > cuando) cuando = resto;
    _timer = Timer(cuando, sondear);
  }

  /// Reacciona al instante (< 0.3 s) cuando Android detecta que regresó una ráfaga de señal (`false → true`),
  /// anulando cualquier backoff pendiente y vaciando todas las colas sin esperar al reloj de sondeo.
  void _alCambiarConexionRed() {
    if (_cerrado) return;
    final actual = RedTelefono.instancia.conectadoActual.value;
    final volvioRed = actual == true && (_conectadoPrevio == false || sinRed || _fallosServidor > 0);
    _conectadoPrevio = actual;
    if (!volvioRed) return;
    _fallosServidor = 0;
    _noAntesDe = DateTime(2000);
    _debounceRed?.cancel();
    _debounceRed = Timer(const Duration(milliseconds: 250), () {
      if (_cerrado) return;
      _tr?.arrancar();
      unawaited(vaciarCola());
      if (observarCicloDeVida && miId > 0) {
        unawaited(ColaAsistencia().subir(api, miId));
      }
      if (_enPrimerPlano) sondear();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _enPrimerPlano = true;
        Ritmo.instancia.primerPlano = true;
        _tr?.arrancar();
        sondear();
        vaciarCola();
        // La ubicación en tiempo real que Android no dejó encender de fondo (14 nov 2026) se enciende ahora, a la vista; y la hora
        // del servidor, al día por si mientras tanto se movió el reloj del teléfono.
        unawaited(HoraServidor.rehacer());
        unawaited(CompartirUbicacion.instancia.retomar());
      case AppLifecycleState.inactive:
        // Un momento tapada (la cortina de avisos, un diálogo del sistema): sigue escuchando. Antes se cortaba el
        // tiempo real y, al volver, el primer mensaje esperaba al siguiente sondeo.
        break;
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _enPrimerPlano = false;
        Ritmo.instancia.primerPlano = false;
        _timer?.cancel();
        _junta?.cancel();
        _tr?.parar();
    }
  }

  /// Manda lo que espera en la cola y avisa al chat abierto de cada uno.
  Future<void> vaciarCola() async {
    final hayCatalogo = local != null && CatalogoOffline.instancia.puedeHaberPublicacionesPendientes;
    final hayClientesNuevos = local != null &&
        miId > 0 &&
        (ColaClientesNuevosOffline.instancia.puedeHaberPendientes ||
            await local!.leer(ColaClientesNuevosOffline.claveBandera(miId)) == '1');
    final hayPedidos = local != null &&
        miId > 0 &&
        (ColaPedidosOffline.instancia.puedeHaberPendientes ||
            await local!.leer(ColaPedidosOffline.claveBandera(miId)) == '1');
    final hayVisitas = local != null &&
        miId > 0 &&
        (ColaVisitasOffline.instancia.puedeHaberPendientes ||
            await local!.leer(ColaVisitasOffline.claveBandera(miId)) == '1');
    final hayCobros = local != null &&
        miId > 0 &&
        (ColaCobrosOffline.instancia.puedeHaberPendientes ||
            await local!.leer(ColaCobrosOffline.claveBandera(miId)) == '1');
    final hayCheckinDiario = local != null &&
        miId > 0 &&
        (ColaCheckinDiarioOffline.instancia.puedeHaberPendientes ||
            await local!.leer(ColaCheckinDiarioOffline.claveBandera(miId)) == '1');
    final hayPredespacho = local != null &&
        miId > 0 &&
        (ColaPredespachoOffline.instancia.puedeHaberPendientes ||
            await local!.leer(ColaPredespachoOffline.claveBandera(miId)) == '1');
    final hayEntregasRuta = local != null &&
        miId > 0 &&
        (ColaEntregasRutaOffline.instancia.puedeHaberPendientes ||
            await local!.leer(ColaEntregasRutaOffline.claveBandera(miId)) == '1');
    final hayConteos = local != null &&
        miId > 0 &&
        (ColaConteosOffline.instancia.puedeHaberPendientes ||
            ((await local!.leer('u${miId}_conteos_offline_cola'))?.isNotEmpty ?? false));
    final hayAgenda = local != null &&
        miId > 0 &&
        await local!.leer('u_${miId}_hay_cola_agenda') == '1';
    if (cola.pendientes.isEmpty &&
        !hayCatalogo &&
        !hayClientesNuevos &&
        !hayPedidos &&
        !hayVisitas &&
        !hayCobros &&
        !hayCheckinDiario &&
        !hayPredespacho &&
        !hayEntregasRuta &&
        !hayConteos &&
        !hayAgenda) {
      return;
    }
    var alguno = false;
    if (cola.pendientes.isNotEmpty) {
      await cola.vaciar(
        alEnviar: (p, real) {
          alguno = true;
          final a = abierta;
          if (a != null && a.id == p.conv) a.confirmarPendiente(p.clienteUuid, real);
        },
        alRechazar: (p, error) {
          final a = abierta;
          if (a != null && a.id == p.conv) a.rechazarPendiente(p.clienteUuid, error);
        },
      );
    }
    if (hayCatalogo) {
      final publicados = await CatalogoOffline.instancia.vaciarPublicaciones(api, local, miId);
      if (publicados > 0) alguno = true;
    }
    // 1º Clientes nuevos creados offline: asignan su `id` real en servidor y lo propagan a Pedidos y Visitas en cola.
    if (hayClientesNuevos) {
      final clientesSubidos = await ColaClientesNuevosOffline.instancia.sincronizar(api, miId, local: local);
      if (clientesSubidos > 0) alguno = true;
    }
    // 2º Pedidos/cotizaciones offline: así, si pertenecen a una visita del mismo cliente que también quedó en cola,
    // al evaluarla justo después el servidor los sella y asocia automáticamente (`PedidoDeVisita::sellar`).
    if (hayPedidos) {
      final enviados = await ColaPedidosOffline.instancia.sincronizar(api, miId, local: local);
      if (enviados > 0) alguno = true;
    }
    // 3º Visitas comerciales y resto de colas operativas.
    if (hayVisitas) {
      final subidas = await ColaVisitasOffline.instancia.sincronizar(api, miId, local: local);
      if (subidas > 0) alguno = true;
    }
    if (hayCobros) {
      final cobrosSubidos = await ColaCobrosOffline.instancia.sincronizar(api, miId, local: local);
      if (cobrosSubidos > 0) alguno = true;
    }
    if (hayCheckinDiario) {
      final cdSubidos = await ColaCheckinDiarioOffline.instancia.sincronizar(api, miId, local: local);
      if (cdSubidos > 0) alguno = true;
    }
    if (hayPredespacho) {
      final preSubidos = await ColaPredespachoOffline.instancia.sincronizar(api, miId, local: local);
      if (preSubidos > 0) alguno = true;
    }
    if (hayEntregasRuta) {
      final rutSubidos = await ColaEntregasRutaOffline.instancia.sincronizar(api, miId, local: local);
      if (rutSubidos > 0) alguno = true;
    }
    if (hayConteos) {
      final conteosSubidos = await ColaConteosOffline.instancia.sincronizar(api, miId, local: local);
      if (conteosSubidos > 0) alguno = true;
    }
    if (hayAgenda) {
      final agendaSubidas = await AgendaOffline.instancia.sincronizarColaPendiente(api, miId, local: local);
      if (agendaSubidas > 0) alguno = true;
    }
    if (alguno) sondear();
  }

  Future<dynamic> _leerGuardado(String que) async {
    final crudo = await local?.leer('u${miId}_$que');
    if (crudo == null) return null;
    try {
      return jsonDecode(crudo);
    } catch (_) {
      return null;
    }
  }

  void _guardar(String que, dynamic datos) {
    local?.guardar('u${miId}_$que', jsonEncode(datos));
  }

  void _guardarLista() => _guardar('lista', conversaciones.map((c) => c.toJson()).toList());

  List<Conversacion> _lista(dynamic v) => aListaDeMapas(v).map(Conversacion.fromJson).toList();

  List<Carpeta> _carpetas(dynamic v) => aListaDeMapas(v).map(Carpeta.fromJson).toList()..sort((a, b) => a.orden.compareTo(b.orden));

  List<Comunidad> _comunidades(dynamic v) => aListaDeMapas(v).map(Comunidad.fromJson).toList()
    ..sort((a, b) {
      final o = a.orden.compareTo(b.orden);
      if (o != 0) return o;
      return a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase());
    });

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  @override
  void dispose() {
    _cerrado = true;
    _timer?.cancel();
    _debounceRed?.cancel();
    _repaso?.cancel();
    _relojEscribiendo?.cancel();
    _junta?.cancel();
    _toques?.cancel();
    _tr?.cerrar();
    if (_escucharRed) {
      RedTelefono.instancia.conectadoActual.removeListener(_alCambiarConexionRed);
    }
    if (observarCicloDeVida) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }
}
