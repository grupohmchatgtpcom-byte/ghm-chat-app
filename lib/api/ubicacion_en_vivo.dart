import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../config.dart';
import '../modelos/ubicacion.dart';
import '../modelos/util.dart';
import 'api.dart';
import 'cliente_http.dart';
import 'hora_servidor.dart';

/// Una ubicación en tiempo real que tiene ESTE teléfono, como la cuenta el servicio de Android.
class Compartida {
  const Compartida({
    required this.mensajeId,
    required this.conv,
    required this.chat,
    required this.usuario,
    required this.restante,
    this.porDetener = false,
  });

  /// Lo que devuelve `activas` del canal: `{mensaje, conv, titulo, usuario, restante, detener}` (ms).
  factory Compartida.deNativo(Map<dynamic, dynamic> m) => Compartida(
        mensajeId: aInt(m['mensaje']),
        conv: aInt(m['conv']),
        chat: aTexto(m['titulo']),
        usuario: aInt(m['usuario']),
        restante: Duration(milliseconds: aInt(m['restante'])),
        porDetener: aBool(m['detener']),
      );

  final int mensajeId;
  final int conv;

  /// El nombre del chat: el aviso fijo dice «con Ventas Maturín».
  final String chat;

  /// La cuenta con que se mandó (la del Admin, o la de otro si había entrado en ella): al cerrar sesión, o al salir de esa
  /// cuenta, se detiene con SU token.
  final int usuario;

  /// Lo que le quedaba cuando se preguntó.
  final Duration restante;

  /// Ya no se mueve: se pidió detenerla («Detener» del aviso, o sin permiso de ubicación) y el servidor todavía no lo contestó
  /// (sin red, o el anti-bots). El servicio reintenta su `detener`.
  final bool porDetener;
}

/// Lo que contestó «Detener»: el contenido nuevo del mensaje (ya detenida) o por qué no se pudo.
typedef ResultadoDetener = ({String? contenido, String? error});

/// Lo que se le pasa al servicio al empezar: el mensaje, su chat y lo que le queda según el servidor.
typedef NuevaCompartida = ({int mensaje, int conv, String titulo, Duration restante});

/// El servicio de Android que mueve la ubicación en tiempo real (`UbicacionVivoService`), detrás de una interfaz: las pruebas
/// ponen uno falso.
abstract class MotorUbicacionEnVivo {
  /// Suma [mensajes] a los que ya mueve, con la cuenta [usuario] y su [token], y lo enciende. [clave] es el `cliente_uuid` del
  /// envío: deja de esperarlo ([esperar]). False si no quedó guardado, o si «Detener» del aviso lo anuló mientras iba camino del
  /// servidor.
  Future<bool> iniciar({
    required String url,
    required String token,
    required String version,
    required String agente,
    required int usuario,
    required List<NuevaCompartida> mensajes,
    String clave = '',
  });

  /// La que se acaba de mandar y todavía va camino del servidor ([clave], su `cliente_uuid`): lo enciende ya, con la app a la
  /// vista, para que un reintento que llegue con la app atrás no necesite encenderlo de fondo. False si Android no lo dejó.
  Future<bool> esperar({required String clave, required int conv, required String titulo});

  /// Ya no se espera esa (llegó y la tiene [iniciar], no llegó, o el servidor la rechazó).
  Future<void> quitarEspera(String clave);

  /// Deja de mover ese mensaje (ya se detuvo en el servidor). Sin ninguno, se apaga.
  Future<void> quitar(int mensajeId);

  /// Todo fuera y apagado, sin avisar al servidor.
  Future<void> parar();

  /// Lo que tiene ahora (también lo que solo espera su `detener`). Con [arrancar] (la app a la vista) lo enciende, aunque ya
  /// corra: así Android le da la ubicación «mientras se usa» si no la tenía.
  Future<List<Compartida>> activas({bool arrancar = false});
}

