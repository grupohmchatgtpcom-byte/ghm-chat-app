import 'package:chat_ghm/api/ubicacion_en_vivo.dart';

/// El servicio de Android de mentira (14 nov 2026): apunta lo que se le pide y lleva su lista, como `UbicacionVivoService`.
/// Nunca manda nada al servidor: eso es justo lo que se prueba (desde Flutter no sale ningún punto).
class MotorFalso implements MotorUbicacionEnVivo {
  /// Lo que se le pidió, en orden: `esperar <clave>`, `iniciar 61`, `quitarEspera <clave>`, `quitar 61`, `parar`, `activas`,
  /// `activas y arrancar`.
  final llamadas = <String>[];

  /// Cada `iniciar`, con lo que se le pasó.
  final iniciados = <({String url, String token, String version, String agente, int usuario, List<NuevaCompartida> mensajes, String clave})>[];

  /// Lo que «tiene» ahora (también lo que solo espera su `detener`).
  final lista = <Compartida>[];

  /// Las que van camino del servidor (`esperar`), por su clave.
  final esperas = <String>{};

  /// Las que «Detener» del aviso anuló mientras iban camino del servidor: `iniciar` dice que no.
  final canceladas = <String>{};

  /// False: Android no deja encenderlo.
  bool deja = true;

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
    llamadas.add('iniciar ${mensajes.map((m) => m.mensaje).join(',')}');
    iniciados.add((url: url, token: token, version: version, agente: agente, usuario: usuario, mensajes: mensajes, clave: clave));
    esperas.remove(clave);
    if (canceladas.remove(clave)) return false;
    if (!deja) return false;
    for (final m in mensajes) {
      lista
        ..removeWhere((c) => c.mensajeId == m.mensaje)
        ..add(Compartida(mensajeId: m.mensaje, conv: m.conv, chat: m.titulo, usuario: usuario, restante: m.restante));
    }
    return true;
  }

  @override
  Future<bool> esperar({required String clave, required int conv, required String titulo}) async {
    llamadas.add('esperar $clave');
    esperas.add(clave);
    return deja;
  }

  @override
  Future<void> quitarEspera(String clave) async {
    llamadas.add('quitarEspera $clave');
    esperas.remove(clave);
    canceladas.remove(clave);
  }

  @override
  Future<void> quitar(int mensajeId) async {
    llamadas.add('quitar $mensajeId');
    lista.removeWhere((c) => c.mensajeId == mensajeId);
  }

  @override
  Future<void> parar() async {
    llamadas.add('parar');
    lista.clear();
    esperas.clear();
    canceladas.clear();
  }

  @override
  Future<List<Compartida>> activas({bool arrancar = false}) async {
    llamadas.add(arrancar ? 'activas y arrancar' : 'activas');
    return List.of(lista);
  }

  /// Lo que no es ni `activas` ni `esperar`/`quitarEspera`: lo que de verdad cambia en el servicio.
  List<String> get cambios => [for (final l in llamadas) if (!l.startsWith('activas') && !l.startsWith('esperar') && !l.startsWith('quitarEspera')) l];
}
