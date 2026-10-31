import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../api/api.dart';
import '../estado/prospectos_estado.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import '../ui/prospectos_comun.dart';
import 'prospecto_ficha.dart';

// «Prospectos» de Mi panel (app 0.9.11, 30 oct 2026). Marcos: «todos los prospectos, todo lo del módulo, las pruebas… los
// formularios para que puedan enviarlos más fácil, y cambiar el estado de los prospectos de ahí mismo. Un buen flujo
// estilo app, nada complicado». La estructura es la que él eligió para la web (`chat/prospectos.blade.php`):
//  - «Revisar uno por uno»: los de un estado, de a uno, en una tarjeta grande. Deslizar a la izquierda pasa a la
//    siguiente y a la derecha vuelve, y NUNCA decide; decidir es con la barra de abajo, que SELLA la tarjeta con el
//    color del estado nuevo y la saca de la pila (avanzar arriba a la derecha, «No califica» a la izquierda), con
//    «Deshacer» 5 s.
//  - «Lista» para buscar a alguien (por nombre o cédula, estado y cargo), «Citas» con los horarios de entrevista y
//    «Formularios» para compartir.
//  - El estado se elige con UNA pastilla que abre la hoja de estados: nada se desplaza de lado.

const _titulos = ['Prospectos', 'Citas', 'Formularios'];

class ProspectosPantalla extends StatefulWidget {
  const ProspectosPantalla({super.key, required this.api, this.estado});

  final Api api;
  final ProspectosEstado? estado;

  @override
  State<ProspectosPantalla> createState() => _ProspectosPantallaState();
}

class _ProspectosPantallaState extends State<ProspectosPantalla> with WidgetsBindingObserver {
  late final ProspectosEstado _e = widget.estado ?? ProspectosEstado(widget.api);
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _e.alAvisar = (t, {bool mal = false}) {
      if (mounted) avisoCorto(context, t, mal: mal);
    };
    _e.addListener(_alCambiar);
    if (!_e.iniciado) _e.abrir();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _e.removeListener(_alCambiar);
    _e.alAvisar = null;
    _e.cerrar();
    super.dispose();
  }

  /// Al irse a otra app, lo decidido se manda (como el `keepalive` de la web).
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) _e.enviarPendiente();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  void _irA(int i) {
    if (i == _tab) return;
    _e.enviarPendiente();
    setState(() => _tab = i);
    if (i == 1 && _e.citas == null) _e.cargarCitas();
    if (i == 2 && _e.formularios == null) _e.cargarFormularios();
  }

  Future<void> _abrirFicha(int id) async {
    await Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => ProspectoFichaPantalla(e: _e, id: id)));
  }

  @override
  Widget build(BuildContext context) {
    final e = _e;
    Widget cuerpo;
    if (!e.iniciado) {
      cuerpo = CargandoFicha(error: e.error, alReintentar: e.abrir);
    } else if (_tab == 0) {
      cuerpo = e.vista == 'revisar' ? _Revisar(e: e, alAbrirFicha: _abrirFicha) : _Lista(e: e, alAbrirFicha: _abrirFicha);
    } else if (_tab == 1) {
      cuerpo = _Citas(e: e, alAbrirFicha: _abrirFicha);
    } else {
      cuerpo = _Formularios(e: e);
    }
    final angosta = MediaQuery.sizeOf(context).width < 400;
    return Scaffold(
      backgroundColor: prSuelo,
      body: Stack(
        children: [
          Positioned.fill(
            child: SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // La cabecera de la web (`.cab`): volver, el nombre de la pestaña y, en la de prospectos, Revisar | Lista.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                    child: Row(
                      children: [
                        _Redondo(clave: 'volver', icono: Icons.arrow_back_rounded, ayuda: 'Volver', alTocar: () => Navigator.of(context).maybePop()),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(_titulos[_tab],
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.4, height: 1.15, color: prTinta)),
                        ),
                        if (_tab == 0 && e.iniciado) _Segmento(valor: e.vista, alCambiar: e.cambiarVista, conIconos: !angosta),
                      ],
                    ),
                  ),
                  Expanded(child: cuerpo),
                ],
              ),
            ),
          ),
          if (e.pendiente != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: _tab == 0 && e.vista == 'revisar' ? 84 : 12,
              child: AvisoDeshacer(e: e, margenAbajo: _tab == 0 && e.vista == 'revisar' ? 80 : 12),
            ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _irA,
        height: 66,
        backgroundColor: prPapel,
        destinations: [
          NavigationDestination(
            icon: Badge(
              isLabelVisible: (e.conteos['activo'] ?? 0) > 0,
              label: Text('${e.conteos['activo'] ?? 0}'),
              child: const Icon(Icons.people_outline),
            ),
            selectedIcon: const Icon(Icons.people),
            label: 'Prospectos',
          ),
          const NavigationDestination(icon: Icon(Icons.event_outlined), selectedIcon: Icon(Icons.event), label: 'Citas'),
          const NavigationDestination(icon: Icon(Icons.description_outlined), selectedIcon: Icon(Icons.description), label: 'Formularios'),
        ],
      ),
    );
  }
}

/// Revisar | Lista, como el `.seg` de la web: el elegido en blanco sobre el carril gris.
class _Segmento extends StatelessWidget {
  const _Segmento({required this.valor, required this.alCambiar, this.conIconos = true});

  final String valor;
  final void Function(String) alCambiar;
  final bool conIconos;

  @override
  Widget build(BuildContext context) {
    Widget op(String clave, IconData icono, String texto) {
      final si = valor == clave;
      return Semantics(
        button: true,
        selected: si,
        child: GestureDetector(
          key: ValueKey('vista_$clave'),
          behavior: HitTestBehavior.opaque,
          onTap: () => alCambiar(clave),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            height: 40,
            padding: EdgeInsets.symmetric(horizontal: conIconos ? 14 : 12),
            decoration: BoxDecoration(
              color: si ? prPapel : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              boxShadow: si && !pal.nocturno ? const [BoxShadow(color: Color(0x1F0F172A), blurRadius: 3, offset: Offset(0, 1))] : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (conIconos) ...[Icon(icono, size: 18, color: si ? prTinta : prGris), const SizedBox(width: 6)],
                Text(texto, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: si ? prTinta : prGris)),
              ],
            ),
          ),
        ),
      );
    }

    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(color: prLinea, borderRadius: BorderRadius.circular(14)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [op('revisar', Icons.style_outlined, 'Revisar'), const SizedBox(width: 2), op('lista', Icons.view_agenda_outlined, 'Lista')],
        ),
      ),
    );
  }
}

/// La pastilla del estado que se mira: el punto, el plural y cuántos hay. Abre la hoja de estados.
class _PastillaSelector extends StatelessWidget {
  const _PastillaSelector({required this.e, required this.clave, required this.numero, required this.alTocar, this.conNumero = true});

  final ProspectosEstado e;
  final String clave;
  final int numero;
  final VoidCallback alTocar;
  final bool conNumero;

  @override
  Widget build(BuildContext context) {
    final est = e.estado(clave);
    final color = est?.color ?? const Color(0xFF64748B);
    final tono = pal.oscuro(est?.tono ?? const Color(0xFF334155));
    final texto = clave.isEmpty ? 'Todos' : (est?.plural ?? clave);
    return Semantics(
      button: true,
      label: 'Ver prospectos en: $texto, $numero',
      excludeSemantics: true,
      onTap: alTocar,
      child: Material(
        color: Color.alphaBlend(color.withValues(alpha: 0.12), prPapel),
        shape: StadiumBorder(side: BorderSide(color: tono, width: 1.5)),
        child: InkWell(
          key: const ValueKey('selector_estado'),
          customBorder: const StadiumBorder(),
          onTap: alTocar,
          child: SizedBox(
            height: 44,
            child: Padding(
              padding: const EdgeInsets.only(left: 14, right: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 9, height: 9, decoration: BoxDecoration(color: clave.isEmpty ? prGris : color, shape: BoxShape.circle)),
                  const SizedBox(width: 8),
                  Flexible(child: Text(texto, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: tono))),
                  if (conNumero) ...[
                    const SizedBox(width: 8),
                    Text('$numero', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: tono, fontFeatures: prTabular)),
                  ],
                  const SizedBox(width: 2),
                  Icon(Icons.expand_more_rounded, color: tono),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// La hoja «Ver prospectos en…»: todos los estados a la vez, en dos columnas, cada uno con su número. Con [conTodos], la
/// fila «Todos» primero (solo en la Lista). Devuelve la clave elegida.
Future<String?> _hojaEstados(BuildContext context, ProspectosEstado e, {required String actual, required Map<String, int> conteos, bool conTodos = false}) {
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: prPapel,
    builder: (ctx) {
      final total = conteos.values.fold<int>(0, (a, b) => a + b);
      Widget casilla(String clave, String texto, int n, Color color) {
        final si = clave == actual;
        return Material(
          color: si ? Color.alphaBlend(color.withValues(alpha: 0.14), prPapel) : prHueco,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            key: ValueKey('estado_${clave.isEmpty ? 'todos' : clave}'),
            borderRadius: BorderRadius.circular(16),
            onTap: () => Navigator.of(ctx).pop(clave),
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: si ? color : prLinea, width: si ? 2 : 1)),
              child: Row(
                children: [
                  Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(texto, maxLines: 2, style: TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w700, color: prTinta))),
                  Text('$n', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: prTinta, fontFeatures: prTabular)),
                ],
              ),
            ),
          ),
        );
      }

      final casillas = <Widget>[
        if (conTodos) casilla('', 'Todos', total, prGris),
        for (final est in e.estados) casilla(est.clave, est.plural, conteos[est.clave] ?? 0, est.color),
      ];
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Ver prospectos en…', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: prTinta, letterSpacing: -0.3)),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (_, caja) {
                  final ancho = (caja.maxWidth - 8) / 2;
                  return Wrap(spacing: 8, runSpacing: 8, children: [for (final c in casillas) SizedBox(width: ancho, child: c)]);
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}