/// El de verdad: el canal `ghm.chat/ubicacion_vivo` de `MainActivity`. Fuera de Android (o en las pruebas, sin el canal) no
/// hace nada: ni enciende ni tiene nada que mover.
class MotorDelTelefono implements MotorUbicacionEnVivo {
  const MotorDelTelefono();

  static const _canal = MethodChannel('ghm.chat/ubicacion_vivo');

  @override
  Future<bool> iniciar({
    required String url,
    required String token,
    required String version,
    required String agente,
    required int usuario,
    required List<NuevaCompartida> mensajes,
    String clave = '',
  }) async {
    try {
      return await _canal.invokeMethod<bool>('iniciar', {
            'url': url,
            'token': token,
            'version': version,
            'agente': agente,
            'usuario': usuario,
            'mensajes': [
              for (final m in mensajes) {'mensaje': m.mensaje, 'conv': m.conv, 'titulo': m.titulo, 'restante': m.restante.inMilliseconds},
            ],
            'clave': clave,
          }) ??
          false;
    } catch (e) {
      debugPrint('Ubicación en tiempo real: no se pudo encender el servicio: $e');
      return false;
    }
  }

  @override
  Future<bool> esperar({required String clave, required int conv, required String titulo}) async {
    try {
      return await _canal.invokeMethod<bool>('esperar', {'clave': clave, 'conv': conv, 'titulo': titulo}) ?? false;
    } catch (_) {
      // Sin el servicio: lo enciende `iniciar` al llegar.
      return false;
    }
  }

  @override
  Future<void> quitarEspera(String clave) async {
    try {
      await _canal.invokeMethod<void>('quitarEspera', {'clave': clave});
    } catch (_) {
      // Sin el servicio no hay nada que esperar.
    }
  }

  @override
  Future<void> quitar(int mensajeId) async {
    try {
      await _canal.invokeMethod<void>('quitar', {'mensaje': mensajeId});
    } catch (_) {
      // Sin el servicio no hay nada que quitar.
    }
  }

  @override
  Future<void> parar() async {
    try {
      await _canal.invokeMethod<void>('parar');
    } catch (_) {
      // Sin el servicio no hay nada que parar.
    }
  }

  @override
  Future<List<Compartida>> activas({bool arrancar = false}) async {
    try {
      final r = await _canal.invokeListMethod<Object?>('activas', {'arrancar': arrancar});
      return [for (final x in r ?? const <Object?>[]) if (x is Map) Compartida.deNativo(x)];
    } catch (_) {
      return const [];
    }
  }
}

/// La ubicación en tiempo real (14 nov 2026, como Telegram), desde la app: la fachada del servicio de Android
/// (`UbicacionVivoService`), que es quien manda por dónde va (`POST ajax/ubicacion`, `accion=mover`) y sigue con la app cerrada
/// (deslizada fuera de Recientes o cerrada por Android), con su aviso fijo y su «Detener», y tras reiniciar el teléfono. Hasta
/// la revisión del 14 nov 2026 los puntos salían de aquí, con el GPS de Flutter, y todo moría con la app: el mensaje se quedaba
/// «en vivo» y quieto hasta su hora. Desde Flutter ya no sale ningún punto.
///
/// [esperar] lo enciende al mandarla (con la app a la vista); [empezar] le pasa el mensaje recién llegado y lo que le queda
/// según el SERVIDOR; [detener] la detiene en el servidor y luego en el servicio; [retomar] lee del servicio lo que tiene. Al
/// cerrar sesión (y al salir de la cuenta de otro), `AppEstado` la detiene con [detenerDe] y apaga el servicio con [parar].
class CompartirUbicacion extends ChangeNotifier {
  CompartirUbicacion({MotorUbicacionEnVivo? motor}) : motor = motor ?? const MotorDelTelefono();

  static CompartirUbicacion instancia = CompartirUbicacion();

  final MotorUbicacionEnVivo motor;
  List<Compartida> _todas = const [];

  /// Lo último que contestó el servidor al detener cada mensaje: la burbuja propia queda terminada sin esperar al sondeo.
  final Map<int, String> _contenidos = {};
  bool _cerrado = false;

