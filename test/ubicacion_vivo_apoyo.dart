import 'package:chat_ghm/api/ubicacion_en_vivo.dart';

/// El servicio de Android de mentira (14 nov 2026): apunta lo que se le pide y lleva su lista, como `UbicacionVivoService`.
/// Nunca manda nada al servidor: eso es justo lo que se prueba (desde Flutter no sale ningún punto).
class MotorFalso implements MotorUbicacionEnVivo {
  /// Lo que se le pidió, en orden: `iniciar 61`, `quitar 61`, `parar`, `activas`, `activas y arrancar`.
  final llamadas = <String>[];

  /// Cada `iniciar`, con lo que se le pasó.
  final iniciados = <({String url, String token, String version, String agente, int usuario, List<NuevaCompartida> mensajes})>[];

  /// Lo que «mueve» ahora.
  final lista = <Compartida>[];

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
  }) async {
    llamadas.add('iniciar ${mensajes.map((m) => m.mensaje).join(',')}');
    iniciados.add((url: url, token: token, version: version, agente: agente, usuario: usuario, mensajes: mensajes));
    if (!deja) return false;
    for (final m in mensajes) {
      lista
        ..removeWhere((c) => c.mensajeId == m.mensaje)
        ..add(Compartida(mensajeId: m.mensaje, conv: m.conv, chat: m.titulo, usuario: usuario, restante: m.restante));
    }
    return true;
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
  }

  @override
  Future<List<Compartida>> activas({bool arrancar = false}) async {
    llamadas.add(arrancar ? 'activas y arrancar' : 'activas');
    return List.of(lista);
  }
}
