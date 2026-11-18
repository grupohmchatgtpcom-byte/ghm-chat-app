import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'tema.dart';
import 'tema.dart' as tm;

/// Del 15 de noviembre a fin de año: lo mismo que `App\Chat\Navidad::esTemporada` del servidor.
bool esTemporadaDeNavidad(DateTime d) => d.month == 12 || (d.month == 11 && d.day >= 15);

/// La apariencia del chat (26 oct 2026, «Ajustes de chats» como Telegram): modo diurno o nocturno (o el del
/// teléfono), el tema de colores, el tamaño del texto de los mensajes y las esquinas de las burbujas.
///
/// - **Toda la app cambia** (27 oct 2026, como Telegram, donde ninguna pantalla se queda blanca de noche): el tema de
///   Material de la app es el del modo ([temaMaterial]), las pantallas leen sus colores de [pal], y los colores fijos
///   de las herramientas pasan por [Paleta.claro] (fondos, chips, bordes) y [Paleta.oscuro] (textos), que de día
///   devuelven el mismo color y de noche su versión oscura o clara.
/// - **[pal] no es una constante**: un widget que la use no puede ser `const`. Al cambiar, [reconstruirTodo] vuelve a
///   construir toda la app (los `const` no se reconstruyen, por eso no lo son).
/// - Se guarda en su propio archivo (`apariencia.json`), no en el almacén del chat: cerrar sesión no la borra.
class Apariencia extends ChangeNotifier with WidgetsBindingObserver {
  Apariencia._();

  static final instancia = Apariencia._();

  /// `diurno`, `nocturno` o `sistema` (el del teléfono, «Modo nocturno automático»).
  String _modo = 'diurno';
  int _tema = 0;
  double _tamanoTexto = 16;
  double _esquinas = 17;
  int _conservarDias = 0;
  bool _cargada = false;

  /// Adónde vuelve el chat cuando se quita el tema de Navidad.
  int _temaAntesDeNavidad = 0;

  /// El año de la última temporada en que el tema ya se puso solo: si esa persona lo cambia, no se le vuelve a poner.
  int _navidadAnio = 0;

  /// La vista previa escondida (mantener pulsado «Clásico»): dura hasta cerrar la app, por eso no se guarda.
  bool _navidadPrueba = false;

  /// El tema se acaba de poner solo: la lista de chats enseña el saludo una vez.
  bool _saludoPendiente = false;

  String get modo => _modo;
  int get tema => _tema;
  double get tamanoTexto => _tamanoTexto;
  double get esquinas => _esquinas;
  bool get automatico => _modo == 'sistema';

  /// «Conservar multimedia» de «Datos y almacenamiento»: días (0 = siempre).
  int get conservarDias => _conservarDias;

  /// El tema de Navidad está puesto: lleva gorro, luces y nieve además de los colores.
  bool get navidad => _tema == indiceTemaNavidad;

  /// Los temas que se ofrecen: el de Navidad, solo en temporada (es una sorpresa) o mientras se está viendo.
  List<int> temasVisibles([DateTime? ahora]) => [
        for (var i = 0; i < temasChat.length; i++)
          if (i != indiceTemaNavidad || esTemporadaDeNavidad(ahora ?? DateTime.now()) || _navidadPrueba || navidad) i,
      ];

  bool get nocturno => _modo == 'nocturno' || (_modo == 'sistema' && ui.PlatformDispatcher.instance.platformBrightness == Brightness.dark);

  TemaChat get temaChat => temasChat[_tema.clamp(0, temasChat.length - 1)];

  Paleta? _paleta;
  Paleta get paleta => _paleta ??= Paleta.de(temaChat, nocturno);

  ThemeData? _material;

  /// El tema de Material de las pantallas del chat (barras, menús, hojas y diálogos que abren).
  ThemeData get temaMaterial => _material ??= _temaMaterial(paleta, nocturno);

  static const tamanoMinimo = 12.0;
  static const tamanoMaximo = 24.0;
  static const esquinasMinimas = 4.0;
  static const esquinasMaximas = 20.0;