// ── Revisar uno por uno ──────────────────────────────────────
//
// La pila de la web (`.pila` y `.carta` de `chat/prospectos.blade.php`), con sus medidas y sus tiempos (31 oct 2026, el
// usuario: «me gustaba bastante el estilo que tenía en la web, adáptalo así con las mismas animaciones»):
//  - la tarjeta de arriba y las dos que asoman detrás, desde el borde de abajo: 12 px más abajo y al 95 %, 24 px y al
//    90 %; la de más atrás aparece de la nada cuando todo sube;
//  - deslizar la sigue con el dedo y la inclina (1° cada 20 px, hasta 12°, girando desde abajo); se mueve si se suelta
//    pasado el 30 % del ancho o con un gesto rápido (0,5 px/ms), y sin nadie hacia ese lado se resiste (25 % del dedo);
//  - a la izquierda sale por ese lado (240 ms; 320 con «›») y sube la de detrás (380 ms); a la derecha entra la
//    anterior desde la izquierda (320 ms); soltada cerca, vuelve a su sitio (300 ms);
//  - decidir la SELLA: el tinte y el nombre del estado nuevo (260 ms) y, a los 340 ms, sale volando (460 ms; avanzar
//    arriba a la derecha, «No califica» a la izquierda) mientras sube la siguiente. «Deshacer» la trae de vuelta por
//    donde se fue. Con movimiento reducido, todo se funde.

const _curvaSalida = Cubic(0.23, 1, 0.32, 1);
const _curvaVuelta = Cubic(0.32, 0.72, 0, 1);

Color get _sueloWeb => pal.claro(const Color(0xFFF1F5F9));

/// La sombra de la tarjeta de arriba (`--sombra-carta`) y la de las que asoman.
List<BoxShadow> _sombraCarta(bool arriba) => pal.nocturno
    ? const []
    : arriba
        ? const [BoxShadow(color: Color(0x0A0F172A), blurRadius: 4, offset: Offset(0, 2)), BoxShadow(color: Color(0x6B0F172A), blurRadius: 48, offset: Offset(0, 24), spreadRadius: -28)]
        : const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 3, offset: Offset(0, 1))];

/// La que sale de la pila: por «›» o deslizando (de donde la dejó el dedo hacia la izquierda), o sellada.
class _Saliente {
  _Saliente.paso(this.fila, {required this.dxDesde, required this.giroDesde, required this.dxHasta, required this.giroHasta})
      : sello = false,
        hacia = '',
        izquierda = true,
        dyHasta = 0;

  _Saliente.sello(this.fila, {required this.hacia, required this.izquierda, required double ancho, required double alto})
      : sello = true,
        dxDesde = 0,
        giroDesde = 0,
        dxHasta = izquierda ? -1.28 * ancho : 1.24 * ancho,
        dyHasta = izquierda ? 0.06 * alto : -0.16 * alto,
        giroHasta = izquierda ? -12 : 12;

  final Map<String, dynamic> fila;
  final bool sello;
  final String hacia;
  final bool izquierda;
  final double dxDesde;
  final double giroDesde;
  final double dxHasta;
  final double dyHasta;
  final double giroHasta;
}

/// La que entra arriba: la anterior (desde la izquierda) o la deshecha (de vuelta por donde se fue, con su sello).
class _Entrante {
  _Entrante({required this.id, required this.dxDesde, this.dyDesde = 0, required this.giroDesde, this.hacia = '', this.izquierda = false});

  final int id;
  final double dxDesde;
  final double dyDesde;
  final double giroDesde;

  /// Con [hacia], es la deshecha: trae su sello, que se apaga al llegar.
  final String hacia;
  final bool izquierda;
}

/// Dónde va la tarjeta del puesto [p] (0 arriba; con decimales mientras sube).
({double dy, double escala, double opacidad}) _puesto(double p) {
  final q = p.clamp(0.0, 3.0);
  final hasta2 = math.min(q, 2.0);
  return (dy: 12 * hasta2, escala: 1 - 0.05 * hasta2, opacidad: (3 - q).clamp(0.0, 1.0));
}

class _Revisar extends StatefulWidget {
  const _Revisar({required this.e, required this.alAbrirFicha});

  final ProspectosEstado e;
  final Future<void> Function(int id) alAbrirFicha;

  @override
  State<_Revisar> createState() => _RevisarState();
}

class _RevisarState extends State<_Revisar> with TickerProviderStateMixin {
  late final AnimationController _mueve;
  late final AnimationController _vuelve;
  late final AnimationController _vuela;
  late final AnimationController _llega;

  // La de arriba, con el dedo.
  bool _dedo = false;
  double _dxCrudo = 0;
  double _dx = 0;
  double _giro = 0;

  /// Cuánto subieron las de detrás con el dedo (0 a 1, solo hacia la siguiente).
  double _k = 0;
  double _dxDesde = 0;
  double _giroDesde = 0;
  double _kDesde = 0;

  // La pila al moverse: un puesto de más (de 1 a 0, al subir) o de menos (de −1 a 0, al entrar una por arriba).
  double _desfaseDesde = 0;
  bool _desfaseConArriba = true;
  Curve _curvaMueve = _curvaSalida;
  double _dxAtrasDesde = 0;

  _Saliente? _sale;
  _Entrante? _entra;

  double _ancho = 320;
  double _alto = 520;
  DateTime? _avisoPrimero;

  ProspectosEstado get e => widget.e;