  /// Lo que mueve el servicio, como se leyó la última vez (sin lo que solo espera su `detener`).
  List<Compartida> get activas => [for (final c in _todas) if (!c.porDetener) c];

  /// Lo que el servicio ya no mueve y todavía intenta detener en el servidor.
  List<Compartida> get porDetener => [for (final c in _todas) if (c.porDetener) c];

  bool compartiendo(int mensajeId) => _todas.any((c) => c.mensajeId == mensajeId && !c.porDetener);

  /// El contenido más nuevo que contestó el servidor para ese mensaje (null si no hay).
  String? contenidoDe(int mensajeId) => _contenidos[mensajeId];

  /// Al abrir la app, o al volver a ella: lo que tiene el servicio, que siguió solo con la app cerrada, y que se encienda con la
  /// app a la vista (si Android no lo dejó de fondo, o no le daba la ubicación, ahora sí; sin permiso de ubicación, las detiene).
  Future<void> retomar() => _releer(arrancar: true);

  /// Al mandar una en tiempo real, antes de que llegue al servidor: el servicio se enciende ya, con la app a la vista ([clave] es
  /// el `cliente_uuid` del envío). Así, si el envío se reintenta sin red y llega con la app atrás, ya corre (Android no deja
  /// encenderlo de fondo).
  Future<bool> esperar(String clave, {required int conv, required String chat}) =>
      motor.esperar(clave: clave, conv: conv, titulo: chat);

  /// El envío de [clave] terminó (llegó y ya lo tiene el servicio, no llegó, o el servidor lo rechazó): no se espera más.
  Future<void> soltarEspera(String clave) => motor.quitarEspera(clave);

  /// Empieza a mover [mensajeId], recién mandado: [datos] es su contenido como lo guardó el servidor (con su `hasta`), y
  /// [repetido] dice si el servidor ya lo tenía (un reintento con la misma clave). El servicio la mueve con [token], el de la
  /// sesión con que SALIÓ el envío (revisión del 14 nov 2026: antes se tomaba el de ese momento, y un reintento que llegaba
  /// después de cambiar de cuenta, o de cerrar sesión, quedaba con el de otra), y se queda con él: si luego se cambia de cuenta
  /// (el Admin que entra en la de otro, `Suplantacion`), sigue moviéndola con el suyo, porque es la ubicación de quien la mandó.
  /// [clave] es su `cliente_uuid`. Null si empezó, o si ya no queda nada que mover; si no, por qué.
  Future<String?> empezar({
    required String token,
    required int miId,
    required int conv,
    required int mensajeId,
    required String chat,
    required DatosUbicacion datos,
    required int minutos,
    bool repetido = false,
    String clave = '',
  }) async {
    if (token.isEmpty) return 'No se pudo compartir la ubicación en tiempo real: vuelve a abrir el chat.';
    final restante = restanteAlEmpezar(datos, minutos: minutos, repetido: repetido);
    // Un reintento que llegó cuando ya había vencido (o detenida): no queda nada que mover.
    if (restante <= Duration.zero) return null;
    final ok = await motor.iniciar(
      url: '$apiBase/ajax/ubicacion',
      token: token,
      version: versionApp,
      agente: agenteHttp(),
      usuario: miId,
      mensajes: [(mensaje: mensajeId, conv: conv, titulo: chat, restante: restante)],
      clave: clave,
    );
    await _releer();
    return ok ? null : 'Este teléfono no dejó compartir la ubicación en tiempo real.';
  }