  Future<void> cargar() async {
    if (_cargada) return;
    _cargada = true;
    WidgetsBinding.instance.addObserver(this);
    try {
      final f = await _archivo();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString());
        if (j is Map) {
          final m = '${j['modo'] ?? ''}';
          if (const ['diurno', 'nocturno', 'sistema'].contains(m)) _modo = m;
          _tema = (j['tema'] is int ? j['tema'] as int : 0).clamp(0, temasChat.length - 1);
          _tamanoTexto = ((j['texto'] as num?)?.toDouble() ?? 16).clamp(tamanoMinimo, tamanoMaximo);
          _esquinas = ((j['esquinas'] as num?)?.toDouble() ?? 17).clamp(esquinasMinimas, esquinasMaximas);
          _conservarDias = j['conservar'] is int ? (j['conservar'] as int).clamp(0, 365) : 0;
          _temaAntesDeNavidad = (j['tema_antes'] is int ? j['tema_antes'] as int : 0).clamp(0, temasChat.length - 1);
          _navidadAnio = j['navidad_anio'] is int ? j['navidad_anio'] as int : 0;
        }
      }
    } catch (_) {
      // Un archivo roto vale lo de fábrica.
    }
    revisarNavidad();
    _recalcular();
  }

  static Future<File> _archivo() async => File('${(await getApplicationSupportDirectory()).path}/apariencia.json');

  Future<void> _guardar() async {
    try {
      await (await _archivo()).writeAsString(jsonEncode({
        'modo': _modo,
        'tema': _tema,
        'texto': _tamanoTexto,
        'esquinas': _esquinas,
        'conservar': _conservarDias,
        'tema_antes': _temaAntesDeNavidad,
        'navidad_anio': _navidadAnio,
      }));
    } catch (_) {}
  }

  void _recalcular() {
    _paleta = null;
    _material = null;
    notifyListeners();
    reconstruirTodo();
  }

  void ponerModo(String m) {
    if (m == _modo) return;
    _modo = m;
    _guardar();
    _recalcular();
  }

  /// Diurno ↔ nocturno (el botón de la lista y de los ajustes). Desde «automático», pasa al contrario del de ahora.
  void alternar() => ponerModo(nocturno ? 'diurno' : 'nocturno');

  void ponerTema(int i) {
    if (i == _tema || i < 0 || i >= temasChat.length) return;
    if (i == indiceTemaNavidad) _temaAntesDeNavidad = _tema;
    _tema = i;
    _guardar();
    _recalcular();
  }

  /// El tema de Navidad se pone solo la primera vez que se abre la app en temporada ([esTemporadaDeNavidad]) y se quita solo
  /// en enero, volviendo al que tenía. Se mira con la fecha del teléfono, así funciona aunque no haya señal.
  ///
  /// Quien lo cambia se queda con el suyo: solo se pone una vez por año ([_navidadAnio]).
  void revisarNavidad([DateTime? ahora]) {
    final hoy = ahora ?? DateTime.now();
    if (esTemporadaDeNavidad(hoy)) {
      if (_navidadAnio == hoy.year) return;
      _navidadAnio = hoy.year;
      _navidadPrueba = false;
      if (!navidad) {
        _temaAntesDeNavidad = _tema;
        _tema = indiceTemaNavidad;
      }
      _saludoPendiente = true;
      _guardar();
      _recalcular();
      return;
    }
    if (navidad && !_navidadPrueba) {
      _tema = _temaAntesDeNavidad == indiceTemaNavidad ? 0 : _temaAntesDeNavidad;
      _guardar();
      _recalcular();
    }
  }

  /// El saludo del primer día, una sola vez.
  bool tomarSaludoNavidad() {
    final hay = _saludoPendiente;
    _saludoPendiente = false;
    return hay;
  }

  /// Para ver el tema antes de tiempo: mantener pulsado «Clásico» en los temas. Lo elegido así no dura: al volver a
  /// abrir la app, el chat vuelve al de siempre. Apagada en temporada, queda la Navidad de verdad ([ahora]: la fecha, para
  /// las pruebas).
  void alternarPruebaNavidad([DateTime? ahora]) {
    _navidadPrueba = !_navidadPrueba;
    notifyListeners();
    if (_navidadPrueba) {
      ponerTema(indiceTemaNavidad);
    } else {
      revisarNavidad(ahora);
    }
  }

  void ponerTamanoTexto(double v) {
    final n = v.roundToDouble().clamp(tamanoMinimo, tamanoMaximo);
    if (n == _tamanoTexto) return;
    _tamanoTexto = n;
    _guardar();
    notifyListeners();
    reconstruirTodo();
  }

  void ponerEsquinas(double v) {
    final n = v.roundToDouble().clamp(esquinasMinimas, esquinasMaximas);
    if (n == _esquinas) return;
    _esquinas = n;
    _guardar();
    notifyListeners();
    reconstruirTodo();
  }

  void ponerConservarDias(int dias) {
    if (dias == _conservarDias) return;
    _conservarDias = dias;
    _guardar();
    notifyListeners();
  }

  /// El teléfono cambió de claro a oscuro: en «automático», la app lo sigue.
  @override
  void didChangePlatformBrightness() {
    if (_modo == 'sistema') _recalcular();
  }

  /// Un teléfono puede pasar días con la app abierta: el cambio de mes se mira también al volver a ella.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) revisarNavidad();
  }

  @visibleForTesting
  void reiniciar() {
    _modo = 'diurno';
    _tema = 0;
    _tamanoTexto = 16;
    _esquinas = 17;
    _conservarDias = 0;
    _temaAntesDeNavidad = 0;
    _navidadAnio = 0;
    _navidadPrueba = false;
    _saludoPendiente = false;
    _paleta = null;
    _material = null;
  }
}