  @override
  void initState() {
    super.initState();
    _mueve = AnimationController(vsync: this, duration: const Duration(milliseconds: 380), value: 1)..addListener(_repintar);
    _vuelve = AnimationController(vsync: this, duration: const Duration(milliseconds: 300))..addListener(_alVolver);
    _vuela = AnimationController(vsync: this, duration: const Duration(milliseconds: 320))
      ..addListener(_repintar)
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed && mounted) setState(() => _sale = null);
      });
    _llega = AnimationController(vsync: this, duration: const Duration(milliseconds: 320))
      ..addListener(_repintar)
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed && mounted) setState(() => _entra = null);
      });
    e.alDevolver = _alDevolver;
  }

  @override
  void dispose() {
    if (e.alDevolver == _alDevolver) e.alDevolver = null;
    _mueve.dispose();
    _vuelve.dispose();
    _vuela.dispose();
    _llega.dispose();
    super.dispose();
  }

  void _repintar() {
    if (mounted) setState(() {});
  }

  void _alVolver() {
    final c = _curvaVuelta.transform(_vuelve.value);
    setState(() {
      _dx = _dxDesde * (1 - c);
      _giro = _giroDesde * (1 - c);
      _k = _kDesde * (1 - c);
    });
  }

  bool get _reducir => MediaQuery.disableAnimationsOf(context);

  /// El puesto de más (o de menos) que le queda a la pila mientras se mueve.
  double get _desfase => _desfaseDesde * (1 - _curvaMueve.transform(_mueve.value));

  void _mover(double desde, {required bool conArriba, required Curve curva, required int ms, double dxAtras = 0}) {
    _desfaseDesde = desde;
    _desfaseConArriba = conArriba;
    _curvaMueve = curva;
    _dxAtrasDesde = dxAtras;
    _mueve.duration = Duration(milliseconds: _reducir ? 1 : ms);
    _mueve.forward(from: 0);
  }

  Map<String, dynamic>? get _actual {
    final c = e.colaRevisar;
    return c.idx >= 0 && c.idx < c.filas.length ? c.filas[c.idx] : null;
  }

  /// La que se mira pasa a ser la del lugar [i] de la cola: se adelantan su ficha y la de la siguiente, y la tanda
  /// siguiente se pide antes de llegar al final.
  void _ir(int i) {
    final c = e.colaRevisar;
    c.idx = i;
    if (c.hayMas && i >= c.filas.length - 5) e.cargar(c, mas: true);
    if (i < c.filas.length) e.adelantarFicha(aInt(c.filas[i]['id']));
    if (i + 1 < c.filas.length) e.adelantarFicha(aInt(c.filas[i + 1]['id']));
    if (i + 2 < c.filas.length) e.adelantarFicha(aInt(c.filas[i + 2]['id']));
  }

  bool get _libre => _sale?.sello != true && _entra == null;

  // ── Moverse ────────────────────────────────────────────────

  void _siguiente({bool arrastre = false}) {
    final c = e.colaRevisar;
    if (c.idx >= c.filas.length - 1) {
      if (c.hayMas) {
        e.cargar(c, mas: true);
      } else {
        _volverASuSitio();
      }
      return;
    }
    final f = c.filas[c.idx];
    final k = _k;
    _vuelve.stop();
    setState(() {
      _sale = _Saliente.paso(f, dxDesde: _dx, giroDesde: _giro, dxHasta: -(_ancho + 48), giroHasta: arrastre ? -14 : 0);
      _dx = _giro = _k = _dxCrudo = 0;
    });
    _ir(c.idx + 1);
    _vuela.duration = Duration(milliseconds: _reducir ? 180 : (arrastre ? 240 : 320));
    _vuela.forward(from: 0);
    _mover(1 - k, conArriba: true, curva: _curvaSalida, ms: 380);
  }

  void _anterior({bool arrastre = false}) {
    final c = e.colaRevisar;
    if (c.idx <= 0 || !_libre) return;
    final dxAtras = _dx;
    _vuelve.stop();
    setState(() {
      _entra = _Entrante(id: aInt(c.filas[c.idx - 1]['id']), dxDesde: -(_ancho + 48), giroDesde: arrastre ? -14 : 0);
      _dx = _giro = _k = _dxCrudo = 0;
    });
    _ir(c.idx - 1);
    _llega.duration = Duration(milliseconds: _reducir ? 180 : 320);
    _llega.forward(from: 0);
    _mover(-1, conArriba: false, curva: _curvaVuelta, ms: 300, dxAtras: dxAtras);
  }

  void _volverASuSitio() {
    _dxDesde = _dx;
    _giroDesde = _giro;
    _kDesde = _k;
    _vuelve.duration = Duration(milliseconds: _reducir ? 1 : 300);
    _vuelve.forward(from: 0);
  }

  /// «Deshacer» (o una decisión que el servidor no aceptó): la tarjeta vuelve por donde se fue, con su sello, que se
  /// apaga al llegar, y las de detrás bajan un puesto.
  void _alDevolver(DecisionPendiente p) {
    if (!mounted || p.desde != e.estadoRevisar) return;
    final izquierda = p.hacia == 'no_calificado';
    setState(() {
      _entra = _Entrante(
        id: p.id,
        dxDesde: izquierda ? -1.28 * _ancho : 1.24 * _ancho,
        dyDesde: izquierda ? 0.06 * _alto : -0.16 * _alto,
        giroDesde: izquierda ? -12 : 12,
        hacia: p.hacia,
        izquierda: izquierda,
      );
    });
    _llega.duration = Duration(milliseconds: _reducir ? 180 : 560);
    _llega.forward(from: 0);
    _mover(-1, conArriba: false, curva: _curvaSalida, ms: 420);
  }

  // ── El dedo ────────────────────────────────────────────────

  void _empieza(DragStartDetails d) {
    if (!_libre || _actual == null) return;
    _vuelve.stop();
    _dedo = true;
    _dxCrudo = _dx;
  }

  void _arrastra(DragUpdateDetails d) {
    if (!_dedo) return;
    final c = e.colaRevisar;
    _dxCrudo += d.delta.dx;
    final hay = c.idx < c.filas.length - 1;
    final libre = _dxCrudo <= 0 ? (hay || c.hayMas) : c.idx > 0;
    setState(() {
      _dx = libre ? _dxCrudo : _dxCrudo * 0.25;
      _giro = libre && !_reducir ? (_dxCrudo / 20).clamp(-12.0, 12.0) : 0;
      _k = hay && _dxCrudo < 0 ? math.min(1.0, -_dxCrudo / (_ancho * 0.6)) : 0;
    });
  }

  void _suelta(DragEndDetails d) {
    if (!_dedo) return;
    _dedo = false;
    final v = (d.primaryVelocity ?? 0) / 1000;
    final rapido = v.abs() > 0.5;
    final lejos = rapido || _dxCrudo.abs() > _ancho * 0.3;
    // Cuando decide la velocidad, el lado es el del lanzamiento, no el de dónde quedó el dedo.
    final derecha = (rapido ? v : _dxCrudo) > 0;
    final c = e.colaRevisar;
    final hay = c.idx < c.filas.length - 1;
    if (lejos && !derecha && hay) return _siguiente(arrastre: true);
    if (lejos && derecha && c.idx > 0) return _anterior(arrastre: true);
    _volverASuSitio();
    if (!lejos) return;
    if (derecha) {
      final ahora = DateTime.now();
      if (_avisoPrimero == null || ahora.difference(_avisoPrimero!) > const Duration(seconds: 2)) {
        _avisoPrimero = ahora;
        avisoSobreLaBarra(context, 'Este es el primero.', margenAbajo: 80);
      }
    } else if (c.hayMas) {
      e.cargar(c, mas: true);
    } else {
      avisoSobreLaBarra(context, 'No hay más en ${e.estado(c.estado)?.plural ?? 'este estado'}.', margenAbajo: 80);
    }
  }

  void _cancela() {
    if (!_dedo) return;
    _dedo = false;
    _volverASuSitio();
  }

  // ── Decidir ────────────────────────────────────────────────

  Future<void> _elegirEstado() async {
    final r = await _hojaEstados(context, e, actual: e.estadoRevisar, conteos: e.conteos);
    if (r != null && r.isNotEmpty) e.revisarEstado(r);
  }

  Future<void> _decidir(Map<String, dynamic> f, String hacia, {String tipo = 'estado'}) async {
    if (!_libre || _sale != null) return;
    final id = aInt(f['id']);
    var obs = '';
    if (hacia == 'no_calificado') {
      final m = await pedirMotivoNoCalifica(context, e);
      if (m == null || !mounted) return;
      obs = m;
    }
    if (!_libre || _sale != null || _actual == null || aInt(_actual!['id']) != id) return;
    HapticFeedback.lightImpact();
    final izquierda = hacia == 'no_calificado';
    setState(() => _sale = _Saliente.sello(f, hacia: hacia, izquierda: izquierda, ancho: _ancho, alto: _alto));
    _vuela.duration = Duration(milliseconds: _reducir ? 520 : 800);
    _vuela.forward(from: 0);
    // A los 340 ms se apunta la decisión y sube la siguiente; el sello sigue volando encima.
    await Future<void>.delayed(Duration(milliseconds: _reducir ? 300 : 340));
    if (!mounted) return;
    e.decidir(id, hacia, tipo: tipo, obs: obs);
    _mover(1, conArriba: true, curva: _curvaSalida, ms: 380);
    final sig = _actual;
    if (sig != null) e.adelantarFicha(aInt(sig['id']));
  }

  Future<void> _mas(Map<String, dynamic> f) async {
    final id = aInt(f['id']);
    final ficha = e.fichas[id];
    if (ficha == null) return;
    final r = await hojaMasAcciones(context, e, ficha, conFicha: true);
    if (r == null || !mounted) return;
    if (r == 'ficha') return widget.alAbrirFicha(id);
    if (r.startsWith('estado:')) return _decidir(f, r.substring(7));
    if (r == 'restablecer') return _decidir(f, 'activo', tipo: 'restablecer');
    await pasoInmediato(context, e, ficha, r);
  }

  // ── Pintar ─────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = e.colaRevisar;
    final actual = _actual;
    if (actual != null) e.adelantarFicha(aInt(actual['id']));
    final ficha = actual == null ? null : e.fichas[aInt(actual['id'])];
    final numero = c.cargada ? c.total : (e.conteos[c.estado] ?? 0);
    final hay = c.idx < c.filas.length - 1 || c.hayMas;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // El estado a la izquierda; «3 de 12» y ‹ › a la derecha (`.pager` de la web).
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
          child: Row(
            children: [
              // Con todo el sitio libre a su disposición: con un `Spacer` al lado se quedaba con la mitad y el nombre del
              // estado no cabía (salía solo el punto).
              Expanded(child: Align(alignment: Alignment.centerLeft, child: _PastillaSelector(e: e, clave: c.estado, numero: numero, conNumero: false, alTocar: _elegirEstado))),
              if (actual != null) ...[
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: '${c.idx + 1}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: prTinta)),
                    TextSpan(text: ' de $numero', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: prGris)),
                  ]),
                  style: const TextStyle(fontFeatures: prTabular),
                ),
                const SizedBox(width: 8),
                _Redondo(clave: 'pila_anterior', icono: Icons.chevron_left_rounded, ayuda: 'Anterior', alTocar: c.idx > 0 && _libre ? () => _anterior() : null),
                const SizedBox(width: 8),
                _Redondo(clave: 'pila_siguiente', icono: Icons.chevron_right_rounded, ayuda: 'Siguiente', alTocar: hay && _libre ? () => _siguiente() : null),
              ],
            ],
          ),
        ),
        Expanded(
          child: !c.cargada && c.cargando
              ? const CargandoFicha()
              : (!c.cargada && c.error != null)
                  ? CargandoFicha(error: c.error, alReintentar: () => e.cargar(c))
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                      child: LayoutBuilder(builder: (context, caja) {
                        _ancho = caja.maxWidth;
                        _alto = math.min(caja.maxHeight, 660);
                        return Align(alignment: Alignment.topCenter, child: SizedBox(height: _alto, child: _pila(c)));
                      }),
                    ),
        ),
        Material(
          color: prSuelo,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: actual == null
                ? const SizedBox(height: 52)
                : (!e.puedeEditar
                    ? BarraDecision(e: e, acciones: const {}, alDecidir: (_) {}, alMas: () {}, alVerFicha: () => widget.alAbrirFicha(aInt(actual['id'])))
                    : BarraDecision(
                        e: e,
                        acciones: ficha == null ? null : aMapa(ficha['acciones']),
                        ocupada: !_libre || _sale != null,
                        alDecidir: (h) => _decidir(actual, h),
                        alMas: () => _mas(actual),
                        alVerFicha: () => widget.alAbrirFicha(aInt(actual['id'])),
                      )),
          ),
        ),
      ],
    );
  }

  Widget _pila(ColaProspectos c) {
    final hijos = <Widget>[];
    if (c.filas.isEmpty || c.idx >= c.filas.length) {
      hijos.add(Positioned.fill(bottom: 24, child: _Fin(e: e, c: c, alElegir: _elegirEstado)));
    }
    // De atrás hacia adelante: la del puesto 3 (invisible, de ahí aparece), la 2, la 1 y la de arriba.
    for (var i = 3; i >= 0; i--) {
      final j = c.idx + i;
      if (j < 0 || j >= c.filas.length) continue;
      final f = c.filas[j];
      final arriba = i == 0;
      final entra = _entra;
      final entrando = arriba && entra != null && entra.id == aInt(f['id']);
      // La de arriba se mueve con la pila solo al subir (la que entra trae su propio camino); las de detrás, siempre, y
      // suben con el dedo hacia la siguiente.
      final p = arriba ? (_desfaseConArriba && entra == null ? _desfase : 0.0) : i + _desfase - _k;
      final pos = _puesto(p < 0 ? 0 : p);
      var dx = 0.0;
      var dy = pos.dy;
      var giro = 0.0;
      var tinte = 0.0;
      var sello = 0.0;
      if (arriba && entrando) {
        final t = _llega.value;
        final conSello = entra.hacia.isNotEmpty;
        final vuelo = _curvaSalida.transform(conSello ? (t * 560 / 420).clamp(0.0, 1.0) : t);
        dx = entra.dxDesde * (1 - vuelo);
        dy = entra.dyDesde * (1 - vuelo);
        giro = entra.giroDesde * (1 - vuelo);
        if (conSello) {
          final apaga = ((t * 560 - 360) / 200).clamp(0.0, 1.0);
          tinte = sello = 1 - apaga;
        }
      } else if (arriba) {
        dx = _dx;
        giro = _giro;
      } else if (i == 1 && !_desfaseConArriba && _dxAtrasDesde != 0 && _mueve.isAnimating) {
        // La que estaba arriba al entrar la anterior: vuelve de donde la dejó el dedo a su puesto, detrás.
        dx = _dxAtrasDesde * (1 - _curvaMueve.transform(_mueve.value));
      }
      Widget carta = _Carta(e: e, f: f, arriba: arriba, alVerFicha: () => widget.alAbrirFicha(aInt(f['id'])));
      if (tinte > 0 || sello > 0) carta = _ConSello(estado: e.estado(entra?.hacia ?? ''), hacia: entra?.hacia ?? '', izquierda: entra?.izquierda ?? false, tinte: tinte, sello: sello, escala: 1, child: carta);
      carta = Transform.translate(
        offset: Offset(dx, dy),
        child: Transform.rotate(
          angle: giro * math.pi / 180,
          alignment: Alignment.bottomCenter,
          child: Transform.scale(scale: pos.escala, alignment: Alignment.bottomCenter, child: carta),
        ),
      );
      if (pos.opacidad < 1) carta = Opacity(opacity: pos.opacidad, child: carta);
      if (arriba) {
        carta = GestureDetector(
          key: const ValueKey('carta_arriba'),
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: _empieza,
          onHorizontalDragUpdate: _arrastra,
          onHorizontalDragEnd: _suelta,
          onHorizontalDragCancel: _cancela,
          child: carta,
        );
      } else {
        carta = IgnorePointer(child: carta);
      }
      hijos.add(Positioned.fill(key: ValueKey('carta_${aInt(f['id'])}'), child: carta));
    }
    // La que sale va encima de todo.
    final s = _sale;
    if (s != null) {
      final t = _vuela.value;
      double dx, dy, giro, tinte = 0, sello = 0, escalaSello = 1, opacidad = 1;
      if (s.sello) {
        final ms = t * (_vuela.duration?.inMilliseconds ?? 800);
        if (_reducir) {
          tinte = sello = 1;
          opacidad = 1 - ((ms - 300) / 220).clamp(0.0, 1.0);
          dx = dy = giro = 0;
        } else {
          final sp = (ms / 260).clamp(0.0, 1.0);
          sello = (sp / 0.65).clamp(0.0, 1.0);
          escalaSello = sp < 0.65 ? 1.5 - 0.54 * _curvaSalida.transform(sp / 0.65) : 0.96 + 0.04 * ((sp - 0.65) / 0.35);
          tinte = (ms / 200).clamp(0.0, 1.0);
          final vuelo = _curvaVuelta.transform(((ms - 340) / 460).clamp(0.0, 1.0));
          dx = s.dxHasta * vuelo;
          dy = s.dyHasta * vuelo;
          giro = s.giroHasta * vuelo;
        }
      } else {
        final v = _reducir ? 0.0 : _curvaSalida.transform(t);
        dx = s.dxDesde + (s.dxHasta - s.dxDesde) * v;
        dy = 0;
        giro = s.giroDesde + (s.giroHasta - s.giroDesde) * v;
        if (_reducir) opacidad = 1 - t;
      }
      Widget carta = _Carta(e: e, f: s.fila, arriba: true, alVerFicha: () {});
      if (s.sello) carta = _ConSello(estado: e.estado(s.hacia), hacia: s.hacia, izquierda: s.izquierda, tinte: tinte, sello: sello, escala: escalaSello, child: carta);
      carta = Transform.translate(offset: Offset(dx, dy), child: Transform.rotate(angle: giro * math.pi / 180, alignment: Alignment.bottomCenter, child: carta));
      if (opacidad < 1) carta = Opacity(opacity: opacidad.clamp(0.0, 1.0), child: carta);
      hijos.add(Positioned.fill(key: const ValueKey('carta_saliente'), child: IgnorePointer(child: carta)));
    }
    return Stack(clipBehavior: Clip.none, children: hijos);
  }
}