  /// «Detener» de la burbuja: `accion=detener` en el servidor y, luego, que el servicio deje de moverla. Se manda aunque este
  /// teléfono ya no la tenga en su lista (se reinstaló la app, o venció aquí antes que allá): quien manda es el servidor. Con
  /// [token], con ese (el de la sesión con que se mandó) y no con el de ahora.
  Future<ResultadoDetener> detener(int mensajeId, {Api? api, String? token}) async {
    if (api == null) return (contenido: null, error: 'No se pudo detener: vuelve a abrir el chat.');
    final campos = {'accion': 'detener', 'id': '$mensajeId'};
    try {
      final r = token == null ? await api.post('/ajax/ubicacion', campos) : await api.postCon(token, '/ajax/ubicacion', campos);
      final contenido = aMapa(r['mensaje'])['contenido'];
      if (contenido != null) _contenidos[mensajeId] = aTexto(contenido);
      await _quitar(mensajeId);
      return (contenido: contenido == null ? null : aTexto(contenido), error: null);
    } on ApiError catch (e) {
      if (_terminada(e)) {
        await _quitar(mensajeId);
        return (contenido: null, error: null);
      }
      // Sin red sigue moviéndose: no se detuvo.
      return (contenido: null, error: e.sinRed ? '${e.avisoCorto}: no se pudo detener. Inténtalo de nuevo.' : e.mensaje);
    }
  }

  /// Al cerrar sesión, o al salir de la cuenta de otro: detiene en el servidor, con [api] (su token todavía vale), cada una que
  /// tiene este teléfono de la cuenta [usuarioId] (0: todas), también las que solo esperaban su `detener`, y las quita del
  /// servicio. Sin red, como mucho [espera]: la sesión se cierra igual, y en el servidor se queda hasta su hora.
  Future<void> detenerDe(Api api, {required int usuarioId, Duration espera = const Duration(seconds: 8)}) async {
    final suyas = (await motor.activas()).where((c) => usuarioId <= 0 || c.usuario <= 0 || c.usuario == usuarioId).toList();
    if (suyas.isEmpty) return;
    try {
      await Future.wait([for (final c in suyas) detener(c.mensajeId, api: api)]).timeout(espera);
    } catch (_) {
      // Sin red (o se agotó la espera): se sale igual.
    }
  }

  /// Todo fuera, sin avisar al servidor: el servicio se apaga (al salir de la sesión).
  Future<void> parar() async {
    await motor.parar();
    _todas = const [];
    _avisar();
  }

  /// El servidor dice que ya no se puede mover: terminó (409), no es mía (403), ya no existe (404) o la sesión se perdió.
  static bool _terminada(ApiError e) =>
      e.status == 409 || e.status == 403 || e.status == 404 || e.sesionPerdida || aBool(e.cuerpo?['terminada']);

  Future<void> _quitar(int mensajeId) async {
    await motor.quitar(mensajeId);
    await _releer();
  }

  Future<void> _releer({bool arrancar = false}) async {
    _todas = List.unmodifiable(await motor.activas(arrancar: arrancar));
    _avisar();
  }

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  @override
  void dispose() {
    _cerrado = true;
    super.dispose();
  }
}

/// Lo que le queda a una ubicación en tiempo real según el SERVIDOR (14 nov 2026), para que el servicio la cuente desde ahora
/// con el reloj del arranque del teléfono, que nadie mueve: así no importa que el reloj del teléfono vaya adelantado o atrasado.
/// Recién guardada es lo pedido: el servidor puso su `hasta` = su hora + los minutos, y `actualizada` = su hora. Un reintento
/// que ya estaba guardado ([repetido]) trae el `hasta` de entonces: le queda ese `hasta` menos la hora del servidor
/// ([HoraServidor], el desfase del arranque); sin ella todavía, lo de entonces (el servidor dirá con su 409 cuándo terminó:
/// mejor de más que cortarla antes). Nunca más de lo pedido; detenida, nada.
@visibleForTesting
Duration restanteAlEmpezar(DatosUbicacion d, {required int minutos, bool repetido = false}) {
  if (!d.vivo || d.detenida) return Duration.zero;
  var tope = Duration(minutes: minutos);
  final hasta = d.hasta;
  if (hasta == null) return tope;
  final desde = d.actualizada;
  if (desde != null && hasta.difference(desde) < tope) tope = hasta.difference(desde);
  final queda = (repetido || desde == null) && HoraServidor.conocida ? hasta.difference(HoraServidor.ahora()) : tope;
  if (queda <= Duration.zero) return Duration.zero;
  return queda > tope ? tope : queda;
}