/// Los colores de las pantallas del chat, ahora mismo (ver [Apariencia]).
Paleta get pal => Apariencia.instancia.paleta;

/// Vuelve a construir toda la app (tras cambiar el modo, el tema, el texto o las esquinas). Los widgets que leen [pal]
/// no son `const`, así que se repintan con los colores nuevos.
void reconstruirTodo() {
  final raiz = WidgetsBinding.instance.rootElement;
  if (raiz == null) return;
  void marcar(Element e) {
    e.markNeedsBuild();
    e.visitChildren(marcar);
  }

  raiz.visitChildren(marcar);
}

/// Un tema de colores, como las tarjetas de Telegram: el acento, la burbuja propia y el fondo del chat.
class TemaChat {
  const TemaChat({
    required this.nombre,
    required this.emoji,
    required this.acento,
    required this.burbujaMia,
    required this.horaMia,
    required this.citaMia,
    required this.fondo,
    this.oscuroDeNoche = 0.9,
  });

  final String nombre;
  final String emoji;
  final Color acento;
  final Color burbujaMia;

  /// La hora, las palomitas y la cita dentro de la burbuja propia (van con su color).
  final Color horaMia;
  final Color citaMia;

  /// Los cuatro colores del degradado del fondo del chat ([tgFondo]).
  final List<Color> fondo;

  /// Cuánto se oscurece ese fondo de noche, de 0 a 1. Los temas pastel casi desaparecen; el de Navidad conserva su pino.
  final double oscuroDeNoche;
}