/// Un botón redondo de 44 (volver, ‹ y ›), blanco con su sombra, como `.redondo` de la web.
class _Redondo extends StatelessWidget {
  const _Redondo({required this.clave, required this.icono, required this.ayuda, required this.alTocar});

  final String clave;
  final IconData icono;
  final String ayuda;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final activo = alTocar != null;
    return Tooltip(
      message: ayuda,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 160),
        opacity: activo ? 1 : 0.4,
        child: _AlPresionar(
          escala: 0.94,
          child: Material(
            key: ValueKey(clave),
            color: prPapel,
            shape: CircleBorder(side: BorderSide(color: pal.nocturno ? prLinea : const Color(0x0F0F172A))),
            elevation: activo && !pal.nocturno ? 1 : 0,
            shadowColor: const Color(0x330F172A),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: alTocar,
              child: SizedBox(width: 44, height: 44, child: Icon(icono, size: 24, color: prTinta)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lo que se presiona se encoge un poco mientras está el dedo encima (`:active { transform: scale(.97) }`).
class _AlPresionar extends StatefulWidget {
  const _AlPresionar({required this.child, this.escala = 0.97});

  final Widget child;
  final double escala;

  @override
  State<_AlPresionar> createState() => _AlPresionarState();
}

class _AlPresionarState extends State<_AlPresionar> {
  bool _abajo = false;

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => setState(() => _abajo = true),
        onPointerUp: (_) => setState(() => _abajo = false),
        onPointerCancel: (_) => setState(() => _abajo = false),
        child: AnimatedScale(scale: _abajo ? widget.escala : 1, duration: const Duration(milliseconds: 120), curve: _curvaSalida, child: widget.child),
      );
}

/// La tarjeta del candidato (`cartaHtml` de la web): la foto, el nombre, cuántos años y de dónde, y el cargo; debajo
/// los datos para decidir —Prueba, Formulario, Cita y Registrado—, y «Ver ficha completa». En una tarjeta baja (casi
/// todo teléfono), la foto va al lado del nombre, como la web en las pantallas bajas.
class _Carta extends StatelessWidget {
  const _Carta({required this.e, required this.f, required this.arriba, required this.alVerFicha});

  final ProspectosEstado e;
  final Map<String, dynamic> f;
  final bool arriba;
  final VoidCallback alVerFicha;

  @override
  Widget build(BuildContext context) {
    final est = e.estado(aTexto(f['estado']));
    final ficha = e.fichas[aInt(f['id'])];
    final foto = aTexto(ficha?['foto_mini']).isNotEmpty ? aTexto(ficha?['foto_mini']) : aTexto(f['foto']);
    final meta = [
      if (aInt(f['edad']) > 0) '${aInt(f['edad'])} años',
      if (aTexto(f['lugar']).isNotEmpty) aTexto(f['lugar']),
    ].join(' · ');
    return Container(
      decoration: BoxDecoration(
        color: prPapel,
        borderRadius: BorderRadius.circular(28),
        boxShadow: _sombraCarta(arriba),
        border: Border.all(color: pal.nocturno ? prLinea : const Color(0x0F0F172A)),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(builder: (context, caja) {
        final baja = caja.maxHeight < 600;
        final muyBaja = caja.maxHeight < 500;
        final cargo = aTexto(f['cargo']);
        final chip = Container(
          margin: EdgeInsets.only(top: baja ? (muyBaja ? 6 : 8) : 10),
          padding: EdgeInsets.symmetric(horizontal: baja ? 10 : 12, vertical: baja ? 4 : 6),
          decoration: BoxDecoration(color: _sueloWeb, borderRadius: BorderRadius.circular(999)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.work_outline_rounded, size: 16, color: prTinta2),
              const SizedBox(width: 6),
              Flexible(
                child: Text(cargo.isEmpty ? 'Sin cargo elegido' : cargo,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: baja ? 13 : 14, fontWeight: cargo.isEmpty ? FontWeight.w500 : FontWeight.w600, color: cargo.isEmpty ? prGris : prTinta2)),
              ),
            ],
          ),
        );
        final avatar = Container(
          padding: EdgeInsets.all(baja ? 3 : 4),
          decoration: BoxDecoration(color: prPapel, shape: BoxShape.circle, border: Border.all(color: prLinea)),
          child: FotoProspecto(api: e.api, url: foto, iniciales: aTexto(f['iniciales']), lado: baja ? 66 : 92, color: est?.color),
        );
        final nombre = Text(aTexto(f['nombre']),
            textAlign: baja ? TextAlign.start : TextAlign.center,
            style: TextStyle(fontSize: baja ? 20 : 24, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: baja ? -0.3 : -0.5, color: prTinta));
        final metaT = meta.isEmpty ? null : Text(meta, style: TextStyle(fontSize: baja ? 14 : 15, color: prGris));
        final heroe = baja
            ? Padding(
                padding: EdgeInsets.only(top: muyBaja ? 2 : 6, bottom: muyBaja ? 10 : 14),
                child: Row(
                  children: [
                    avatar,
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [nombre, if (metaT != null) Padding(padding: const EdgeInsets.only(top: 4), child: metaT), chip],
                      ),
                    ),
                  ],
                ),
              )
            : Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(
                  children: [
                    avatar,
                    const SizedBox(height: 12),
                    nombre,
                    if (metaT != null) Padding(padding: const EdgeInsets.only(top: 4), child: metaT),
                    chip,
                  ],
                ),
              );
        final vertical = muyBaja ? 8.0 : (baja ? 10.0 : 11.0);
        Widget dato(String etiqueta, Widget valor) => Container(
              padding: EdgeInsets.symmetric(vertical: vertical),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: prLinea))),
              child: Row(
                children: [
                  SizedBox(width: 92, child: Text(etiqueta, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: prGris))),
                  const SizedBox(width: 12),
                  Expanded(child: valor),
                ],
              ),
            );
        final datos = Column(
          children: [
            dato('Prueba', _DatoPrueba(p: aMapa(f['prueba']))),
            dato('Formulario', _DatoFormulario(f: f)),
            dato('Cita', _DatoCita(c: aMapa(f['cita']))),
            if (aTexto(f['hace']).isNotEmpty || aTexto(f['registrado']).isNotEmpty) dato('Registrado', _DatoDosLineas(arriba: aTexto(f['hace']), abajo: aTexto(f['registrado']))),
          ],
        );
        return Column(
          children: [
            Expanded(
              child: LayoutBuilder(builder: (context, cuerpo) {
                final arribaPad = muyBaja ? 12.0 : 20.0;
                return SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(20, arribaPad, 20, 4),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: math.max(0.0, cuerpo.maxHeight - arribaPad - 4)),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [heroe, datos]),
                  ),
                );
              }),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(12, muyBaja ? 0 : 4, 12, muyBaja ? 10 : 12),
              child: _AlPresionar(
                escala: 0.98,
                child: Material(
                  color: _sueloWeb,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    key: ValueKey('ver_ficha_${aInt(f['id'])}'),
                    borderRadius: BorderRadius.circular(16),
                    onTap: alVerFicha,
                    child: SizedBox(
                      height: muyBaja ? 44 : 48,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('Ver ficha completa', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: prTinta)),
                          const SizedBox(width: 6),
                          Icon(Icons.chevron_right_rounded, size: 20, color: prTinta),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      }),
    );
  }
}

