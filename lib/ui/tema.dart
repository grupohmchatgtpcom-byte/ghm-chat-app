import 'package:flutter/material.dart';

// El aspecto de la PWA del chat (22 oct 2026, Marcos: «el aspecto quiero que sea más como el que teníamos en la
// PWA»). Los valores salen MEDIDOS de la web en un teléfono (`getComputedStyle` en 412 px): si allí cambian, se
// cambian aquí. La letra es la misma de la web, Inter (`assets/fuentes`).

/// El azul de la marca (`theme_color` del manifiesto de la PWA).
const azulGhm = Color(0xFF00286A);

/// El azul de los botones y de lo activo (enviar, la pestaña elegida).
const azulPrimario = Color(0xFF2563EB);

/// El del botón flotante (✏️) y los números de no leídos.
const azulFuerte = Color(0xFF1D4ED8);

/// El azul de los no leídos (la suma de las carpetas en la web).
const azulNoLeidos = azulFuerte;

/// La pastilla elegida («Todas»): degradado de 135°.
const pastillaInicio = Color(0xFF0284C7);
const pastillaFin = Color(0xFF0369A1);

/// Tintas.
const tinta = Color(0xFF0F172A);
const tinta2 = Color(0xFF1E293B);
const gris = Color(0xFF64748B);
const gris2 = Color(0xFF94A3B8);
const borde = Color(0xFFE2E8F0);
const superficie = Color(0xFFF8FAFC);
const verdeEnLinea = Color(0xFF22C55E);

/// La conversación: el beige de la web con su dibujo de repuestos y marcas encima (`fondo_chat.png`).
const fondoChat = Color(0xFFEFEAE2);
const burbujaMia = Color(0xFFDBEAFE);
const bordeBurbujaMia = Color(0xFFBAE6FD);
const burbujaOtro = Colors.white;

/// Las palomitas de leído (✓✓) sobre la burbuja azul.
const checkLeido = Color(0xFF3B82F6);

/// Las menciones sin ver (24 oct 2026, la «@» naranja de la web: `.chat-badge-mencion` y el botón «@» del chat).
const naranjaMencion = Color(0xFFF97316);
const naranjaMencionBorde = Color(0xFFEA580C);
const naranjaMencionNumero = Color(0xFFC2410C);

/// El color del nombre de cada persona en las burbujas: los siete de Telegram (`colorDeNombre` de la web), fijos
/// por usuario.
const _coloresNombre = [
  Color(0xFFCC5049), Color(0xFFD67722), Color(0xFF955CDB), Color(0xFF40A920), Color(0xFF309EBA), Color(0xFF368AD1), Color(0xFFC7508B),
];

Color colorDeNombre(int usuarioId, String nombre) {
  var n = usuarioId;
  if (n == 0) {
    for (final c in nombre.codeUnits) {
      n = (n * 31 + c) & 0x7FFFFFFF;
    }
  }
  return _coloresNombre[n.abs() % _coloresNombre.length];
}

/// El fondo de la conversación: el beige con el dibujo repetido en mosaicos de 420 px al 45 %, como la web.
const decoracionFondoChat = BoxDecoration(
  color: fondoChat,
  image: DecorationImage(
    image: AssetImage('assets/fondo_chat.png'),
    repeat: ImageRepeat.repeat,
    // La imagen mide 1024 px: con esta escala cada mosaico ocupa 420 puntos.
    scale: 1024 / 420,
    opacity: 0.45,
    alignment: Alignment.topLeft,
  ),
);

/// Sombra suave de las tarjetas flotantes (la caja de escribir, el menú del mensaje).
const sombraSuave = [BoxShadow(color: Color(0x1A0F172A), blurRadius: 14, offset: Offset(0, 4))];

ThemeData temaGhm() {
  final esquema = ColorScheme.fromSeed(seedColor: azulGhm, primary: azulPrimario, surface: Colors.white);
  return ThemeData(
    useMaterial3: true,
    colorScheme: esquema,
    fontFamily: 'Inter',
    scaffoldBackgroundColor: Colors.white,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: tinta,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(fontFamily: 'Inter', fontSize: 17, fontWeight: FontWeight.w700, color: tinta),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: tinta,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
    ),
    dividerTheme: const DividerThemeData(color: borde, thickness: 1, space: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: azulPrimario,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700),
      ),
    ),
  );
}