const temasChat = <TemaChat>[
  TemaChat(nombre: 'Clásico', emoji: '🌿', acento: tgAzul, burbujaMia: tgBurbujaMia, horaMia: tgHoraMia, citaMia: tgCitaMia, fondo: tgFondo),
  TemaChat(
    nombre: 'Océano',
    emoji: '🌊',
    acento: Color(0xFF2E8BE6),
    burbujaMia: Color(0xFFDCEEFF),
    horaMia: Color(0xFF4F8CC9),
    citaMia: Color(0xFF2E7BC8),
    fondo: [Color(0xFFB9D8F2), Color(0xFF6FA8DC), Color(0xFFC7E3F7), Color(0xFF8BB8E8)],
  ),
  TemaChat(
    nombre: 'Atardecer',
    emoji: '🌅',
    acento: Color(0xFFE8742C),
    burbujaMia: Color(0xFFFFE9D6),
    horaMia: Color(0xFFC07A45),
    citaMia: Color(0xFFD9671F),
    fondo: [Color(0xFFF6D5A8), Color(0xFFE8A07A), Color(0xFFF3C79B), Color(0xFFE3936E)],
  ),
  TemaChat(
    nombre: 'Lavanda',
    emoji: '💜',
    acento: Color(0xFF8E5BD6),
    burbujaMia: Color(0xFFEDE3FF),
    horaMia: Color(0xFF8C6CC2),
    citaMia: Color(0xFF7D4CC8),
    fondo: [Color(0xFFD9C8F2), Color(0xFFB18BE0), Color(0xFFE3D5F7), Color(0xFFA77FD9)],
  ),
  TemaChat(
    nombre: 'Rosa',
    emoji: '🌸',
    acento: Color(0xFFE0508A),
    burbujaMia: Color(0xFFFFE0EC),
    horaMia: Color(0xFFC4668D),
    citaMia: Color(0xFFD13F7A),
    fondo: [Color(0xFFF6C8DA), Color(0xFFE58FB1), Color(0xFFF9D5E3), Color(0xFFDF85A8)],
  ),
  TemaChat(
    nombre: 'Menta',
    emoji: '🪴',
    acento: Color(0xFF1E9E8F),
    burbujaMia: Color(0xFFDDF4F1),
    horaMia: Color(0xFF4A9E93),
    citaMia: Color(0xFF178F81),
    fondo: [Color(0xFFC9E3DF), Color(0xFF8CC5BD), Color(0xFFD7ECE8), Color(0xFF7FBDB3)],
  ),
  // Siempre el último: los temas se guardan por su posición. Solo se ofrece en temporada (`Apariencia.temasVisibles`).
  TemaChat(
    nombre: 'Navidad',
    emoji: '🎄',
    acento: Color(0xFFC62828),
    burbujaMia: Color(0xFFFFE3DF),
    horaMia: Color(0xFFB4564C),
    citaMia: Color(0xFFB71C1C),
    fondo: [Color(0xFF2F7D5B), Color(0xFF14523C), Color(0xFF3E8F6B), Color(0xFF1B6148)],
    oscuroDeNoche: 0.6,
  ),
];

/// La posición del tema de Navidad en [temasChat].
const indiceTemaNavidad = 6;

/// Los colores de las pantallas del chat. Los nombres son los de `tema.dart` (lo que reemplazan), para que una
/// pantalla pase de `tinta` a `pal.tinta` sin cambiar de significado.
class Paleta {
  const Paleta({
    required this.nocturno,
    required this.fondo,
    required this.barra,
    required this.tarjeta,
    required this.tinta,
    required this.tinta2,
    required this.gris,
    required this.gris2,
    required this.borde,
    required this.superficie,
    required this.rayaSuave,
    required this.azulPrimario,
    required this.azulFuerte,
    required this.tgAzul,
    required this.tgAzulTexto,
    required this.tgNombre,
    required this.tgMensaje,
    required this.tgHora,
    required this.tgContadorSilenciado,
    required this.tgIconoGris,
    required this.tgFijado,
    required this.tgBurbujaMia,
    required this.tgBurbujaOtro,
    required this.tgHoraMia,
    required this.tgHoraOtro,
    required this.tgPalomitas,
    required this.tgCitaMia,
    required this.tgReenviado,
    required this.tgSeleccion,
    required this.tgIconosCaja,
    required this.tgTextoBandaNoLeidos,
    required this.tgServicio,
    required this.tgFondo,
    required this.patron,
    required this.seleccion,
    required this.vidrio,
    required this.fondoAgrupado,
    required this.texto,
  });