/// Una etiqueta de la tarjeta (`.et` de la web).
class _Et extends StatelessWidget {
  const _Et({required this.texto, required this.tinta, required this.fondo, this.icono});

  final String texto;
  final Color tinta;
  final Color fondo;
  final IconData? icono;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 24),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(8)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icono != null) ...[Icon(icono, size: 14, color: tinta), const SizedBox(width: 4)],
            Flexible(child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, height: 1.25, color: tinta))),
          ],
        ),
      );
}

class _DatoPrueba extends StatelessWidget {
  const _DatoPrueba({required this.p});

  final Map<String, dynamic> p;

  @override
  Widget build(BuildContext context) {
    if (p.isEmpty) return Text('Sin hacer', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: prGris));
    if (!aBool(p['hecha'])) return Align(alignment: Alignment.centerLeft, child: _Et(texto: 'Sin terminar', tinta: prAmbar, fondo: prAmbarVelo, icono: Icons.schedule_rounded));
    final (tinta, _) = tonoDePrueba(aTexto(p['tono']));
    final score = aInt(p['score']).clamp(0, 100);
    final clasificacion = aTexto(p['clasificacion']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text.rich(
              TextSpan(children: [
                TextSpan(text: '$score', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.4, height: 1, color: prTinta)),
                TextSpan(text: '/100', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: prGris)),
              ]),
              style: const TextStyle(fontFeatures: prTabular),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 8,
                  child: Stack(
                    children: [
                      Positioned.fill(child: ColoredBox(color: prLinea)),
                      FractionallySizedBox(widthFactor: score / 100, child: Container(decoration: BoxDecoration(color: tinta, borderRadius: BorderRadius.circular(4)))),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        if (clasificacion.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(clasificacion, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: tinta))),
      ],
    );
  }
}

/// El formulario complementario (`datoFormulario` de la web): «Enviado» solo mientras no lo haya firmado.
class _DatoFormulario extends StatelessWidget {
  const _DatoFormulario({required this.f});

  final Map<String, dynamic> f;

  @override
  Widget build(BuildContext context) {
    final estado = aTexto(f['complementario']);
    final (texto, tinta, fondo, icono) = switch (estado) {
      'firmado' => ('Firmado', prVerde, prVerdeVelo, Icons.check_rounded),
      'rechazado' => ('Rechazado', prRojo, prRojoVelo, Icons.close_rounded),
      'en_progreso' => ('Lo está llenando', prAmbar, prAmbarVelo, Icons.schedule_rounded),
      _ => ('No lo ha llenado', prGris, _sueloWeb, null),
    };
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        _Et(texto: texto, tinta: tinta, fondo: fondo, icono: icono),
        if (aBool(f['enviado']) && estado != 'firmado') _Et(texto: 'Enviado', tinta: prAzul, fondo: pal.claro(const Color(0xFFDBEAFE)), icono: Icons.send_rounded),
      ],
    );
  }
}

class _DatoCita extends StatelessWidget {
  const _DatoCita({required this.c});

  final Map<String, dynamic> c;

  @override
  Widget build(BuildContext context) {
    if (aTexto(c['texto']).isEmpty) return Text('Sin cita', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: prGris));
    return _DatoDosLineas(arriba: aTexto(c['texto']), abajo: aTexto(c['lugar']));
  }
}

class _DatoDosLineas extends StatelessWidget {
  const _DatoDosLineas({required this.arriba, required this.abajo});

  final String arriba;
  final String abajo;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (arriba.isNotEmpty) Text(arriba, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.35, color: prTinta)),
          if (abajo.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(abajo, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: prGris, fontFeatures: prTabular))),
        ],
      );
}

/// El sello (`.carta-tinte` y `.sello` de la web): la tarjeta teñida del estado nuevo, con su borde, y su nombre
/// estampado (avanzar a la izquierda girado −12°, «No califica» a la derecha girado 12°).
class _ConSello extends StatelessWidget {
  const _ConSello({required this.estado, required this.hacia, required this.izquierda, required this.tinte, required this.sello, required this.escala, required this.child});

  final EstadoProspecto? estado;
  final String hacia;
  final bool izquierda;
  final double tinte;
  final double sello;
  final double escala;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tono = pal.oscuro(estado?.tono ?? const Color(0xFF1D4ED8));
    final color = estado?.color ?? const Color(0xFF3B82F6);
    final texto = (hacia == 'no_calificado' ? 'No califica' : (estado?.label ?? hacia)).toUpperCase();
    final rot = (izquierda ? 12 : -12) * math.pi / 180;
    return Stack(
      children: [
        Positioned.fill(child: child),
        if (tinte > 0)
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: tinte.clamp(0.0, 1.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: tono, width: 3),
                  ),
                ),
              ),
            ),
          ),
        if (sello > 0)
          Positioned(
            top: 64,
            left: izquierda ? null : 20,
            right: izquierda ? 20 : null,
            child: IgnorePointer(
              child: Opacity(
                opacity: sello.clamp(0.0, 1.0),
                child: Transform.rotate(
                  angle: rot,
                  child: Transform.scale(
                    scale: escala,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 7),
                      decoration: BoxDecoration(
                        color: prPapel.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: tono, width: 3.5),
                      ),
                      child: Text(texto, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: 1.3, height: 1, color: tono)),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Lo que ocupa el sitio de la pila cuando no hay a quién revisar (`.carta-msg` de la web).
class _Fin extends StatelessWidget {
  const _Fin({required this.e, required this.c, required this.alElegir});

  final ProspectosEstado e;
  final ColaProspectos c;
  final VoidCallback alElegir;

  @override
  Widget build(BuildContext context) {
    if (c.hayMas || c.cargando) return const CargandoFicha();
    if (c.error != null) return CargandoFicha(error: c.error, alReintentar: () => e.cargar(c, mas: true));
    final est = e.estado(c.estado);
    final vacia = c.filas.isEmpty;
    final color = est?.color ?? prGris;
    return Container(
      decoration: BoxDecoration(color: prPapel, borderRadius: BorderRadius.circular(28), boxShadow: _sombraCarta(false), border: Border.all(color: prLinea)),
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.14), shape: BoxShape.circle),
            child: Icon(vacia ? Icons.inbox_outlined : Icons.task_alt_rounded, size: 30, color: pal.oscuro(est?.tono ?? const Color(0xFF475569))),
          ),
          const SizedBox(height: 16),
          Text(vacia ? 'No hay ${(est?.plural ?? 'prospectos').toLowerCase()}' : 'Revisaste todos los ${(est?.plural ?? '').toLowerCase()}',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: prTinta)),
          const SizedBox(height: 8),
          Text('Elige otro estado para seguir revisando.', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: prGris)),
          const SizedBox(height: 16),
          OutlinedButton.icon(onPressed: alElegir, icon: const Icon(Icons.swap_horiz_rounded), label: const Text('Ver otro estado')),
        ],
      ),
    );
  }
}

// ── Lista ─────────────────────────────────────────────────────

class _Lista extends StatefulWidget {
  const _Lista({required this.e, required this.alAbrirFicha});

  final ProspectosEstado e;
  final Future<void> Function(int id) alAbrirFicha;

  @override
  State<_Lista> createState() => _ListaState();
}

class _ListaState extends State<_Lista> {
  late final _buscar = TextEditingController(text: widget.e.lista.q);
  final _scroll = ScrollController();
  Timer? _demora;

