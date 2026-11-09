import 'dart:async';

import 'package:flutter/foundation.dart';

// El ritmo de lo que la app le pide al servidor (app 0.9.31, 9 nov 2026, pedido de Marcos): el servidor se cayó de 13:45 a
// 14:09 y el sondeo del chat era cerca del 40 % de lo que recibía. Con el tiempo real (Ably) conectado, los timbres
// avisan al instante y los repasos fijos se espacian; con la app en segundo plano no se pide nada (los avisos van por
// FCM). Lo pone al día `ChatsEstado`, que es quien escucha a Ably y el ciclo de vida de la app; lo leen los repasos de
// los comentarios, la campana, las fichas de negociación y Asistencias.

class Ritmo {
  Ritmo._();

  static final instancia = Ritmo._();

  /// Ably está conectado: lo que cambia se avisa por su timbre.
  bool tiempoReal = false;

  /// La app está a la vista.
  bool primerPlano = true;

  final _comentarios = StreamController<({String tipo, int id})>.broadcast();

  /// El timbre `coment` {t, id}: comentario nuevo en la conversación de la ficha de ese documento.
  Stream<({String tipo, int id})> get comentarios => _comentarios.stream;

  void comento(String tipo, int id) {
    if (tipo.isNotEmpty && id > 0) _comentarios.add((tipo: tipo, id: id));
  }

  /// Cada cuánto repasar algo que con el timbre no hace falta mirar tan seguido: [conTimbre] con Ably, [sinTimbre] sin él.
  Duration cada(Duration conTimbre, Duration sinTimbre) => tiempoReal ? conTimbre : sinTimbre;

  /// Si ahora toca pedir: solo con la app a la vista.
  bool get puedePedir => primerPlano;

  @visibleForTesting
  void reiniciar() {
    tiempoReal = false;
    primerPlano = true;
  }
}

/// Lo que se espera después de que el servidor falle (5xx, 508) al sondear: 10, 20, 40 s y después cada minuto.
/// Reintentar seguido lo mantenía caído. Null si no ha fallado.
Duration? esperaTrasFallos(int fallos) {
  if (fallos <= 0) return null;
  const pasos = [10, 20, 40];
  return Duration(seconds: fallos <= pasos.length ? pasos[fallos - 1] : 60);
}