  factory Paleta.de(TemaChat t, bool noche) {
    if (!noche) {
      return Paleta(
        nocturno: false,
        fondo: Colors.white,
        barra: Colors.white,
        tarjeta: Colors.white,
        tinta: tm.tinta,
        tinta2: tm.tinta2,
        gris: tm.gris,
        gris2: tm.gris2,
        borde: tm.borde,
        superficie: tm.superficie,
        rayaSuave: const Color(0xFFF1F5F9),
        azulPrimario: t.acento == tm.tgAzul ? tm.azulPrimario : t.acento,
        azulFuerte: t.acento == tm.tgAzul ? tm.azulFuerte : _mezcla(t.acento, Colors.black, 0.18),
        tgAzul: t.acento,
        tgAzulTexto: t.acento == tm.tgAzul ? tm.tgAzulTexto : _mezcla(t.acento, Colors.black, 0.1),
        tgNombre: tm.tgNombre,
        tgMensaje: tm.tgMensaje,
        tgHora: tm.tgHora,
        tgContadorSilenciado: tm.tgContadorSilenciado,
        tgIconoGris: tm.tgIconoGris,
        tgFijado: tm.tgFijado,
        tgBurbujaMia: t.burbujaMia,
        tgBurbujaOtro: tm.tgBurbujaOtro,
        tgHoraMia: t.horaMia,
        tgHoraOtro: tm.tgHoraOtro,
        tgPalomitas: t.acento == tm.tgAzul ? tm.tgPalomitas : t.horaMia,
        tgCitaMia: t.citaMia,
        tgReenviado: t.acento == tm.tgAzul ? tm.tgReenviado : t.citaMia,
        tgSeleccion: t.acento == tm.tgAzul ? tm.tgSeleccion : t.acento.withAlpha(0x1F),
        tgIconosCaja: tm.tgIconosCaja,
        tgTextoBandaNoLeidos: t.acento == tm.tgAzul ? tm.tgTextoBandaNoLeidos : t.acento,
        tgServicio: tm.tgServicio,
        tgFondo: t.fondo,
        patron: t.acento == tm.tgAzul ? const Color(0xFF24452B) : _mezcla(t.fondo[1], Colors.black, 0.62),
        seleccion: t.acento == tm.tgAzul ? const Color(0xFFE6F2FD) : _mezcla(t.acento, Colors.white, 0.86),
        vidrio: const Color(0xF7FFFFFF),
        fondoAgrupado: const Color(0xFFF0F2F5),
        texto: const Color(0xFF000000),
      );
    }
    // El nocturno de Telegram (video del usuario, 27 oct 2026). «Clásico» es su azul pizarra; los demás temas son casi
    // negros con un toque de su color en el fondo y las tarjetas, y el acento va en todo lo elegido: botones,
    // interruptores, contadores, la pestaña y la barra de abajo, y la burbuja propia, vivida y con texto blanco.
    final clasico = t.acento == tm.tgAzul;
    final acentoNoche = _mezcla(t.acento, Colors.white, clasico ? 0.18 : 0.1);
    final agrupado = clasico ? const Color(0xFF0E1621) : _mezcla(t.acento, const Color(0xFF050507), 0.95);
    final fondo = clasico ? const Color(0xFF17212B) : _mezcla(t.acento, const Color(0xFF0C0C0F), 0.94);
    final tarjeta = clasico ? const Color(0xFF1E2A36) : _mezcla(t.acento, const Color(0xFF1B1B1F), 0.92);
    final superficie = clasico ? const Color(0xFF242F3D) : _mezcla(t.acento, const Color(0xFF26262C), 0.9);
    final raya = clasico ? const Color(0xFF1C2733) : _mezcla(t.acento, const Color(0xFF222227), 0.93);
    final burbujaMia = clasico ? const Color(0xFF2B5278) : _mezcla(t.acento, Colors.black, 0.3);
    // El acento como TEXTO (los títulos de sección, los enlaces, «Agregar miembro»): aclarado lo justo para leerse.
    final textoAcento = aclararHasta(acentoNoche, superficie, contrasteMinimo);
    return Paleta(
      nocturno: true,
      fondo: fondo,
      barra: fondo,
      tarjeta: tarjeta,
      tinta: const Color(0xFFF5F7FA),
      tinta2: const Color(0xFFDDE3E9),
      gris: const Color(0xFF9AA8B5),
      gris2: const Color(0xFF8C9BAA),
      borde: _mezcla(tarjeta, const Color(0xFF9AA8B5), 0.2),
      superficie: superficie,
      rayaSuave: raya,
      azulPrimario: acentoNoche,
      azulFuerte: textoAcento,
      tgAzul: acentoNoche,
      tgAzulTexto: textoAcento,
      tgNombre: const Color(0xFFF5F7FA),
      tgMensaje: const Color(0xFF9AA8B5),
      tgHora: const Color(0xFF8C9BAA),
      tgContadorSilenciado: _mezcla(superficie, Colors.white, 0.12),
      tgIconoGris: const Color(0xFF9AA8B5),
      tgFijado: const Color(0xFF8C9BAA),
      tgBurbujaMia: burbujaMia,
      tgBurbujaOtro: clasico ? const Color(0xFF182533) : tarjeta,
      tgHoraMia: clasico ? _mezcla(t.acento, Colors.white, 0.45) : const Color(0xB3FFFFFF),
      tgHoraOtro: const Color(0xFF8C9BAA),
      tgPalomitas: clasico ? _mezcla(t.acento, Colors.white, 0.45) : const Color(0xCCFFFFFF),
      tgCitaMia: clasico ? _mezcla(t.acento, Colors.white, 0.35) : const Color(0xE6FFFFFF),
      tgReenviado: clasico ? _mezcla(t.acento, Colors.white, 0.35) : const Color(0xE6FFFFFF),
      tgSeleccion: t.acento.withAlpha(0x33),
      tgIconosCaja: const Color(0xFF9AA8B5),
      tgTextoBandaNoLeidos: textoAcento,
      tgServicio: _mezcla(tarjeta, Colors.transparent, 0.35),
      tgFondo: [for (final c in t.fondo) _mezcla(c, clasico ? agrupado : const Color(0xFF070709), clasico ? 0.84 : t.oscuroDeNoche)],
      patron: const Color(0x30FFFFFF),
      seleccion: _mezcla(acentoNoche, fondo, 0.72),
      vidrio: tarjeta.withAlpha(0xF2),
      fondoAgrupado: agrupado,
      texto: const Color(0xFFF5F7FA),
    );
  }