  ProspectosEstado get e => widget.e;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final l = e.lista;
      if (l.hayMas && !l.cargando && _scroll.position.pixels > _scroll.position.maxScrollExtent - 400) e.cargar(l, mas: true);
    });
  }

  @override
  void dispose() {
    _demora?.cancel();
    _buscar.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _alEscribir(String t) {
    _demora?.cancel();
    _demora = Timer(const Duration(milliseconds: 380), () => e.filtrarLista(q: t.trim()));
    setState(() {});
  }

  Future<void> _elegirEstado() async {
    final l = e.lista;
    final cs = l.filtrada ? l.conteos : e.conteos;
    final r = await _hojaEstados(context, e, actual: l.estado, conteos: cs, conTodos: true);
    if (r != null) e.filtrarLista(estado: r);
  }

  Future<void> _elegirCargo() async {
    final r = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: prPapel,
      builder: (_) => _HojaCargos(cargos: e.cargos, actual: e.lista.cargo),
    );
    if (r != null) e.filtrarLista(cargo: r);
  }

  @override
  Widget build(BuildContext context) {
    final l = e.lista;
    final cs = l.filtrada ? l.conteos : e.conteos;
    final numero = l.estado.isEmpty ? cs.values.fold<int>(0, (a, b) => a + b) : (cs[l.estado] ?? l.total);
    String? cargo;
    for (final c in e.cargos) {
      if (c.id == l.cargo) cargo = c.nombre;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            children: [
              Flexible(child: _PastillaSelector(e: e, clave: l.estado, numero: l.cargada ? l.total : numero, alTocar: _elegirEstado)),
              if (e.cargos.isNotEmpty) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: _FiltroCargo(texto: cargo, alTocar: _elegirCargo, alQuitar: l.cargo > 0 ? () => e.filtrarLista(cargo: 0) : null),
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            key: const ValueKey('buscar_prospecto'),
            controller: _buscar,
            onChanged: _alEscribir,
            textInputAction: TextInputAction.search,
            style: TextStyle(fontSize: 16, color: prTinta),
            decoration: InputDecoration(
              hintText: 'Nombre, apellido o cédula',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _buscar.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Borrar',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _buscar.clear();
                        _alEscribir('');
                      },
                    ),
              filled: true,
              fillColor: prPapel,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: prLinea)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: prLinea)),
            ),
          ),
        ),
        Expanded(
          child: !l.cargada
              ? CargandoFicha(error: l.error, alReintentar: () => e.cargar(l))
              : RefreshIndicator(
                  onRefresh: () => e.cargar(l),
                  child: l.filas.isEmpty
                      ? ListView(children: [
                          Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(l.q.trim().isEmpty ? 'No hay prospectos aquí.' : 'Nadie con «${l.q.trim()}».',
                                textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: prGris)),
                          ),
                        ])
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 90),
                          itemCount: l.filas.length + (l.hayMas ? 1 : 0),
                          itemBuilder: (_, i) {
                            if (i >= l.filas.length) {
                              return const Padding(padding: EdgeInsets.all(18), child: Center(child: CircularProgressIndicator()));
                            }
                            final f = l.filas[i];
                            return _FilaLista(e: e, f: f, alTocar: () => widget.alAbrirFicha(aInt(f['id'])));
                          },
                        ),
                ),
        ),
      ],
    );
  }
}

class _FilaLista extends StatelessWidget {
  const _FilaLista({required this.e, required this.f, required this.alTocar});

  final ProspectosEstado e;
  final Map<String, dynamic> f;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final est = e.estado(aTexto(f['estado']));
    final sub = aTexto(f['cargo']);
    // La fecha de la postulación (la web, 8d37d3e9): «29/10/2026 · hace 2 días».
    final fecha = [aTexto(f['registrado']), aTexto(f['hace'])].where((t) => t.isNotEmpty).join(' · ');
    final etiquetas = etiquetasDeFila(f);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: prPapel,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FotoProspecto(api: e.api, url: aTexto(f['foto']), iniciales: aTexto(f['iniciales']), lado: 48, color: est?.color),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(aTexto(f['nombre']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: prTinta)),
                      if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: prTinta2)),
                      if (fecha.isNotEmpty)
                        Text(fecha, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: prGris, fontFeatures: prTabular)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          PastillaEstado(estado: est, texto: aTexto(f['estado_label']).isEmpty ? (est?.label ?? '') : aTexto(f['estado_label'])),
                          if (etiquetas.isNotEmpty) etiquetas.first,
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Citas ─────────────────────────────────────────────────────

class _Citas extends StatelessWidget {
  const _Citas({required this.e, required this.alAbrirFicha});

  final ProspectosEstado e;
  final Future<void> Function(int id) alAbrirFicha;

  Future<void> _accion(BuildContext context, Map<String, dynamic> datos) async {
    final mensajero = ScaffoldMessenger.of(context);
    try {
      final msg = await e.accionCitas(datos);
      mensajero.showSnackBar(SnackBar(content: Text(msg.isEmpty ? 'Listo.' : msg)));
    } on ApiError catch (x) {
      mensajero.showSnackBar(SnackBar(content: Text(x.mensaje), backgroundColor: const Color(0xFF991B1B)));
    }
  }

  Future<void> _nuevos(BuildContext context) async {
    final c = e.citas ?? const <String, dynamic>{};
    final lugares = (c['lugares'] is List ? c['lugares'] as List : const []).map(aTexto).where((t) => t.isNotEmpty).toList();
    final datos = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: prPapel,
      builder: (_) => _HojaHorarios(hoy: e.hoy, lugares: lugares),
    );
    if (datos != null && context.mounted) await _accion(context, datos);
  }

  @override
  Widget build(BuildContext context) {
    final c = e.citas;
    if (c == null) return CargandoFicha(error: e.errorCitas, alReintentar: e.cargarCitas);
    final dias = aListaDeMapas(c['dias']);
    final editar = aBool(c['puede_editar']);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: editar
          ? FloatingActionButton.extended(
              key: const ValueKey('nuevos_horarios'),
              onPressed: () => _nuevos(context),
              icon: const Icon(Icons.add),
              label: const Text('Horarios'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: e.cargarCitas,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
          children: [
            if (dias.isEmpty)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Text(editar ? 'No hay horarios de entrevista desde hoy. Crea los de un día con «Horarios».' : 'No hay horarios de entrevista desde hoy.',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: prGris)),
              ),
            for (final d in dias) _Dia(e: e, dia: d, editar: editar, alAccion: (x) => _accion(context, x), alAbrirFicha: alAbrirFicha),
          ],
        ),
      ),
    );
  }
}

class _Dia extends StatelessWidget {
  const _Dia({required this.e, required this.dia, required this.editar, required this.alAccion, required this.alAbrirFicha});

  final ProspectosEstado e;
  final Map<String, dynamic> dia;
  final bool editar;
  final void Function(Map<String, dynamic>) alAccion;
  final Future<void> Function(int id) alAbrirFicha;

  @override
  Widget build(BuildContext context) {
    final slots = aListaDeMapas(dia['slots']);
    final libres = slots.where((s) => aTexto(s['estado']) != 'tomada').length;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(color: prPapel, borderRadius: BorderRadius.circular(22), boxShadow: prSombra),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(aTexto(dia['titulo']), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: prTinta))),
              Text('$libres libre${libres == 1 ? '' : 's'}', style: TextStyle(fontSize: 13.5, color: prGris)),
              if (editar && libres > 0)
                PopupMenuButton<String>(
                  tooltip: 'Más',
                  onSelected: (_) async {
                    final si = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('¿Borrar los horarios libres?'),
                        content: Text('Se borran los $libres horarios libres de ${aTexto(dia['titulo'])}. Los tomados se quedan.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancelar')),
                          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Borrar')),
                        ],
                      ),
                    );
                    if (si == true) alAccion({'accion': 'eliminar_fecha', 'fecha': aTexto(dia['fecha'])});
                  },
                  itemBuilder: (_) => const [PopupMenuItem(value: 'borrar', child: Text('Borrar los libres del día'))],
                ),
            ],
          ),
          const SizedBox(height: 4),
          for (final s in slots) _Slot(e: e, s: s, editar: editar, alAccion: alAccion, alAbrirFicha: alAbrirFicha),
        ],
      ),
    );
  }
}

class _Slot extends StatelessWidget {
  const _Slot({required this.e, required this.s, required this.editar, required this.alAccion, required this.alAbrirFicha});

  final ProspectosEstado e;
  final Map<String, dynamic> s;
  final bool editar;
  final void Function(Map<String, dynamic>) alAccion;
  final Future<void> Function(int id) alAbrirFicha;

  @override
  Widget build(BuildContext context) {
    final tomada = aTexto(s['estado']) == 'tomada';
    final p = aMapa(s['prospecto']);
    final lugar = aTexto(s['lugar']);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: p.isEmpty ? null : () => alAbrirFicha(aInt(p['id'])),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            SizedBox(
              width: 84,
              child: Text(aTexto(s['hora_texto']), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: prTinta, fontFeatures: prTabular)),
            ),
            Expanded(
              child: p.isNotEmpty
                  ? Row(
                      children: [
                        FotoProspecto(api: e.api, url: aTexto(p['foto_mini']), iniciales: inicialesDe(aTexto(p['nombre'])), lado: 36),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(aTexto(p['nombre']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: prTinta)),
                              Text([aTexto(p['cargo']), lugar].where((t) => t.isNotEmpty).join(' · '),
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: prGris)),
                            ],
                          ),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tomada ? 'Tomado' : 'Libre', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: tomada ? prTinta2 : prVerde)),
                        if (lugar.isNotEmpty) Text(lugar, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: prGris)),
                      ],
                    ),
            ),
            if (editar && !tomada)
              PopupMenuButton<String>(
                tooltip: 'Opciones del horario',
                onSelected: (v) => alAccion({'accion': v, 'id': aInt(s['id'])}),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'tomada', child: Text('Marcar como tomado')),
                  PopupMenuItem(value: 'eliminar', child: Text('Borrar el horario')),
                ],
              )
            else if (p.isNotEmpty)
              Icon(Icons.chevron_right, color: prGris),
          ],
        ),
      ),
    );
  }
}

/// Crear los horarios de un día (`citasAccion` → crear): la fecha, las horas (de media en media hora) y el lugar.
class _HojaHorarios extends StatefulWidget {
  const _HojaHorarios({required this.hoy, required this.lugares});

  final String hoy;
  final List<String> lugares;

  @override
  State<_HojaHorarios> createState() => _HojaHorariosState();
}

class _HojaHorariosState extends State<_HojaHorarios> {
  late DateTime _fecha = DateTime.tryParse(widget.hoy) ?? DateTime.now();
  final _horas = <String>{};
  late final _lugar = TextEditingController(text: widget.lugares.isEmpty ? '' : widget.lugares.first);

  static final _todas = [
    for (var h = 7; h <= 17; h++)
      for (final m in const ['00', '30']) '${h.toString().padLeft(2, '0')}:$m',
  ];

  @override
  void dispose() {
    _lugar.dispose();
    super.dispose();
  }

