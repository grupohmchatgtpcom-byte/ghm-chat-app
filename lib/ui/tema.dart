import 'package:flutter/material.dart';

/// El azul de la PWA del chat (`theme_color` del manifiesto en
/// `ChatController`): la app y la web se ven de la misma marca.
const azulGhm = Color(0xFF00286A);

/// El azul de los no leídos (la suma de las carpetas en la web).
const azulNoLeidos = Color(0xFF2563EB);

/// Fondo de la conversación y burbujas, como el chat web.
const fondoChat = Color(0xFFEFF3F8);
const burbujaMia = Color(0xFFDCEBFF);
const burbujaOtro = Colors.white;

ThemeData temaGhm() {
  final esquema = ColorScheme.fromSeed(seedColor: azulGhm, primary: azulGhm);
  return ThemeData(
    useMaterial3: true,
    colorScheme: esquema,
    appBarTheme: const AppBarTheme(
      backgroundColor: azulGhm,
      foregroundColor: Colors.white,
      elevation: 0,
    ),
    scaffoldBackgroundColor: Colors.white,
  );
}