  /// Un color CLARO fijo de una pantalla (un fondo, un chip de estado, un borde). De día, el mismo. De noche: los
  /// grises casi blancos pasan a las capas de la noche (tarjeta, superficie, borde) y los tintes (el ámbar de
  /// «pendiente», el verde de «pagado») a un tinte oscuro del mismo tono. Un color que no es claro no se toca.
  Color claro(Color c) {
    // Un velo (blanco translúcido sobre un degradado) se queda como está.
    if (!nocturno || c.a < 0.9) return c;
    final (l, croma) = _luz(c);
    if (l < 0.8) return c;
    if (croma < 0.07) {
      if (l >= 0.985) return tarjeta;
      if (l >= 0.945) return superficie;
      return borde;
    }
    final h = HSLColor.fromColor(c);
    return h.withSaturation(math.min(h.saturation, 0.42)).withLightness(0.16).toColor().withAlpha(c.alpha);
  }

  /// El fondo de una pantalla que de día era un gris claro (o blanco): de noche, el fondo oscuro de las pantallas por
  /// grupos, que va DEBAJO de las tarjetas (con [claro] quedaría más claro que ellas).
  Color pantalla(Color c) {
    if (!nocturno) return c;
    return _luz(c).$1 >= 0.8 ? fondoAgrupado : c;
  }

  /// El contraste mínimo de un texto de noche (WCAG AA, texto normal): la regla de la auditoría del 27 oct 2026.
  static const contrasteMinimo = 4.5;

  /// Contra qué se mide: un poco más claro que la capa más clara de la noche, para que valga también sobre una
  /// tarjeta, un chip o un botón.
  Color get _referencia => Color.lerp(superficie, Colors.white, 0.12)!;