  String get _ymd => '${_fecha.year}-${_fecha.month.toString().padLeft(2, '0')}-${_fecha.day.toString().padLeft(2, '0')}';

  static String _hora12(String hm) {
    final p = hm.split(':');
    final h = int.tryParse(p[0]) ?? 0;
    final h12 = h % 12 == 0 ? 12 : h % 12;
    return '$h12:${p[1]} ${h < 12 ? 'a. m.' : 'p. m.'}';
  }

  static const _dias = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];
  static const _meses = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];

  @override
  Widget build(BuildContext context) {
    final hoy = DateTime.tryParse(widget.hoy) ?? DateTime.now();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.86,
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 0, 18, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Horarios de entrevista', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: prTinta)),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const ValueKey('fecha_horarios'),
              onPressed: () async {
                final d = await showDatePicker(context: context, firstDate: hoy, lastDate: hoy.add(const Duration(days: 365)), initialDate: _fecha.isBefore(hoy) ? hoy : _fecha);
                if (d != null) setState(() => _fecha = d);
              },
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), alignment: Alignment.centerLeft, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text('${_dias[_fecha.weekday - 1]} ${_fecha.day} ${_meses[_fecha.month - 1]} ${_fecha.year}', style: const TextStyle(fontSize: 16)),
            ),
            const SizedBox(height: 12),
            Text('Las horas (toca las que quieras)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: prGris)),
            const SizedBox(height: 8),
            Expanded(
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final h in _todas)
                      FilterChip(
                        key: ValueKey('hora_$h'),
                        label: Text(_hora12(h), style: const TextStyle(fontFeatures: prTabular)),
                        selected: _horas.contains(h),
                        onSelected: (si) => setState(() => si ? _horas.add(h) : _horas.remove(h)),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _lugar,
              maxLength: 200,
              decoration: InputDecoration(labelText: 'Lugar', counterText: '', border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
            ),
            if (widget.lugares.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [for (final l in widget.lugares.take(5)) ActionChip(label: Text(l), onPressed: () => setState(() => _lugar.text = l))],
                ),
              ),
            const SizedBox(height: 12),
            SizedBox(
              height: 52,
              child: FilledButton(
                key: const ValueKey('crear_horarios'),
                onPressed: _horas.isEmpty
                    ? null
                    : () {
                        final horas = _horas.toList()..sort();
                        Navigator.of(context).pop({'accion': 'crear', 'fecha': _ymd, 'horas': horas, 'lugar': _lugar.text.trim()});
                      },
                style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                child: Text(_horas.isEmpty ? 'Elige al menos una hora' : 'Crear ${_horas.length} horario${_horas.length == 1 ? '' : 's'}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Formularios ───────────────────────────────────────────────
//
// Como la pestaña de la web (`pintarForms` de `chat/prospectos.blade.php`, 31 oct 2026, el usuario: «que lo de los
// formularios tenga el mismo aspecto que el de la web»): una línea de introducción; cada grupo con su título; cada
// formulario en una tarjeta blanca con sus botones en cuadros (Compartir · WhatsApp · Copiar · QR), y los de un cargo
// juntos en UNA tarjeta con «Elegir cargo», que abre la hoja con el buscador y los cargos en orden, cada uno con sus
// botones al tocarlo.

class _Formularios extends StatelessWidget {
  const _Formularios({required this.e});

  final ProspectosEstado e;

  @override
  Widget build(BuildContext context) {
    final grupos = e.formularios;
    if (grupos == null) return CargandoFicha(error: e.errorFormularios, alReintentar: e.cargarFormularios);
    return RefreshIndicator(
      onRefresh: e.cargarFormularios,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: [
          if (grupos.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text('No hay formularios activos. Se activan en el módulo de Prospectos del sistema.', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: prGris)),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text('Comparte el enlace: cada candidato lo llena desde su teléfono y se identifica adentro.', style: TextStyle(fontSize: 14, height: 1.4, color: prGris)),
            ),
          for (final g in grupos) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
              child: Text(aTexto(g['titulo']), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.2, height: 1.25, color: prTinta)),
            ),
            ..._tarjetas(aListaDeMapas(g['items'])),
          ],
        ],
      ),
    );
  }

  /// Los de un cargo (uno por cargo activo) van juntos en UNA tarjeta, en el sitio del primero; los demás, uno por
  /// tarjeta.
  List<Widget> _tarjetas(List<Map<String, dynamic>> items) {
    final out = <Widget>[];
    final porCargo = <String, List<Map<String, dynamic>>>{};
    for (final it in items) {
      final tipo = _tipoForm(it);
      if (tipo == 'postulacion_cargo' || tipo == 'propuesta_cargo') {
        final lista = porCargo.putIfAbsent(tipo, () => <Map<String, dynamic>>[]);
        if (lista.isEmpty) out.add(_TarjetaCargos(tipo: tipo, items: lista));
        lista.add(it);
      } else {
        out.add(_TarjetaFormulario(it: it));
      }
    }
    return [
      for (var i = 0; i < out.length; i++) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 12), child: out[i]),
    ];
  }
}

/// Qué es cada formulario lo dice el servidor (`tipo`); si no lo trae, su clave (`postulacion:<id>`, `propuesta:<id>`).
String _tipoForm(Map<String, dynamic> it) {
  final t = aTexto(it['tipo']);
  if (t.isNotEmpty) return t;
  final c = aTexto(it['clave']);
  if (c.startsWith('postulacion:')) return 'postulacion_cargo';
  if (c.startsWith('propuesta:')) return 'propuesta_cargo';
  if (c.startsWith('formulario:')) return 'formulario';
  return c;
}

String _nombreCargo(Map<String, dynamic> it) {
  final c = aTexto(it['cargo']);
  if (c.isNotEmpty) return c;
  final t = aTexto(it['titulo']);
  return _tipoForm(it) == 'propuesta_cargo' ? t.replaceFirst(RegExp(r'^Propuesta para '), '') : t;
}

/// «María José» → «maria jose»: para buscar sin acentos ni mayúsculas.
String _sinAcentos(String s) {
  const de = 'áàäâãéèëêíìïîóòöôõúùüûñç';
  const a = 'aaaaaeeeeiiiiooooouuuunc';
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final i = de.indexOf(ch);
    b.write(i >= 0 ? a[i] : ch);
  }
  return b.toString().trim();
}

/// La tarjeta blanca de un formulario (`.form-item` de la web).
class _CajaForm extends StatelessWidget {
  const _CajaForm({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        decoration: BoxDecoration(
          color: prPapel,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: pal.nocturno ? prLinea : const Color(0x0D0F172A)),
          boxShadow: pal.nocturno ? null : const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 2, offset: Offset(0, 1))],
        ),
        child: child,
      );
}

class _TarjetaFormulario extends StatelessWidget {
  const _TarjetaFormulario({required this.it});

  final Map<String, dynamic> it;

  @override
  Widget build(BuildContext context) {
    final desc = aTexto(it['descripcion']);
    return _CajaForm(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(aTexto(it['titulo']), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, height: 1.3, color: prTinta)),
          if (desc.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(desc, style: TextStyle(fontSize: 14, height: 1.4, color: prGris))),
          const SizedBox(height: 12),
          _AccionesForm(it: it),
        ],
      ),
    );
  }
}

/// Los botones de un formulario, en cuadros (`.acc4` de la web): Compartir · WhatsApp · Copiar · QR (el QR, solo a
/// quien puede ver Formularios: el servidor manda `qr`). [alQr] lo abre en la misma fila (en la hoja de cargos).
class _AccionesForm extends StatelessWidget {
  const _AccionesForm({required this.it, this.alQr});

  final Map<String, dynamic> it;
  final VoidCallback? alQr;

  @override
  Widget build(BuildContext context) {
    final url = aTexto(it['url']);
    final texto = aTexto(it['texto']);
    final botones = <Widget>[
      _Acc(
        clave: 'form_compartir',
        icono: Icons.ios_share_rounded,
        texto: 'Compartir',
        alTocar: () => SharePlus.instance.share(ShareParams(text: texto.isEmpty ? url : texto, subject: aTexto(it['titulo']))),
      ),
      if (aTexto(it['whatsapp']).isNotEmpty)
        _Acc(clave: 'form_whatsapp', icono: Icons.chat_rounded, color: prWa, texto: 'WhatsApp', alTocar: () => abrirEnlace(context, aTexto(it['whatsapp']))),
      _Acc(
        clave: 'form_copiar',
        icono: Icons.content_copy_rounded,
        texto: 'Copiar',
        alTocar: () async {
          final mensajero = ScaffoldMessenger.of(context);
          await Clipboard.setData(ClipboardData(text: url));
          mensajero.showSnackBar(const SnackBar(content: Text('Enlace copiado.')));
        },
      ),
      if (aTexto(it['qr']).isNotEmpty) _Acc(clave: 'form_qr', icono: Icons.qr_code_2_rounded, texto: 'QR', alTocar: alQr ?? () => _abrirQr(context, it)),
    ];
    return Row(
      children: [
        for (var i = 0; i < botones.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: botones[i]),
        ],
      ],
    );
  }
}

/// Un cuadro de acción (`.acc`): el icono y su nombre debajo, sobre el gris del suelo; se encoge al presionarlo.
class _Acc extends StatelessWidget {
  const _Acc({required this.clave, required this.icono, required this.texto, required this.alTocar, this.color});

  final String clave;
  final IconData icono;
  final String texto;
  final VoidCallback alTocar;
  final Color? color;

  @override
  Widget build(BuildContext context) => _AlPresionar(
        escala: 0.96,
        child: Material(
          color: _sueloWeb,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            key: ValueKey(clave),
            borderRadius: BorderRadius.circular(14),
            onTap: alTocar,
            child: SizedBox(
              height: 60,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icono, size: 22, color: color ?? prTinta),
                  const SizedBox(height: 4),
                  Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: prTinta)),
                ],
              ),
            ),
          ),
        ),
      );
}

