import 'package:flutter/material.dart';

import 'transiciones.dart';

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

// ── Telegram (24 oct 2026, solo la app) ─────────────────────────────────────────────────────────────────────────
// La lista de chats y la conversación se ven como Telegram para Android. Los valores son los del tema por defecto de
// Telegram, sacados de su código (`ThemeColors.java` y `Theme.createDefaultWallpaper` de DrKLO/Telegram): si se quiere
// cambiar un tono, se cambia aquí y se mueve en toda la app.

/// `TELEGRAM_COLOR` y `TELEGRAM_COLOR_TEXT`: el azul de los botones y el del texto azul (el autor en la lista).
const tgAzul = Color(0xFF229AF0);
const tgAzulTexto = Color(0xFF298ACF);

/// La lista de chats: nombre, mensaje, hora, contador (gris si el chat está silenciado) y el punto de «en línea».
const tgNombre = Color(0xFF1A1D21);
const tgMensaje = Color(0xFF75787A);
const tgHora = Color(0xFF848688);
const tgContadorSilenciado = Color(0xFFBEC3C7);
const tgPalomitasLista = Color(0xFF46AA36);
const tgEnLinea = Color(0xFF4BCB1C);
const tgIconoGris = Color(0xFF889198);
const tgFijado = Color(0xFF919294);

/// La conversación: burbuja mía (verde clara) y ajena (blanca), sus horas y palomitas, y la cita.
const tgBurbujaMia = Color(0xFFEFFFDE);
const tgBurbujaOtro = Colors.white;
const tgHoraMia = Color(0xFF70B15C);
const tgHoraOtro = Color(0xFFA1AAB3);
const tgPalomitas = Color(0xFF5DB050);
const tgCitaMia = Color(0xFF55AB4F);
const tgEnlace = Color(0xFF2678B6);
const tgReenviado = Color(0xFF3886C7);
const tgSeleccion = Color(0x280A90F0);
const tgIconosCaja = Color(0xFF8E959B);
const tgTextoBandaNoLeidos = Color(0xFF5695CC);

/// Las pastillas de servicio sobre el fondo (los días, «Ana creó el grupo»): un verde oscuro transparente, el que
/// Telegram saca del fondo por defecto.
const tgServicio = Color(0x66456B4C);

/// El fondo por defecto de Telegram: cuatro colores en un degradado libre (`MotionBackgroundDrawable`).
const tgFondo = [Color(0xFFDBDDBB), Color(0xFF6BA587), Color(0xFFD5D88D), Color(0xFF88B884)];

/// Los siete colores de Telegram para los avatares (degradado de arriba a abajo), en el mismo orden que los del nombre
/// de [colorDeNombre]: rojo, naranja, violeta, verde, cian, azul y rosa. Así una persona tiene el mismo color en su
/// avatar y en su nombre.
const tgAvatarArriba = [
  Color(0xFFFF845E), Color(0xFFFEBB5B), Color(0xFFB694F9), Color(0xFF9AD164), Color(0xFF5BCBE3), Color(0xFF5CAFFA), Color(0xFFFF8AAC),
];
const tgAvatarAbajo = [
  Color(0xFFD45246), Color(0xFFF68136), Color(0xFF6C61DF), Color(0xFF46BA43), Color(0xFF359AD4), Color(0xFF408ACF), Color(0xFFD95574),
];

/// El índice de color de una persona o un chat: el de Telegram (`id % 7`); sin id, por el nombre.
int indiceDeColor(int id, String nombre) {
  var n = id;
  if (n == 0) {
    for (final c in nombre.codeUnits) {
      n = (n * 31 + c) & 0x7FFFFFFF;
    }
  }
  return n.abs() % 7;
}

/// Las curvas de Telegram para lo que entra y para lo que se mueve en pantalla.
const tgSalida = Cubic(0.23, 1, 0.32, 1);
const tgMovimiento = Cubic(0.32, 0.72, 0, 1);

ThemeData temaGhm() {
  final esquema = ColorScheme.fromSeed(seedColor: azulGhm, primary: azulPrimario, surface: Colors.white);
  return ThemeData(
    useMaterial3: true,
    colorScheme: esquema,
    fontFamily: 'Inter',
    scaffoldBackgroundColor: Colors.white,
    // Las pantallas entran y salen como en Telegram (`ui/transiciones.dart`).
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: TransicionTelegram(), TargetPlatform.iOS: TransicionTelegram()},
    ),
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