  /// Un color OSCURO fijo de un texto o un icono. De día, el mismo. De noche, si no llega a [contrasteMinimo]: los
  /// grises pasan a la tinta o al gris de la noche, y los de color (el azul de un botón, el morado de un sello, el rojo
  /// de «vencida») se aclaran LO JUSTO para llegar, con su mismo tono. Uno que ya se lee no se toca.
  Color oscuro(Color c) {
    if (!nocturno || c.a < 0.9) return c;
    final ref = _referencia;
    if (contraste(c, ref) >= contrasteMinimo) return c;
    final (l, croma) = _luz(c);
    if (croma < 0.12) {
      if (l < 0.22) return tinta;
      if (l < 0.38) return tinta2;
      return gris;
    }
    return aclararHasta(c, ref, contrasteMinimo).withAlpha(c.alpha);
  }

  /// El mismo tono, más claro paso a paso hasta que contra [fondo] llegue a [minimo] (o al blanco casi).
  static Color aclararHasta(Color c, Color fondo, double minimo) {
    var h = HSLColor.fromColor(c);
    for (var i = 0; i < 30 && contraste(h.toColor(), fondo) < minimo; i++) {
      h = h.withLightness(math.min(0.97, h.lightness + 0.025));
    }
    return h.toColor();
  }

  /// [oscuro] para un color que puede no venir.
  Color? oscuroN(Color? c) => c == null ? null : oscuro(c);

  /// [claro] para un color que puede no venir.
  Color? claroN(Color? c) => c == null ? null : claro(c);