/// El QR de un formulario (el de la página `formularios.qr` del sistema: api.qrserver.com con su URL pública).
String _qrImagen(String url, int lado) => 'https://api.qrserver.com/v1/create-qr-code/?size=${lado}x$lado&margin=10&data=${Uri.encodeComponent(url)}';

class _Qr extends StatelessWidget {
  const _Qr({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: prLinea)),
            child: Image.network(
              _qrImagen(url, 480),
              width: 220,
              height: 220,
              errorBuilder: (_, __, ___) => SizedBox(width: 220, height: 220, child: Center(child: Text('Sin conexión para el QR.', style: TextStyle(color: prGris)))),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SelectableText(url, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: prGris)),
          ),
        ],
      );
}

Future<void> _abrirQr(BuildContext context, Map<String, dynamic> it) {
  final url = aTexto(it['url']);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: prPapel,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(aTexto(it['titulo']), textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: prTinta)),
            Padding(padding: const EdgeInsets.only(top: 2, bottom: 14), child: Text('Para escanearlo con la cámara del teléfono', style: TextStyle(fontSize: 14, color: prGris))),
            _Qr(url: url),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => abrirEnlace(ctx, _qrImagen(url, 800)),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                    icon: const Icon(Icons.download_rounded),
                    label: const Text('Descargar QR'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () async {
                      final mensajero = ScaffoldMessenger.of(ctx);
                      await Clipboard.setData(ClipboardData(text: url));
                      mensajero.showSnackBar(const SnackBar(content: Text('Enlace copiado.')));
                    },
                    style: FilledButton.styleFrom(backgroundColor: prTinta, foregroundColor: prPapel, minimumSize: const Size(0, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                    icon: const Icon(Icons.content_copy_rounded),
                    label: const Text('Copiar enlace'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// Los de un cargo en UNA tarjeta (Marcos, 30 oct 2026: la pestaña era una lista eterna): cuántos hay y «Elegir cargo».
class _TarjetaCargos extends StatelessWidget {
  const _TarjetaCargos({required this.tipo, required this.items});

  final String tipo;
  final List<Map<String, dynamic>> items;

  @override
  Widget build(BuildContext context) {
    final post = tipo == 'postulacion_cargo';
    final n = items.length;
    return _CajaForm(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(post ? 'Postulación por cargo específico' : 'Propuesta por cargo específico', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, height: 1.3, color: prTinta)),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(post ? '$n ${n == 1 ? 'cargo activo' : 'cargos activos'}' : '$n ${n == 1 ? 'cargo con preguntas' : 'cargos con preguntas'}',
                style: TextStyle(fontSize: 14, color: prGris)),
          ),
          const SizedBox(height: 12),
          _AlPresionar(
            child: Material(
              color: _sueloWeb,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                key: ValueKey('elegir_cargo_$tipo'),
                borderRadius: BorderRadius.circular(16),
                onTap: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  backgroundColor: prPapel,
                  builder: (_) => _HojaCargosForm(tipo: tipo, items: items),
                ),
                child: SizedBox(
                  height: 52,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Icon(Icons.work_outline_rounded, size: 20, color: prTinta),
                        const SizedBox(width: 8),
                        Text('Elegir cargo', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: prTinta)),
                        const Spacer(),
                        Icon(Icons.chevron_right_rounded, color: prGris),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// La hoja «Postulación por cargo» / «Propuesta por cargo»: el buscador arriba (sin acentos ni mayúsculas) y los cargos
/// en orden; al tocar uno se despliegan sus botones debajo, uno abierto a la vez, y su QR en la misma fila.
class _HojaCargosForm extends StatefulWidget {
  const _HojaCargosForm({required this.tipo, required this.items});

  final String tipo;
  final List<Map<String, dynamic>> items;

  @override
  State<_HojaCargosForm> createState() => _HojaCargosFormState();
}

class _HojaCargosFormState extends State<_HojaCargosForm> {
  final _buscar = TextEditingController();
  int? _abierto;
  bool _conQr = false;

  @override
  void dispose() {
    _buscar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.tipo == 'postulacion_cargo';
    final lista = [...widget.items]..sort((a, b) => _sinAcentos(_nombreCargo(a)).compareTo(_sinAcentos(_nombreCargo(b))));
    final q = _sinAcentos(_buscar.text);
    final vistos = [for (var i = 0; i < lista.length; i++) if (q.isEmpty || _sinAcentos(_nombreCargo(lista[i])).contains(q)) i];
    final n = lista.length;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.86,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Text(post ? 'Postulación por cargo' : 'Propuesta por cargo', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: prTinta)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 2, 18, 10),
              child: Text(post ? '$n ${n == 1 ? 'cargo activo' : 'cargos activos'}' : '$n ${n == 1 ? 'cargo con preguntas' : 'cargos con preguntas'}',
                  style: TextStyle(fontSize: 14, color: prGris)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: TextField(
                key: const ValueKey('buscar_cargo_form'),
                controller: _buscar,
                onChanged: (_) => setState(() => _abierto = null),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded),
                  hintText: 'Buscar cargo',
                  isDense: true,
                  filled: true,
                  fillColor: _sueloWeb,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Expanded(
              child: vistos.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text('Ningún cargo coincide con «${_buscar.text.trim()}».', style: TextStyle(fontSize: 15, color: prGris)),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
                      itemCount: vistos.length,
                      itemBuilder: (_, k) {
                        final i = vistos[k];
                        final it = lista[i];
                        final abierto = _abierto == i;
                        return Container(
                          decoration: BoxDecoration(border: k == 0 ? null : Border(top: BorderSide(color: prLinea))),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              InkWell(
                                key: ValueKey('cargo_form_$k'),
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => setState(() {
                                  _abierto = abierto ? null : i;
                                  _conQr = false;
                                }),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(minHeight: 52),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                                    child: Row(
                                      children: [
                                        Expanded(child: Text(_nombreCargo(it), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, height: 1.3, color: prTinta))),
                                        AnimatedRotation(
                                          turns: abierto ? 0.25 : 0,
                                          duration: const Duration(milliseconds: 200),
                                          curve: _curvaSalida,
                                          child: Icon(Icons.chevron_right_rounded, color: prGris),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (abierto)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 14),
                                  child: Column(
                                    children: [
                                      _AccionesForm(it: it, alQr: () => setState(() => _conQr = !_conQr)),
                                      if (_conQr) Padding(padding: const EdgeInsets.only(top: 12), child: _Qr(url: aTexto(it['url']))),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// El filtro «Cargo» de la Lista: «Todos los cargos» o el elegido, con la × para quitarlo.
class _FiltroCargo extends StatelessWidget {
  const _FiltroCargo({required this.texto, required this.alTocar, required this.alQuitar});

  final String? texto;
  final VoidCallback alTocar;
  final VoidCallback? alQuitar;

  @override
  Widget build(BuildContext context) {
    final puesto = texto != null;
    return Material(
      color: puesto ? pal.claro(const Color(0xFFDBEAFE)) : prPapel,
      shape: StadiumBorder(side: BorderSide(color: puesto ? prAzul : prLinea, width: 1.5)),
      child: InkWell(
        key: const ValueKey('filtro_cargo'),
        customBorder: const StadiumBorder(),
        onTap: alTocar,
        child: SizedBox(
          height: 44,
          child: Padding(
            padding: EdgeInsets.only(left: 12, right: puesto ? 2 : 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.work_outline, size: 18, color: puesto ? prAzul : prGris),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(texto ?? 'Cargo',
                      overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: puesto ? prAzul : prTinta2)),
                ),
                if (alQuitar != null)
                  IconButton(
                    key: const ValueKey('quitar_cargo'),
                    tooltip: 'Todos los cargos',
                    visualDensity: VisualDensity.compact,
                    onPressed: alQuitar,
                    icon: Icon(Icons.close, size: 18, color: prAzul),
                  )
                else
                  Icon(Icons.expand_more, color: prGris),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// La hoja del filtro «Cargo»: los cargos con alguien postulado (también los cerrados), con cuántos tiene y un buscador.
/// Devuelve el id elegido (0 = todos).
class _HojaCargos extends StatefulWidget {
  const _HojaCargos({required this.cargos, required this.actual});

  final List<({int id, String nombre, bool activo, int n})> cargos;
  final int actual;

  @override
  State<_HojaCargos> createState() => _HojaCargosState();
}

class _HojaCargosState extends State<_HojaCargos> {
  final _buscar = TextEditingController();

  @override
  void dispose() {
    _buscar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _buscar.text.trim().toLowerCase();
    final vistos = widget.cargos.where((c) => q.isEmpty || c.nombre.toLowerCase().contains(q)).toList();
    Widget fila(int id, String nombre, String detalle) => ListTile(
          key: ValueKey('cargo_$id'),
          selected: widget.actual == id,
          title: Text(nombre, style: TextStyle(fontSize: 16, fontWeight: widget.actual == id ? FontWeight.w800 : FontWeight.w600, color: prTinta)),
          subtitle: detalle.isEmpty ? null : Text(detalle, style: TextStyle(fontSize: 13, color: prGris)),
          trailing: widget.actual == id ? Icon(Icons.check, color: prAzul) : null,
          onTap: () => Navigator.of(context).pop(id),
        );
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.78,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
              child: Text('Filtrar por cargo', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: prTinta, letterSpacing: -0.3)),
            ),
            if (widget.cargos.length > 6)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: TextField(
                  controller: _buscar,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: 'Buscar un cargo',
                    isDense: true,
                    filled: true,
                    fillColor: prHueco,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                  ),
                ),
              ),
            Expanded(
              child: ListView(
                children: [
                  if (q.isEmpty) fila(0, 'Todos los cargos', ''),
                  for (final c in vistos)
                    fila(c.id, c.nombre, '${c.n} postulado${c.n == 1 ? '' : 's'}${c.activo ? '' : ' · cerrado'}'),
                  if (vistos.isEmpty)
                    Padding(padding: const EdgeInsets.all(24), child: Text('Ningún cargo con ese nombre.', textAlign: TextAlign.center, style: TextStyle(color: prGris))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