  /// El contraste entre dos colores (1 a 21), como lo mide WCAG.
  static double contraste(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  /// La luz (0 negro, 1 blanco) y el croma (cuánto color tiene) de un color, sin su transparencia.
  static (double, double) _luz(Color c) {
    final m = math.max(c.r, math.max(c.g, c.b));
    final n = math.min(c.r, math.min(c.g, c.b));
    return ((m + n) / 2, m - n);
  }

  static Color _mezcla(Color a, Color b, double t) => Color.lerp(a, b, t)!;

  final bool nocturno;

  /// El fondo de las pantallas (blanco de día) y de las barras.
  final Color fondo;
  final Color barra;

  /// Lo que va encima del fondo: tarjetas, hojas, la burbuja ajena de las pantallas que no son el chat.
  final Color tarjeta;

  final Color tinta;
  final Color tinta2;
  final Color gris;
  final Color gris2;
  final Color borde;
  final Color superficie;
  final Color rayaSuave;
  final Color azulPrimario;
  final Color azulFuerte;
  final Color tgAzul;
  final Color tgAzulTexto;
  final Color tgNombre;
  final Color tgMensaje;
  final Color tgHora;
  final Color tgContadorSilenciado;
  final Color tgIconoGris;
  final Color tgFijado;
  final Color tgBurbujaMia;
  final Color tgBurbujaOtro;
  final Color tgHoraMia;
  final Color tgHoraOtro;
  final Color tgPalomitas;
  final Color tgCitaMia;
  final Color tgReenviado;
  final Color tgSeleccion;
  final Color tgIconosCaja;
  final Color tgTextoBandaNoLeidos;
  final Color tgServicio;
  final List<Color> tgFondo;

  /// El tinte del dibujo del fondo del chat (`fondo_chat.png`).
  final Color patron;

  /// El fondo de lo elegido (la pestaña de la barra, el chip de la carpeta).
  final Color seleccion;

  /// Lo que flota sobre el chat (la fecha, el botón de bajar): casi opaco.
  final Color vidrio;

  /// El fondo gris de las pantallas por grupos (ajustes, información del chat).
  final Color fondoAgrupado;

  /// El texto de los mensajes (negro de día, como Telegram).
  final Color texto;
}

ThemeData _temaMaterial(Paleta p, bool noche) {
  final base = temaGhm();
  final acento = p.azulPrimario;
  // El acento del tema en todo lo que se elige o se pulsa, como Telegram: botones, interruptores, casillas, chips.
  final boton = FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: acento,
      foregroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700),
    ),
  );
  final elegido = WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? acento : null);
  if (!noche) {
    return base.copyWith(
      colorScheme: base.colorScheme.copyWith(primary: acento),
      filledButtonTheme: boton,
      progressIndicatorTheme: ProgressIndicatorThemeData(color: p.tgAzul),
      checkboxTheme: CheckboxThemeData(fillColor: elegido),
      radioTheme: RadioThemeData(fillColor: elegido),
      floatingActionButtonTheme: FloatingActionButtonThemeData(backgroundColor: acento, foregroundColor: Colors.white),
    );
  }
  final esquema = ColorScheme.fromSeed(seedColor: p.tgAzul, brightness: Brightness.dark).copyWith(
    primary: acento,
    onPrimary: Colors.white,
    secondary: acento,
    surface: p.fondo,
    onSurface: p.tinta,
    onSurfaceVariant: p.gris,
    surfaceContainerLowest: p.fondoAgrupado,
    surfaceContainerLow: p.tarjeta,
    surfaceContainer: p.tarjeta,
    surfaceContainerHigh: p.superficie,
    surfaceContainerHighest: p.superficie,
    outline: p.gris2,
    outlineVariant: p.rayaSuave,
  );
  final textos = ThemeData(brightness: Brightness.dark, fontFamily: 'Inter').textTheme.apply(bodyColor: p.tinta, displayColor: p.tinta);
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: esquema,
    fontFamily: 'Inter',
    textTheme: textos,
    pageTransitionsTheme: base.pageTransitionsTheme,
    scaffoldBackgroundColor: p.fondo,
    canvasColor: p.fondo,
    cardColor: p.tarjeta,
    cardTheme: CardThemeData(color: p.tarjeta, surfaceTintColor: Colors.transparent),
    dividerColor: p.rayaSuave,
    dividerTheme: DividerThemeData(color: p.rayaSuave, space: 1, thickness: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: p.barra,
      foregroundColor: p.tinta,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(fontFamily: 'Inter', fontSize: 17, fontWeight: FontWeight.w700, color: p.tinta),
    ),
    listTileTheme: ListTileThemeData(textColor: p.tinta, iconColor: p.gris),
    iconTheme: IconThemeData(color: p.gris),
    popupMenuTheme: PopupMenuThemeData(color: p.tarjeta, surfaceTintColor: Colors.transparent, textStyle: TextStyle(color: p.tinta)),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.fondo,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: p.gris2,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    ),
    filledButtonTheme: boton,
    dialogTheme: DialogThemeData(backgroundColor: p.tarjeta, surfaceTintColor: Colors.transparent),
    snackBarTheme: base.snackBarTheme,
    inputDecorationTheme: InputDecorationTheme(
      hintStyle: TextStyle(color: p.gris2),
      labelStyle: TextStyle(color: p.gris),
      fillColor: p.superficie,
    ),
    chipTheme: ChipThemeData(backgroundColor: p.superficie, selectedColor: p.seleccion, labelStyle: TextStyle(fontFamily: 'Inter', color: p.tinta), side: BorderSide(color: p.rayaSuave)),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : p.gris),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? acento : p.superficie),
    ),
    checkboxTheme: CheckboxThemeData(fillColor: elegido, side: BorderSide(color: p.gris2, width: 2)),
    radioTheme: RadioThemeData(fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? acento : p.gris2)),
    floatingActionButtonTheme: FloatingActionButtonThemeData(backgroundColor: acento, foregroundColor: Colors.white),
    tabBarTheme: TabBarThemeData(labelColor: acento, unselectedLabelColor: p.gris, indicatorColor: acento),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: p.tgAzul),
  );
}

/// Envuelve una pantalla con el tema de Material del modo actual. Desde el 27 oct 2026 la app entera ya lo lleva
/// (`main.dart`); esto queda para las pantallas que se arman fuera de la app (pruebas, hojas sueltas).
class TemaDelChat extends StatelessWidget {
  const TemaDelChat({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(data: Apariencia.instancia.temaMaterial, child: child);
}
